enum CrashReportStatus { open, investigating, resolved, ignored }

extension CrashReportStatusValue on CrashReportStatus {
  String get value => name;

  static CrashReportStatus parse(Object? value) {
    return CrashReportStatus.values.firstWhere(
      (status) => status.name == value,
      orElse: () => throw const FormatException('Invalid crash status.'),
    );
  }
}

class CrashReportPayload {
  static const int currentSchemaVersion = 1;
  static const int maxMessageLength = 500;
  static const int maxStackLength = 12000;

  final int schemaVersion;
  final String fingerprint;
  final String ownerUid;
  final String libraryId;
  final String deviceInstallId;
  final String deviceManufacturer;
  final String deviceModel;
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
  final String errorType;
  final String errorMessage;
  final String stackTrace;
  final bool fatal;
  final String source;
  final CrashReportStatus status;
  final String adminNote;
  final DateTime? receivedAt;
  final DateTime? resolvedAt;
  final String resolvedBy;
  final DateTime? updatedAt;

  const CrashReportPayload({
    this.schemaVersion = currentSchemaVersion,
    required this.fingerprint,
    required this.ownerUid,
    required this.libraryId,
    required this.deviceInstallId,
    required this.deviceManufacturer,
    required this.deviceModel,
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
    required this.errorType,
    required this.errorMessage,
    required this.stackTrace,
    required this.fatal,
    required this.source,
    this.status = CrashReportStatus.open,
    this.adminNote = '',
    this.receivedAt,
    this.resolvedAt,
    this.resolvedBy = '',
    this.updatedAt,
  });

  String get deviceDisplayName {
    final value = '$deviceManufacturer $deviceModel'.trim();
    return value.isEmpty ? platform : value;
  }

  String get shortInstallId {
    if (deviceInstallId.isEmpty) return '-';
    final suffix = deviceInstallId.length <= 4
        ? deviceInstallId
        : deviceInstallId.substring(deviceInstallId.length - 4);
    return '...$suffix';
  }

  bool get isValid =>
      schemaVersion == currentSchemaVersion &&
      fingerprint.isNotEmpty &&
      fingerprint.length <= 64 &&
      ownerUid.isNotEmpty &&
      ownerUid.length <= 128 &&
      libraryId.length <= 128 &&
      deviceInstallId.length <= 128 &&
      deviceManufacturer.length <= 100 &&
      deviceModel.length <= 100 &&
      platform.isNotEmpty &&
      platform.length <= 30 &&
      androidVersion.length <= 30 &&
      appVersion.length <= 40 &&
      buildNumber.length <= 40 &&
      const {'debug', 'profile', 'release'}.contains(environment) &&
      routeName.length <= 160 &&
      screenName.length <= 120 &&
      moduleName.length <= 120 &&
      operationName.length <= 120 &&
      errorType.isNotEmpty &&
      errorType.length <= 200 &&
      errorMessage.length <= maxMessageLength &&
      stackTrace.length <= maxStackLength &&
      source.length <= 50 &&
      adminNote.length <= 2000 &&
      resolvedBy.length <= 128;

  Map<String, Object?> toMap() => {
        'schemaVersion': schemaVersion,
        'fingerprint': fingerprint,
        'ownerUid': ownerUid,
        'libraryId': libraryId,
        'deviceInstallId': deviceInstallId,
        'deviceManufacturer': deviceManufacturer,
        'deviceModel': deviceModel,
        'platform': platform,
        'androidVersion': androidVersion,
        'androidSdkInt': androidSdkInt,
        'appVersion': appVersion,
        'buildNumber': buildNumber,
        'environment': environment,
        'routeName': routeName,
        'screenName': screenName,
        'moduleName': moduleName,
        'operationName': operationName,
        'errorType': errorType,
        'errorMessage': errorMessage,
        'stackTrace': stackTrace,
        'fatal': fatal,
        'source': source,
        'status': status.value,
        'adminNote': adminNote,
        'receivedAt': receivedAt,
        'resolvedAt': resolvedAt,
        'resolvedBy': resolvedBy,
        'updatedAt': updatedAt,
      };

