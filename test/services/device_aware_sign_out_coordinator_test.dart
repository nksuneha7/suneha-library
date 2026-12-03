import 'package:flutter_test/flutter_test.dart';
import 'package:my123/services/device_aware_sign_out_coordinator.dart';

void main() {
  test('normal logout removes current device before local sign-out', () async {
    final calls = <String>[];
    final coordinator = DeviceAwareSignOutCoordinator(
      removeCurrentDevice: () async => calls.add('remove-device'),
      finishLocalSignOut: () async => calls.add('local-sign-out'),
    );

    await coordinator.normalSignOut();

    expect(calls, ['remove-device', 'local-sign-out']);
  });

  test('revoked-device sign-out never removes a device record', () async {
    final calls = <String>[];
    final coordinator = DeviceAwareSignOutCoordinator(
      removeCurrentDevice: () async => calls.add('remove-device'),
      finishLocalSignOut: () async => calls.add('local-sign-out'),
    );

    await coordinator.revokedDeviceSignOut();

    expect(calls, ['local-sign-out']);
  });
}
