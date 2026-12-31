import 'dart:convert';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:buildtrack_mobile/config/api_config.dart';
import 'package:buildtrack_mobile/controller/user_session.dart';
import 'package:buildtrack_mobile/services/api_service.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:buildtrack_mobile/config/navigator_key.dart';
import 'package:buildtrack_mobile/controller/inventory_provider.dart';
import 'package:buildtrack_mobile/controller/project_provider.dart';
import 'package:buildtrack_mobile/controller/subscription_provider.dart';
import 'package:buildtrack_mobile/controller/theme_provider.dart';
import 'package:buildtrack_mobile/screen/reports/report.dart' show ReportFilterState;
import 'package:buildtrack_mobile/services/push_notification_service.dart';
import 'package:buildtrack_mobile/bug_report/report_queue.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';

class AuthService {
  // [BT-SEC-05] The JWT lives in OS-backed secure storage (Keystore/Keychain),
  // not SharedPreferences (which is plaintext on Android). All token reads go
  // through getToken() so there is a single source of truth.
  static const _secure = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );
  static const _kTokenKey = 'token';

  /// True from the moment a logout starts until the next successful login.
  /// Responses that come back 401 after that (requests that were in flight
  /// when the user tapped Logout, or screens refreshing while they unmount)
  /// are not a "session expired" event — the session was ended on purpose —
  /// so [handleUnauthorized] ignores them. It also makes a real expiry show
  /// its alert once, not once per concurrent 401.
  static bool _sessionEnded = false;
  static GoogleSignIn _createGoogleSignIn() {
    return GoogleSignIn(
      scopes: const ['email', 'profile'],
      clientId: kIsWeb ? ApiConfig.googleServerClientId : null,
      serverClientId: kIsWeb ? null : ApiConfig.googleServerClientId,
    );
  }

  static Future<Map<String, dynamic>> _persistAuthSuccess(
    Map<String, dynamic> data, {
    String? fallbackEmail,
  }) async {
    final token = data['token'];
    final Map<String, dynamic> user = Map<String, dynamic>.from(
      data['user'] ?? {},
    );
    if (token == null) {
      throw Exception('Token not found in login response');
    }
    await _secure.write(key: _kTokenKey, value: token.toString()); // [BT-SEC-05]
    _sessionEnded = false;
    final prefs = await SharedPreferences.getInstance();
    final roleStr = user['role']?.toString() ?? 'Mason';
    final emailToCache =
        user['email']?.toString().trim().isNotEmpty == true
            ? user['email'].toString().trim()
            : (fallbackEmail ?? '').trim();
    await prefs.setString('user_role', roleStr);
    if (emailToCache.isNotEmpty) {
      await prefs.setString('cached_email', emailToCache); // Cache the email for auto-fill
    }
    await UserSession.fromLoginResponse(user);
    debugPrint(
      '[AuthService] Login OK — role=$roleStr '
      'projectId=${UserSession.projectId} '
      'permissions=${UserSession.permissions}',
    );
    return data;
  }

  static Future<Map<String, dynamic>?> login(
    String email,
    String password,
  ) async {
    try {
      final response = await ApiService.post('/auth/login', {
        'email': email,
        'password': password,
      });
      final data = jsonDecode(response.body);
      if (response.statusCode == 200) {
        return await _persistAuthSuccess(
          Map<String, dynamic>.from(data as Map),
          fallbackEmail: email,
        );
      } else {
        final message = data is Map && data.containsKey('message')
            ? data['message'].toString()
            : 'Login failed (${response.statusCode})';
        throw Exception(message);
      }
    } catch (e) {
      debugPrint('[AuthService] Login error: $e');
      rethrow;
    }
  }

  /// Signs in via native Google Sign-In and exchanges the Google ID token for
  /// a BuildTrack JWT via `POST /auth/google/mobile`.
  /// Returns `null` if the user cancels the Google account picker.
  static Future<Map<String, dynamic>?> loginWithGoogle() async {
    try {
      final googleSignIn = _createGoogleSignIn();
      final account = await googleSignIn.signIn();
      if (account == null) return null;

      final auth = await account.authentication;
      final idToken = auth.idToken;
      if (idToken == null || idToken.isEmpty) {
        throw Exception(
          'Google sign-in did not return an ID token. Please check OAuth configuration.',
        );
      }

      // Direct HTTP call (not ApiService.post): a 401 from token verification
      // must surface the server's message instead of triggering session-expired logout.
      final response = await http
          .post(
            Uri.parse('${ApiService.baseUrl}/auth/google/mobile'),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({'idToken': idToken}),
          )
          .timeout(const Duration(seconds: 30));

      Map<String, dynamic>? data;
      try {
        final decoded = jsonDecode(response.body);
        if (decoded is Map) {
          data = Map<String, dynamic>.from(decoded);
        }
      } catch (_) {}

      if (response.statusCode == 200 && data != null) {
        return await _persistAuthSuccess(data, fallbackEmail: account.email);
      }
      if (response.statusCode == 404) {
        throw Exception(
          'Google sign-in is not available on this server yet. Please update the backend.',
        );
      }
      final message = data != null && data['message'] != null
          ? data['message'].toString()
          : 'Google sign-in failed (${response.statusCode})';
      throw Exception(message);
    } on PlatformException catch (e) {
      debugPrint('[AuthService] Google PlatformException: ${e.code} ${e.message}');
      if (e.code == 'sign_in_canceled') return null;
      if (e.code == 'network_error') {
        throw Exception("Can't reach Google. Check your connection and try again.");
      }
      if (e.code == 'sign_in_failed' && (e.message?.contains('10:') == true || e.message?.contains('ApiException: 10') == true)) {
        throw Exception(
          'Google sign-in is not configured for this app signature yet (SHA-1 / OAuth client).',
        );
      }
      throw Exception(e.message?.isNotEmpty == true ? e.message! : 'Google sign-in failed.');
    } catch (e) {
      debugPrint('[AuthService] Google login error: $e');
      rethrow;
    }
  }
  /// Called by ApiService for every 401. Logs out with the "Session expired"
  /// alert only when a signed-in session was actually rejected by the server:
  /// - not after an intentional logout (in-flight requests coming back 401),
  /// - not when no token is stored (e.g. a wrong password on the login screen),
  /// - and only once when several requests fail together.
  static Future<void> handleUnauthorized() async {
    if (_sessionEnded) return;
    final token = await getToken();
    if (token == null || token.isEmpty) return;
    if (_sessionEnded) return; // a logout started while we were reading the token
    await logout(sessionExpired: true);
  }

  static Future<void> logout({bool sessionExpired = false}) async {
    // Set synchronously, before any await, so 401s that race with this logout
    // are recognised as part of it.
    _sessionEnded = true;
    // Stop pushes for this account on this device (needs the JWT, so before
    // it is deleted). Time-boxed; never throws.
    await PushNotificationService.unregister();
    // Sign out of Google Sign-In so the user can choose a different Google account next time.
    try {
      await _createGoogleSignIn().signOut();
    } catch (_) {}
    // [BT-SEC-VAPT WBC-11] Tell the server (clears the web cookie; best effort, time-boxed, never
    // throws). Plain http on purpose: ApiService would treat a 401 as another session expiry.
    // Real token revocation needs a backend change, see CROSS-FILE-REQUESTS.md.
    try {
      final tok = await getToken();
      if (tok != null && tok.isNotEmpty) {
        await http.post(
          Uri.parse('${ApiService.baseUrl}/auth/logout'),
          headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer $tok'},
        ).timeout(const Duration(seconds: 4));
      }
    } catch (_) {}
    await _secure.deleteAll(); // [BT-SEC-05] [BT-SEC-VAPT WBC-11] everything in secure storage, not just the token
    try {
      await BugReportQueue().clearAll(); // [BT-SEC-VAPT WBC-11] queued reports + their screenshots
    } catch (_) {}
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('token');       // clear any pre-migration plaintext token
    await prefs.remove('jwt_token');
    await prefs.remove('user_role');
    await UserSession.clear();
    ReportFilterState.reset();
    debugPrint('[AuthService] Logged out — session cleared');

    final ctx = globalNavigatorKey.currentContext;
    if (ctx != null) {
      // Every logout path (button, session expiry, delete account) clears the
      // previous account's in-memory data and theme.
      try {
        ctx.read<ProjectProvider>().clear();
        ctx.read<InventoryProvider>().clear();
        ctx.read<SubscriptionProvider>().clear();
        ctx.read<ThemeProvider>().reload();
      } catch (e) {
        debugPrint('[AuthService] provider reset after logout failed: $e');
      }
    }

    if (globalNavigatorKey.currentContext != null) {
      if (sessionExpired) {
        ScaffoldMessenger.of(globalNavigatorKey.currentContext!).showSnackBar(
          SnackBar(
            content: const Text('Session expired. Please log in again.'),
            backgroundColor: Colors.red.shade600,
          ),
        );
      }
      Navigator.of(globalNavigatorKey.currentContext!).pushNamedAndRemoveUntil('/login', (route) => false);
    }
  }

  /// Startup check of the stored token against GET /auth/me.
  ///
  /// * true  — the server accepted it (session refreshed), **or** the server
  ///   couldn't be asked (offline, timeout, 5xx): keep the user signed in.
  /// * false — no token, or the server rejected it (401/403/404 …): the
  ///   caller sends the user to Login.
  ///
  /// Uses a plain request (not ApiService.get) so a 401 here doesn't fire the
  /// global "session expired" logout before the app is even drawn — and so
  /// a 401 is never mistaken for "offline" (that left expired sessions stuck
  /// on an empty Home).
  static Future<bool> validateSession({Duration timeout = const Duration(seconds: 8)}) async {
    final token = await getToken();
    if (token == null || token.isEmpty) return false;
    http.Response response;
    try {
      response = await http.get(
        Uri.parse('${ApiService.baseUrl}/auth/me'),
        headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer $token'},
      ).timeout(timeout);
    } catch (e) {
      debugPrint('[AuthService] Session check failed (offline?): $e');
      return true;
    }
    if (response.statusCode == 200) {
      try {
        final data = jsonDecode(response.body);
        if (data is Map && data['user'] is Map) {
          await UserSession.fromLoginResponse(Map<String, dynamic>.from(data['user'] as Map));
          _sessionEnded = false;
          return true;
        }
      } catch (e) {
        debugPrint('[AuthService] /auth/me parse error: $e');
      }
      return true; // reachable + accepted, odd body: keep the cached session
    }
    if (response.statusCode >= 500) return true; // server trouble ≠ signed out
    debugPrint('[AuthService] Session rejected (${response.statusCode})');
    return false;
  }

  static Future<void> updateStoredToken(String token) async {
    if (token.isEmpty) return;
    await _secure.write(key: _kTokenKey, value: token);
    _sessionEnded = false;
  }

  static Future<String?> getToken() async {
    // [BT-SEC-05] Prefer secure storage. One-time migration: if a token from a
    // previous app version is still in SharedPreferences, move it into secure
    // storage and clear the plaintext copy, so existing sessions survive the update.
    final secureToken = await _secure.read(key: _kTokenKey);
    if (secureToken != null && secureToken.isNotEmpty) return secureToken;

    final prefs = await SharedPreferences.getInstance();
    final legacy = prefs.getString('token') ?? prefs.getString('jwt_token');
    if (legacy != null && legacy.isNotEmpty) {
      await _secure.write(key: _kTokenKey, value: legacy);
      await prefs.remove('token');
      await prefs.remove('jwt_token');
      return legacy;
    }
    return null;
  }

  static Future<String?> getUserRole() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString('user_role');
  }

  static Future<bool> isLoggedIn() async {
    final token = await getToken();
    return token != null && token.isNotEmpty;
  }
}
