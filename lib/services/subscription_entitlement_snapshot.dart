import 'package:cloud_firestore/cloud_firestore.dart';

import 'canonical_entitlement.dart';

class SubscriptionEntitlementSnapshot {
  static const int currentSchemaVersion =
      CanonicalEntitlementSchema.currentVersion;
  static const Set<int> supportedLegacySchemaVersions =
      CanonicalEntitlementSchema.supportedLegacyVersions;

  const SubscriptionEntitlementSnapshot.canonical({
    required this.planId,
    required this.planName,
    required this.planType,
    required this.schemaVersion,
    required this.sourceSchemaVersion,
    required this.planVersion,
    required this.status,
    required this.billingCycle,
    required this.startDate,
    required this.endDate,
    required this.trialDays,
    required this.limits,
    required this.features,
    required this.legacyNormalizedFields,
    required this.fairUse,
    required this.createdAt,
    required this.updatedAt,
  });

  factory SubscriptionEntitlementSnapshot({
    required String planId,
    required String planName,
    required int schemaVersion,
    required int planVersion,
    required String status,
    required String billingCycle,
    required DateTime? startDate,
    required DateTime? endDate,
    required int trialDays,
    required int maxActiveStudents,
    required int maxRooms,
    required int maxTotalSeats,
    required int maxDevices,
    required int maxShifts,
    required int maxExpenseEntriesPerMonth,
    required int maxFeePaymentsPerMonth,
    required int maxSeatsPerRoom,
    required int maxSeatCreatePerOperation,
    required Map<String, bool> featureFlags,
    required Map<String, dynamic> fairUse,
    required DateTime? createdAt,
    required DateTime? updatedAt,
  }) {
    return _fromLegacyMap({
      'planId': planId,
      'planName': planName,
      'schemaVersion': schemaVersion,
      'planVersion': planVersion,
      'status': status,
      'billingCycle': billingCycle,
      'startDate': startDate,
      'endDate': endDate,
      'trialDays': trialDays,
      'maxActiveStudents': maxActiveStudents,
      'maxRooms': maxRooms,
      'maxTotalSeats': maxTotalSeats,
      'maxDevices': maxDevices,
      'maxShifts': maxShifts,
      'maxExpenseEntriesPerMonth': maxExpenseEntriesPerMonth,
      'maxFeePaymentsPerMonth': maxFeePaymentsPerMonth,
      'maxSeatsPerRoom': maxSeatsPerRoom,
      'maxSeatCreatePerOperation': maxSeatCreatePerOperation,
      'features': featureFlags,
      'fairUse': fairUse,
      'createdAt': createdAt,
      'updatedAt': updatedAt,
    });
  }

  final String planId;
  final String planName;
  final String planType;
  final int schemaVersion;
  final int sourceSchemaVersion;
  final int planVersion;
  final String status;
  final String billingCycle;
  final DateTime? startDate;
  final DateTime? endDate;
  final int trialDays;
  final EntitlementLimits limits;
  final CanonicalFeatureSet features;
  final Set<String> legacyNormalizedFields;
  final Map<String, dynamic> fairUse;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  int get maxActiveStudents => limits.activeStudents.legacyValue;
  int get maxRooms => limits.rooms.legacyValue;
  int get maxTotalSeats => limits.totalSeats.legacyValue;
  int get maxDevices => limits.devices.legacyValue;
  int get maxShifts => limits.shifts.legacyValue;
  int get maxExpenseEntriesPerMonth =>
      limits.expenseEntriesPerMonth.legacyValue;
  int get maxFeePaymentsPerMonth => limits.feePaymentsPerMonth.legacyValue;
  int get maxSeatsPerRoom => limits.maxSeatsPerRoom.legacyValue;
  int get maxSeatCreatePerOperation =>
      limits.maxSeatCreatePerOperation.legacyValue;
  Map<String, bool> get featureFlags => features.toMap();
  bool get wasLegacyNormalized => legacyNormalizedFields.isNotEmpty;

