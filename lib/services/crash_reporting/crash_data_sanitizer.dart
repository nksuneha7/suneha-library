class CrashDataSanitizer {
  static const int maxMessageLength = 500;
  static const int maxStackLength = 12000;
  static const Set<String> safeContextKeys = {
    'screenName',
    'moduleName',
    'operationName',
    'routeName',
  };

  static final RegExp _email = RegExp(
    r'\b[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}\b',
    caseSensitive: false,
  );
  static final RegExp _bearer = RegExp(
    r'\b(Bearer|Basic)\s+[A-Za-z0-9._~+/=-]+',
    caseSensitive: false,
  );
  static final RegExp _tokenPair = RegExp(
    r'\b(access[_ -]?token|refresh[_ -]?token|id[_ -]?token|password)\s*[:=]\s*[^\s,;]+',
    caseSensitive: false,
  );
  static final RegExp _phone =
      RegExp(r'(?<!\w)(?:\+?91[ -]?)?[6-9](?:[ -]?\d){9}(?!\w)');
  static final RegExp _otp = RegExp(
    r'\b(otp|one[ -]?time[ -]?password|verification[ -]?code)\s*[:= -]?\s*\d{4,8}\b',
    caseSensitive: false,
  );
  static final RegExp _urlQuery = RegExp(r'(https?://[^\s?]+)\?[^\s]+');
  static final RegExp _windowsUserPath = RegExp(
    r'\b[A-Za-z]:\\(?:Users|Documents and Settings)\\[^\\\s]+(?:\\[^\s:),]+)*',
    caseSensitive: false,
  );
  static final RegExp _unixUserPath = RegExp(
    r'(?<![A-Za-z0-9_.-])/(?:Users|home)/[^/\s]+(?:/[^\s:),]+)*',
    caseSensitive: false,
  );

  const CrashDataSanitizer();

  String sanitizeMessage(Object? value) =>
      _sanitize(value?.toString() ?? '', maxMessageLength);

  String sanitizeStack(Object? value) =>
      _sanitize(value?.toString() ?? '', maxStackLength);

  Map<String, String> sanitizeContext(Map<String, Object?>? context) {
    if (context == null || context.isEmpty) return const {};
    final result = <String, String>{};
    for (final entry in context.entries) {
      if (!safeContextKeys.contains(entry.key)) continue;
      result[entry.key] = _sanitize(entry.value?.toString() ?? '', 120);
    }
    return result;
  }

  String _sanitize(String input, int maxLength) {
    var value = input.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    value = value.replaceAll(_email, '[REDACTED_EMAIL]');
    value = value.replaceAll(_bearer, '[REDACTED_TOKEN]');
    value = value.replaceAllMapped(
      _tokenPair,
      (match) => '${match.group(1)}=[REDACTED]',
    );
    value = value.replaceAll(_phone, '[REDACTED_PHONE]');
    value = value.replaceAllMapped(
      _otp,
      (match) => '${match.group(1)}=[REDACTED_OTP]',
    );
    value = value.replaceAllMapped(
        _urlQuery, (match) => '${match.group(1)}?[REDACTED_QUERY]');
    value = value.replaceAll(_windowsUserPath, '[REDACTED_LOCAL_PATH]');
    value = value.replaceAll(_unixUserPath, '[REDACTED_LOCAL_PATH]');
    value = value.trim();
    return value.length <= maxLength ? value : value.substring(0, maxLength);
  }
}