  factory CrashReportPayload.fromMap(Map<String, dynamic> map) {
    String text(String key, {bool required = false}) {
      final value = map[key];
      if (value is! String || (required && value.isEmpty)) {
        throw FormatException('Invalid $key.');
      }
      return value;
    }

    DateTime? date(String key) {
      final value = map[key];
      if (value == null) return null;
      if (value is DateTime) return value;
      try {
        final converted = (value as dynamic).toDate();
        if (converted is DateTime) return converted;
      } catch (_) {}
      throw FormatException('Invalid $key.');
    }

    final schemaVersion = map['schemaVersion'];
    final fatal = map['fatal'];
    final sdk = map['androidSdkInt'];
    if (schemaVersion is! int ||
        fatal is! bool ||
        (sdk != null && sdk is! int)) {
      throw const FormatException('Invalid crash report field type.');
    }
    final payload = CrashReportPayload(
      schemaVersion: schemaVersion,
      fingerprint: text('fingerprint', required: true),
      ownerUid: text('ownerUid', required: true),
      libraryId: text('libraryId'),
      deviceInstallId: text('deviceInstallId'),
      deviceManufacturer: text('deviceManufacturer'),
      deviceModel: text('deviceModel'),
      platform: text('platform', required: true),
      androidVersion: text('androidVersion'),
      androidSdkInt: sdk as int?,
      appVersion: text('appVersion'),
      buildNumber: text('buildNumber'),
      environment: text('environment', required: true),
      routeName: text('routeName'),
      screenName: text('screenName'),
      moduleName: text('moduleName'),
      operationName: text('operationName'),
      errorType: text('errorType', required: true),
      errorMessage: text('errorMessage'),
      stackTrace: text('stackTrace'),
      fatal: fatal,
      source: text('source', required: true),
      status: CrashReportStatusValue.parse(map['status']),
      adminNote: text('adminNote'),
      receivedAt: date('receivedAt'),
      resolvedAt: date('resolvedAt'),
      resolvedBy: text('resolvedBy'),
      updatedAt: date('updatedAt'),
    );
    if (!payload.isValid) throw const FormatException('Invalid crash report.');
    return payload;
  }

  CrashReportPayload copyWith({
    CrashReportStatus? status,
    String? adminNote,
    DateTime? receivedAt,
    DateTime? resolvedAt,
    bool clearResolvedAt = false,
    String? resolvedBy,
    DateTime? updatedAt,
  }) {
    return CrashReportPayload(
      schemaVersion: schemaVersion,
      fingerprint: fingerprint,
      ownerUid: ownerUid,
      libraryId: libraryId,
      deviceInstallId: deviceInstallId,
      deviceManufacturer: deviceManufacturer,
      deviceModel: deviceModel,
      platform: platform,
      androidVersion: androidVersion,
      androidSdkInt: androidSdkInt,
      appVersion: appVersion,
      buildNumber: buildNumber,
      environment: environment,
      routeName: routeName,
      screenName: screenName,
      moduleName: moduleName,
      operationName: operationName,
      errorType: errorType,
      errorMessage: errorMessage,
      stackTrace: stackTrace,
      fatal: fatal,
      source: source,
      status: status ?? this.status,
      adminNote: adminNote ?? this.adminNote,
      receivedAt: receivedAt ?? this.receivedAt,
      resolvedAt: clearResolvedAt ? null : (resolvedAt ?? this.resolvedAt),
      resolvedBy: resolvedBy ?? this.resolvedBy,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is CrashReportPayload && _mapEquals(toMap(), other.toMap());

  @override
  int get hashCode =>
      Object.hashAll(toMap().entries.map((e) => Object.hash(e.key, e.value)));
}

bool _mapEquals(Map<String, Object?> a, Map<String, Object?> b) {
  if (a.length != b.length) return false;
  for (final entry in a.entries) {
    if (b[entry.key] != entry.value) return false;
  }
  return true;
}