  factory SubscriptionEntitlementSnapshot.fromMap(Map<String, dynamic> map) {
    final sourceVersion = _schemaVersion(map['schemaVersion']);
    if (sourceVersion > currentSchemaVersion) {
      throw EntitlementSchemaUnsupportedException(
        'Entitlement schema $sourceVersion is newer than supported schema '
        '$currentSchemaVersion.',
      );
    }
    if (sourceVersion == currentSchemaVersion) return _fromCanonicalMap(map);
    if (!supportedLegacySchemaVersions.contains(sourceVersion)) {
      throw EntitlementSchemaUnsupportedException(
        'Entitlement schema $sourceVersion is unsupported.',
      );
    }
    // Google Play snapshots can use schema v2 with canonical nested limits.
    // Presence, not validity, selects this path so malformed limits fail closed.
    if (map.containsKey('limits')) return _fromCanonicalMap(map);
    return _fromLegacyMap(map);
  }

  factory SubscriptionEntitlementSnapshot.fromSubscriptionMap(
    Map<String, dynamic> map,
  ) {
    final nested = map['entitlementSnapshot'];
    if (nested is Map) {
      return SubscriptionEntitlementSnapshot.fromMap(
        Map<String, dynamic>.from(nested),
      );
    }
    if (nested != null) {
      throw const SubscriptionEntitlementUnavailableException(
        'Entitlement snapshot must be a map.',
      );
    }
    return SubscriptionEntitlementSnapshot.fromMap(map);
  }

  static SubscriptionEntitlementSnapshot _fromCanonicalMap(
    Map<String, dynamic> map,
  ) {
    final planId = _requiredText(map, 'planId');
    final planName = _requiredText(map, 'planName');
    final planType = _requiredText(map, 'planType');
    final status = _requiredText(map, 'status');
    final billingCycle = _requiredText(map, 'billingCycle');
    final planVersion = _positivePlanVersion(map['planVersion']);
    final limitsMap = map['limits'];
    final featuresMap = map['features'];
    if (limitsMap is! Map || featuresMap is! Map) {
      throw const SubscriptionEntitlementUnavailableException(
        'Canonical entitlement limits and features are required.',
      );
    }
    final startDate = _requiredDate(map, 'startDate');
    final endDate = _requiredDate(map, 'endDate');
    return SubscriptionEntitlementSnapshot.canonical(
      planId: planId,
      planName: planName,
      planType: planType,
      schemaVersion: currentSchemaVersion,
      sourceSchemaVersion: _schemaVersion(map['schemaVersion']),
      planVersion: planVersion,
      status: status,
      billingCycle: billingCycle,
      startDate: startDate,
      endDate: endDate,
      trialDays: _nonNegativeInt(map['trialDays'], 'trialDays'),
      limits: EntitlementLimits.fromMap(Map<String, dynamic>.from(limitsMap)),
      features:
          CanonicalFeatureSet.fromMap(Map<String, dynamic>.from(featuresMap)),
      legacyNormalizedFields: const <String>{},
      fairUse: Map<String, dynamic>.from(map['fairUse'] ?? {}),
      createdAt: _toDate(map['createdAt']),
      updatedAt: _toDate(map['updatedAt']),
    );
  }

