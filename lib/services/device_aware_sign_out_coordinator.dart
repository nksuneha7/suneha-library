class DeviceAwareSignOutCoordinator {
  const DeviceAwareSignOutCoordinator({
    required this.removeCurrentDevice,
    required this.finishLocalSignOut,
  });

  final Future<void> Function() removeCurrentDevice;
  final Future<void> Function() finishLocalSignOut;

  Future<void> normalSignOut() async {
    await removeCurrentDevice();
    await finishLocalSignOut();
  }

  Future<void> revokedDeviceSignOut() => finishLocalSignOut();
}
