import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:my123/services/device_login_diagnostics.dart';
import 'package:my123/services/device_registration_service.dart';
import 'package:my123/services/explicit_login_device_verification.dart';

void main() {
  late List<String> lines;
  late DeviceLoginDiagnostics diagnostics;

  List<Map<String, dynamic>> entries() => lines
      .map((line) =>
          jsonDecode(line.substring(line.indexOf('{'))) as Map<String, dynamic>)
      .toList();

  setUp(() {
    lines = [];
    diagnostics = DeviceLoginDiagnostics(sink: lines.add);
  });

  for (final provider in ['email', 'phone', 'google']) {
    test('$provider registration and validation share ordered attempt',
        () async {
      var calls = 0;
      String? pending;
      diagnostics.begin(provider);
      diagnostics.observeOwner('private-owner');
      final verification = ExplicitLoginDeviceVerification(
        diagnostics: diagnostics,
        currentUid: () => 'private-owner',
        register: () async {
          calls++;
          diagnostics.registrationIdentity(
              diagnostics.current, 'private-device');
          diagnostics.record('registerOwnerDevice', 'callable_succeeded');
          return {'deviceId': 'private-device'};
        },
        readPending: () async => pending,
        writePending: (value) async => pending = value,
        clearPending: () async => pending = null,
        signOut: () async => fail('Successful verification must not sign out'),
      );
      await verification.begin();
      await diagnostics.trace(() async {
        diagnostics.record('subscription_eligibility', 'resolved',
            classification: 'trial', eligible: true);
        final first = verification.verify();
        expect(identical(first, verification.verify()), isTrue);
        await first;
        diagnostics.record('validateOwnerDevice', 'callable_succeeded',
            active: true,
            responseValid: true,
            idsMatch: diagnostics.deviceIdsMatch(
                diagnostics.current, 'private-device'));
      });

      final events = entries();
      expect(events.map((event) => event['attempt']).toSet(), hasLength(1));
      expect(events.map((event) => event['sequence']),
          List.generate(events.length, (index) => index + 1));
      expect(events.last['registrationValidationIdsMatch'], isTrue);
      expect(calls, 1);
      expect(pending, isNull);
      expect(verification.isRequired, isFalse);
      expect(lines.join(), isNot(contains('private-owner')));
      expect(lines.join(), isNot(contains('private-device')));
    });
  }

  test('different IDs report false; absent registration is unknown', () {
    diagnostics.begin('email');
    final trace = diagnostics.current;
    expect(diagnostics.deviceIdsMatch(trace, 'secret-device'), isNull);
    diagnostics.registrationIdentity(trace, 'secret-device');
    diagnostics.record('validateOwnerDevice', 'callable_succeeded',
        active: false,
        responseValid: true,
        idsMatch: diagnostics.deviceIdsMatch(trace, 'different-secret-device'));
    expect(entries().last['registrationValidationIdsMatch'], isFalse);
    expect(lines.join(), isNot(contains('secret-device')));
  });

  test('old async callback retains attempt and flags newer attempt', () async {
    diagnostics.begin('phone');
    final old = diagnostics.current;
    final wait = Completer<void>();
    final completion = diagnostics.trace(() async {
      await wait.future;
      diagnostics.record('registration', 'returned');
    });
    diagnostics.begin('email');
    wait.complete();
    await completion;
    expect(entries().last['attempt'], old!.id);
    expect(entries().last['currentAttempt'], isFalse);
    expect(diagnostics.current!.id, isNot(old.id));
  });

  test(
      'owner changes create a separate persisted-session trace without UID logs',
      () {
    diagnostics.observeOwner('private-owner-a');
    final first = diagnostics.current;
    diagnostics.observeOwner('private-owner-b');
    expect(diagnostics.current, isNot(same(first)));
    expect(lines.join(), isNot(contains('private-owner')));
  });

  test('error messages/details and unrecognized codes are never serialized',
      () {
    diagnostics.begin('phone');
    diagnostics.record('registration', 'failed',
        error: const DeviceRegistrationException(
          'password=secret token=secret phone=private complete-device-id',
          code: 'permission-denied',
          reason: 'secret-owner',
        ),
        code: 'permission-denied',
        reason: 'secret-owner');
    expect(entries().last['code'], 'permission-denied');
    expect(entries().last['reason'], 'other');
    diagnostics.record('registration', 'failed',
        classification: 'private-name',
        code: 'secret-token',
        reason: 'device-limit');
    expect(entries().last['code'], 'other');
    expect(entries().last['classification'], 'other');
    expect(entries().last['reason'], 'device-limit');
    for (final value in [
      'secret',
      'private',
      'complete-device-id',
      'password='
    ]) {
      expect(lines.join(), isNot(contains(value)));
    }
  });

  for (final limit in [false, true]) {
    test(
        'failure diagnostics preserve ${limit ? 'device-limit' : 'abort'} behavior',
        () async {
      var signOuts = 0;
      String? pending;
      const generic =
          DeviceRegistrationException('private-error', code: 'unavailable');
      const deviceLimit = DeviceRegistrationException('private-error',
          code: 'resource-exhausted', reason: 'device-limit');
      final error = limit ? deviceLimit : generic;
      diagnostics.begin('phone');
      final verification = ExplicitLoginDeviceVerification(
        diagnostics: diagnostics,
        currentUid: () => 'private-owner',
        register: () async => throw error,
        readPending: () async => pending,
        writePending: (value) async => pending = value,
        clearPending: () async => pending = null,
        signOut: () async => signOuts++,
        keepAuthenticatedOnError: (error) =>
            error is DeviceRegistrationException && error.isLimitReached,
      );
      await verification.begin();
      await expectLater(verification.verify(), throwsA(same(error)));
      expect(signOuts, limit ? 0 : 1);
      expect(verification.isRequired, limit);
      expect(pending, limit ? 'uid:private-owner' : null);
      expect(entries().map((event) => event['state']),
          contains(limit ? 'pending_retained' : 'sign_out_completed'));
      expect(lines.join(), isNot(contains('private')));
    });
  }

  test('disabled diagnostics retain no owner/device state and emit nothing',
      () {
    final disabled = DeviceLoginDiagnostics(enabled: false, sink: lines.add);
    disabled.begin('phone');
    disabled.observeOwner('private-owner');
    disabled.registrationIdentity(disabled.current, 'private-device');
    disabled.record('registration', 'failed', error: StateError('secret'));
    final sentinel = Object();
    expect(disabled.trace(() => sentinel), same(sentinel));
    expect(disabled.current, isNull);
    expect(disabled.deviceIdsMatch(disabled.current, 'private-device'), isNull);
    expect(lines, isEmpty);
  });

  test('diagnostic sink failure cannot fail successful verification', () async {
    final failing =
        DeviceLoginDiagnostics(sink: (_) => throw StateError('sink failed'));
    final verification = ExplicitLoginDeviceVerification(
      diagnostics: failing,
      currentUid: () => 'owner',
      register: () async => {'success': true},
      readPending: () async => null,
      writePending: (_) async {},
      clearPending: () async {},
      signOut: () async => fail('Must not sign out'),
    );
    failing.begin('email');
    await verification.begin();
    expect(await verification.verify(), {'success': true});
  });
}