  static SubscriptionEntitlementSnapshot _fromLegacyMap(
    Map<String, dynamic> map,
  ) {
    final sourceVersion = _schemaVersion(map['schemaVersion']);
    if (!supportedLegacySchemaVersions.contains(sourceVersion)) {
      throw EntitlementSchemaUnsupportedException(
        'Legacy entitlement schema $sourceVersion is unsupported.',
      );
    }
    final planId = _requiredText(map, 'planId');
    // Metadata alone is not a legacy entitlement: absent canonical limits
    // must not manufacture an all-unlimited paid snapshot.
    if (!const [
      'maxActiveStudents',
      'studentLimit',
      'maxRooms',
      'maxTotalSeats',
      'maxShifts',
      'maxDevices',
      'deviceLimit',
      'maxExpenseEntriesPerMonth',
      'maxFeePaymentsPerMonth',
      'maxSeatsPerRoom',
      'maxSeatCreatePerOperation',
    ].any(map.containsKey)) {
      throw const SubscriptionEntitlementUnavailableException(
        'Legacy entitlement limits are required.',
      );
    }
    final adapted = EntitlementLimits.fromLegacyMap(map);
    final rawFeatures = map['featureFlags'] ?? map['features'] ?? const {};
    if (rawFeatures is! Map) {
      throw const UnknownPlanStructureException(
        'Legacy entitlement features must be a map.',
      );
    }
    return SubscriptionEntitlementSnapshot.canonical(
      planId: planId,
      planName: _text(map['planName'] ?? map['name'], fallback: planId),
      planType: _text(
        map['planType'],
        fallback: _text(map['status']) == 'trial' ? 'trial' : 'paid',
      ),
      schemaVersion: currentSchemaVersion,
      sourceSchemaVersion: sourceVersion,
      planVersion: _legacyPositiveInt(map['planVersion'], fallback: 1),
      status: _text(map['status'], fallback: 'none'),
      billingCycle: _text(map['billingCycle'] ?? map['duration']),
      startDate: _toDate(map['startDate']),
      endDate: _toDate(map['endDate'] ?? map['expiryDate']),
      trialDays: _legacyNonNegativeInt(map['trialDays']),
      limits: adapted.limits,
      features: CanonicalFeatureSet.fromMap(
        Map<String, dynamic>.from(rawFeatures),
      ),
      legacyNormalizedFields: adapted.normalizedFields,
      fairUse: Map<String, dynamic>.from(map['fairUse'] ?? {}),
      createdAt: _toDate(map['createdAt']),
      updatedAt: _toDate(map['updatedAt']),
    );
  }

  Map<String, dynamic> toMap() => {
        'planId': planId.trim(),
        'planName': planName.trim(),
        'planType': planType.trim(),
        'schemaVersion': currentSchemaVersion,
        'planVersion': planVersion,
        'status': status.trim(),
        'billingCycle': billingCycle.trim(),
        'startDate': startDate == null ? null : Timestamp.fromDate(startDate!),
        'endDate': endDate == null ? null : Timestamp.fromDate(endDate!),
        'trialDays': trialDays,
        'limits': limits.toMap(),
        'features': features.toMap(),
        if (legacyNormalizedFields.isNotEmpty)
          'legacyNormalization': {
            'applied': true,
            'sourceSchemaVersion': sourceSchemaVersion,
            'fields': legacyNormalizedFields.toList()..sort(),
          },
        'fairUse': fairUse,
        'createdAt': createdAt == null ? null : Timestamp.fromDate(createdAt!),
        'updatedAt': updatedAt == null ? null : Timestamp.fromDate(updatedAt!),
      };

  @override
  bool operator ==(Object other) =>
      other is SubscriptionEntitlementSnapshot &&
      other.planId == planId &&
      other.planName == planName &&
      other.planType == planType &&
      other.schemaVersion == schemaVersion &&
      other.planVersion == planVersion &&
      other.status == status &&
      other.billingCycle == billingCycle &&
      other.startDate == startDate &&
      other.endDate == endDate &&
      other.trialDays == trialDays &&
      other.limits == limits &&
      other.features == features &&
      _mapEquals(other.fairUse, fairUse) &&
      other.createdAt == createdAt &&
      other.updatedAt == updatedAt;

  @override
  int get hashCode => Object.hashAll([
        planId,
        planName,
        planType,
        schemaVersion,
        planVersion,
        status,
        billingCycle,
        startDate,
        endDate,
        trialDays,
        limits,
        features,
        Object.hashAll(fairUse.entries),
        createdAt,
        updatedAt,
      ]);
}

class SubscriptionEntitlementSnapshotMapper {
  const SubscriptionEntitlementSnapshotMapper._();

