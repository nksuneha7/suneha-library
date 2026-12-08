import 'dart:convert';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';

import '../../services/canonical_entitlement.dart';
import '../../services/subscription_entitlement_snapshot.dart';

class OwnerProfileModel {
  final String uid;
  final String ownerName;
  final String libraryName;
  final String phone;
  final String email;
  final String publicUserId;
  final String libraryCode;
  final String address;
  final String country;
  final String state;
  final String district;
  final String town;
  final String photoBase64;
  final String logoUrl;
  final bool emailVerified;
  final bool phoneVerified;
  final String planId;
  final String planName;
  final String planType;
  final String billingCycle;
  final String subscriptionStatus;
  final DateTime? subscriptionStartDate;
  final DateTime? subscriptionEndDate;
  final int activeStudents;
  final int totalStudents;
  final int totalSeats;
  final int roomsUsed;
  final int devicesUsed;
  final int availableSeats;
  final int expenseEntriesUsed;
  final DateTime? expenseUsagePeriodStart;
  final DateTime? expenseUsagePeriodEnd;
  final int maxActiveStudents;
  final int maxTotalSeats;
  final PlanLimit? activeStudentLimit;
  final PlanLimit? totalSeatLimit;
  final PlanLimit? roomLimit;
  final PlanLimit? shiftLimit;
  final PlanLimit? deviceLimit;
  final PlanLimit? expenseEntryLimit;
  final PlanLimit? feePaymentLimit;
  final Map<String, bool> planFeatures;
  final String entitlementSource;
  final bool notificationsEnabled;
  final bool walletAutoPayEnabled;
  final bool showFeeReceiptAfterPayment;

  const OwnerProfileModel({
    required this.uid,
    required this.ownerName,
    required this.libraryName,
    required this.phone,
    required this.email,
    required this.publicUserId,
    this.libraryCode = '',
    required this.address,
    required this.country,
    required this.state,
    required this.district,
    required this.town,
    required this.photoBase64,
    this.logoUrl = '',
    required this.emailVerified,
    required this.phoneVerified,
    this.planId = '',
    required this.planName,
    this.planType = '',
    this.billingCycle = '',
    required this.subscriptionStatus,
    this.subscriptionStartDate,
    required this.subscriptionEndDate,
    required this.activeStudents,
    this.totalStudents = 0,
    required this.totalSeats,
    this.roomsUsed = 0,
    this.devicesUsed = 0,
    required this.availableSeats,
    this.expenseEntriesUsed = 0,
    this.expenseUsagePeriodStart,
    this.expenseUsagePeriodEnd,
    required this.maxActiveStudents,
    required this.maxTotalSeats,
    this.activeStudentLimit,
    this.totalSeatLimit,
    this.roomLimit,
    this.shiftLimit,
    this.deviceLimit,
    this.expenseEntryLimit,
    this.feePaymentLimit,
    this.planFeatures = const {},
    this.entitlementSource = 'unavailable',
    required this.notificationsEnabled,
    this.walletAutoPayEnabled = false,
    this.showFeeReceiptAfterPayment = true,
  });

