import 'package:cloud_firestore/cloud_firestore.dart';

class UserAppControlConfig {
  static const int defaultSubscriptionExpiryWarningDays = 3;

  final bool maintenanceMode;
  final String maintenanceMessage;
  final bool forceUpdate;
  final String minAppVersion;
  final String latestAppVersion;
  final String noticeTitle;
  final String noticeMessage;
  final String supportPhone;
  final String supportEmail;
  final int subscriptionExpiryWarningDays;
  final bool usesDefaultSubscriptionExpiryWarningDays;
  final OwnerProfileFeatureConfig ownerProfile;
  final DateTime? updatedAt;

  const UserAppControlConfig({
    required this.maintenanceMode,
    required this.maintenanceMessage,
    required this.forceUpdate,
    required this.minAppVersion,
    required this.latestAppVersion,
    required this.noticeTitle,
    required this.noticeMessage,
    required this.supportPhone,
    required this.supportEmail,
    required this.subscriptionExpiryWarningDays,
    required this.usesDefaultSubscriptionExpiryWarningDays,
    required this.ownerProfile,
    required this.updatedAt,
  });

  factory UserAppControlConfig.empty() {
    return UserAppControlConfig(
      maintenanceMode: false,
      maintenanceMessage: '',
      forceUpdate: false,
      minAppVersion: '',
      latestAppVersion: '',
      noticeTitle: '',
      noticeMessage: '',
      supportPhone: '',
      supportEmail: '',
      subscriptionExpiryWarningDays:
          UserAppControlConfig.defaultSubscriptionExpiryWarningDays,
      usesDefaultSubscriptionExpiryWarningDays: true,
      ownerProfile: OwnerProfileFeatureConfig.defaults(),
      updatedAt: null,
    );
  }

  factory UserAppControlConfig.fromMap(Map<String, dynamic> map) {
    final warningDays = _validWarningDays(
      map['subscriptionExpiryWarningDays'],
    );
    return UserAppControlConfig(
      maintenanceMode: map['maintenanceMode'] == true,
      maintenanceMessage: _text(map['maintenanceMessage']),
      forceUpdate: map['forceUpdate'] == true,
      minAppVersion: _text(map['minAppVersion']),
      latestAppVersion: _text(map['latestAppVersion']),
      noticeTitle: _text(map['noticeTitle']),
      noticeMessage: _text(map['noticeMessage']),
      supportPhone: _text(map['supportPhone']),
      supportEmail: _text(map['supportEmail']),
      subscriptionExpiryWarningDays:
          warningDays ?? defaultSubscriptionExpiryWarningDays,
      usesDefaultSubscriptionExpiryWarningDays: warningDays == null,
      ownerProfile: OwnerProfileFeatureConfig.fromMap(map['ownerProfile']),
      updatedAt: _date(map['updatedAt']),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is UserAppControlConfig &&
        other.maintenanceMode == maintenanceMode &&
        other.maintenanceMessage == maintenanceMessage &&
        other.forceUpdate == forceUpdate &&
        other.minAppVersion == minAppVersion &&
        other.latestAppVersion == latestAppVersion &&
        other.noticeTitle == noticeTitle &&
        other.noticeMessage == noticeMessage &&
        other.supportPhone == supportPhone &&
        other.supportEmail == supportEmail &&
        other.subscriptionExpiryWarningDays == subscriptionExpiryWarningDays &&
        other.usesDefaultSubscriptionExpiryWarningDays ==
            usesDefaultSubscriptionExpiryWarningDays &&
        other.ownerProfile == ownerProfile &&
        other.updatedAt == updatedAt;
  }

  @override
  int get hashCode => Object.hash(
        maintenanceMode,
        maintenanceMessage,
        forceUpdate,
        minAppVersion,
        latestAppVersion,
        noticeTitle,
        noticeMessage,
        supportPhone,
        supportEmail,
        subscriptionExpiryWarningDays,
        usesDefaultSubscriptionExpiryWarningDays,
        ownerProfile,
        updatedAt,
      );
}

class OwnerProfileFeatureConfig {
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

