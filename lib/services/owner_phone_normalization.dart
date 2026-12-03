String digitsOnlyPhone(String value) {
  return value.replaceAll(RegExp(r'[^0-9]'), '');
}

bool isLikelyOwnerPhone(String value) {
  return digitsOnlyPhone(value).length >= 10;
}

String normalizeOwnerPhone(String value) {
  final raw = value.trim();
  final digits = digitsOnlyPhone(raw);
  if (digits.length == 10) return '+91$digits';
  if (digits.length == 12 && digits.startsWith('91')) return '+$digits';
  return raw;
}
