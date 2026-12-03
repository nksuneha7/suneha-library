class AppSettingsModel {
  final bool maintenanceMode;
  final String maintenanceMessage;
  final bool forceUpdate;
  final String minAppVersion;
  final String latestAppVersion;
  final String noticeTitle;
  final String noticeMessage;
  final String supportPhone;
  final String supportEmail;
  final bool allowNewRegistrations;
  final bool supportTicketsEnabled;
  final bool whatsappRemindersEnabled;
  final bool backupRequired;
  final OwnerProfileControls ownerProfile;

  const AppSettingsModel({
    required this.maintenanceMode,
    required this.maintenanceMessage,
    required this.forceUpdate,
    required this.minAppVersion,
    required this.latestAppVersion,
    required this.noticeTitle,
    required this.noticeMessage,
    required this.supportPhone,
    required this.supportEmail,
    required this.allowNewRegistrations,
    required this.supportTicketsEnabled,
    required this.whatsappRemindersEnabled,
    required this.backupRequired,
    required this.ownerProfile,
  });

  factory AppSettingsModel.empty() {
    return AppSettingsModel(
      maintenanceMode: false,
      maintenanceMessage: '',
      forceUpdate: false,
      minAppVersion: '',
      latestAppVersion: '',
      noticeTitle: '',
      noticeMessage: '',
      supportPhone: '',
      supportEmail: '',
      allowNewRegistrations: true,
      supportTicketsEnabled: true,
      whatsappRemindersEnabled: true,
      backupRequired: false,
      ownerProfile: OwnerProfileControls.defaults(),
    );
  }

  factory AppSettingsModel.fromMap(Map<String, dynamic> map) {
    return AppSettingsModel(
      maintenanceMode: map['maintenanceMode'] == true,
      maintenanceMessage: _text(map['maintenanceMessage']),
      forceUpdate: map['forceUpdate'] == true,
      minAppVersion: _text(map['minAppVersion']),
      latestAppVersion: _text(map['latestAppVersion']),
      noticeTitle: _text(map['noticeTitle']),
      noticeMessage: _text(map['noticeMessage']),
      supportPhone: _text(map['supportPhone']),
      supportEmail: _text(map['supportEmail']),
      allowNewRegistrations: map['allowNewRegistrations'] != false,
      supportTicketsEnabled: map['supportTicketsEnabled'] != false,
      whatsappRemindersEnabled: map['whatsappRemindersEnabled'] != false,
      backupRequired: map['backupRequired'] == true,
      ownerProfile: OwnerProfileControls.fromMap(map['ownerProfile']),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'maintenanceMode': maintenanceMode,
      'maintenanceMessage': maintenanceMessage.trim(),
      'forceUpdate': forceUpdate,
      'minAppVersion': minAppVersion.trim(),
      'latestAppVersion': latestAppVersion.trim(),
      'noticeTitle': noticeTitle.trim(),
      'noticeMessage': noticeMessage.trim(),
      'supportPhone': supportPhone.trim(),
      'supportEmail': supportEmail.trim(),
      'allowNewRegistrations': allowNewRegistrations,
      'supportTicketsEnabled': supportTicketsEnabled,
      'whatsappRemindersEnabled': whatsappRemindersEnabled,
      'backupRequired': backupRequired,
      'ownerProfile': ownerProfile.toMap(),
    };
  }

  AppSettingsModel copyWith({
    bool? maintenanceMode,
    String? maintenanceMessage,
    bool? forceUpdate,
    String? minAppVersion,
    String? latestAppVersion,
    String? noticeTitle,
    String? noticeMessage,
    String? supportPhone,
    String? supportEmail,
    bool? allowNewRegistrations,
    bool? supportTicketsEnabled,
    bool? whatsappRemindersEnabled,
    bool? backupRequired,
    OwnerProfileControls? ownerProfile,
  }) {
    return AppSettingsModel(
      maintenanceMode: maintenanceMode ?? this.maintenanceMode,
      maintenanceMessage: maintenanceMessage ?? this.maintenanceMessage,
      forceUpdate: forceUpdate ?? this.forceUpdate,
      minAppVersion: minAppVersion ?? this.minAppVersion,
      latestAppVersion: latestAppVersion ?? this.latestAppVersion,
      noticeTitle: noticeTitle ?? this.noticeTitle,
      noticeMessage: noticeMessage ?? this.noticeMessage,
      supportPhone: supportPhone ?? this.supportPhone,
      supportEmail: supportEmail ?? this.supportEmail,
      allowNewRegistrations:
          allowNewRegistrations ?? this.allowNewRegistrations,
      supportTicketsEnabled:
          supportTicketsEnabled ?? this.supportTicketsEnabled,
      whatsappRemindersEnabled:
          whatsappRemindersEnabled ?? this.whatsappRemindersEnabled,
      backupRequired: backupRequired ?? this.backupRequired,
      ownerProfile: ownerProfile ?? this.ownerProfile,
    );
  }
}

class OwnerProfileControls {
  final bool quickActions;
  final bool upgradePlan;
  final bool libraryHealth;
  final bool connectedDevices;
  final bool invoices;
  final bool notifications;
  final bool theme;
  final bool language;
  final bool helpSupport;
  final bool faq;
  final bool rateUs;
  final bool shareApp;
  final bool privacyPolicy;
  final bool termsAndConditions;
  final bool changelog;
  final bool about;
  final String playStoreUrl;
  final String shareUrl;
  final String privacyPolicyUrl;
  final String termsUrl;