  const OwnerProfileFeatureConfig({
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

  factory OwnerProfileFeatureConfig.defaults() {
    return const OwnerProfileFeatureConfig(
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

  factory OwnerProfileFeatureConfig.fromMap(dynamic value) {
    final defaults = OwnerProfileFeatureConfig.defaults();
    final map = value is Map
        ? Map<String, dynamic>.from(value)
        : const <String, dynamic>{};
    bool flag(String key, bool fallback) =>
        map.containsKey(key) ? map[key] == true : fallback;
    return OwnerProfileFeatureConfig(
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

  bool get canRate => rateUs && _isWebUrl(playStoreUrl);
  bool get canShare => shareApp && _isWebUrl(shareUrl);
  bool get canOpenPrivacy => privacyPolicy && _isWebUrl(privacyPolicyUrl);
  bool get canOpenTerms => termsAndConditions && _isWebUrl(termsUrl);

  @override
  bool operator ==(Object other) {
    return other is OwnerProfileFeatureConfig &&
        other.quickActions == quickActions &&
        other.upgradePlan == upgradePlan &&
        other.libraryHealth == libraryHealth &&
        other.connectedDevices == connectedDevices &&
        other.invoices == invoices &&
        other.notifications == notifications &&
        other.theme == theme &&
        other.language == language &&
        other.helpSupport == helpSupport &&
        other.faq == faq &&
        other.rateUs == rateUs &&
        other.shareApp == shareApp &&
        other.privacyPolicy == privacyPolicy &&
        other.termsAndConditions == termsAndConditions &&
        other.changelog == changelog &&
        other.about == about &&
        other.playStoreUrl == playStoreUrl &&
        other.shareUrl == shareUrl &&
        other.privacyPolicyUrl == privacyPolicyUrl &&
        other.termsUrl == termsUrl;
  }

  @override
  int get hashCode => Object.hashAll([
        quickActions,
        upgradePlan,
        libraryHealth,
        connectedDevices,
        invoices,
        notifications,
        theme,
        language,
        helpSupport,
        faq,
        rateUs,
        shareApp,
        privacyPolicy,
        termsAndConditions,
        changelog,
        about,
        playStoreUrl,
        shareUrl,
        privacyPolicyUrl,
        termsUrl,
      ]);
}

class UserAppControlService {
  UserAppControlService._();

  static final UserAppControlService instance = UserAppControlService._();

  static const String currentAppVersion = '1.0.0';

  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  Stream<UserAppControlConfig> watchConfig() {
    return _firestore
        .collection('app_config')
        .doc('global')
        .snapshots()
        .map((doc) => UserAppControlConfig.fromMap(doc.data() ?? {}))
        .distinct();
  }

  bool shouldForceUpdate(UserAppControlConfig config) {
    if (!config.forceUpdate) return false;
    if (config.minAppVersion.trim().isEmpty) return true;

    return _compareVersions(currentAppVersion, config.minAppVersion) < 0;
  }
}

String _text(dynamic value) => value?.toString().trim() ?? '';

int? _validWarningDays(dynamic value) {
  if (value is! int || value < 1 || value > 30) return null;
  return value;
}

DateTime? _date(dynamic value) {
  if (value is Timestamp) return value.toDate();
  if (value is DateTime) return value;
  return DateTime.tryParse(value?.toString() ?? '');
}

bool _isWebUrl(String value) {
  final uri = Uri.tryParse(value.trim());
  return uri != null &&
      (uri.scheme == 'https' || uri.scheme == 'http') &&
      uri.host.isNotEmpty;
}

int _compareVersions(String left, String right) {
  final leftParts = _versionParts(left);
  final rightParts = _versionParts(right);
  final maxLength = leftParts.length > rightParts.length
      ? leftParts.length
      : rightParts.length;

  for (var index = 0; index < maxLength; index++) {
    final leftValue = index < leftParts.length ? leftParts[index] : 0;
    final rightValue = index < rightParts.length ? rightParts[index] : 0;

    if (leftValue != rightValue) {
      return leftValue.compareTo(rightValue);
    }
  }

  return 0;
}

List<int> _versionParts(String version) {
  return version
      .split('+')
      .first
      .split('.')
      .map((part) => int.tryParse(part.trim()) ?? 0)
      .toList(growable: false);
}
