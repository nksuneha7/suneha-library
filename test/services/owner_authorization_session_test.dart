import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:my123/services/owner_authorization_session.dart';

class Transport implements OwnerSessionTransport {
  @override
  String? currentUid = 'synthetic-owner';
  final calls = <String>[];
  String scope = 'protected-write';
  String claimSid = 'synthetic-session';
  String? failAt;
  String? exchangeUid;
  Completer<void>? activation;
  Completer<Map<String, dynamic>>? authorization;
  Completer<Map<String, dynamic>>? claims;
  String responseSid = 'synthetic-session';
  final now = DateTime.utc(2026);
  Map<String, dynamic> session() => {
        'sessionId': responseSid,
        'scope': scope,
        'state': 'active',
        'expiresAtMs': now.millisecondsSinceEpoch + 900000
      };
  @override
  Future<String> publicKey() async => 'synthetic-public-key';
  @override
  Future<String> sign(String payload) async => 'synthetic-proof';
  @override
  Future<void> exchange(String token) async {
    calls.add('exchange');
    if (failAt == 'exchange') throw StateError('Synthetic exchange failure');
    if (exchangeUid != null) currentUid = exchangeUid;
  }

  @override
  Future<Map<String, dynamic>> refreshedClaims() async => claims != null
      ? await claims!.future
      : {
          'sunehaAuthorizationVersion': 1,
          'sunehaSessionId': claimSid,
        };
  @override
  Future<Map<String, dynamic>> call(
      String operation, Map<String, dynamic> data) async {
    calls.add(operation);
    if (operation == failAt) {
      throw StateError('Synthetic failure');
    }
    if (operation == 'begin') {
      return {
        'payload': 'synthetic-challenge',
        'challengeId': 'synthetic-challenge-id'
      };
    }
    if (operation == 'issue') {
      return {
        ...session(),
        'customToken': 'synthetic-not-a-token',
        'activationPayload': 'synthetic-activation'
      };
    }
    if (operation == 'activate' && activation != null) await activation!.future;
    if (operation == 'authorize' && authorization != null) {
      return authorization!.future;
    }
    return session();
  }
}

