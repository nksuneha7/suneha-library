class AppConfigModel {
  final bool maintenanceMode;
  final String maintenanceMessage;
  final bool forceUpdate;
  final String minAppVersion;
  final String latestAppVersion;
  final String noticeTitle;
  final String noticeMessage;
  final String supportPhone;
  final String supportEmail;

  const AppConfigModel({
    required this.maintenanceMode,
    required this.maintenanceMessage,
    required this.forceUpdate,
    required this.minAppVersion,
    required this.latestAppVersion,
    required this.noticeTitle,
    required this.noticeMessage,
    required this.supportPhone,
    required this.supportEmail,
  });

  factory AppConfigModel.fromMap(Map<String, dynamic> map) {
    return AppConfigModel(
      maintenanceMode: map['maintenanceMode'] == true,
      maintenanceMessage: _text(map['maintenanceMessage']),
      forceUpdate: map['forceUpdate'] == true,
      minAppVersion: _text(map['minAppVersion']),
      latestAppVersion: _text(map['latestAppVersion']),
      noticeTitle: _text(map['noticeTitle']),
      noticeMessage: _text(map['noticeMessage']),
      supportPhone: _text(map['supportPhone']),
      supportEmail: _text(map['supportEmail']),
    );
  }
}

String _text(dynamic value) => value?.toString().trim() ?? '';