  const OwnerProfileControls({
    required this.quickActions,
    required this.upgradePlan,
    required this.libraryHealth,
    required this.connectedDevices,
    required this.invoices,
    required this.notifications,
    required this.theme,
    required this.language,
    required this.helpSupport,
    required this.faq,
    required this.rateUs,
    required this.shareApp,
    required this.privacyPolicy,
    required this.termsAndConditions,
    required this.changelog,
    required this.about,
    required this.playStoreUrl,
    required this.shareUrl,
    required this.privacyPolicyUrl,
    required this.termsUrl,
  });

  factory OwnerProfileControls.defaults() {
    return const OwnerProfileControls(
      quickActions: true,
      upgradePlan: true,
      libraryHealth: false,
      connectedDevices: false,
      invoices: false,
      notifications: true,
      theme: false,
      language: false,
      helpSupport: true,
      faq: true,
      rateUs: false,
      shareApp: false,
      privacyPolicy: false,
      termsAndConditions: false,
      changelog: true,
      about: true,
      playStoreUrl: '',
      shareUrl: '',
      privacyPolicyUrl: '',
      termsUrl: '',
    );
  }

  factory OwnerProfileControls.fromMap(dynamic value) {
    final defaults = OwnerProfileControls.defaults();
    final map = value is Map
        ? Map<String, dynamic>.from(value)
        : const <String, dynamic>{};
    bool flag(String key, bool fallback) =>
        map.containsKey(key) ? map[key] == true : fallback;
    return OwnerProfileControls(
      quickActions: flag('quickActions', defaults.quickActions),
      upgradePlan: flag('upgradePlan', defaults.upgradePlan),
      libraryHealth: flag('libraryHealth', defaults.libraryHealth),
      connectedDevices: flag('connectedDevices', defaults.connectedDevices),
      invoices: flag('invoices', defaults.invoices),
      notifications: flag('notifications', defaults.notifications),
      theme: flag('theme', defaults.theme),
      language: flag('language', defaults.language),
      helpSupport: flag('helpSupport', defaults.helpSupport),
      faq: flag('faq', defaults.faq),
      rateUs: flag('rateUs', defaults.rateUs),
      shareApp: flag('shareApp', defaults.shareApp),
      privacyPolicy: flag('privacyPolicy', defaults.privacyPolicy),
      termsAndConditions:
          flag('termsAndConditions', defaults.termsAndConditions),
      changelog: flag('changelog', defaults.changelog),
      about: flag('about', defaults.about),
      playStoreUrl: _text(map['playStoreUrl']),
      shareUrl: _text(map['shareUrl']),
      privacyPolicyUrl: _text(map['privacyPolicyUrl']),
      termsUrl: _text(map['termsUrl']),
    );
  }

  Map<String, dynamic> toMap() => {
        'quickActions': quickActions,
        'upgradePlan': upgradePlan,
        'libraryHealth': libraryHealth,
        'connectedDevices': connectedDevices,
        'invoices': invoices,
        'notifications': notifications,
        'theme': theme,
        'language': language,
        'helpSupport': helpSupport,
        'faq': faq,
        'rateUs': rateUs,
        'shareApp': shareApp,
        'privacyPolicy': privacyPolicy,
        'termsAndConditions': termsAndConditions,
        'changelog': changelog,
        'about': about,
        'playStoreUrl': playStoreUrl.trim(),
        'shareUrl': shareUrl.trim(),
        'privacyPolicyUrl': privacyPolicyUrl.trim(),
        'termsUrl': termsUrl.trim(),
      };

  OwnerProfileControls copyWith({
    bool? quickActions,
    bool? upgradePlan,
    bool? libraryHealth,
    bool? connectedDevices,
    bool? invoices,
    bool? notifications,
    bool? theme,
    bool? language,
    bool? helpSupport,
    bool? faq,
    bool? rateUs,
    bool? shareApp,
    bool? privacyPolicy,
    bool? termsAndConditions,
    bool? changelog,
    bool? about,
    String? playStoreUrl,
    String? shareUrl,
    String? privacyPolicyUrl,
    String? termsUrl,
  }) {
    return OwnerProfileControls(
      quickActions: quickActions ?? this.quickActions,
      upgradePlan: upgradePlan ?? this.upgradePlan,
      libraryHealth: libraryHealth ?? this.libraryHealth,
      connectedDevices: connectedDevices ?? this.connectedDevices,
      invoices: invoices ?? this.invoices,
      notifications: notifications ?? this.notifications,
      theme: theme ?? this.theme,
      language: language ?? this.language,
      helpSupport: helpSupport ?? this.helpSupport,
      faq: faq ?? this.faq,
      rateUs: rateUs ?? this.rateUs,
      shareApp: shareApp ?? this.shareApp,
      privacyPolicy: privacyPolicy ?? this.privacyPolicy,
      termsAndConditions: termsAndConditions ?? this.termsAndConditions,
      changelog: changelog ?? this.changelog,
      about: about ?? this.about,
      playStoreUrl: playStoreUrl ?? this.playStoreUrl,
      shareUrl: shareUrl ?? this.shareUrl,
      privacyPolicyUrl: privacyPolicyUrl ?? this.privacyPolicyUrl,
      termsUrl: termsUrl ?? this.termsUrl,
    );
  }
}

String _text(dynamic value) => value?.toString().trim() ?? '';
