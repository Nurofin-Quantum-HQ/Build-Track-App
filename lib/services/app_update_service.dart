import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart' as crypto;
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:open_filex/open_filex.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:buildtrack_mobile/common/widgets/app_update_dialog.dart';

class AppUpdateInfo {
  final String version;
  final int buildNumber;
  final String downloadUrl;
  final String releaseNotes;
  final bool forceUpdate;
  final DateTime? publishedAt;

  /// [BT-SEC-VAPT WBC-2] Lower-case hex SHA-256 of the APK, published in version.json by CI.
  /// An update without a valid hash is never offered or installed.
  final String? sha256;

  const AppUpdateInfo({
    required this.version,
    required this.buildNumber,
    required this.downloadUrl,
    required this.releaseNotes,
    this.forceUpdate = false,
    this.publishedAt,
    this.sha256,
  });

  /// True when the download URL is on the allow-listed release host and a SHA-256 is present.
  bool get isInstallable =>
      AppUpdateService.isAllowedDownloadUrl(downloadUrl) &&
      AppUpdateService.isValidSha256(sha256);

  factory AppUpdateInfo.fromJson(Map<String, dynamic> json) {
    return AppUpdateInfo(
      version: json['version'] as String? ?? '1.0.0',
      buildNumber: (json['buildNumber'] as num?)?.toInt() ?? 1,
      downloadUrl: json['downloadUrl'] as String? ??
          'https://github.com/Nurofin-Quantum-HQ/Build-Track-App/releases/latest/download/app-release.apk',
      releaseNotes: json['releaseNotes'] as String? ??
          'Latest performance improvements and bug fixes.',
      forceUpdate: json['forceUpdate'] as bool? ?? false,
      publishedAt: json['publishedAt'] != null
          ? DateTime.tryParse(json['publishedAt'] as String)
          : null,
      sha256: (json['sha256'] as String?)?.trim().toLowerCase(),
    );
  }
}

class AppUpdateCheckResult {
  final bool isAvailable;
  final AppUpdateInfo? info;
  final String currentVersion;
  final int currentBuildNumber;

  const AppUpdateCheckResult({
    required this.isAvailable,
    this.info,
    required this.currentVersion,
    required this.currentBuildNumber,
  });
}

class AppUpdateService {
  /// [BT-SEC-VAPT WBC-2] Master switch for the sideload self-updater.
  /// Default (no define) = enabled, the current behaviour for APKs distributed outside Google Play.
  /// Google Play builds MUST be made with `--dart-define=PLAY_STORE=true`: that disables every
  /// update check/download/install path here, and the same define makes Gradle strip the
  /// REQUEST_INSTALL_PACKAGES permission from the release manifest.
  static const bool enabled = !bool.fromEnvironment('PLAY_STORE');

  // [BT-SEC-VAPT WBC-2] The only repo the updater may download from.
  static const String _repoPathPrefix = '/Nurofin-Quantum-HQ/Build-Track-App/releases/';
  // GitHub serves release assets through these hosts after a redirect from github.com.
  static const Set<String> _redirectHosts = {
    'objects.githubusercontent.com',
    'release-assets.githubusercontent.com',
    'github-releases.githubusercontent.com',
  };
  static final RegExp _sha256Re = RegExp(r'^[0-9a-f]{64}$');

  static bool isValidSha256(String? v) => v != null && _sha256Re.hasMatch(v);

  /// https://github.com/Nurofin-Quantum-HQ/Build-Track-App/releases/... only.
  static bool isAllowedDownloadUrl(String url) {
    final u = Uri.tryParse(url);
    return u != null &&
        u.scheme == 'https' &&
        u.host == 'github.com' &&
        !u.hasPort &&
        u.userInfo.isEmpty &&
        u.path.startsWith(_repoPathPrefix);
  }

  static bool _isAllowedRedirectTarget(Uri u) =>
      u.scheme == 'https' &&
      !u.hasPort &&
      u.userInfo.isEmpty &&
      (u.host == 'github.com' ? u.path.startsWith(_repoPathPrefix) : _redirectHosts.contains(u.host));

