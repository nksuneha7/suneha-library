import 'device_login_diagnostics.dart';

/// Keeps device registration tied to explicit login, rather than app reopen.
class ExplicitLoginDeviceVerification {
  ExplicitLoginDeviceVerification({
    required this.currentUid,
    required this.register,
    required this.readPending,
    required this.writePending,
    required this.clearPending,
    required this.signOut,
    this.keepAuthenticatedOnError,
    DeviceLoginDiagnostics? diagnostics,
  }) : _diagnostics = diagnostics ?? DeviceLoginDiagnostics.instance;

  final String? Function() currentUid;
  final Future<Map<String, dynamic>> Function() register;
  final Future<String?> Function() readPending;
  final Future<void> Function(String value) writePending;
  final Future<void> Function() clearPending;
  final Future<void> Function() signOut;
  final bool Function(Object error)? keepAuthenticatedOnError;
  final DeviceLoginDiagnostics _diagnostics;
  bool isRequired = false;
  String? _uid;
  Future<Map<String, dynamic>>? _future;

  Future<void> begin() async {
    _diagnostics.record('verification_intent', 'begin');
    isRequired = true;
    _uid = null;
    _future = null;
    await writePending('pending');
    _diagnostics.record('verification_intent', 'persisted');
  }

  Future<bool> restorePendingForCurrentSession() async {
    final pending = await readPending();
    _diagnostics.record('verification_intent', 'restore_checked',
        pending: pending != null && pending.isNotEmpty);
    if (pending == null || pending.isEmpty) return isRequired;
    final uid = currentUid()?.trim() ?? '';
    if (uid.isEmpty) return false;
    isRequired = true;
    _uid = null;
    _future = null;
    await writePending('uid:$uid');
    return true;
  }

  Future<void> completeWithoutVerification() async {
    await clearPending();
    _clearMemory();
    _diagnostics.record('verification_intent', 'cleared_without_registration');
  }

  Future<void> abortAuthenticatedSession() async {
    final diagnostic = _diagnostics.current;
    _diagnostics.record('verification_abort', 'sign_out_started',
        trace: diagnostic);
    await signOut();
    _diagnostics.record('verification_abort', 'sign_out_completed',
        trace: diagnostic);
    await clearPending();
    _clearMemory();
    _diagnostics.record('verification_abort', 'pending_cleared',
        trace: diagnostic);
  }

  void _clearMemory() {
    isRequired = false;
    _uid = null;
    _future = null;
  }

  Future<Map<String, dynamic>> verify({
    bool retry = false,
    bool keepAuthenticatedOnFailure = false,
  }) {
    final uid = currentUid();
    if (!isRequired || uid == null || uid.isEmpty) {
      return Future.error(StateError('No authenticated explicit login.'));
    }
    if (retry || _uid != uid) _future = null;
    _uid = uid;
    _diagnostics.record(
        'verification', _future == null ? 'started' : 'inflight_reused');
    // Cache failures as well as successes; rebuilds cannot retry registration.
    return _future ??= _verify(
      uid,
      keepAuthenticatedOnFailure: keepAuthenticatedOnFailure,
    );
  }

  Future<Map<String, dynamic>> _verify(
    String uid, {
    required bool keepAuthenticatedOnFailure,
  }) async {
    final diagnostic = _diagnostics.current;
    await writePending('uid:$uid');
    try {
      final result = await register();
      _diagnostics.record('verification', 'registration_returned',
          trace: diagnostic, ownerMatches: currentUid() == uid);
      await clearPending();
      _clearMemory();
      _diagnostics.record('verification', 'completed',
          trace: diagnostic, ownerMatches: currentUid() == uid);
      return result;
    } catch (error, stackTrace) {
      _diagnostics.record('verification', 'failed',
          trace: diagnostic, error: error, ownerMatches: currentUid() == uid);
      if (keepAuthenticatedOnFailure ||
          keepAuthenticatedOnError?.call(error) == true) {
        _diagnostics.record('verification', 'pending_retained',
            trace: diagnostic);
        isRequired = true;
        _future = null;
        Error.throwWithStackTrace(error, stackTrace);
      }
      try {
        await abortAuthenticatedSession();
      } catch (_) {
        // Keep the durable marker and required state if sign-out itself fails.
        isRequired = true;
      }
      Error.throwWithStackTrace(error, stackTrace);
    }
  }
}
