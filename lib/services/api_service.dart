import 'dart:convert';
import 'dart:async';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:buildtrack_mobile/models/project_model.dart';
import 'package:buildtrack_mobile/config/api_config.dart';
import 'package:flutter/foundation.dart';

import 'dart:math';
import 'package:buildtrack_mobile/services/auth_service.dart';
import 'package:buildtrack_mobile/controller/user_session.dart';
import 'package:buildtrack_mobile/common/utils/entry_names.dart';
import 'package:buildtrack_mobile/bug_report/breadcrumbs.dart';

class ApiService {
  /// Optional hook registered at app startup to surface view-only entitlement
  /// blocks returned with HTTP 403 (`code == 'SUBSCRIPTION_READ_ONLY'`).
  static void Function(Map<String, dynamic>? entitlement)? onReadOnlyBlocked;

  static Future<bool> backupCsv() async {
    try {
      final response = await post('/transactions/backup-csv', {});
      return response.statusCode == 200 || response.statusCode == 201;
    } catch (e) {
      debugPrint('Backup CSV Error: $e');
      return false;
    }
  }

  static Future<bool> revertCsv() async {
    try {
      final response = await post('/transactions/revert-csv', {});
      if (response.statusCode == 200 || response.statusCode == 201) {
        return true;
      }
      return false;
    } catch (e) {
      debugPrint('Revert CSV Error: $e');
      return false;
    }
  }

  static List<ProjectModel>? mockProjects;
  static String get baseUrl => ApiConfig.baseUrl;

  static String _generateRequestId() {
    final random = Random();
    String hex(int max) => random.nextInt(max).toRadixString(16).padLeft(2, '0');
    return 'BT-${DateTime.now().toIso8601String().replaceAll(RegExp(r'[-:T.]'), '').substring(0, 14)}-'
           '${hex(256)}${hex(256)}${hex(256)}';
  }

  static Future<Map<String, String>> _getHeaders() async {
    final token = await AuthService.getToken(); // [BT-SEC-05] single source of truth
    return {
      'Content-Type': 'application/json',
      'X-Request-ID': _generateRequestId(),
      if (token != null) 'Authorization': 'Bearer $token',
    };
  }

  /// Problem-report breadcrumbs: failed calls only (method, path without
  /// query, status or "network error"). Never bodies, headers or tokens. The
  /// report endpoint itself is skipped.
  static void _trace(String method, String endpoint, {int? status}) {
    if (status != null && status < 400) return;
    if (endpoint.startsWith('/bug-reports')) return;
    Breadcrumbs.apiFailure(method, endpoint, status);
  }

  static void _checkUnauthorized(http.Response response) {
    if (response.statusCode == 401) {
      AuthService.handleUnauthorized();
      throw Exception('Unauthorized');
    }
    if (response.statusCode == 403) {
      try {
        final decoded = jsonDecode(response.body);
        if (decoded is Map && decoded['code'] == 'SUBSCRIPTION_READ_ONLY') {
          final rawEnt = decoded['entitlement'];
          final ent = rawEnt is Map
              ? Map<String, dynamic>.from(rawEnt)
              : null;
          onReadOnlyBlocked?.call(ent);
        }
      } catch (_) {}
    }
  }

  // --- OFFLINE SYNC LOGIC ---
  //
  // Only new entries (POST /transactions, POST /transactions/bulk) are ever
  // queued when the network is down. Everything else — auth, approvals,
  // payments, every PUT/DELETE — fails with a real error so the screen can
  // say so. A queued POST returns 202 `{offline: true, message}` (see
  // [isOfflineQueued]); it is replayed by [syncOfflineEntries] (one run at a
  // time) for the same signed-in user only, and dropped if the server answers
  // with a 4xx (other than 401).
  static const String _offlineQueueKey = 'offline_post_queue';
  static const String offlineSavedMessage = "Saved offline — will sync when you're back online";
  static const Set<String> _queueableEndpoints = {'/transactions', '/transactions/bulk'};

  static bool _isQueueable(String endpoint, String method) =>
      method == 'POST' && _queueableEndpoints.contains(endpoint.split('?').first);

  /// True when [response] is the 202 "saved offline" reply of a queued POST.
  static bool isOfflineQueued(http.Response response) {
    if (response.statusCode != 202) return false;
    try {
      final body = jsonDecode(response.body);
      return body is Map && body['offline'] == true;
    } catch (_) {
      return false;
    }
  }

  static String _newClientRequestId() {
    final random = Random();
    // Two 24-bit parts: `1 << 32` is 0 on web (JS 32-bit shifts) and nextInt(0) throws.
    String part() => random.nextInt(0xFFFFFF).toRadixString(16).padLeft(6, '0');
    return 'm-${DateTime.now().microsecondsSinceEpoch}-${part()}${part()}';
  }

  static Future<List<Map<String, dynamic>>> _readQueue(SharedPreferences prefs) async {
    try {
      final raw = prefs.getString(_offlineQueueKey);
      if (raw == null || raw.isEmpty) return [];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return [];
      return decoded.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
    } catch (_) {
      return [];
    }
  }

