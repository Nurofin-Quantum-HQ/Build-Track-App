/// [BT-SEC-VAPT WBC-12] Receipts / documents are URLs written by any teammate, so before the
/// app opens or downloads one it must be https on a host we actually store files on.
class SafeUrl {
  SafeUrl._();

  static const _exactHosts = {
    'res.cloudinary.com',
    'buildtrack-api.nurofin.com',
    'buildtrack.nurofin.com',
  };

  static bool _hostAllowed(String host) =>
      _exactHosts.contains(host) || host.endsWith('.cloudinary.com');

  /// Returns the https [Uri] when [raw] is an allow-listed https URL (an old `http://` link on an
  /// allow-listed host is upgraded to https); otherwise null. `data:`, `javascript:`, `intent:`,
  /// `file:` and any foreign host are rejected.
  static Uri? parseTrusted(String? raw) {
    if (raw == null) return null;
    final u = Uri.tryParse(raw.trim());
    if (u == null || u.host.isEmpty || u.userInfo.isNotEmpty) return null;
    if (u.scheme != 'https' && u.scheme != 'http') return null;
    if (!_hostAllowed(u.host.toLowerCase())) return null;
    if (u.hasPort && u.port != 443 && u.port != 80) return null;
    return u.scheme == 'https' ? u : u.replace(scheme: 'https', port: null);
  }
}