  static const String _primaryUrl =
      'https://github.com/Nurofin-Quantum-HQ/Build-Track-App/releases/latest/download/version.json';
  static const String _fallbackUrl =
      'https://raw.githubusercontent.com/Nurofin-Quantum-HQ/Build-Track-App/main/version.json';

  static const String _prefLastPromptTime = 'bt_app_update_last_prompt_time';
  static const String _prefDismissedBuild = 'bt_app_update_dismissed_build';

  /// Fetch remote metadata and compare with current app version.
  static Future<AppUpdateCheckResult> checkForUpdate() async {
    if (!enabled) {
      return const AppUpdateCheckResult(
        isAvailable: false,
        currentVersion: '',
        currentBuildNumber: 0,
      );
    }
    try {
      final packageInfo = await PackageInfo.fromPlatform();
      final currentVersion = packageInfo.version;
      final currentBuildNumber = int.tryParse(packageInfo.buildNumber) ?? 0;

      AppUpdateInfo? remoteInfo;

      // Try primary release asset URL first with cache-busting timestamp
      try {
        final cacheBusterUri = Uri.parse(
          '$_primaryUrl?t=${DateTime.now().millisecondsSinceEpoch}',
        );
        final res = await http.get(cacheBusterUri).timeout(
              const Duration(seconds: 12),
            );
        if (res.statusCode == 200) {
          final data = jsonDecode(res.body) as Map<String, dynamic>;
          remoteInfo = AppUpdateInfo.fromJson(data);
        }
      } catch (e) {
        debugPrint('[AppUpdateService] Primary check failed: $e');
      }

      // Try GitHub Releases API fallback if primary asset failed
      if (remoteInfo == null) {
        try {
          final res = await http.get(
            Uri.parse('https://api.github.com/repos/Nurofin-Quantum-HQ/Build-Track-App/releases/latest'),
            headers: {'User-Agent': 'BuildTrack-App', 'Accept': 'application/vnd.github.v3+json'},
          ).timeout(const Duration(seconds: 10));
          if (res.statusCode == 200) {
            final data = jsonDecode(res.body) as Map<String, dynamic>;
            final assets = (data['assets'] as List?) ?? [];
            final versionAsset = assets.firstWhere(
              (a) => (a['name'] as String?) == 'version.json',
              orElse: () => null,
            );
            if (versionAsset != null && versionAsset['browser_download_url'] != null) {
              final vRes = await http.get(Uri.parse(versionAsset['browser_download_url'] as String)).timeout(const Duration(seconds: 10));
              if (vRes.statusCode == 200) {
                remoteInfo = AppUpdateInfo.fromJson(jsonDecode(vRes.body) as Map<String, dynamic>);
              }
            }
          }
        } catch (e) {
          debugPrint('[AppUpdateService] API fallback failed: $e');
        }
      }

      // Try raw github fallback as last resort
      if (remoteInfo == null) {
        try {
          final res = await http.get(Uri.parse(_fallbackUrl)).timeout(
                const Duration(seconds: 5),
              );
          if (res.statusCode == 200) {
            final data = jsonDecode(res.body) as Map<String, dynamic>;
            remoteInfo = AppUpdateInfo.fromJson(data);
          }
        } catch (e) {
          debugPrint('[AppUpdateService] Fallback check failed: $e');
        }
      }

      // [BT-SEC-VAPT WBC-2] Untrusted / unverifiable metadata (foreign host, no SHA-256) is dropped.
      if (remoteInfo != null && !remoteInfo.isInstallable) {
        debugPrint('[AppUpdateService] Ignoring update metadata: download URL not allow-listed or sha256 missing');
        remoteInfo = null;
      }

      if (remoteInfo == null) {
        return AppUpdateCheckResult(
          isAvailable: false,
          currentVersion: currentVersion,
          currentBuildNumber: currentBuildNumber,
        );
      }

      final isAvailable = _isUpdateAvailable(
        currentVersion: currentVersion,
        currentBuildNumber: currentBuildNumber,
        remoteVersion: remoteInfo.version,
        remoteBuildNumber: remoteInfo.buildNumber,
      );

      return AppUpdateCheckResult(
        isAvailable: isAvailable,
        info: remoteInfo,
        currentVersion: currentVersion,
        currentBuildNumber: currentBuildNumber,
      );
    } catch (e) {
      debugPrint('[AppUpdateService] Update check error: $e');
      return const AppUpdateCheckResult(
        isAvailable: false,
        currentVersion: '1.0.0',
        currentBuildNumber: 0,
      );
    }
  }

