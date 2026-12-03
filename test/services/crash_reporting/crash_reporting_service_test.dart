import 'package:flutter_test/flutter_test.dart';
import 'package:my123/services/crash_reporting/crash_context_provider.dart';
import 'package:my123/services/crash_reporting/crash_report_payload.dart';
import 'package:my123/services/crash_reporting/crash_report_sink.dart';
import 'package:my123/services/crash_reporting/crash_reporting_service.dart';
import 'package:my123/services/crash_reporting/firebase_crashlytics_adapter.dart';
import 'package:my123/services/subscription_write_guard_service.dart';

void main() {
  test('adapter failures never escape and later adapters still record',
      () async {
    final capture = _CaptureSink();
    final service = CrashReportingService(
      sinks: [_FailingSink(), capture],
      contextProvider: _FakeContextProvider(),
    );

    await expectLater(
      service.recordNonFatal(StateError('safe'), StackTrace.current),
      completes,
    );
    expect(capture.payloads, hasLength(1));
  });

  test('same global error callback is suppressed inside the duplicate window',
      () async {
    final capture = _CaptureSink();
    final service = CrashReportingService(
      sinks: [capture],
      contextProvider: _FakeContextProvider(),
      clock: () => DateTime.utc(2026, 1, 1),
    );
    final error = StateError('same');
    final stack = StackTrace.fromString('#0 same (a.dart:1:1)');

    await service.record(error, stack,
        fatal: true, source: 'global', deduplicateGlobal: true);
    await service.record(error, stack,
        fatal: true, source: 'global', deduplicateGlobal: true);

    expect(capture.payloads, hasLength(1));
  });

  test('expected subscription write blocks are recorded as non-fatal',
      () async {
    final capture = _CaptureSink();
    final service = CrashReportingService(
      sinks: [capture],
      contextProvider: _FakeContextProvider(),
    );

    await service.recordUnhandled(
      const SubscriptionExpiredException(),
      StackTrace.current,
      source: 'dart_async',
    );
    await service.recordUnhandled(
      const SubscriptionRevalidationRequiredException(),
      StackTrace.current,
      source: 'dart_async',
    );

    expect(capture.payloads, hasLength(2));
    expect(capture.payloads, everyElement(predicate<CrashReportPayload>(
      (payload) => !payload.fatal,
    )));
  });

  test('unexpected unhandled errors remain fatal', () async {
    final capture = _CaptureSink();
    final service = CrashReportingService(
      sinks: [capture],
      contextProvider: _FakeContextProvider(),
    );

    await service.recordUnhandled(
      StateError('unexpected'),
      StackTrace.current,
      source: 'flutter_framework',
    );

    expect(capture.payloads.single.fatal, isTrue);
  });

  test('safe context cannot inject arbitrary personal fields', () async {
    final capture = _CaptureSink();
    final service = CrashReportingService(
        sinks: [capture], contextProvider: _FakeContextProvider());
    await service.recordNonFatal(
      Exception('owner@test.com'),
      StackTrace.current,
      safeContext: {'screenName': 'profile', 'ownerEmail': 'owner@test.com'},
    );
    expect(capture.payloads.single.screenName, 'profile');
    expect(capture.payloads.single.errorMessage,
        isNot(contains('owner@test.com')));
  });

  test('Crashlytics receives only sanitized exception and stack data',
      () async {
    final client = _CaptureCrashlyticsClient();
    final service = CrashReportingService(
      sinks: [FirebaseCrashlyticsAdapter(client: client)],
      contextProvider: _FakeContextProvider(),
    );
    const rawEmail = 'owner@example.com';
    const rawPhone = '+919876543210';
    const rawToken = 'Bearer secret.token';
    const rawPassword = 'password=hunter2';
    const rawUrl = 'https://example.com/path?token=secret';
    const rawWindowsPath = r'C:\Users\owner\private\source.dart';
    const rawUnixPath = '/home/owner/private/source.dart';

    await service.recordNonFatal(
      Exception(
        '$rawEmail $rawPhone $rawToken $rawPassword $rawUrl $rawWindowsPath',
      ),
      StackTrace.fromString('#0 work ($rawUnixPath:10:2)'),
    );

    final forwarded = '${client.error}\n${client.stackTrace}';
    for (final secret in [
      rawEmail,
      rawPhone,
      'secret.token',
      'hunter2',
      '?token=secret',
      rawWindowsPath,
      rawUnixPath,
    ]) {
      expect(forwarded, isNot(contains(secret)));
    }
    expect(forwarded, contains('[REDACTED_EMAIL]'));
    expect(forwarded, contains('[REDACTED_LOCAL_PATH]'));
  });

  test('Crashlytics logout cleanup includes every session custom key',
      () async {
    final client = _CaptureCrashlyticsClient();
    final adapter = FirebaseCrashlyticsAdapter(client: client);

    await adapter.clearSessionContext();

    expect(client.userIdentifiers.last, '');
    expect(
      client.customKeys.keys,
      containsAll([
        'library_id',
        'route',
        'screen',
        'module',
        'operation',
        'fingerprint',
      ]),
    );
    expect(client.customKeys.values, everyElement(''));
  });
}

class _CaptureSink implements CrashReportSink {
  final payloads = <CrashReportPayload>[];
  @override
  Future<void> record(CrashReportPayload payload) async {
    payloads.add(payload);
  }
}

class _FailingSink implements CrashReportSink {
  @override
  Future<void> record(CrashReportPayload payload) {
    throw StateError('adapter failure');
  }
}

class _CaptureCrashlyticsClient implements CrashlyticsClient {
  final userIdentifiers = <String>[];
  final customKeys = <String, Object>{};
  Object? error;
  StackTrace? stackTrace;

  @override
  void crash() {}

  @override
  Future<void> recordError(
    Object error,
    StackTrace stackTrace, {
    required bool fatal,
    String? reason,
  }) async {
    this.error = error;
    this.stackTrace = stackTrace;
  }

  @override
  Future<void> setCustomKey(String key, Object value) async {
    customKeys[key] = value;
  }

  @override
  Future<void> setUserIdentifier(String identifier) async {
    userIdentifiers.add(identifier);
  }
}

class _FakeContextProvider extends CrashContextProvider {
  @override
  Future<CrashRuntimeContext> current() async => const CrashRuntimeContext(
        ownerUid: 'owner-1',
        libraryId: 'default_library',
        installId: 'install-1',
        manufacturer: 'Samsung',
        model: 'SM-A146B',
        platform: 'android',
        androidVersion: '15',
        androidSdkInt: 35,
        appVersion: '1.0.0',
        buildNumber: '1',
        environment: 'debug',
        routeName: '/home',
        screenName: 'home',
        moduleName: 'dashboard',
        operationName: '',
      );
}
