import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/foundation.dart';

import 'crash_report_payload.dart';
import 'crash_report_sink.dart';

abstract interface class CrashlyticsClient {
  Future<void> setUserIdentifier(String identifier);
  Future<void> setCustomKey(String key, Object value);
  Future<void> recordError(
    Object error,
    StackTrace stackTrace, {
    required bool fatal,
    String? reason,
  });
  void crash();
}

class FirebaseCrashlyticsClient implements CrashlyticsClient {
  FirebaseCrashlyticsClient({FirebaseCrashlytics? crashlytics})
      : _crashlytics = crashlytics ?? FirebaseCrashlytics.instance;

  final FirebaseCrashlytics _crashlytics;

  @override
  Future<void> setUserIdentifier(String identifier) =>
      _crashlytics.setUserIdentifier(identifier);

  @override
  Future<void> setCustomKey(String key, Object value) =>
      _crashlytics.setCustomKey(key, value);

  @override
  Future<void> recordError(
    Object error,
    StackTrace stackTrace, {
    required bool fatal,
    String? reason,
  }) =>
      _crashlytics.recordError(
        error,
        stackTrace,
        fatal: fatal,
        reason: reason,
      );

  @override
  void crash() => _crashlytics.crash();
}

class FirebaseCrashlyticsAdapter
    implements CrashReportSink, CrashSessionContextSink {
  FirebaseCrashlyticsAdapter({CrashlyticsClient? client})
      : _client = client ?? FirebaseCrashlyticsClient();

  final CrashlyticsClient _client;

  @override
  Future<void> record(CrashReportPayload payload) async {
    if (kIsWeb) return;
    await setSessionContext(
      ownerUid: payload.ownerUid,
      libraryId: payload.libraryId,
    );
    await _client.setCustomKey('route', payload.routeName);
    await _client.setCustomKey('screen', payload.screenName);
    await _client.setCustomKey('module', payload.moduleName);
    await _client.setCustomKey('operation', payload.operationName);
    await _client.setCustomKey('fingerprint', payload.fingerprint);
    await _client.recordError(
      SanitizedCrashException(payload.errorType, payload.errorMessage),
      StackTrace.fromString(payload.stackTrace),
      fatal: payload.fatal,
      reason: payload.source,
    );
  }

  @override
  Future<void> clearSessionContext() async {
    if (kIsWeb) return;
    await _client.setUserIdentifier('');
    for (final key in [
      'library_id',
      'route',
      'screen',
      'module',
      'operation',
      'fingerprint',
    ]) {
      await _client.setCustomKey(key, '');
    }
  }

  @override
  Future<void> setSessionContext({
    required String ownerUid,
    required String libraryId,
  }) async {
    if (kIsWeb) return;
    await _client.setUserIdentifier(ownerUid);
    await _client.setCustomKey('library_id', libraryId);
  }

  Future<void> verifyFatalInDebug() async {
    if (!kDebugMode || kIsWeb) return;
    _client.crash();
  }
}

class SanitizedCrashException implements Exception {
  const SanitizedCrashException(this.type, this.message);

  final String type;
  final String message;

  @override
  String toString() => message.isEmpty ? type : '$type: $message';
}