  static bool _isUpdateAvailable({
    required String currentVersion,
    required int currentBuildNumber,
    required String remoteVersion,
    required int remoteBuildNumber,
  }) {
    if (remoteBuildNumber > currentBuildNumber && remoteBuildNumber > 0) {
      return true;
    }
    return _isSemanticNewer(remoteVersion, currentVersion);
  }

  static bool _isSemanticNewer(String remote, String current) {
    try {
      final rParts = remote.split('.').map((e) => int.tryParse(e) ?? 0).toList();
      final cParts = current.split('.').map((e) => int.tryParse(e) ?? 0).toList();

      while (rParts.length < 3) {
        rParts.add(0);
      }
      while (cParts.length < 3) {
        cParts.add(0);
      }

      for (int i = 0; i < 3; i++) {
        if (rParts[i] > cParts[i]) return true;
        if (rParts[i] < cParts[i]) return false;
      }
    } catch (_) {}
    return false;
  }

  /// Check whether we should prompt the user right now (respects 1h snooze).
  static Future<bool> shouldPrompt(AppUpdateInfo info) async {
    if (info.forceUpdate) return true;
    final prefs = await SharedPreferences.getInstance();
    final dismissedBuild = prefs.getInt(_prefDismissedBuild);
    final lastPromptMillis = prefs.getInt(_prefLastPromptTime) ?? 0;
    final nowMillis = DateTime.now().millisecondsSinceEpoch;

    // If already dismissed this exact build and within 1 hour, snooze briefly.
    // If a newer build is released or 1 hour has passed, prompt again.
    if (dismissedBuild == info.buildNumber) {
      final hoursPassed = (nowMillis - lastPromptMillis) / (1000 * 60 * 60);
      if (hoursPassed < 1) return false;
    }
    return true;
  }

