import 'dart:async';
import 'package:flutter/foundation.dart';

/// Release activation requires a separately reviewed backend/Rules migration.
/// Deliberately not a dart-define, preference, or remotely writable flag.
const ownerAuthorizationRuntimeEnabled = false;

enum OwnerAuthorizationPhase { blocked, pending, renewalOnly, readOnly, write }

abstract class OwnerSessionTransport {
  String? get currentUid;
  Future<String> publicKey();
  Future<String> sign(String encodedPayload);
  Future<Map<String, dynamic>> call(
      String operation, Map<String, dynamic> data);
  Future<void> exchange(String customToken);
  Future<Map<String, dynamic>> refreshedClaims();
}

/// Owned by the existing explicit-login coordinator, not another registration
/// loop. The same durable pending marker remains until authorization succeeds.
/// No tokens, signatures, or personal information are persisted here.
class OwnerAuthorizationSession extends ChangeNotifier {
  OwnerAuthorizationSession(this.transport, {DateTime Function()? now})
      : _now = now ?? DateTime.now;

  final OwnerSessionTransport transport;
  final DateTime Function() _now;
  OwnerAuthorizationPhase phase = OwnerAuthorizationPhase.blocked;
  String? _uid;
  String? _sid;
  int _epoch = 0;
  int _expires = 0;
  Future<void>? _inflight;

  bool get usable =>
      transport.currentUid == _uid &&
      _now().millisecondsSinceEpoch < _expires &&
      const {
        OwnerAuthorizationPhase.renewalOnly,
        OwnerAuthorizationPhase.readOnly,
        OwnerAuthorizationPhase.write
      }.contains(phase);
  bool get protectedAccess =>
      usable && phase != OwnerAuthorizationPhase.renewalOnly;

  void invalidate() {
    _epoch++;
    phase = OwnerAuthorizationPhase.blocked;
    _uid = null;
    _sid = null;
    _expires = 0;
    notifyListeners();
    // A replacement cannot run until the old exchange has settled. In
    // particular, an old async continuation must not sign out a newer login.
  }

  Future<void> complete(String operationId) =>
      _inflight ??= _tracked(operationId);

  Future<void> _tracked(String operationId) async {
    try {
      await _complete(operationId);
    } finally {
      _inflight = null;
    }
  }

  void _check(int epoch, String uid) {
    if (epoch != _epoch || uid != transport.currentUid) {
      throw StateError('Authorization attempt superseded.');
    }
  }

  String _text(Map<String, dynamic> value, String key) {
    final result = value[key];
    if (result is! String || result.isEmpty || result.length > 16384) {
      throw StateError('Invalid authorization response.');
    }
    return result;
  }

  void _accept(Map<String, dynamic> result, String uid, String sid) {
    final expires = result['expiresAtMs'];
    final next = switch (result['scope']) {
      'renewal-only' => OwnerAuthorizationPhase.renewalOnly,
      'protected-read-only' => OwnerAuthorizationPhase.readOnly,
      'protected-write' => OwnerAuthorizationPhase.write,
      _ => throw StateError('Invalid authorization scope.'),
    };
    if (result['sessionId'] != sid ||
        result['state'] != 'active' ||
        expires is! int ||
        expires <= _now().millisecondsSinceEpoch) {
      throw StateError('Session activation not confirmed.');
    }
    _uid = uid;
    _sid = sid;
    _expires = expires;
    phase = next;
  }

  Future<void> _complete(String operationId) async {
    final uid = transport.currentUid;
    if (uid == null || uid.isEmpty) {
      throw StateError('Authentication required.');
    }
    final epoch = ++_epoch;
    phase = OwnerAuthorizationPhase.pending;
    _expires = 0;
    notifyListeners();
    try {
      final key = await transport.publicKey();
      _check(epoch, uid);
      final challenge = await transport.call('begin', {
        'operationId': operationId,
        'publicKey': key,
        'action': 'issue-session',
      });
      _check(epoch, uid);
      final proof = await transport.sign(_text(challenge, 'payload'));
      _check(epoch, uid);
      final issued = await transport.call('issue', {
        'challengeId': _text(challenge, 'challengeId'),
        'signature': proof,
      });
      _check(epoch, uid);
      final sid = _text(issued, 'sessionId');
      // Same UID callbacks are not proof of activation. Await exchange and
      // force refresh, then independently check the returned session claims.
      await transport.exchange(_text(issued, 'customToken'));
      _check(epoch, uid);
      final claims = await transport.refreshedClaims();
      _check(epoch, uid);
      if (claims['sunehaAuthorizationVersion'] != 1 ||
          claims['sunehaSessionId'] != sid) {
        throw StateError('Session token mismatch.');
      }
      final activation =
          await transport.sign(_text(issued, 'activationPayload'));
      _check(epoch, uid);
      final result = await transport
          .call('activate', {'sessionId': sid, 'signature': activation});
      _check(epoch, uid);
      _accept(result, uid, sid);
      // Recheck live server authorization, never the purchase result or claims.
      await validate();
      _check(epoch, uid);
      notifyListeners();
    } catch (_) {
      if (epoch == _epoch) invalidate();
      rethrow;
    }
  }

  /// Reopen validates an existing lease, without enrollment or token minting.
  /// A pending marker must be handled by the existing explicit-login recovery.
  Future<void> restore() async {
    final uid = transport.currentUid;
    if (uid == null) throw StateError('Authentication required.');
    final epoch = ++_epoch;
    phase = OwnerAuthorizationPhase.pending;
    notifyListeners();
    try {
      final claims = await transport.refreshedClaims();
      _check(epoch, uid);
      if (claims['sunehaAuthorizationVersion'] != 1) {
        throw StateError('Session required.');
      }
      final sid = _text(claims, 'sunehaSessionId');
      final result =
          await transport.call('authorize', {'capability': 'renewal'});
      _check(epoch, uid);
      _accept({...result, 'state': 'active'}, uid, sid);
      notifyListeners();
    } catch (_) {
      if (epoch == _epoch) invalidate();
      rethrow;
    }
  }

  Future<void> validate() async {
    final epoch = _epoch;
    final uid = _uid;
    final sid = _sid;
    if (uid == null || sid == null || !usable) {
      throw StateError('Session required.');
    }
    try {
      final result =
          await transport.call('authorize', {'capability': 'renewal'});
      _check(epoch, uid);
      _accept({...result, 'state': 'active'}, uid, sid);
    } catch (_) {
      if (epoch == _epoch) invalidate();
      rethrow;
    }
  }
}
