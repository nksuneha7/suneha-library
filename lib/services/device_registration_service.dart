import 'package:android_id/android_id.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/foundation.dart';

import 'crash_reporting/crash_context_provider.dart';
import 'device_login_diagnostics.dart';

class DeviceRegistrationException implements Exception {
  const DeviceRegistrationException(
    this.message, {
    this.code = '',
    this.reason = '',
  });

  final String message;
  final String code;
  final String reason;

  bool get isLimitReached =>
      reason == 'device-limit' || code == 'resource-exhausted';

  @override
  String toString() => message;
}

class DeviceRegistrationService {
  DeviceRegistrationService._();

  static final DeviceRegistrationService instance =
      DeviceRegistrationService._();

  final FirebaseFunctions _functions = FirebaseFunctions.instance;
  final CrashContextProvider _contextProvider = CrashContextProvider();

  bool _isExplicitlyExemptFromRevocation = false;

  void markExemptFromRevocation() {
    _isExplicitlyExemptFromRevocation = true;
  }

  void clearRevocationExemption() {
    _isExplicitlyExemptFromRevocation = false;
  }

  bool get isExemptFromRevocation => _isExplicitlyExemptFromRevocation;

  void _debugLog({
    required String operation,
    required String state,
    required Object error,
    String code = '',
    String reason = '',
    required String safeMessage,
    DeviceLoginTrace? trace,
  }) {
    DeviceLoginDiagnostics.instance.record(operation, state,
        trace: trace, error: error, code: code, reason: reason);
  }

  Future<Map<String, dynamic>> registerCurrentDevice() async {
    final diagnostic = DeviceLoginDiagnostics.instance.current;
    DeviceLoginDiagnostics.instance
        .record('registration', 'started', trace: diagnostic);
    final context = await _contextProvider.current();
    final deviceId = await _currentDeviceId(
      operation: 'registerCurrentDevice',
      fallbackInstallId: context.installId,
    );

    final deviceName = [
      context.manufacturer.trim(),
      context.model.trim(),
    ].where((value) => value.isNotEmpty).join(' ').trim();
    DeviceLoginDiagnostics.instance.registrationIdentity(diagnostic, deviceId);

    try {
      final callable = _functions.httpsCallable(
        'registerOwnerDevice',
        options: HttpsCallableOptions(
          timeout: const Duration(seconds: 25),
        ),
      );

      DeviceLoginDiagnostics.instance
          .record('registerOwnerDevice', 'callable_started', trace: diagnostic);

      final result = await callable
          .call(<String, dynamic>{
            'deviceId': deviceId,
            'deviceName': deviceName.isEmpty ? context.platform : deviceName,
            'manufacturer': context.manufacturer,
            'model': context.model,
            'platform': context.platform,
            'appVersion': context.appVersion,
            'buildNumber': context.buildNumber,
          })
          .timeout(
            const Duration(seconds: 28),
            onTimeout: () => throw const DeviceRegistrationException(
              'Request timed out. Please try again.',
              code: 'deadline-exceeded',
              reason: 'cold-start-timeout',
            ),
          );

      DeviceLoginDiagnostics.instance.record(
          'registerOwnerDevice', 'callable_succeeded',
          trace: diagnostic, responseValid: result.data is Map);

      return _resultMap(result.data);
    } on FirebaseFunctionsException catch (error) {
      final details = error.details;

      String reason = '';

      if (details is Map) {
        reason = (details['reason'] ?? '').toString().trim();
      }

      final safeMessage = _messageFor(error, reason);
      _debugLog(
        operation: 'registerOwnerDevice',
        trace: diagnostic,
        state: 'callable_failed',
        error: error,
        code: error.code,
        reason: reason,
        safeMessage: safeMessage,
      );

      throw DeviceRegistrationException(
        safeMessage,
        code: error.code,
        reason: reason,
      );
    } on DeviceRegistrationException catch (error) {
      _debugLog(
        operation: 'registerOwnerDevice',
        trace: diagnostic,
        state: 'failed',
        error: error,
        code: error.code,
        reason: error.reason,
        safeMessage: error.message,
      );
      rethrow;
    } catch (error) {
      const safeError = DeviceRegistrationException(
        'Device could not be registered. Please try again.',
      );
      _debugLog(
        operation: 'registerOwnerDevice',
        trace: diagnostic,
        state: 'failed',
        error: error,
        safeMessage: safeError.message,
      );
      throw safeError;
    }
  }