  static Future<void> _queueOfflineRequest(String endpoint, Map<String, dynamic> body) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final queue = await _readQueue(prefs);
      queue.add({
        'endpoint': endpoint,
        'body': body,
        'method': 'POST',
        'userId': UserSession.userId,
        'clientRequestId': body['clientRequestId'],
        'timestamp': DateTime.now().toIso8601String(),
      });
      await prefs.setString(_offlineQueueKey, jsonEncode(queue));
      if (kDebugMode) debugPrint('Queued offline POST to $endpoint');
    } catch (e) {
      if (kDebugMode) debugPrint('Failed to queue offline request: $e');
      rethrow;
    }
  }

  /// Startup clean-up: removes anything older builds queued that must never
  /// be replayed (auth requests with passwords, approvals, PUTs, payments…)
  /// and gives legacy items an owner + id.
  static Future<void> purgeOfflineQueue() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final queue = await _readQueue(prefs);
      if (queue.isEmpty) {
        if (prefs.containsKey(_offlineQueueKey)) await prefs.remove(_offlineQueueKey);
        return;
      }
      final kept = <Map<String, dynamic>>[];
      for (final item in queue) {
        final endpoint = item['endpoint']?.toString() ?? '';
        final method = (item['method'] as String?) ?? 'POST';
        if (!_isQueueable(endpoint, method)) continue;
        final body = item['body'] is Map ? Map<String, dynamic>.from(item['body'] as Map) : <String, dynamic>{};
        final id = (item['clientRequestId'] ?? body['clientRequestId'] ?? _newClientRequestId()).toString();
        body['clientRequestId'] = id;
        kept.add({
          ...item,
          'body': body,
          'clientRequestId': id,
          'userId': (item['userId']?.toString().isNotEmpty ?? false) ? item['userId'] : UserSession.userId,
        });
      }
      if (kDebugMode && kept.length != queue.length) {
        debugPrint('purgeOfflineQueue: dropped ${queue.length - kept.length} non-entry item(s)');
      }
      await prefs.setString(_offlineQueueKey, jsonEncode(kept));
    } catch (e) {
      if (kDebugMode) debugPrint('purgeOfflineQueue error: $e');
    }
  }

  static Future<void>? _syncInFlight;

  /// Replays queued entry POSTs. Only one sync runs at a time; concurrent
  /// callers share it.
  static Future<void> syncOfflineEntries() {
    return _syncInFlight ??= _syncOfflineEntries().whenComplete(() => _syncInFlight = null);
  }

  static Future<void> _syncOfflineEntries() async {
    try {
      final me = UserSession.userId;
      if (me.isEmpty) return;
      final prefs = await SharedPreferences.getInstance();
      final queue = await _readQueue(prefs);
      final mine = queue.where((r) => (r['userId']?.toString() ?? '') == me).toList();
      if (mine.isEmpty) return;

      if (kDebugMode) debugPrint('Syncing ${mine.length} offline entries...');
      final headers = await _getHeaders();
      if (!headers.containsKey('Authorization')) return;
      final done = <String>{}; // clientRequestIds synced or dropped

      for (final req in mine) {
        final id = req['clientRequestId']?.toString() ?? '';
        try {
          final response = await http
              .post(Uri.parse('$baseUrl${req['endpoint']}'), headers: headers, body: jsonEncode(req['body']))
              .timeout(const Duration(seconds: 30));
          final code = response.statusCode;
          if (code >= 200 && code < 300) {
            if (kDebugMode) debugPrint('Synced: ${req['endpoint']}');
            done.add(id);
          } else if (code >= 400 && code < 500 && code != 401 && code != 408 && code != 429) {
            // The server refused it — retrying will never succeed.
            if (kDebugMode) debugPrint('Dropped offline entry ($code): ${response.body}');
            done.add(id);
          } else {
            break; // 401 / 5xx: try again later, keep order.
          }
        } catch (_) {
          break; // still offline
        }
      }
      if (done.isEmpty) return;
      // Re-read: entries may have been queued while we were syncing.
      final latest = await _readQueue(prefs);
      latest.removeWhere((r) => done.contains(r['clientRequestId']?.toString() ?? ''));
      await prefs.setString(_offlineQueueKey, jsonEncode(latest));
    } catch (e) {
      if (kDebugMode) debugPrint('Failed to sync offline entries: $e');
    }
  }

  static Future<http.Response> get(
    String endpoint, {
    Duration timeout = const Duration(seconds: 90),
  }) async {
    final headers = await _getHeaders();
    final url = '$baseUrl$endpoint';
    debugPrint('API Request [GET]: $url');
    final http.Response response;
    try {
      response = await http
          .get(Uri.parse(url), headers: headers)
          .timeout(timeout);
    } catch (_) {
      _trace('GET', endpoint);
      rethrow;
    }
    _trace('GET', endpoint, status: response.statusCode);

    _checkUnauthorized(response);

    // Opportunistically sync
    syncOfflineEntries();

    return response;
  }

  static Future<http.Response> post(
    String endpoint,
    Map<String, dynamic> body,
  ) async {
    final headers = await _getHeaders();
    final url = '$baseUrl$endpoint';
    debugPrint('API Request [POST]: $url');
    final queueable = _isQueueable(endpoint, 'POST');
    if (queueable && body['clientRequestId'] == null) {
      body = {...body, 'clientRequestId': _newClientRequestId()};
    }
    http.Response response;
    try {
      response = await http
          .post(Uri.parse(url), headers: headers, body: jsonEncode(body))
          .timeout(const Duration(seconds: 90));
    } catch (e) {
      // Network error / timeout (the request may not have reached the server).
      _trace('POST', endpoint);
      if (!queueable) rethrow;
      debugPrint('Network/API error caught: $e. Queuing entry for offline sync.');
      await _queueOfflineRequest(endpoint, body);
      return http.Response(jsonEncode({'offline': true, 'message': offlineSavedMessage}), 202);
    }
    debugPrint('Status: ${response.statusCode}');
    _trace('POST', endpoint, status: response.statusCode);
    _checkUnauthorized(response);
    // Opportunistically sync
    syncOfflineEntries();
    return response;
  }

  static Future<http.Response> put(
    String endpoint,
    Map<String, dynamic> body,
  ) async {
    final headers = await _getHeaders();
    final url = '$baseUrl$endpoint';
    debugPrint('API Request [PUT]: $url');
    final http.Response response;
    try {
      response = await http
          .put(Uri.parse(url), headers: headers, body: jsonEncode(body))
          .timeout(const Duration(seconds: 90));
    } catch (_) {
      _trace('PUT', endpoint);
      rethrow;
    }
    debugPrint('Status: ${response.statusCode}');
    _trace('PUT', endpoint, status: response.statusCode);
    _checkUnauthorized(response);
    // Opportunistically sync
    syncOfflineEntries();
    return response;
  }
  static Future<http.Response> patch(
    String endpoint,
    Map<String, dynamic> body,
  ) async {
    final headers = await _getHeaders();
    final url = '$baseUrl$endpoint';
    debugPrint('API Request [PATCH]: $url');
    final http.Response response;
    try {
      response = await http
          .patch(Uri.parse(url), headers: headers, body: jsonEncode(body))
          .timeout(const Duration(seconds: 90));
    } catch (_) {
      _trace('PATCH', endpoint);
      rethrow;
    }
    debugPrint('Status: ${response.statusCode}');
    _trace('PATCH', endpoint, status: response.statusCode);
    _checkUnauthorized(response);
    return response;
  }

  static Future<http.Response> delete(String endpoint, {Map<String, dynamic>? body}) async {
    final headers = await _getHeaders();
    final url = '$baseUrl$endpoint';
    debugPrint('API Request [DELETE]: $url');
    final http.Response response;
    try {
      response = await http
          .delete(Uri.parse(url), headers: headers, body: body == null ? null : jsonEncode(body))
          .timeout(const Duration(seconds: 90));
    } catch (_) {
      _trace('DELETE', endpoint);
      rethrow;
    }
    debugPrint('Status: ${response.statusCode}');
    _trace('DELETE', endpoint, status: response.statusCode);

    _checkUnauthorized(response);

    return response;
  }
  static Future<List<ProjectModel>> fetchProjects() async {
    if (mockProjects != null) return mockProjects!;
    try {
      final response = await get('/projects');
      if (response.statusCode == 200) {
        final decoded = json.decode(response.body);
        List<dynamic> rawList = [];
        if (decoded is List) {
          rawList = decoded;
        } else if (decoded is Map) {
          rawList = decoded['projects'] ?? decoded['data'] ?? [];
        }
        List<ProjectModel> validProjects = [];
        for (var item in rawList) {
          try {
            validProjects.add(
              ProjectModel.fromJson(item as Map<String, dynamic>),
            );
          } catch (e) {
            if (kDebugMode) {
              debugPrint('CRASH parsing project ${item['_id']}: $e');
            }
          }
        }
        return validProjects;
      } else if (response.statusCode == 401) {
        if (kDebugMode) {
          debugPrint('AUTH Error: Token missing (401).');
        }
        throw Exception('Unauthorized');
      } else {
        if (kDebugMode) {
          debugPrint('GET /projects failed: ${response.statusCode}');
        }
        throw Exception('Failed to load projects (HTTP ${response.statusCode})');
      }
    } catch (e) {
      // Callers (ProjectProvider) keep their previous data on error — never
      // turn a failed load into an empty list.
      if (kDebugMode) {
        debugPrint('fetchProjects Master Error: $e');
      }
      rethrow;
    }
  }
  static Future<ProjectModel?> addProject(Map<String, dynamic> payload) async {
    try {
      final response = await post('/projects', payload);
      if (response.statusCode == 200 || response.statusCode == 201) {
        final decoded = json.decode(response.body);
        final Map<String, dynamic> projectJson =
            (decoded is Map && decoded.containsKey('project'))
            ? decoded['project'] as Map<String, dynamic>
            : decoded as Map<String, dynamic>;
        return ProjectModel.fromJson(projectJson);
      } else {
        if (kDebugMode) {
          debugPrint(
            'POST /projects failed (${response.statusCode}): ${response.body}',
          );
        }
        return null;
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint('addProject Error: $e');
      }
      return null;
    }
  }
  /// Project insights analytics (GET /projects/:id/insights).
  /// Throws an Exception with the server's message on failure.
  static Future<Map<String, dynamic>> fetchProjectInsights(String projectId) async {
    final response = await get('/projects/$projectId/insights');
    if (response.statusCode == 200) {
      return json.decode(response.body) as Map<String, dynamic>;
    }
    String message = 'Could not load project insights (${response.statusCode})';
    try {
      final body = json.decode(response.body);
      if (body is Map && body['message'] != null) message = '${body['message']}';
    } catch (_) {}
    throw Exception(message);
  }

  static Future<ProjectModel?> fetchProjectById(String id) async {
    try {
      final response = await get('/projects/$id');
      if (response.statusCode == 200) {
        final decoded = json.decode(response.body);
        final Map<String, dynamic> projectJson =
            (decoded is Map && decoded.containsKey('project'))
            ? decoded['project'] as Map<String, dynamic>
            : decoded as Map<String, dynamic>;
        return ProjectModel.fromJson(projectJson);
      }
      return null;
    } catch (e) {
      if (kDebugMode) {
        debugPrint('fetchProjectById error: $e');
      }
      return null;
    }
  }
  static Future<List<dynamic>> fetchMaterials({String? projectId}) async {
    try {
      String endpoint = '/transactions?filterByViewAccess=true&limit=10000';
      if (projectId != null && projectId.isNotEmpty && projectId != 'all') {
        endpoint += '&project=$projectId';
      }
      final response = await get(endpoint);
      if (response.statusCode == 200) {
        final decoded = json.decode(response.body);
        if (decoded is List) {
          return decoded;
        } else if (decoded is Map) {
          return decoded['transactions'] ?? decoded['data'] ?? [];
        }
        return [];
      } else if (response.statusCode == 401) {
        if (kDebugMode) {
          debugPrint(
            'AUTH Error: Token missing or expired (401). Body: ${response.body}',
          );
        }
        throw Exception('Unauthorized – please log in again');
      } else {
        if (kDebugMode) {
          debugPrint(
            'GET /transactions failed with status ${response.statusCode}: ${response.body}',
          );
        }
        throw Exception(
          'Failed to load transactions (HTTP ${response.statusCode})',
        );
      }
    } catch (e) {
      // Throw (don't return []): an empty list here was cached by
      // ProjectProvider and showed ₹0 everywhere until the next good load.
      if (kDebugMode) {
        debugPrint('GET Error: $e');
      }
      rethrow;
    }
  }
  static Future<bool> addMaterial(Map<String, dynamic> payload) async {
    try {
      final response = await post('/transactions', payload);
      if (kDebugMode) {
        debugPrint('=== SERVER RESPONSE DEBUG ===');
        debugPrint('Status Code: ${response.statusCode}');
        debugPrint('Response Body: ${response.body}');
        debugPrint('=============================');
      }
      // 202 = saved offline (queued); see [isOfflineQueued].
      return response.statusCode == 200 || response.statusCode == 201 || isOfflineQueued(response);
    } catch (e) {
      if (kDebugMode) {
        debugPrint('POST Error: $e');
      }
      return false;
    }
  }
  static Future<Map<String, dynamic>?> addTransactionsBulk(
    List<Map<String, dynamic>> payloads,
  ) async {
    try {
      final response = await post('/transactions/bulk', {
        'transactions': payloads,
      });
      if (kDebugMode) {
        debugPrint('=== BULK UPLOAD SERVER RESPONSE ===');
        debugPrint('Status Code: ${response.statusCode}');
        debugPrint('Response Body: ${response.body}');
        debugPrint('===================================');
      }
      if (response.statusCode == 207 ||
          response.statusCode == 200 ||
          response.statusCode == 201 ||
          isOfflineQueued(response)) {
        // 202 → `{offline: true, message}` (queued for sync).
        return json.decode(response.body);
      }
      return null;
    } catch (e) {
      if (kDebugMode) {
        debugPrint('BULK POST Error: $e');
      }
      return null;
    }
  }
  static Future<Map<String, dynamic>?> addTransaction(
    Map<String, dynamic> payload,
  ) async {
    try {
      final response = await post('/transactions', payload);
      if (kDebugMode) {
        debugPrint('=== SERVER RESPONSE DEBUG ===');
        debugPrint('Status Code: ${response.statusCode}');
        debugPrint('Response Body: ${response.body}');
        debugPrint('=============================');
      }
      // 202 → `{offline: true, message}`: queued for sync, no server id yet.
      if (response.statusCode == 200 || response.statusCode == 201 || isOfflineQueued(response)) {
        return json.decode(response.body);
      }
      return null;
    } catch (e) {
      if (kDebugMode) {
        debugPrint('POST Error: $e');
      }
      return null;
    }
  }
  static Future<http.Response> updateTransactionPayment(
    String id,
    Map<String, dynamic> payload,
  ) async {
    // Return response directly so caller can distinguish status codes
    Breadcrumbs.tap('Update payment');
    return await put('/transactions/$id', payload);
  }
  static Future<bool> updateTransaction(
    String id,
    Map<String, dynamic> payload,
  ) async {
    try {
      final response = await put('/transactions/$id', payload);
      if (kDebugMode) {
        debugPrint('=== PUT UPDATE TRANSACTION RESPONSE ===');
        debugPrint('Status Code: ${response.statusCode}');
        debugPrint('Response Body: ${response.body}');
      }
      return response.statusCode == 200 || response.statusCode == 201;
    } catch (e) {
      if (kDebugMode) {
        debugPrint('PUT /transactions/$id Error: $e');
      }
      return false;
    }
  }
  static Future<bool> deleteTransaction(String id) async {
    try {
      final response = await delete('/transactions/$id');
      if (kDebugMode) {
        debugPrint('=== DELETE TRANSACTION RESPONSE ===');
        debugPrint('Status Code: ${response.statusCode}');
      }
      return response.statusCode == 200 || response.statusCode == 204;
    } catch (e) {
      if (kDebugMode) {
        debugPrint('DELETE /transactions/$id Error: $e');
      }
      return false;
    }
  }
  static Future<Uint8List> downloadProjectArchive(String id, {bool zip = false}) async {
    final token = await AuthService.getToken();
    final response = await http.get(
      Uri.parse('$baseUrl/projects/$id/export-archive?format=${zip ? 'zip' : 'xlsx'}'),
      headers: {
        if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
      },
    );
    if (response.statusCode == 200) {
      if (zip && !(response.headers['content-type'] ?? '').toLowerCase().startsWith('application/zip')) {
        throw Exception('Full ZIP backup is unavailable on this server. Please download Excel instead.');
      }
      final bytes = response.bodyBytes;
      if (bytes.length < 4 || bytes[0] != 80 || bytes[1] != 75) {
        throw Exception('Invalid archive');
      }
      return bytes;
    }
    String msg = 'Failed to download project archive (${response.statusCode})';
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map && decoded['message'] is String) {
        msg = decoded['message'] as String;
      }
    } catch (_) {}
    throw Exception(msg);
  }

  static Future<String?> deleteProjectWithError(String id) async {
    try {
      final response = await delete('/projects/$id');
      if (response.statusCode == 200 || response.statusCode == 204) {
        return null;
      }
      try {
        final decoded = jsonDecode(response.body);
        if (decoded is Map && decoded['message'] is String) {
          return decoded['message'] as String;
        }
      } catch (_) {}
      return 'Failed to delete project (${response.statusCode})';
    } catch (e) {
      return 'Network error: $e';
    }
  }

  static Future<bool> deleteProject(String id) async {
    try {
      final response = await delete('/projects/$id');
      if (kDebugMode) {
        debugPrint('=== DELETE PROJECT RESPONSE ===');
        debugPrint('Status Code: ${response.statusCode}');
      }
      return response.statusCode == 200 || response.statusCode == 204;
    } catch (e) {
      if (kDebugMode) {
        debugPrint('DELETE /projects/$id Error: $e');
      }
      return false;
    }
  }
  static Future<Map<String, dynamic>?> fetchTransactionById(String id) async {
    try {
      final response = await get('/transactions/$id');
      if (kDebugMode) {
        debugPrint('=== FETCH TRANSACTION BY ID ===');
        debugPrint('Status Code: ${response.statusCode}');
        debugPrint('Body: ${response.body}');
      }
      if (response.statusCode == 200) {
        final decoded = json.decode(response.body);
        if (decoded is Map<String, dynamic>) {
          return decoded['transaction'] ?? decoded['data'] ?? decoded;
        }
      }
      return null;
    } catch (e) {
      if (kDebugMode) {
        debugPrint('fetchTransactionById error: $e');
      }
      return null;
    }
  }
  static Future<List<dynamic>> fetchInventory(String projectId) async {
    try {
      String endpoint = '/transactions?limit=10000&filterByViewAccess=true';
      if (projectId.isNotEmpty) endpoint += '&project=$projectId';
      final response = await get(endpoint);
      if (kDebugMode) {
        debugPrint('fetchInventory status: ${response.statusCode}');
        debugPrint('fetchInventory body: ${response.body}');
      }
      if (response.statusCode == 200) {
        final decoded = json.decode(response.body);
        List<dynamic> raw = [];
        if (decoded is List) {
          raw = decoded;
        } else if (decoded is Map) {
          raw =
              (decoded['transactions'] ??
                      decoded['inventory'] ??
                      decoded['data'] ??
                      decoded['items'] ??
                      [])
                  as List<dynamic>;
        }
        final Map<String, Map<String, dynamic>> grouped = {};
        for (final t in raw) {
          final String rawType = (t['type'] ?? '')
              .toString()
              .trim()
              .toLowerCase();
          if (rawType == 'income' || rawType == 'revenue') {
            continue;
          }
          final String approvalStatus = (t['approvalStatus'] ?? '')
              .toString()
              .toLowerCase()
              .trim();
          if (approvalStatus != 'approved') {
            continue;
          }
          final String itemName =
              (t['title'] ?? t['materialName'] ?? t['name'] ?? 'Unknown')
                  .toString()
                  .trim();
          String tabType = 'material';
          if (rawType == 'wages' || rawType == 'labour') {
            tabType = 'labour';
          } else if (rawType == 'expense' || rawType == 'equipment') {
            tabType = 'equipment';
          } else if (rawType == 'materials') {
            tabType = 'material';
          } else {
            final String originalCategory =
                (t['category'] ?? t['materialName'] ?? '')
                    .toString()
                    .trim()
                    .toLowerCase();
            if (originalCategory == 'labour' ||
                originalCategory == 'wages' ||
                originalCategory == 'labor' ||
                originalCategory.contains('labour')) {
              tabType = 'labour';
            } else if (originalCategory == 'equipment' ||
                originalCategory == 'machinery' ||
                originalCategory == 'expense') {
              tabType = 'equipment';
            }
          }
          String unit = (t['unit'] ?? '').toString().trim();
          if (unit.toLowerCase() == 'units' || unit.toLowerCase() == 'unit') {
            unit = '';
          }
          final String key = '$itemName||$tabType||$unit';
          final double qty = (t['quantity'] ?? t['purchased'] ?? 0).toDouble();
          final bool isPositive =
              t['subType']?.toString().toLowerCase() != 'consumption' &&
              t['materialType']?.toString().toLowerCase() != 'usage';
          if (grouped.containsKey(key)) {
            if (isPositive) {
              grouped[key]!['purchased'] =
                  (grouped[key]!['purchased'] as double) + qty;
              grouped[key]!['closingStock'] =
                  (grouped[key]!['closingStock'] as double) + qty;
            } else {
              grouped[key]!['used'] = (grouped[key]!['used'] as double) + qty;
              grouped[key]!['closingStock'] =
                  (grouped[key]!['closingStock'] as double) - qty;
            }
            (grouped[key]!['transactions'] as List<dynamic>).add(t);
          } else {
            grouped[key] = {
              '_id': t['_id'] ?? key,
              'materialName': itemName,
              'category': tabType,
              'purchased': isPositive ? qty : 0.0,
              'used': isPositive ? 0.0 : qty,
              'closingStock': isPositive ? qty : -qty,
              'threshold': 10.0,
              'unit': unit,
              'transactions': [t],
            };
          }
        }
        for (final item in grouped.values) {
          final txs = item['transactions'] as List<dynamic>;
          txs.sort((a, b) {
            final dateA = a['date'] ?? '';
            final dateB = b['date'] ?? '';
            return dateB.toString().compareTo(dateA.toString());
          });
        }
        if (kDebugMode) {
          debugPrint('fetchInventory grouped items: ${grouped.length}');
        }
        return grouped.values.toList();
      } else {
        if (kDebugMode) {
          debugPrint(
            'fetchInventory failed: ${response.statusCode} ${response.body}',
          );
        }
        throw Exception('Failed to load inventory (HTTP ${response.statusCode})');
      }
    } catch (e, stack) {
      if (kDebugMode) {
        debugPrint('Inventory GET Error: $e');
        debugPrint(stack.toString());
      }
      rethrow;
    }
  }
  static Future<void> addInventoryItem({
    required String materialName,
    required double purchased,
    required String unit,
    required String projectId,
    required String category,
    double threshold = 10,
  }) async {
    try {
      final response = await post('/inventory/add', {
        'materialName': materialName,
        'purchased': purchased,
        'unit': unit,
        'project': projectId,
        'category': category,
        'threshold': threshold,
      });
      if (response.statusCode != 200 && response.statusCode != 201) {
        if (kDebugMode) {
          debugPrint(
            'addInventoryItem failed (${response.statusCode}): ${response.body}',
          );
        }
        throw Exception('Failed to add inventory item');
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint('addInventoryItem Error: $e');
      }
      rethrow;
    }
  }
  static Future<List<dynamic>> searchMaterials({
    String? query,
    String? category,
    String? projectId,
  }) async {
    try {
      String endpoint = '/transactions?limit=10000&filterByViewAccess=true&';
      if (projectId != null && projectId.isNotEmpty) {
        endpoint += 'project=$projectId&';
      }
      if (query != null && query.isNotEmpty) endpoint += 'search=$query&';
      if (category != null && category.isNotEmpty && category != 'All') {
        String backendType = 'Materials';
        if (category.toLowerCase() == 'labour') backendType = 'Wages';
        if (category.toLowerCase() == 'equipment') backendType = 'Expense';
        endpoint += 'type=$backendType&';
      }
      final response = await get(endpoint);
      if (response.statusCode == 200) {
        final decoded = json.decode(response.body);
        List<dynamic> raw = [];
        if (decoded is List) {
          raw = decoded;
        } else if (decoded is Map) {
          raw =
              (decoded['transactions'] ?? decoded['data'] ?? [])
                  as List<dynamic>;
        }
        final Map<String, Map<String, dynamic>> grouped = {};
        for (final t in raw) {
          final String rawType = (t['type'] ?? '')
              .toString()
              .trim()
              .toLowerCase();
          if (rawType == 'income' || rawType == 'revenue') {
            continue;
          }
          final String approvalStatus = (t['approvalStatus'] ?? '')
              .toString()
              .toLowerCase()
              .trim();
          if (approvalStatus != 'approved') {
            continue;
          }
          final String itemName =
              (t['title'] ?? t['materialName'] ?? t['name'] ?? 'Unknown')
                  .toString()
                  .trim();
          String tabType = 'material';
          if (rawType == 'wages' || rawType == 'labour') {
            tabType = 'labour';
          } else if (rawType == 'expense' || rawType == 'equipment') {
            tabType = 'equipment';
          } else if (rawType == 'materials') {
            tabType = 'material';
          } else {
            final String originalCategory =
                (t['category'] ?? t['materialName'] ?? '')
                    .toString()
                    .trim()
                    .toLowerCase();
            if (originalCategory == 'labour' ||
                originalCategory == 'wages' ||
                originalCategory == 'labor' ||
                originalCategory.contains('labour')) {
              tabType = 'labour';
            } else if (originalCategory == 'equipment' ||
                originalCategory == 'machinery' ||
                originalCategory == 'expense') {
              tabType = 'equipment';
            }
          }
          String unit = (t['unit'] ?? '').toString().trim();
          if (unit.toLowerCase() == 'units' || unit.toLowerCase() == 'unit') {
            unit = '';
          }
          final String key = '$itemName||$tabType||$unit';
          final double qty = (t['quantity'] ?? t['purchased'] ?? 0).toDouble();
          final bool isPositive =
              t['subType']?.toString().toLowerCase() != 'consumption' &&
              t['materialType']?.toString().toLowerCase() != 'usage';
          if (grouped.containsKey(key)) {
            if (isPositive) {
              grouped[key]!['purchased'] =
                  (grouped[key]!['purchased'] as double) + qty;
              grouped[key]!['closingStock'] =
                  (grouped[key]!['closingStock'] as double) + qty;
            } else {
              grouped[key]!['used'] = (grouped[key]!['used'] as double) + qty;
              grouped[key]!['closingStock'] =
                  (grouped[key]!['closingStock'] as double) - qty;
            }
            (grouped[key]!['transactions'] as List<dynamic>).add(t);
          } else {
            grouped[key] = {
              '_id': t['_id'] ?? key,
              'materialName': itemName,
              'category': tabType,
              'purchased': isPositive ? qty : 0.0,
              'used': isPositive ? 0.0 : qty,
              'closingStock': isPositive ? qty : -qty,
              'threshold': 10.0,
              'unit': unit,
              'transactions': [t],
            };
          }
        }
        for (final item in grouped.values) {
          final txs = item['transactions'] as List<dynamic>;
          txs.sort((a, b) {
            final dateA = a['date'] ?? '';
            final dateB = b['date'] ?? '';
            return dateB.toString().compareTo(dateA.toString());
          });
        }
        return grouped.values.toList();
      } else {
        throw Exception('Search failed with status: ${response.statusCode}');
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint('Search API Error: $e');
      }
      return [];
    }
  }
  static Future<List<dynamic>> fetchDailyTasks() async {
    try {
      final response = await get('/tasks/daily');
      if (response.statusCode == 200) {
        final decoded = json.decode(response.body);
        if (decoded is List) return decoded;
        if (decoded is Map) return decoded['tasks'] ?? decoded['data'] ?? [];
        return [];
      } else {
        throw Exception('Failed to load daily tasks');
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint('Tasks API Error: $e');
      }
      return [];
    }
  }
  static Future<String?> resetPassword(String email) async {
    try {
      final response = await post('/auth/forgot-password', {'email': email});
      if (response.statusCode == 200 || response.statusCode == 201) {
        final body = json.decode(response.body);
        return body['resetToken'] as String?;
      } else {
        throw Exception('Server returned ${response.statusCode}');
      }
    } catch (e) {
      if (kDebugMode) debugPrint('resetPassword Error: $e');
      rethrow;
    }
  }
  static Future<void> confirmResetPassword({
    required String token,
    required String password,
  }) async {
    try {
      final response = await post('/auth/reset-password', {
        'token': token,
        'password': password,
      });
      if (response.statusCode != 200 && response.statusCode != 201) {
        final body = json.decode(response.body);
        throw Exception(body['message'] ?? 'Failed to reset password');
      }
    } catch (e) {
      if (kDebugMode) debugPrint('confirmResetPassword Error: $e');
      rethrow;
    }
  }
  static Future<List<dynamic>> fetchRecentTransactions({
    required String projectId,
    required String type,
    String? userId,
  }) async {
    try {
      String url = '/transactions?project=$projectId&type=$type&limit=5';
      if (userId != null && userId.isNotEmpty) {
        url += '&createdBy=$userId';
      }
      final response = await get(url);
      if (response.statusCode == 200) {
        final decoded = json.decode(response.body);
        if (decoded is List) return decoded;
        if (decoded is Map) {
          final list = (decoded['transactions'] ?? decoded['data'] ?? []) as List<dynamic>;
          return list.where((tx) => tx['type'] == type).toList();
        }
      }
      return [];
    } catch (e) {
      if (kDebugMode) {
        debugPrint('fetchRecentTransactions Error: $e');
      }
      return [];
    }
  }
  /// Name suggestions for an entry form: every name used on [projectId]
  /// (first), then elsewhere in the company, for transaction [type].
  ///
  /// Whole company, not just this user: GET /transactions (live server,
  /// b7de495) never requires `createdBy` — it already limits results to the
  /// projects the caller may see (an admin's own projects; a team member's
  /// accessible projects), so the filter is dropped for everyone.
  ///
  /// Spelling variants ("M sand", "M-Sand", "msand") are one suggestion
  /// (same [entryNameKey]) shown with the most common spelling.
  static Future<List<Map<String, dynamic>>> fetchSuggestions({
    required String projectId,
    required String type,
  }) async {
    Future<List<dynamic>> load(String url) async {
      try {
        final r = await get(url);
        if (r.statusCode != 200) return const [];
        final d = json.decode(r.body);
        if (d is List) return d;
        if (d is Map) {
          final list = (d['transactions'] ?? d['data'] ?? []) as List<dynamic>;
          return list.where((tx) => tx is Map && tx['type'] == type).toList();
        }
      } catch (_) {}
      return const [];
    }

    try {
      final type_ = Uri.encodeQueryComponent(type);
      final results = await Future.wait([
        load('/transactions?limit=10000&project=$projectId&type=$type_'),
        load('/transactions?limit=10000&type=$type_'),
      ]);
      final projectTxs = results[0], globalTxs = results[1];
      final Map<String, Map<String, dynamic>> byKey = {};
      final Map<String, int> frequency = {};
      final Map<String, bool> isCurrentProject = {};
      final Map<String, List<String>> spellings = {};
      final projectIds = <String>{};
      void add(Map<String, dynamic> tx, bool inProject) {
        final title = (tx['title'] ?? tx['name'] ?? '').toString().trim();
        final key = entryNameKey(title);
        if (key.isEmpty) return;
        (spellings[key] ??= []).add(title);
        frequency[key] = (frequency[key] ?? 0) + 1;
        if (inProject) isCurrentProject[key] = true;
        isCurrentProject[key] ??= false;
        final existing = byKey[key];
        // Prefill from the newest entry, preferring this project's.
        final exInProject = existing?[r'$fromProject'] == true;
        final newer = (tx['date']?.toString() ?? '').compareTo(existing?['date']?.toString() ?? '') > 0;
        final preferNew = existing == null || (inProject && !exInProject) || (inProject == exInProject && newer);
        if (preferNew) byKey[key] = Map<String, dynamic>.from(tx)..[r'$fromProject'] = inProject;
      }

      for (final raw in projectTxs) {
        if (raw is! Map) continue;
        final tx = Map<String, dynamic>.from(raw);
        final id = (tx['_id'] ?? tx['id'] ?? '').toString();
        if (id.isNotEmpty) projectIds.add(id);
        add(tx, true);
      }
      for (final raw in globalTxs) {
        if (raw is! Map) continue;
        final tx = Map<String, dynamic>.from(raw);
        final id = (tx['_id'] ?? tx['id'] ?? '').toString();
        if (id.isNotEmpty && projectIds.contains(id)) continue; // already counted
        add(tx, false);
      }
      final entries = byKey.entries.toList()
        ..sort((a, b) {
          final aProj = isCurrentProject[a.key] == true ? 1 : 0;
          final bProj = isCurrentProject[b.key] == true ? 1 : 0;
          if (aProj != bProj) return bProj - aProj;
          final dateCmp = (b.value['date']?.toString() ?? '').compareTo(a.value['date']?.toString() ?? '');
          if (dateCmp != 0) return dateCmp;
          return (frequency[b.key] ?? 0) - (frequency[a.key] ?? 0);
        });
      final result = <Map<String, dynamic>>[];
      for (final e in entries.take(50)) {
        final record = Map<String, dynamic>.from(e.value)
          ..remove(r'$fromProject')
          ..['title'] = mostCommonSpelling(spellings[e.key] ?? const []) ?? e.value['title']
          ..[r'$freq'] = frequency[e.key] ?? 1
          ..[r'$isCurrentProject'] = isCurrentProject[e.key] ?? false;
        result.add(record);
      }
      if (kDebugMode) {
        debugPrint('fetchSuggestions [$type]: ${result.length} unique suggestions');
      }
      return result;
    } catch (e, stack) {
      if (kDebugMode) {
        debugPrint('fetchSuggestions Error: $e');
        debugPrint(stack.toString());
      }
      return [];
    }
  }
  static Future<Map<String, dynamic>?> fetchPendingApprovals() async {
    try {
      final response = await get('/approvals/pending');
      if (kDebugMode) {
        debugPrint('fetchPendingApprovals status: ${response.statusCode}');
        debugPrint('fetchPendingApprovals body: ${response.body}');
      }
      if (response.statusCode == 200) {
        return json.decode(response.body) as Map<String, dynamic>;
      }
      return null;
    } catch (e) {
      if (kDebugMode) debugPrint('fetchPendingApprovals error: $e');
      return null;
    }
  }
  static Future<bool> assignSupervisorOversight(
    String supervisorId,
    List<String> roles,
  ) async {
    try {
      final response = await put('/users/$supervisorId/oversight', {
        'overseesRoles': roles,
      });
      return response.statusCode == 200 || response.statusCode == 201;
    } catch (e) {
      if (kDebugMode) debugPrint('assignSupervisorOversight error: $e');
      return false;
    }
  }
  static Future<Map<String, dynamic>?> fetchApprovalsHistory({
    String? projectId,
  }) async {
    try {
      String endpoint = '/approvals/history';
      if (projectId != null && projectId.isNotEmpty) {
        endpoint += '?project=$projectId';
      }
      final response = await get(endpoint);
      if (kDebugMode) {
        debugPrint('fetchApprovalsHistory status: ${response.statusCode}');
        debugPrint('fetchApprovalsHistory body: ${response.body}');
      }
      if (response.statusCode == 200) {
        return json.decode(response.body) as Map<String, dynamic>;
      }
      return null;
    } catch (e) {
      if (kDebugMode) debugPrint('fetchApprovalsHistory error: $e');
      return null;
    }
  }
  static Future<bool> approveTransaction(String txId) async {
    Breadcrumbs.tap('Approve entry');
    try {
      final response = await put('/transactions/$txId/approve', {});
      return response.statusCode == 200;
    } catch (e) {
      if (kDebugMode) debugPrint('approveTransaction error: $e');
      return false;
    }
  }
  static Future<bool> rejectTransaction(String txId, String reason) async {
    Breadcrumbs.tap('Reject entry');
    try {
      final response = await put('/transactions/$txId/reject', {
        'rejectionReason': reason,
      });
      return response.statusCode == 200;
    } catch (e) {
      if (kDebugMode) debugPrint('rejectTransaction error: $e');
      return false;
    }
  }
  static Future<bool> approveProjectUpdate(String updateId) async {
    Breadcrumbs.tap('Approve progress update');
    try {
      final response = await put('/project-updates/$updateId/approve', {});
      return response.statusCode == 200;
    } catch (e) {
      if (kDebugMode) debugPrint('approveProjectUpdate error: $e');
      return false;
    }
  }
  static Future<bool> rejectProjectUpdate(
    String updateId,
    String reason,
  ) async {
    Breadcrumbs.tap('Reject progress update');
    try {
      final response = await put('/project-updates/$updateId/reject', {
        'rejectionReason': reason,
      });
      return response.statusCode == 200;
    } catch (e) {
      if (kDebugMode) debugPrint('rejectProjectUpdate error: $e');
      return false;
    }
  }
  static Future<List<dynamic>> fetchMyRecentEntries({String? projectId}) async {
    try {
      String url = '/transactions?limit=10&filterByViewAccess=true';
      if (projectId != null && projectId.isNotEmpty) {
        url += '&project=$projectId';
      }
      final response = await get(url);
      if (response.statusCode == 200) {
        final decoded = json.decode(response.body);
        final List<dynamic> rawEntries = decoded is List
            ? decoded
            : (decoded['transactions'] ?? decoded['data'] ?? [])
                  as List<dynamic>;
        final filtered = rawEntries.where((entry) {
          if (entry is! Map<String, dynamic>) return false;
          final type = (entry['type'] ?? '').toString().toLowerCase().trim();
          final approvalStatus = (entry['approvalStatus'] ?? '')
              .toString()
              .toLowerCase()
              .trim();
          if (type == 'income' || type == 'revenue') return false;
          if (approvalStatus == 'rejected') return false;
          if (approvalStatus != 'approved') {
            return false;
          }
          return true;
        }).toList();
        filtered.sort((a, b) {
          final aDate = (a['date'] ?? a['createdAt'] ?? '').toString();
          final bDate = (b['date'] ?? b['createdAt'] ?? '').toString();
          return bDate.compareTo(aDate);
        });
        return filtered.take(10).toList();
      }
    } catch (e) {
      debugPrint('fetchMyRecentEntries error: $e');
    }
    return [];
  }
  static Future<Map<String, dynamic>?> requestEsignature(
      String clientEmail, Map<String, dynamic> meta) async {
    try {
      final response = await post(
        '/esign/request',
        {'clientEmail': clientEmail, 'meta': meta},
      );
      if (response.statusCode == 201) {
        return json.decode(response.body);
      }
    } catch (e) {
      if (kDebugMode) debugPrint('requestEsignature error: $e');
    }
    return null;
  }
  static Future<Map<String, dynamic>?> checkEsignatureStatus(String requestId) async {
    try {
      final response = await get('/esign/status/$requestId');
      if (response.statusCode == 200) {
        return json.decode(response.body);
      }
    } catch (e) {
      if (kDebugMode) debugPrint('checkEsignatureStatus error: $e');
    }
    return null;
  }
  static Future<Map<String, dynamic>?> getEsignatureDetails(String token) async {
    try {
      final response = await get('/esign/details/$token');
      if (response.statusCode == 200) {
        return json.decode(response.body);
      }
    } catch (e) {
      if (kDebugMode) debugPrint('getEsignatureDetails error: $e');
    }
    return null;
  }
  /// Throws on failure so the Activity list can show "Couldn't load · Retry"
  /// instead of a false "All caught up".
  static Future<Map<String, dynamic>> fetchNotificationPage({int page = 1, int limit = 50}) async {
    final response = await get('/notifications?page=$page&limit=$limit');
    if (response.statusCode == 200) {
      final decoded = json.decode(response.body);
      if (decoded is Map<String, dynamic>) return decoded;
    }
    throw Exception('Failed to load notifications (${response.statusCode})');
  }

  static Future<List<dynamic>> getNotifications() async {
    try {
      final data = await fetchNotificationPage();
      return (data['items'] as List?) ?? [];
    } catch (e) {
      if (kDebugMode) debugPrint('getNotifications error: $e');
      return [];
    }
  }

  static Future<int> getUnreadNotificationCount() async {
    try {
      final response = await get('/notifications/unread-count');
      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        if (data is Map<String, dynamic>) return (data['unreadCount'] as int?) ?? 0;
      }
    } catch (e) {
      if (kDebugMode) debugPrint('getUnreadNotificationCount error: $e');
    }
    return 0;
  }

  static Future<Map<String, dynamic>> getNotificationPreferences() async {
    try {
      final response = await get('/notifications/preferences');
      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        if (data is Map<String, dynamic>) {
          return Map<String, dynamic>.from((data['preferences'] as Map?) ?? {});
        }
      }
    } catch (e) {
      if (kDebugMode) debugPrint('getNotificationPreferences error: $e');
    }
    return {};
  }

  static Future<bool> saveNotificationPreferences(Map<String, dynamic> preferences) async {
    try {
      final response = await put('/notifications/preferences', {'preferences': preferences});
      return response.statusCode == 200;
    } catch (e) {
      if (kDebugMode) debugPrint('saveNotificationPreferences error: $e');
      return false;
    }
  }

  static Future<bool> markNotificationAsRead(String id) async {
    try {
      final response = await put('/notifications/$id/read', {});
      return response.statusCode == 200;
    } catch (e) {
      if (kDebugMode) debugPrint('markNotificationAsRead error: $e');
      return false;
    }
  }

  static Future<bool> markAllNotificationsAsRead() async {
    try {
      final response = await put('/notifications/read-all', {});
      return response.statusCode == 200;
    } catch (e) {
      if (kDebugMode) debugPrint('markAllNotificationsAsRead error: $e');
      return false;
    }
  }

  static Future<bool> clearAllNotifications() async {
    try {
      final response = await delete('/notifications/all');
      return response.statusCode == 200;
    } catch (e) {
      if (kDebugMode) debugPrint('clearAllNotifications error: $e');
      return false;
    }
  }
}

