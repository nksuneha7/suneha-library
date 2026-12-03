import 'dart:math';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'crash_install_id_store.dart';

class CrashRuntimeContext {
  final String ownerUid;
  final String libraryId;
  final String installId;
  final String manufacturer;
  final String model;
  final String platform;
  final String androidVersion;
  final int? androidSdkInt;
  final String appVersion;
  final String buildNumber;
  final String environment;
  final String routeName;
  final String screenName;
  final String moduleName;
  final String operationName;

  const CrashRuntimeContext({
    required this.ownerUid,
    required this.libraryId,
    required this.installId,
    required this.manufacturer,
    required this.model,
    required this.platform,
    required this.androidVersion,
    required this.androidSdkInt,
    required this.appVersion,
    required this.buildNumber,
    required this.environment,
    required this.routeName,
    required this.screenName,
    required this.moduleName,
    required this.operationName,
  });
}

class CrashContextProvider {
  CrashContextProvider({
    CrashInstallIdStore? installIdStore,
    DeviceInfoPlugin? deviceInfo,
  })  : _installIdStore = installIdStore ?? CrashInstallIdStore(),
        _deviceInfo = deviceInfo ?? DeviceInfoPlugin();

  final CrashInstallIdStore _installIdStore;
  final DeviceInfoPlugin _deviceInfo;
  String _ownerUid = '';
  String _libraryId = '';
  String _routeName = '';
  String _screenName = '';
  String _moduleName = '';
  String _operationName = '';
  Future<_StaticContext>? _staticContext;

  void setUser({required String ownerUid, String? libraryId}) {
    _ownerUid = ownerUid.trim();
    _libraryId = (libraryId ?? '').trim();
  }

  void clearUser() {
    _ownerUid = '';
    _libraryId = '';
  }

  void setScreen(
      {String routeName = '',
      required String screenName,
      String moduleName = ''}) {
    _routeName = routeName;
    _screenName = screenName;
    _moduleName = moduleName;
  }

  void setOperation(String value) => _operationName = value;
  void clearOperation() => _operationName = '';

  Future<CrashRuntimeContext> current() async {
    final staticContext = await (_staticContext ??= _loadStaticContext());
    return CrashRuntimeContext(
      ownerUid: _ownerUid,
      libraryId: _libraryId,
      installId: staticContext.installId,
      manufacturer: staticContext.manufacturer,
      model: staticContext.model,
      platform: staticContext.platform,
      androidVersion: staticContext.androidVersion,
      androidSdkInt: staticContext.androidSdkInt,
      appVersion: staticContext.appVersion,
      buildNumber: staticContext.buildNumber,
      environment:
          kReleaseMode ? 'release' : (kProfileMode ? 'profile' : 'debug'),
      routeName: _routeName,
      screenName: _screenName,
      moduleName: _moduleName,
      operationName: _operationName,
    );
  }

  Future<_StaticContext> _loadStaticContext() async {
    var installId = '';
    try {
      installId = (await _installIdStore.read()) ?? '';
      if (installId.isEmpty) {
        installId = _randomInstallId();
        await _installIdStore.write(installId);
      }
    } catch (_) {
      installId = _randomInstallId();
    }

    var manufacturer = '';
    var model = '';
    var platform = kIsWeb ? 'web' : defaultTargetPlatform.name;
    var androidVersion = '';
    int? sdk;
    try {
      if (kIsWeb) {
        final info = await _deviceInfo.webBrowserInfo;
        manufacturer = info.vendor ?? '';
        model = info.browserName.name;
      } else if (defaultTargetPlatform == TargetPlatform.android) {
        final info = await _deviceInfo.androidInfo;
        manufacturer = info.manufacturer;
        model = info.model;
        androidVersion = info.version.release;
        sdk = info.version.sdkInt;
      }
    } catch (_) {}

    var appVersion = '';
    var buildNumber = '';
    try {
      final package = await PackageInfo.fromPlatform();
      appVersion = package.version;
      buildNumber = package.buildNumber;
    } catch (_) {}

    return _StaticContext(
      installId: installId,
      manufacturer: manufacturer,
      model: model,
      platform: platform,
      androidVersion: androidVersion,
      androidSdkInt: sdk,
      appVersion: appVersion,
      buildNumber: buildNumber,
    );
  }

  String _randomInstallId() {
    final random = Random.secure();
    return List.generate(32, (_) => random.nextInt(16).toRadixString(16))
        .join();
  }
}

class _StaticContext {
  final String installId;
  final String manufacturer;
  final String model;
  final String platform;
  final String androidVersion;
  final int? androidSdkInt;
  final String appVersion;
  final String buildNumber;

  const _StaticContext({
    required this.installId,
    required this.manufacturer,
    required this.model,
    required this.platform,
    required this.androidVersion,
    required this.androidSdkInt,
    required this.appVersion,
    required this.buildNumber,
  });
}
