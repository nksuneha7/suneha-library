import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:my123/services/device_registration_service.dart';
import 'package:my123/services/explicit_login_device_verification.dart';

class MemoryPendingVerificationStore {
  String? value;

  Future<String?> read() async => value;

  Future<void> write(String next) async {
    value = next;
  }

  Future<void> clear() async {
    value = null;
  }
}

ExplicitLoginDeviceVerification createVerification({
  required MemoryPendingVerificationStore store,
  required String? Function() currentUid,
  required Future<Map<String, dynamic>> Function() register,
  required Future<void> Function() signOut,
}) {
  return ExplicitLoginDeviceVerification(
    currentUid: currentUid,
    register: register,
    readPending: store.read,
    writePending: store.write,
    clearPending: store.clear,
    signOut: signOut,
    keepAuthenticatedOnError: (error) =>
        error is DeviceRegistrationException && error.isLimitReached,
  );
}

void main() {
  test('ordinary verified persisted session has no registration intent',
      () async {
    var calls = 0;
    final store = MemoryPendingVerificationStore();
    final verification = createVerification(
      store: store,
      currentUid: () => 'owner-a',
      register: () async {
        calls++;
        return {};
      },
      signOut: () async {},
    );

    expect(await verification.restorePendingForCurrentSession(), isFalse);
    expect(verification.isRequired, isFalse);
    await expectLater(verification.verify(), throwsStateError);
    expect(calls, 0);
  });

  for (final provider in ['email', 'phone', 'Google']) {
    test('$provider explicit login verifies exactly once', () async {
      var calls = 0;
      final store = MemoryPendingVerificationStore();
      final verification = createVerification(
        store: store,
        currentUid: () => 'owner-a',
        register: () async {
          calls++;
          return {'verified': true};
        },
        signOut: () async {},
      );

      await verification.begin();
      final first = verification.verify();
      expect(identical(first, verification.verify()), isTrue);
      expect(await first, {'verified': true});
      expect(calls, 1);
      expect(store.value, isNull);
      expect(verification.isRequired, isFalse);
    });
  }

  test('device-limit failure preserves authenticated pending verification',
      () async {
    var signOuts = 0;
    final store = MemoryPendingVerificationStore();
    final verification = createVerification(
      store: store,
      currentUid: () => 'owner-a',
      register: () async {
        throw const DeviceRegistrationException(
          'Device limit reached for your current plan.',
          code: 'resource-exhausted',
          reason: 'device-limit',
        );
      },
      signOut: () async {
        signOuts++;
      },
    );

    await verification.begin();
    await expectLater(
      verification.verify(),
      throwsA(
        isA<DeviceRegistrationException>()
            .having((error) => error.isLimitReached, 'limit reached', isTrue),
      ),
    );
    expect(signOuts, 0);
    expect(store.value, 'uid:owner-a');
    expect(verification.isRequired, isTrue);

    await verification.abortAuthenticatedSession();
    expect(signOuts, 1);
    expect(store.value, isNull);
    expect(verification.isRequired, isFalse);
  });

  test('generic device verification failure signs out', () async {
    var signOuts = 0;
    final store = MemoryPendingVerificationStore();
    final verification = createVerification(
      store: store,
      currentUid: () => 'owner-a',
      register: () async => throw const DeviceRegistrationException(
        'Device could not be verified. Please try again.',
      ),
      signOut: () async {
        signOuts++;
      },
    );

    await verification.begin();
    await expectLater(
      verification.verify(),
      throwsA(isA<DeviceRegistrationException>()),
    );
    expect(signOuts, 1);
    expect(store.value, isNull);
    expect(verification.isRequired, isFalse);
  });

  test('manage-devices retry failure keeps temporary session blocked',
      () async {
    var signOuts = 0;
    final store = MemoryPendingVerificationStore();
    final verification = createVerification(
      store: store,
      currentUid: () => 'owner-a',
      register: () async => throw const DeviceRegistrationException(
        'Network unavailable.',
        code: 'unavailable',
      ),
      signOut: () async {
        signOuts++;
      },
    );

    await verification.begin();
    await expectLater(
      verification.verify(
        retry: true,
        keepAuthenticatedOnFailure: true,
      ),
      throwsA(isA<DeviceRegistrationException>()),
    );

    expect(signOuts, 0);
    expect(store.value, 'uid:owner-a');
    expect(verification.isRequired, isTrue);
  });

  test('process restart restores pending verification and cannot bypass it',
      () async {
    final store = MemoryPendingVerificationStore();
    final firstProcess = createVerification(
      store: store,
      currentUid: () => null,
      register: () async => {},
      signOut: () async {},
    );
    await firstProcess.begin();
    expect(store.value, 'pending');

    var registrations = 0;
    final restartedProcess = createVerification(
      store: store,
      currentUid: () => 'owner-a',
      register: () async {
        registrations++;
        return {'verified': true};
      },
      signOut: () async {},
    );

    expect(
      await restartedProcess.restorePendingForCurrentSession(),
      isTrue,
    );
    await restartedProcess.verify();
    expect(registrations, 1);
    expect(store.value, isNull);
  });

  test('successfully verified persisted session reopens without registration',
      () async {
    final store = MemoryPendingVerificationStore();
    var registrations = 0;
    final firstProcess = createVerification(
      store: store,
      currentUid: () => 'owner-a',
      register: () async {
        registrations++;
        return {};
      },
      signOut: () async {},
    );
    await firstProcess.begin();
    await firstProcess.verify();

    final restartedProcess = createVerification(
      store: store,
      currentUid: () => 'owner-a',
      register: () async {
        registrations++;
        return {};
      },
      signOut: () async {},
    );
    expect(
      await restartedProcess.restorePendingForCurrentSession(),
      isFalse,
    );
    expect(registrations, 1);
  });

  test('rebuilds and concurrent verification do not duplicate registration',
      () async {
    final store = MemoryPendingVerificationStore();
    final completion = Completer<Map<String, dynamic>>();
    var registrations = 0;
    final verification = createVerification(
      store: store,
      currentUid: () => 'owner-a',
      register: () {
        registrations++;
        return completion.future;
      },
      signOut: () async {},
    );
    await verification.begin();

    final first = verification.verify();
    final rebuild = verification.verify();
    expect(identical(first, rebuild), isTrue);
    completion.complete({'verified': true});
    await Future.wait([first, rebuild]);
    expect(registrations, 1);
  });

  test('post-auth failure signs out and leaves no usable pending session',
      () async {
    final store = MemoryPendingVerificationStore();
    var signOuts = 0;
    final verification = createVerification(
      store: store,
      currentUid: () => 'owner-a',
      register: () async => {},
      signOut: () async {
        signOuts++;
      },
    );
    await verification.begin();

    await verification.abortAuthenticatedSession();

    expect(signOuts, 1);
    expect(store.value, isNull);
    expect(verification.isRequired, isFalse);
    await expectLater(verification.verify(), throwsStateError);
  });

  test('failed sign-out keeps durable pending state blocking restart',
      () async {
    final store = MemoryPendingVerificationStore();
    final verification = createVerification(
      store: store,
      currentUid: () => 'owner-a',
      register: () async => throw StateError('verification failed'),
      signOut: () async => throw StateError('sign-out failed'),
    );
    await verification.begin();

    await expectLater(verification.verify(), throwsStateError);

    expect(store.value, 'uid:owner-a');
    expect(verification.isRequired, isTrue);
  });
}