  static Map<String, dynamic> forWrite({
    required String planId,
    required Map<String, dynamic> planData,
    required String status,
    required String billingCycle,
    required DateTime startDate,
    required DateTime endDate,
    Object? createdAt,
    Object? updatedAt,
  }) {
    if (planId.trim().isEmpty) {
      throw const SubscriptionEntitlementUnavailableException(
        'Plan ID is required for an entitlement snapshot.',
      );
    }
    final adapted = EntitlementLimits.fromPlanMap(planData);
    final rawFeatures = planData['features'] ?? const {};
    if (rawFeatures is! Map) {
      throw const UnknownPlanStructureException(
        'Plan features must be a map.',
      );
    }
    final snapshot = SubscriptionEntitlementSnapshot.canonical(
      planId: planId.trim(),
      planName: _text(planData['name'], fallback: planId),
      planType: _text(planData['planType'], fallback: 'paid'),
      schemaVersion: SubscriptionEntitlementSnapshot.currentSchemaVersion,
      sourceSchemaVersion: _schemaVersion(planData['schemaVersion']),
      planVersion: _legacyPositiveInt(planData['planVersion'], fallback: 1),
      status: status.trim(),
      billingCycle: billingCycle.trim(),
      startDate: startDate,
      endDate: endDate,
      trialDays: _legacyNonNegativeInt(planData['trialDays']),
      limits: adapted.limits,
      features: CanonicalFeatureSet.fromMap(
        Map<String, dynamic>.from(rawFeatures),
      ),
      legacyNormalizedFields: adapted.normalizedFields,
      fairUse: Map<String, dynamic>.from(planData['fairUse'] ?? {}),
      createdAt: null,
      updatedAt: null,
    );
    return {
      ...snapshot.toMap(),
      'createdAt': createdAt ?? FieldValue.serverTimestamp(),
      'updatedAt': updatedAt ?? FieldValue.serverTimestamp(),
    };
  }
}

String _requiredText(Map<String, dynamic> map, String key) {
  final value = _text(map[key]);
  if (value.isEmpty) {
    throw SubscriptionEntitlementUnavailableException(
      'Canonical entitlement is missing required field $key.',
    );
  }
  return value;
}

DateTime _requiredDate(Map<String, dynamic> map, String key) {
  final value = _toDate(map[key]);
  if (value == null) {
    throw SubscriptionEntitlementUnavailableException(
      'Canonical entitlement is missing required date $key.',
    );
  }
  return value;
}

int _schemaVersion(dynamic value) {
  if (value == null) return 1;
  if (value is int && value > 0) return value;
  if (value is num && value == value.roundToDouble() && value > 0) {
    return value.toInt();
  }
  throw const EntitlementSchemaUnsupportedException(
    'Entitlement schema version is malformed.',
  );
}

int _positivePlanVersion(dynamic value) {
  if (value is int && value > 0) return value;
  if (value is num && value == value.roundToDouble() && value > 0) {
    return value.toInt();
  }
  throw const SubscriptionEntitlementUnavailableException(
    'Canonical planVersion must be a positive integer.',
  );
}

int _nonNegativeInt(dynamic value, String field) {
  if (value is int && value >= 0) return value;
  if (value is num && value == value.roundToDouble() && value >= 0) {
    return value.toInt();
  }
  throw SubscriptionEntitlementUnavailableException(
    'Canonical $field must be a non-negative integer.',
  );
}

int _legacyPositiveInt(dynamic value, {required int fallback}) {
  if (value == null) return fallback;
  final parsed = value is num
      ? (value == value.roundToDouble() ? value.toInt() : -1)
      : int.tryParse(value.toString().trim()) ?? -1;
  if (parsed <= 0) {
    throw const SubscriptionEntitlementUnavailableException(
      'Legacy planVersion must be a positive integer.',
    );
  }
  return parsed;
}

int _legacyNonNegativeInt(dynamic value) {
  if (value == null) return 0;
  final parsed = value is num
      ? (value == value.roundToDouble() ? value.toInt() : -1)
      : int.tryParse(value.toString().trim()) ?? -1;
  if (parsed < 0) {
    throw const SubscriptionEntitlementUnavailableException(
      'Legacy trialDays must be a non-negative integer.',
    );
  }
  return parsed;
}

String _text(dynamic value, {String fallback = ''}) {
  final text = value?.toString().trim() ?? '';
  return text.isEmpty ? fallback : text;
}

DateTime? _toDate(dynamic value) {
  if (value is Timestamp) return value.toDate();
  if (value is DateTime) return value;
  return DateTime.tryParse(value?.toString() ?? '');
}

bool _mapEquals(Map<dynamic, dynamic> a, Map<dynamic, dynamic> b) {
  if (a.length != b.length) return false;
  for (final entry in a.entries) {
    if (!b.containsKey(entry.key) || b[entry.key] != entry.value) return false;
  }
  return true;
}
