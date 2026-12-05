/// [BT-SEC-VAPT WBC-17] Spreadsheet formula-injection guard for every CSV the app writes.
/// A text cell whose first character is = + - @ TAB or CR is prefixed with an apostrophe so Excel /
/// Sheets show it as text instead of evaluating it. Plain numbers (e.g. "-500.00") are left alone.
final RegExp _plainNumber = RegExp(r'^[+-]?\d+(\.\d+)?$');

String csvSafeText(String s) {
  if (s.isEmpty) return s;
  if ('=+-@\t\r'.contains(s[0]) && !_plainNumber.hasMatch(s)) return "'$s";
  return s;
}

/// For rows of mixed values: strings are guarded, numbers / null pass through unchanged.
dynamic csvSafeValue(dynamic v) => v is String ? csvSafeText(v) : v;