  Future<Map<String, dynamic>> removeCurrentDevice() async {
    final diagnostic = DeviceLoginDiagnostics.instance.current;
    final context = await _contextProvider.current();
    final deviceId = await _currentDeviceId(
      operation: 'removeCurrentDevice',
      fallbackInstallId: context.installId,
    );

    try {
      final callable = _functions.httpsCallable(
        'removeOwnerDevice',
      );

      DeviceLoginDiagnostics.instance
          .record('removeOwnerDevice', 'callable_started', trace: diagnostic);

      final result = await callable.call(<String, dynamic>{
        'deviceId': deviceId,
      });

      DeviceLoginDiagnostics.instance
          .record('removeOwnerDevice', 'callable_succeeded', trace: diagnostic);

      return _resultMap(result.data);
    } on FirebaseFunctionsException catch (error) {
      final details = error.details;

      String reason = '';

      if (details is Map) {
        reason = (details['reason'] ?? '').toString().trim();
      }

      final message = error.message?.trim() ?? '';

      final safeMessage = message.isNotEmpty
          ? message
          : 'Device could not be released. Please check your internet connection and try again.';

      _debugLog(
        operation: 'removeOwnerDevice',
        state: 'callable_failed',
        trace: diagnostic,
        error: error,
        code: error.code,
        reason: reason,
        safeMessage: safeMessage,
      );

      throw DeviceRegistrationException(
        safeMessage,
        code: error.code,
        reason: reason,
      );
    } on DeviceRegistrationException {
      rethrow;
    } catch (error) {
      const safeError = DeviceRegistrationException(
        'Device could not be released. Please check your internet connection and try again.',
      );

      _debugLog(
        operation: 'removeOwnerDevice',
        state: 'failed',
        trace: diagnostic,
        error: error,
        safeMessage: safeError.message,
      );

      throw safeError;
    }
  }

  Future<List<Map<String, dynamic>>> listRegisteredDevices() async {
    try {
      final callable = _functions.httpsCallable('listOwnerDevices');
      final result = await callable.call();
      final data = _resultMap(result.data);
      final devices = data['devices'];
      if (devices is! List) return const <Map<String, dynamic>>[];
      return devices
          .whereType<Map>()
          .map((item) => item.map(
                (key, value) => MapEntry(key.toString(), value),
              ))
          .toList(growable: false);
    } on FirebaseFunctionsException catch (error) {
      final reason = _reasonFrom(error.details);
      final safeMessage = error.message?.trim().isNotEmpty == true
          ? error.message!.trim()
          : 'Registered devices could not be loaded. Please try again.';
      _debugLog(
        operation: 'listOwnerDevices',
        state: 'callable_failed',
        error: error,
        code: error.code,
        reason: reason,
        safeMessage: safeMessage,
      );
      throw DeviceRegistrationException(
        safeMessage,
        code: error.code,
        reason: reason,
      );
    } catch (error) {
      const safeError = DeviceRegistrationException(
        'Registered devices could not be loaded. Please try again.',
      );
      _debugLog(
        operation: 'listOwnerDevices',
        state: 'failed',
        error: error,
        safeMessage: safeError.message,
      );
      throw safeError;
    }
  }

  Future<bool> validateCurrentDeviceAccess() async {
    final diagnostic = DeviceLoginDiagnostics.instance.current;
    DeviceLoginDiagnostics.instance
        .record('validation', 'started', trace: diagnostic);

    if (_isExplicitlyExemptFromRevocation) {
      DeviceLoginDiagnostics.instance.record(
        'validateOwnerDevice',
        'explicit_login_exempt',
        trace: diagnostic,
      );
      return true;
    }

    final deviceId = await _currentDeviceId(
      operation: 'validateCurrentDeviceAccess',
    );

    try {
      final callable = _functions.httpsCallable('validateOwnerDevice');
      DeviceLoginDiagnostics.instance.record(
          'validateOwnerDevice', 'callable_started',
          trace: diagnostic,
          idsMatch: DeviceLoginDiagnostics.instance
              .deviceIdsMatch(diagnostic, deviceId));
      final result = await callable.call(<String, dynamic>{
        'deviceId': deviceId,
      });
      final data = _resultMap(result.data);
      final active = data['active'] == true;
      DeviceLoginDiagnostics.instance.record(
          'validateOwnerDevice', 'callable_succeeded',
          trace: diagnostic,
          responseValid: data['active'] is bool,
          active: active,
          idsMatch: DeviceLoginDiagnostics.instance
              .deviceIdsMatch(diagnostic, deviceId));
      if (active) {
        return true;
      }

      try {
        final registered = await listRegisteredDevices();
        if (registered.isEmpty) {
          DeviceLoginDiagnostics.instance.record(
            'validateOwnerDevice',
            'unregistered_account_exempt',
            trace: diagnostic,
          );
          return true;
        }
      } catch (_) {
        // Fall back to active response if listing fails.
      }

      return false;
    } on FirebaseFunctionsException catch (error) {
      final reason = _reasonFrom(error.details);
      final safeMessage = error.message?.trim().isNotEmpty == true
          ? error.message!.trim()
          : 'Device access could not be verified. Please try again.';
      _debugLog(
        operation: 'validateOwnerDevice',
        trace: diagnostic,
        state: 'callable_failed',
        error: error,
        code: error.code,
        reason: reason,
        safeMessage: safeMessage,
      );
      throw DeviceRegistrationException(
        safeMessage,
        code: error.code,
        reason: reason,
      );
    } catch (error) {
      const safeError = DeviceRegistrationException(
        'Device access could not be verified. Please check your connection and try again.',
      );
      _debugLog(
        operation: 'validateOwnerDevice',
        trace: diagnostic,
        state: 'failed',
        error: error,
        safeMessage: safeError.message,
      );
      throw safeError;
    }
  }