void main() {
  late Transport transport;
  late OwnerAuthorizationSession session;
  setUp(() {
    transport = Transport();
    session = OwnerAuthorizationSession(transport, now: () => transport.now);
  });
  test('runtime gate is hard disabled',
      () => expect(ownerAuthorizationRuntimeEnabled, isFalse));
  for (final provider in ['email/password', 'phone/password']) {
    test('$provider shares one exchange/activation protocol', () async {
      await session.complete('synthetic-operation');
      expect(transport.calls,
          ['begin', 'issue', 'exchange', 'activate', 'authorize']);
      expect(session.protectedAccess, isTrue);
    });
  }
  test('renewal-only activation never grants protected access', () async {
    transport.scope = 'renewal-only';
    await session.complete('synthetic-operation');
    expect(session.usable, isTrue);
    expect(session.protectedAccess, isFalse);
  });
  test('expired authorized read-only session remains read-only', () async {
    transport.scope = 'protected-read-only';
    await session.complete('synthetic-operation');
    expect(session.phase, OwnerAuthorizationPhase.readOnly);
  });
  test('pending cannot mount protected UI', () async {
    transport.activation = Completer<void>();
    final pending = session.complete('synthetic-operation');
    await Future<void>.delayed(Duration.zero);
    expect(session.protectedAccess, isFalse);
    transport.activation!.complete();
    await pending;
    expect(session.protectedAccess, isTrue);
  });
  test('duplicate completions share the same operation', () async {
    await Future.wait([session.complete('first'), session.complete('second')]);
    expect(transport.calls.where((c) => c == 'begin').length, 1);
  });
  for (final operation in [
    'begin',
    'issue',
    'exchange',
    'activate',
    'authorize'
  ]) {
    test('$operation failure is fail closed', () async {
      transport.failAt = operation;
      await expectLater(
          session.complete('synthetic-operation'), throwsStateError);
      expect(session.usable, isFalse);
    });
  }
  test('wrong same-UID session claims cannot activate', () async {
    transport.claimSid = 'wrong-session';
    await expectLater(
        session.complete('synthetic-operation'), throwsStateError);
    expect(transport.calls, isNot(contains('activate')));
  });
  test('reopen validates, never enrolls or mints', () async {
    await session.restore();
    expect(transport.calls, ['authorize']);
    expect(session.protectedAccess, isTrue);
  });
  test('plain UID persisted session is not accepted', () async {
    transport.claimSid = '';
    await expectLater(session.restore(), throwsStateError);
    expect(session.usable, isFalse);
  });
  test('revoked reopen cannot be accepted', () async {
    transport.failAt = 'authorize';
    await expectLater(session.restore(), throwsStateError);
    expect(session.usable, isFalse);
  });
  test('invalidation prevents stale activation success', () async {
    transport.activation = Completer<void>();
    final pending = session.complete('synthetic-operation');
    await Future<void>.delayed(Duration.zero);
    session.invalidate();
    transport.activation!.complete();
    await expectLater(pending, throwsStateError);
    expect(session.usable, isFalse);
  });
  test('new login UID cannot inherit old lease', () async {
    await session.complete('synthetic-operation');
    transport.currentUid = 'different-synthetic-owner';
    expect(session.usable, isFalse);
  });
  test('identity change during token exchange cannot activate', () async {
    transport.exchangeUid = 'different-synthetic-owner';
    await expectLater(
        session.complete('synthetic-operation'), throwsStateError);
    expect(transport.calls, isNot(contains('activate')));
    expect(session.usable, isFalse);
  });
  test('lease expiry immediately blocks protected access', () async {
    var clock = transport.now;
    session = OwnerAuthorizationSession(transport, now: () => clock);
    await session.complete('synthetic-operation');
    clock = clock.add(const Duration(minutes: 15));
    expect(session.protectedAccess, isFalse);
    expect(session.usable, isFalse);
  });
  test('same UID with a different server session cannot reuse the old lease',
      () async {
    await session.complete('synthetic-operation');
    transport.responseSid = 'rotated-synthetic-session';
    await expectLater(session.validate(), throwsStateError);
    expect(session.usable, isFalse);
  });
  test('logout invalidation defeats a late successful validation callback',
      () async {
    await session.complete('synthetic-operation');
    transport.authorization = Completer<Map<String, dynamic>>();
    final validation = session.validate();
    session.invalidate();
    transport.authorization!.complete(transport.session());
    await expectLater(validation, throwsStateError);
    expect(session.usable, isFalse);
  });
  test(
      'restart pending authorization cannot enroll as a side effect of restore',
      () async {
    transport.failAt = 'authorize'; // Real backend denies a pending record.
    await expectLater(session.restore(), throwsStateError);
    expect(transport.calls, ['authorize']);
    expect(session.protectedAccess, isFalse);
  });
  test('stale same-UID restore cannot override an explicit invalidation',
      () async {
    transport.claims = Completer<Map<String, dynamic>>();
    final restore = session.restore();
    session.invalidate();
    transport.claims!.complete({
      'sunehaAuthorizationVersion': 1,
      'sunehaSessionId': 'synthetic-session'
    });
    await expectLater(restore, throwsStateError);
    expect(transport.calls, isEmpty);
    expect(session.usable, isFalse);
  });
  test('payment success alone leaves recovery restricted', () async {
    transport.scope = 'renewal-only';
    await session.complete('synthetic-operation');
    transport.scope = 'protected-write'; // Simulated payment notification only.
    expect(session.protectedAccess, isFalse);
    // A fresh signed enrollment + exchange + activation is still required.
    await session.complete('new-synthetic-operation');
    expect(session.protectedAccess, isTrue);
    expect(transport.calls.where((c) => c == 'activate').length, 2);
  });
}