  factory OwnerProfileModel.fromSources({
    required String uid,
    required String authEmail,
    required bool authEmailVerified,
    required Map<String, dynamic> user,
    required Map<String, dynamic> profile,
    required Map<String, dynamic> library,
    required Map<String, dynamic> stats,
    required Map<String, dynamic> subscription,
    int roomsUsed = 0,
    int devicesUsed = 0,
    Map<String, dynamic> plan = const {},
  }) {
    final merged = <String, dynamic>{...user, ...library, ...profile};
    final entitlement = _readEntitlement(subscription, plan);
    final address = _address(merged);
    final addressMap = merged['address'] is Map
        ? Map<String, dynamic>.from(merged['address'] as Map)
        : const <String, dynamic>{};
    return OwnerProfileModel(
      uid: uid,
      ownerName: _firstText([
        merged['ownerName'],
        merged['libraryOwnerName'],
        merged['name'],
      ]),
      libraryName: _firstText([merged['libraryName']]),
      phone: _firstText([merged['phone'], merged['mobile']]),
      email: _firstText([merged['email'], authEmail]),
      publicUserId: _firstText([merged['userId'], merged['username']]),
      libraryCode: _firstText([
        library['libraryCode'],
        profile['libraryCode'],
        user['libraryCode'],
        merged['libraryCode'],
        merged['username'],
        merged['userId'],
      ]),
      address: address,
      country: _firstText([addressMap['country'], merged['country']]),
      state: _firstText([addressMap['state'], merged['state']]),
      district: _firstText([addressMap['district'], merged['district']]),
      town: _firstText([
        addressMap['town'],
        merged['town'],
        merged['village'],
      ]),
      photoBase64: _firstText([
        merged['profilePhotoBase64'],
        merged['photoBase64'],
      ]),
      logoUrl: _firstText([library['logoUrl']]),
      emailVerified: authEmailVerified || merged['emailVerified'] == true,
      phoneVerified: merged['phoneVerified'] == true,
      planId: _firstText([
        entitlement.snapshot?.planId,
        subscription['planId'],
        plan['id'],
      ]),
      planName: _firstText([
        entitlement.snapshot?.planName,
        subscription['planName'],
        plan['name'],
        plan['planName'],
      ]),
      planType: _firstText([
        entitlement.snapshot?.planType,
        subscription['planType'],
        plan['planType'],
        _isTrialStatus(subscription['status']) ? 'trial' : null,
      ]),
      billingCycle: _firstText([
        entitlement.snapshot?.billingCycle,
        subscription['billingCycle'],
        subscription['duration'],
      ]),
      subscriptionStatus:
          _firstText([subscription['status']], fallback: 'none').toLowerCase(),
      subscriptionStartDate:
          entitlement.snapshot?.startDate ?? _date(subscription['startDate']),
      subscriptionEndDate: entitlement.snapshot?.endDate ??
          _date(subscription['endDate'] ?? subscription['expiryDate']),
      activeStudents: _int(stats['activeStudents']),
      totalStudents: _int(
        stats['totalStudents'] ?? stats['studentCount'],
      ),
      totalSeats: _int(stats['totalSeats']),
      roomsUsed: roomsUsed < 0 ? 0 : roomsUsed,
      devicesUsed: devicesUsed < 0 ? 0 : devicesUsed,
      availableSeats: _int(stats['availableSeats']),
      expenseEntriesUsed: _int(
        stats['expenseEntriesUsed'],
      ),
      expenseUsagePeriodStart: _date(
        stats['expenseUsagePeriodStart'],
      ),
      expenseUsagePeriodEnd: _date(
        stats['expenseUsagePeriodEnd'],
      ),
      maxActiveStudents: entitlement.limits?.activeStudents.legacyValue ?? 0,
      maxTotalSeats: entitlement.limits?.totalSeats.legacyValue ?? 0,
      activeStudentLimit: entitlement.limits?.activeStudents,
      totalSeatLimit: entitlement.limits?.totalSeats,
      roomLimit: entitlement.limits?.rooms,
      shiftLimit: entitlement.limits?.shifts,
      deviceLimit: entitlement.limits?.devices,
      expenseEntryLimit: entitlement.limits?.expenseEntriesPerMonth,
      feePaymentLimit: entitlement.limits?.feePaymentsPerMonth,
      planFeatures: entitlement.features,
      entitlementSource: entitlement.source,
      notificationsEnabled: merged['appNotificationEnabled'] != false,
      walletAutoPayEnabled: library['walletAutoPayEnabled'] == true,
      showFeeReceiptAfterPayment:
          library['showFeeReceiptAfterPayment'] != false,
    );
  }

  String get displayOwnerName =>
      ownerName.isEmpty ? 'Name not added yet' : ownerName;
  String get displayLibraryName =>
      libraryName.isEmpty ? 'Library name not added yet' : libraryName;
  String get displayPhone => phone.isEmpty ? 'Not added yet' : phone;
  String get displayEmail => email.isEmpty ? 'Not added yet' : email;
  String get displayUserId => publicUserId.isEmpty ? uid : publicUserId;
  String get displayLibraryCode =>
      libraryCode.isNotEmpty ? libraryCode : displayUserId;
  String get displayAddress => address.isEmpty ? 'Not added yet' : address;
  String get displayPlanName =>
      planName.isEmpty ? 'No plan assigned' : planName;
  int get studentsUsed => totalStudents < 0 ? 0 : totalStudents;
  int get seatsUsed => totalSeats < 0 ? 0 : totalSeats;
  bool get hasActivePlan =>
      subscriptionStatus == 'active' || subscriptionStatus == 'trial';
  bool get isVerified => emailVerified || phoneVerified;
  bool get isTrial =>
      planType.toLowerCase() == 'trial' ||
      subscriptionStatus.toLowerCase() == 'trial';

  PlanLimit? get resolvedStudentLimit =>
      activeStudentLimit ??
      (maxActiveStudents > 0 ? PlanLimit.finite(maxActiveStudents) : null);

  PlanLimit? get resolvedSeatLimit =>
      totalSeatLimit ??
      (maxTotalSeats > 0 ? PlanLimit.finite(maxTotalSeats) : null);

  PlanLimit? get resolvedRoomLimit => roomLimit;
  double? get roomUsage {
    final limit = resolvedRoomLimit;

    if (limit == null || limit.unlimited || limit.value <= 0) {
      return null;
    }

    return (roomsUsed / limit.value).clamp(0, 1);
  }

  PlanLimit? get resolvedDeviceLimit => deviceLimit;

  double? get deviceUsage {
    final limit = resolvedDeviceLimit;

    if (limit == null || limit.unlimited || limit.value <= 0) {
      return null;
    }

    return (devicesUsed / limit.value).clamp(0, 1);
  }

  PlanLimit? get resolvedExpenseLimit => expenseEntryLimit;

  int expensesUsedFor(DateTime? trustedNowUtc) {
    final used = expenseEntriesUsed < 0 ? 0 : expenseEntriesUsed;

    final periodEnd = expenseUsagePeriodEnd;

    if (periodEnd != null && trustedNowUtc != null) {
      final now = trustedNowUtc.toUtc();
      final end = periodEnd.toUtc();

      if (!now.isBefore(end)) {
        return 0;
      }
    }

    return used;
  }

