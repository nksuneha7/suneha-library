import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

import 'crash_context_provider.dart';
import 'crash_data_sanitizer.dart';
import 'crash_fingerprint_service.dart';
import 'crash_report_payload.dart';
import 'crash_report_sink.dart';
import '../subscription_write_guard_service.dart';

class CrashReportingService {
  CrashReportingService({
    required List<CrashReportSink> sinks,
    CrashContextProvider? contextProvider,
    CrashDataSanitizer sanitizer = const CrashDataSanitizer(),
    CrashFingerprintService fingerprintService =
        const CrashFingerprintService(),
    FirebaseAuth? auth,
    String? Function()? activeLibraryId,
    DateTime Function()? clock,
  })  : _sinks = List.unmodifiable(sinks),
        _contextProvider = contextProvider ?? CrashContextProvider(),
        _sanitizer = sanitizer,
        _fingerprintService = fingerprintService,
        _auth = auth,
        _activeLibraryId = activeLibraryId,
        _clock = clock ?? DateTime.now;

  static CrashReportingService? _instance;

  static CrashReportingService get instance {
    final value = _instance;
    if (value == null) {
      throw StateError('CrashReportingService is not configured.');
    }
    return value;
  }

  static void configure(CrashReportingService service) => _instance = service;

  final List<CrashReportSink> _sinks;
  final CrashContextProvider _contextProvider;
  final CrashDataSanitizer _sanitizer;
  final CrashFingerprintService _fingerprintService;
  final FirebaseAuth? _auth;
  final String? Function()? _activeLibraryId;
  final DateTime Function() _clock;
  final Map<String, DateTime> _recentGlobalErrors = {};
  StreamSubscription<User?>? _authSubscription;
  bool _initialized = false;
  bool _recording = false;
  int _authContextVersion = 0;

  Future<void> initialize({bool installGlobalHandlers = true}) async {
    if (_initialized) return;
    _initialized = true;
    try {
      final auth = _auth;
      if (auth != null) {
        await _applyUser(auth.currentUser);
        _authSubscription = auth.authStateChanges().listen(
          (user) => unawaited(_applyUser(user)),
        );
      }
      if (installGlobalHandlers) _installGlobalHandlers();
    } catch (_) {
      // Crash reporting must never prevent application startup.
    }
  }

  void _installGlobalHandlers() {
    FlutterError.onError = (details) {
      FlutterError.presentError(details);
      unawaited(
        recordUnhandled(
          details.exception,
          details.stack ?? StackTrace.current,
          source: 'flutter_framework',
        ),
      );
    };
    PlatformDispatcher.instance.onError = (error, stack) {
      unawaited(
        recordUnhandled(
          error,
          stack,
          source: 'dart_async',
        ),
      );
      return true;
    };
  }

  Future<void> recordUnhandled(
    Object error,
    StackTrace stackTrace, {
    required String source,
  }) {
    return record(
      error,
      stackTrace,
      fatal: !_isExpectedSubscriptionWriteBlock(error),
      source: source,
      deduplicateGlobal: true,
    );
  }

  Future<void> _applyUser(User? user) async {
    final version = ++_authContextVersion;
    _contextProvider.clearUser();
    for (final sink in _sinks) {
      if (sink is CrashSessionContextSink) {
        final sessionSink = sink as CrashSessionContextSink;
        try {
          await sessionSink.clearSessionContext();
        } catch (_) {}
      }
    }
    if (user == null || version != _authContextVersion) return;

    String libraryId = '';
    try {
      libraryId = (_activeLibraryId?.call() ?? '').trim();
    } catch (_) {}
    if (version != _authContextVersion) return;

    _contextProvider.setUser(ownerUid: user.uid, libraryId: libraryId);
    for (final sink in _sinks) {
      if (sink is CrashSessionContextSink) {
        final sessionSink = sink as CrashSessionContextSink;
        try {
          await sessionSink.setSessionContext(
            ownerUid: user.uid,
            libraryId: libraryId,
          );
        } catch (_) {}
      }
    }
  }

  void setScreen(
      {String routeName = '',
      required String screenName,
      String moduleName = ''}) {
    _contextProvider.setScreen(
      routeName: routeName,
      screenName: screenName,
      moduleName: moduleName,
    );
  }