  Future<Map<String, dynamic>> removeRegisteredDevice(String deviceId) async {
    final selectedDeviceId = deviceId.trim();
    if (selectedDeviceId.isEmpty) {
      throw const DeviceRegistrationException(
        'Please select a registered device.',
        code: 'invalid-argument',
      );
    }

    try {
      final callable = _functions.httpsCallable('removeOwnerDevice');
      final result = await callable.call(<String, dynamic>{
        'deviceId': selectedDeviceId,
      });
      return _resultMap(result.data);
    } on FirebaseFunctionsException catch (error) {
      final reason = _reasonFrom(error.details);
      final safeMessage = error.message?.trim().isNotEmpty == true
          ? error.message!.trim()
          : 'Device could not be removed. Please try again.';
      _debugLog(
        operation: 'removeOwnerDevice',
        state: 'selected_device_failed',
        error: error,
        code: error.code,
        reason: reason,
        safeMessage: safeMessage,
      );
      throw DeviceRegistrationException(
        safeMessage,
        code: error.code,
        reason: reason,
      );
    } catch (error) {
      const safeError = DeviceRegistrationException(
        'Device could not be removed. Please try again.',
      );
      _debugLog(
        operation: 'removeOwnerDevice',
        state: 'selected_device_failed',
        error: error,
        safeMessage: safeError.message,
      );
      throw safeError;
    }
  }

  String _reasonFrom(dynamic details) {
    if (details is Map) {
      return (details['reason'] ?? '').toString().trim();
    }
    return '';
  }

  Future<String> _currentDeviceId({
    required String operation,
    String? fallbackInstallId,
  }) async {
    var deviceId = fallbackInstallId?.trim() ?? '';
    if (deviceId.isEmpty) {
      final context = await _contextProvider.current();
      deviceId = context.installId.trim();
    }

    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      try {
        const androidIdPlugin = AndroidId();
        final androidId = (await androidIdPlugin.getId())?.trim() ?? '';
        if (androidId.length >= 16) {
          deviceId = 'android_$androidId';
        }
      } catch (_) {
        // Safe fallback: existing install ID.
      }
    }

    if (deviceId.length >= 16) return deviceId;

    const error = DeviceRegistrationException(
      'Device could not be identified.',
    );
    _debugLog(
      operation: operation,
      state: 'failed_before_callable',
      error: error,
      code: error.code,
      reason: error.reason,
      safeMessage: error.message,
    );
    throw error;
  }

  Map<String, dynamic> _resultMap(dynamic value) {
    if (value is Map) {
      return value.map(
        (key, value) => MapEntry(
          key.toString(),
          value,
        ),
      );
    }

    return <String, dynamic>{};
  }

  String _messageFor(
    FirebaseFunctionsException error,
    String reason,
  ) {
    final message = error.message?.trim() ?? '';

    if (message.isNotEmpty) {
      return message;
    }

    if (reason == 'device-limit') {
      return 'Device limit reached for your current plan.';
    }

    switch (error.code) {
      case 'unauthenticated':
        return 'Please log in to continue.';

      case 'permission-denied':
        return 'Your subscription is not active.';

      case 'resource-exhausted':
        return 'Device limit reached for your current plan.';

      case 'failed-precondition':
        return 'Your subscription could not be verified.';

      case 'unavailable':
        return 'Service is temporarily unavailable. Please try again.';

      case 'deadline-exceeded':
        return 'Request timed out. Please try again.';

      default:
        return 'Device could not be registered. Please try again.';
    }
  }
}