  double? expenseUsageFor(DateTime? trustedNowUtc) {
    final limit = resolvedExpenseLimit;

    if (limit == null || limit.unlimited || limit.value <= 0) {
      return null;
    }

    final used = expensesUsedFor(trustedNowUtc);

    return (used / limit.value).clamp(0, 1);
  }

  Uint8List? get photoBytes {
    if (photoBase64.isEmpty) return null;
    try {
      return base64Decode(photoBase64);
    } catch (_) {
      return null;
    }
  }

  double? get studentUsage {
    final limit = resolvedStudentLimit;
    if (limit == null || limit.unlimited || limit.value <= 0) return null;
    return (studentsUsed / limit.value).clamp(0, 1);
  }

  double? get seatUsage {
    final limit = resolvedSeatLimit;
    if (limit == null || limit.unlimited || limit.value <= 0) return null;
    return (seatsUsed / limit.value).clamp(0, 1);
  }
}

class _EntitlementData {
  const _EntitlementData({
    required this.snapshot,
    required this.limits,
    required this.features,
    required this.source,
  });

  final SubscriptionEntitlementSnapshot? snapshot;
  final EntitlementLimits? limits;
  final Map<String, bool> features;
  final String source;
}

_EntitlementData _readEntitlement(
  Map<String, dynamic> subscription,
  Map<String, dynamic> plan,
) {
  final nested = subscription['entitlementSnapshot'];
  if (nested is Map) {
    try {
      final snapshot = SubscriptionEntitlementSnapshot.fromMap(
        Map<String, dynamic>.from(nested),
      );
      return _EntitlementData(
        snapshot: snapshot,
        limits: snapshot.limits,
        features: snapshot.featureFlags,
        source: 'subscription_snapshot',
      );
    } catch (_) {
      return const _EntitlementData(
        snapshot: null,
        limits: null,
        features: {},
        source: 'invalid_subscription_snapshot',
      );
    }
  }

  final subscriptionEntitlement = _readLegacyEntitlement(subscription);
  if (subscriptionEntitlement != null) {
    return subscriptionEntitlement;
  }
  final planEntitlement = _readPlanEntitlement(plan);
  if (planEntitlement != null) return planEntitlement;
  return const _EntitlementData(
    snapshot: null,
    limits: null,
    features: {},
    source: 'unavailable',
  );
}

_EntitlementData? _readLegacyEntitlement(Map<String, dynamic> source) {
  final hasLimits = source['limits'] is Map ||
      const [
        'maxActiveStudents',
        'studentLimit',
        'maxRooms',
        'maxTotalSeats',
        'maxShifts',
        'maxDevices',
        'deviceLimit',
        'maxExpenseEntriesPerMonth',
        'maxFeePaymentsPerMonth',
      ].any(source.containsKey);
  if (!hasLimits) return null;
  try {
    final limits = source['limits'] is Map
        ? EntitlementLimits.fromMap(
            Map<String, dynamic>.from(source['limits'] as Map),
          )
        : EntitlementLimits.fromLegacyMap(source).limits;
    return _EntitlementData(
      snapshot: null,
      limits: limits,
      features: _features(source['features'] ?? source['featureFlags']),
      source: 'subscription_fields',
    );
  } catch (_) {
    return null;
  }
}

_EntitlementData? _readPlanEntitlement(Map<String, dynamic> plan) {
  if (plan.isEmpty) return null;
  try {
    return _EntitlementData(
      snapshot: null,
      limits: EntitlementLimits.fromPlanMap(plan).limits,
      features: _features(plan['features']),
      source: 'referenced_plan',
    );
  } catch (_) {
    return null;
  }
}

Map<String, bool> _features(dynamic value) {
  if (value is! Map) return const {};
  return Map<String, dynamic>.from(value)
      .map((key, flag) => MapEntry(key, flag == true));
}

String _firstText(List<dynamic> values, {String fallback = ''}) {
  for (final value in values) {
    final text = value?.toString().trim() ?? '';
    if (text.isNotEmpty) return text;
  }
  return fallback;
}

String _address(Map<String, dynamic> source) {
  final nested = source['address'];
  final address =
      nested is Map ? Map<String, dynamic>.from(nested) : <String, dynamic>{};
  return [
    address['town'] ?? source['town'] ?? source['village'],
    address['district'] ?? source['district'],
    address['state'] ?? source['state'],
    address['country'] ?? source['country'],
  ]
      .map((value) => value?.toString().trim() ?? '')
      .where((value) => value.isNotEmpty)
      .join(', ');
}

int _int(dynamic value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '') ?? 0;
}

DateTime? _date(dynamic value) {
  if (value is Timestamp) return value.toDate();
  if (value is DateTime) return value;
  return DateTime.tryParse(value?.toString() ?? '');
}

bool _isTrialStatus(dynamic value) {
  final status = value?.toString().trim().toLowerCase() ?? '';
  return status == 'trial' || status == 'trail';
}
