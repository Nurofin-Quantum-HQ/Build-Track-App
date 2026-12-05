import 'package:flutter_test/flutter_test.dart';
import 'package:buildtrack_mobile/common/utils/csv_safe.dart';
import 'package:buildtrack_mobile/common/utils/safe_url.dart';
import 'package:buildtrack_mobile/services/app_update_service.dart';

// [BT-SEC-VAPT WBC-2 / WBC-12 / WBC-17]
void main() {
  group('csvSafeText', () {
    test('prefixes formula starters on non-numeric text', () {
      expect(csvSafeText('=HYPERLINK("x")'), "'=HYPERLINK(\"x\")");
      expect(csvSafeText('+cmd|x'), "'+cmd|x");
      expect(csvSafeText('-1+1'), "'-1+1");
      expect(csvSafeText('@SUM(A1)'), "'@SUM(A1)");
      expect(csvSafeText('\tx'), "'\tx");
      expect(csvSafeText('\rx'), "'\rx");
    });
    test('leaves normal text and plain numbers alone', () {
      expect(csvSafeText('Cement'), 'Cement');
      expect(csvSafeText('-500.00'), '-500.00');
      expect(csvSafeText('+12'), '+12');
      expect(csvSafeText(''), '');
      expect(csvSafeValue(42), 42);
    });
  });

  group('SafeUrl.parseTrusted', () {
    test('accepts https on file hosts, upgrades http', () {
      expect(SafeUrl.parseTrusted('https://res.cloudinary.com/x/a.jpg')?.toString(), 'https://res.cloudinary.com/x/a.jpg');
      expect(SafeUrl.parseTrusted('http://res.cloudinary.com/x/a.jpg')?.scheme, 'https');
    });
    test('rejects foreign hosts and non-http schemes', () {
      expect(SafeUrl.parseTrusted('https://evil.example/a.jpg'), isNull);
      expect(SafeUrl.parseTrusted('https://res.cloudinary.com.evil.example/a'), isNull);
      expect(SafeUrl.parseTrusted('javascript:alert(1)'), isNull);
      expect(SafeUrl.parseTrusted('data:text/html;base64,AAAA'), isNull);
      expect(SafeUrl.parseTrusted('intent://x#Intent;end'), isNull);
      expect(SafeUrl.parseTrusted(null), isNull);
    });
  });

  group('AppUpdateService allow-list', () {
    test('only the release host/repo', () {
      expect(AppUpdateService.isAllowedDownloadUrl('https://github.com/Nurofin-Quantum-HQ/Build-Track-App/releases/latest/download/app-release.apk'), isTrue);
      expect(AppUpdateService.isAllowedDownloadUrl('https://github.com/attacker/Build-Track-App/releases/latest/download/app-release.apk'), isFalse);
      expect(AppUpdateService.isAllowedDownloadUrl('http://github.com/Nurofin-Quantum-HQ/Build-Track-App/releases/x.apk'), isFalse);
      expect(AppUpdateService.isAllowedDownloadUrl('https://github.com.evil.example/Nurofin-Quantum-HQ/Build-Track-App/releases/x.apk'), isFalse);
      expect(AppUpdateService.isAllowedDownloadUrl('https://evil.example/Nurofin-Quantum-HQ/Build-Track-App/releases/x.apk'), isFalse);
    });
    test('sha256 must be 64 lowercase hex', () {
      expect(AppUpdateService.isValidSha256('a' * 64), isTrue);
      expect(AppUpdateService.isValidSha256(null), isFalse);
      expect(AppUpdateService.isValidSha256('abc'), isFalse);
      expect(AppUpdateService.isValidSha256('G' * 64), isFalse);
    });
    test('update without sha256 is not installable', () {
      const noHash = AppUpdateInfo(
        version: '1.0.1',
        buildNumber: 2,
        downloadUrl: 'https://github.com/Nurofin-Quantum-HQ/Build-Track-App/releases/latest/download/app-release.apk',
        releaseNotes: '',
      );
      expect(noHash.isInstallable, isFalse);
    });
  });
}