  /// Mark the update as dismissed for later reminder.
  static Future<void> markDismissed(int buildNumber) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_prefDismissedBuild, buildNumber);
    await prefs.setInt(_prefLastPromptTime, DateTime.now().millisecondsSinceEpoch);
  }

  /// Downloads the APK with progress streaming.
  ///
  /// [BT-SEC-VAPT WBC-2] Only https://github.com/Nurofin-Quantum-HQ/Build-Track-App/releases/...
  /// is accepted (redirects are followed by hand and every hop is re-checked), and the file is
  /// deleted and an error thrown unless its SHA-256 equals [expectedSha256] from version.json.
  static Future<File?> downloadApk(
    String url, {
    required String? expectedSha256,
    required void Function(double progress, int received, int total) onProgress,
    required void Function(String message) onStatus,
  }) async {
    if (!enabled) throw Exception('Updates are not available in this build.');
    if (!isAllowedDownloadUrl(url)) {
      throw Exception('The update location is not trusted. Update cancelled.');
    }
    if (!isValidSha256(expectedSha256)) {
      throw Exception('The update cannot be verified (missing checksum). Update cancelled.');
    }
    final client = http.Client();
    try {
      onStatus('Connecting to download server...');
      var current = Uri.parse(url);
      http.StreamedResponse response;
      var hops = 0;
      while (true) {
        final request = http.Request('GET', current)..followRedirects = false;
        response = await client.send(request);
        if (response.isRedirect) {
          final loc = response.headers['location'];
          await response.stream.drain<void>();
          final next = loc == null ? null : current.resolve(loc);
          if (next == null || !_isAllowedRedirectTarget(next) || ++hops > 5) {
            throw Exception('The update server redirected to an untrusted location. Update cancelled.');
          }
          current = next;
          continue;
        }
        break;
      }

      if (response.statusCode >= 400) {
        throw Exception('Server returned HTTP ${response.statusCode}');
      }

      final totalBytes = response.contentLength ?? 0;
      final tempDir = await getTemporaryDirectory();
      final targetFile = File('${tempDir.path}/buildtrack-update.apk');

      if (await targetFile.exists()) {
        try {
          await targetFile.delete();
        } catch (_) {}
      }

      onStatus('Downloading update...');
      final sink = targetFile.openWrite();
      final digestSink = _DigestSink();
      final hasher = crypto.sha256.startChunkedConversion(digestSink);
      int receivedBytes = 0;

      try {
        await for (final chunk in response.stream) {
          sink.add(chunk);
          hasher.add(chunk);
          receivedBytes += chunk.length;
          final progress = totalBytes > 0
              ? (receivedBytes / totalBytes).clamp(0.0, 1.0)
              : 0.0;
          onProgress(progress, receivedBytes, totalBytes);
        }
        await sink.flush();
      } finally {
        await sink.close();
      }
      hasher.close();

      onStatus('Verifying download...');
      final actual = digestSink.value?.toString().toLowerCase();
      if (actual == null || actual != expectedSha256!.toLowerCase()) {
        try {
          await targetFile.delete();
        } catch (_) {}
        throw Exception('The downloaded update failed its integrity check and was discarded.');
      }
      onStatus('Download complete.');
      return targetFile;
    } finally {
      client.close();
    }
  }

  /// Initiates APK package installation.
  static Future<bool> installApk(File apkFile, {required String? expectedSha256}) async {
    if (!enabled) return false;
    if (!await apkFile.exists()) return false;
    // [BT-SEC-VAPT WBC-2] Re-verify right before handing the file to the installer
    // (the temp file could have been swapped since the download finished).
    if (!isValidSha256(expectedSha256) ||
        (await crypto.sha256.bind(apkFile.openRead()).first).toString() != expectedSha256!.toLowerCase()) {
      try {
        await apkFile.delete();
      } catch (_) {}
      return false;
    }

    if (Platform.isAndroid) {
      try {
        final status = await Permission.requestInstallPackages.status;
        if (status.isDenied) {
          final res = await Permission.requestInstallPackages.request();
          if (!res.isGranted) {
            debugPrint('[AppUpdateService] REQUEST_INSTALL_PACKAGES not granted yet.');
          }
        }
      } catch (e) {
        debugPrint('[AppUpdateService] Permission check error: $e');
      }
    }

    final result = await OpenFilex.open(
      apkFile.path,
      type: 'application/vnd.android.package-archive',
    );
    debugPrint('[AppUpdateService] Install open result: ${result.type} - ${result.message}');
    return result.type == ResultType.done;
  }

  /// High-level method to check and display update prompt if available.
  static Future<void> checkAndPrompt(
    BuildContext context, {
    bool forceCheck = false,
  }) async {
    if (!enabled) return; // [BT-SEC-VAPT WBC-2] Play builds never self-update
    if (!context.mounted) return;

    final check = await checkForUpdate();
    if (!context.mounted) return;

    if (check.isAvailable && check.info != null) {
      final ok = forceCheck ? true : await shouldPrompt(check.info!);
      if (ok && context.mounted) {
        showDialog(
          context: context,
          barrierDismissible: !check.info!.forceUpdate,
          builder: (ctx) => AppUpdateDialog(
            info: check.info!,
            currentVersion: check.currentVersion,
            currentBuildNumber: check.currentBuildNumber,
          ),
        );
      }
    } else if (forceCheck && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'BuildTrack is up to date (v${check.currentVersion})',
          ),
          duration: const Duration(seconds: 2),
        ),
      );
    }
  }
}

/// Collects the single digest produced by a chunked SHA-256 conversion.
class _DigestSink implements Sink<crypto.Digest> {
  crypto.Digest? value;
  @override
  void add(crypto.Digest data) => value = data;
  @override
  void close() {}
}
