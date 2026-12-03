import 'dart:convert';

import 'package:crypto/crypto.dart';

class CrashFingerprintService {
  const CrashFingerprintService();

  String create({
    required String errorType,
    required String message,
    required String stackTrace,
    required String routeName,
    required String moduleName,
    required String platform,
  }) {
    final normalizedMessage = message
        .toLowerCase()
        .replaceAll(RegExp(r'\b\d+\b'), '#')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    final frames = stackTrace
        .split('\n')
        .map((line) => line.trim().replaceAll(RegExp(r':\d+(?::\d+)?'), ':#'))
        .where((line) => line.isNotEmpty)
        .take(5)
        .join('|');
    final canonical = [
      errorType.trim().toLowerCase(),
      normalizedMessage,
      frames,
      routeName.trim().toLowerCase(),
      moduleName.trim().toLowerCase(),
      platform.trim().toLowerCase(),
    ].join('\n');
    return sha256.convert(utf8.encode(canonical)).toString();
  }
}