  void setOperation(String operationName) =>
      _contextProvider.setOperation(operationName);
  void clearOperation() => _contextProvider.clearOperation();

  Future<void> recordNonFatal(
    Object error,
    StackTrace stackTrace, {
    String screenName = '',
    String moduleName = '',
    String operationName = '',
    Map<String, Object?>? safeContext,
  }) {
    return record(
      error,
      stackTrace,
      fatal: false,
      source: 'caught_exception',
      screenName: screenName,
      moduleName: moduleName,
      operationName: operationName,
      safeContext: safeContext,
    );
  }

  Future<void> record(
    Object error,
    StackTrace stackTrace, {
    required bool fatal,
    required String source,
    String screenName = '',
    String moduleName = '',
    String operationName = '',
    Map<String, Object?>? safeContext,
    bool deduplicateGlobal = false,
  }) async {
    if (_recording) return;
    if (deduplicateGlobal && _isDuplicateGlobal(error, stackTrace)) return;
    _recording = true;
    try {
      final context = await _contextProvider.current();
      final safe = _sanitizer.sanitizeContext(safeContext);
      final message = _sanitizer.sanitizeMessage(error);
      final stack = _sanitizer.sanitizeStack(stackTrace);
      final effectiveScreen = screenName.isNotEmpty
          ? screenName
          : (safe['screenName'] ?? context.screenName);
      final effectiveModule = moduleName.isNotEmpty
          ? moduleName
          : (safe['moduleName'] ?? context.moduleName);
      final effectiveOperation = operationName.isNotEmpty
          ? operationName
          : (safe['operationName'] ?? context.operationName);
      final fingerprint = _fingerprintService.create(
        errorType: error.runtimeType.toString(),
        message: message,
        stackTrace: stack,
        routeName: context.routeName,
        moduleName: effectiveModule,
        platform: context.platform,
      );
      final payload = CrashReportPayload(
        fingerprint: fingerprint,
        ownerUid: context.ownerUid,
        libraryId: context.libraryId,
        deviceInstallId: context.installId,
        deviceManufacturer: context.manufacturer,
        deviceModel: context.model,
        platform: context.platform,
        androidVersion: context.androidVersion,
        androidSdkInt: context.androidSdkInt,
        appVersion: context.appVersion,
        buildNumber: context.buildNumber,
        environment: context.environment,
        routeName: context.routeName,
        screenName: effectiveScreen,
        moduleName: effectiveModule,
        operationName: effectiveOperation,
        errorType: error.runtimeType.toString(),
        errorMessage: message,
        stackTrace: stack,
        fatal: fatal,
        source: source,
      );
      for (final sink in _sinks) {
        try {
          await sink.record(payload);
        } catch (_) {
          // One adapter must never block another or escape to production code.
        }
      }
    } catch (_) {
      // Reporting an error must never become a second production error.
    } finally {
      _recording = false;
    }
  }

  bool _isDuplicateGlobal(Object error, StackTrace stackTrace) {
    final now = _clock();
    _recentGlobalErrors.removeWhere(
        (_, time) => now.difference(time) > const Duration(seconds: 5));
    final firstFrame = stackTrace.toString().split('\n').firstOrNull ?? '';
    final key = '${identityHashCode(error)}|$firstFrame';
    final previous = _recentGlobalErrors[key];
    _recentGlobalErrors[key] = now;
    return previous != null &&
        now.difference(previous) < const Duration(seconds: 2);
  }

  bool _isExpectedSubscriptionWriteBlock(Object error) {
    return error is SubscriptionExpiredException ||
        error is SubscriptionRevalidationRequiredException;
  }

  Future<void> verifyNonFatalInDebug() async {
    if (!kDebugMode) return;
    await recordNonFatal(
      StateError('Controlled Crash Center verification'),
      StackTrace.current,
      screenName: 'debug_verification',
      moduleName: 'crash_center',
      operationName: 'verify_non_fatal',
    );
  }

  Future<void> dispose() async => _authSubscription?.cancel();
}

extension _FirstOrNull<T> on List<T> {
  T? get firstOrNull => isEmpty ? null : first;
}
