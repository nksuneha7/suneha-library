import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

/// Observational only: never used to authorize, register, or sign out a user.
class DeviceLoginTrace {
  DeviceLoginTrace._(this.id);

  final String id;
  String? _ownerUid;
  String? _registrationDeviceId;
}

class DeviceLoginDiagnostics {
  DeviceLoginDiagnostics({bool enabled = true, void Function(String)? sink})
      : _enabled = kDebugMode && enabled,
        _sink = sink ?? ((line) => debugPrint(line));

  static final instance = DeviceLoginDiagnostics();
  final bool _enabled;
  final void Function(String) _sink;
  final Object _zoneKey = Object();
  final String _process =
      DateTime.now().microsecondsSinceEpoch.toRadixString(36);
  int _attempt = 0;
  int _sequence = 0;
  DeviceLoginTrace? _current;

  DeviceLoginTrace? get current => _enabled
      ? (Zone.current[_zoneKey] as DeviceLoginTrace? ?? _current)
      : null;

  DeviceLoginTrace? begin(String provider) {
    if (!_enabled) return null;
    _current = DeviceLoginTrace._('$_process-${++_attempt}');
    record('explicit_login', 'begin',
        trace: _current, classification: provider);
    return _current;
  }

  void observeOwner(String uid) {
    if (!_enabled) return;
    var trace = current;
    if (trace == null ||
        (Zone.current[_zoneKey] == null &&
            trace._ownerUid != null &&
            trace._ownerUid != uid)) {
      _current = trace = DeviceLoginTrace._('$_process-${++_attempt}');
    }
    trace._ownerUid ??= uid;
    record('authenticated_owner', 'observed',
        trace: trace, ownerMatches: trace._ownerUid == uid);
  }

  /// Keep old async callbacks associated with their original attempt.
  T trace<T>(T Function() action, {DeviceLoginTrace? context}) {
    if (!_enabled) return action();
    return runZoned(action, zoneValues: {_zoneKey: context ?? current});
  }

  void registrationIdentity(DeviceLoginTrace? trace, String deviceId) {
    if (!_enabled || trace == null) return;
    trace._registrationDeviceId = deviceId;
  }

  bool? deviceIdsMatch(DeviceLoginTrace? trace, String deviceId) {
    if (!_enabled || trace?._registrationDeviceId == null) return null;
    return trace!._registrationDeviceId == deviceId;
  }

  void record(
    String operation,
    String state, {
    DeviceLoginTrace? trace,
    String? classification,
    Object? error,
    String? code,
    String? reason,
    bool? ownerMatches,
    bool? pending,
    bool? eligible,
    bool? timeVerified,
    bool? expiryPresent,
    bool? unexpired,
    int? schemaVersion,
    bool? active,
    bool? readOnly,
    bool? responseValid,
    bool? idsMatch,
    bool? mounted,
    bool? messagePresent,
    bool? sessionCurrent,
    int? generation,
  }) {
    if (!_enabled) return;
    final context = trace ?? current;
    // Never serialize exceptions/messages/details, UIDs, or device identifiers.
    final entry = <String, Object?>{
      'attempt': context?.id ?? 'unobserved',
      'sequence': ++_sequence,
      'timestamp': DateTime.now().toUtc().toIso8601String(),
      'operation': operation,
      'state': state,
      'currentAttempt': context == null ? null : identical(context, _current),
      if (classification != null)
        'classification': _safeClassification(classification),
      if (error != null) 'errorType': error.runtimeType.toString(),
      if (code != null) 'code': _safeCode(code),
      if (reason != null)
        'reason': reason == 'device-limit'
            ? reason
            : (reason.isEmpty ? 'none' : 'other'),
      if (ownerMatches != null) 'ownerMatches': ownerMatches,
      if (pending != null) 'pending': pending,
      if (eligible != null) 'eligible': eligible,
      if (timeVerified != null) 'timeVerified': timeVerified,
      if (expiryPresent != null) 'expiryPresent': expiryPresent,
      if (unexpired != null) 'unexpired': unexpired,
      if (schemaVersion != null) 'schemaVersion': schemaVersion,
      if (active != null) 'active': active,
      if (readOnly != null) 'readOnly': readOnly,
      if (responseValid != null) 'responseValid': responseValid,
      if (idsMatch != null) 'registrationValidationIdsMatch': idsMatch,
      if (mounted != null) 'mounted': mounted,
      if (messagePresent != null) 'messagePresent': messagePresent,
      if (sessionCurrent != null) 'sessionCurrent': sessionCurrent,
      if (generation != null) 'generation': generation,
    };
    try {
      _sink('[device-login-diag] ${jsonEncode(entry)}');
    } catch (_) {
      // Diagnostics must never affect authentication, even if the sink fails.
    }
  }

  String _safeClassification(String value) => const {
        'email',
        'phone',
        'google',
        'active',
        'trial',
        'expired',
        'inactive',
        'none',
        'super_admin',
        'incomplete_or_restricted',
        'read_only',
      }.contains(value)
          ? value
          : 'other';

  String _safeCode(String value) => const {
        'unauthenticated',
        'permission-denied',
        'resource-exhausted',
        'failed-precondition',
        'invalid-argument',
        'not-found',
        'already-exists',
        'unavailable',
        'deadline-exceeded',
        'internal',
        'unknown',
        'cancelled',
        'network-request-failed',
        'invalid-credential',
        'invalid-phone-credential',
        'wrong-password',
        'user-not-found',
        'too-many-requests',
        'stale-login',
      }.contains(value)
          ? value
          : (value.isEmpty ? 'none' : 'other');
}
