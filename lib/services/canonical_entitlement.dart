import 'dart:collection';

abstract final class CanonicalEntitlementSchema {
  static const int currentVersion = 3;
  static const Set<int> supportedLegacyVersions = {1, 2};
}

class EntitlementException implements Exception {
  const EntitlementException(this.message);

  final String message;

  @override
  String toString() => message;
}

class MalformedPlanLimitException extends EntitlementException {
  const MalformedPlanLimitException(super.message);
}

class ConflictingEntitlementFieldsException extends EntitlementException {
  const ConflictingEntitlementFieldsException(super.message);
}

class EntitlementSchemaUnsupportedException extends EntitlementException {
  const EntitlementSchemaUnsupportedException(super.message);
}

class SubscriptionEntitlementUnavailableException extends EntitlementException {
  const SubscriptionEntitlementUnavailableException(super.message);
}

class UnknownPlanStructureException extends EntitlementException {
  const UnknownPlanStructureException(super.message);
}

class PlanLimit {
  const PlanLimit._({required this.unlimited, required this.value});

  factory PlanLimit({required bool unlimited, required int value}) {
    if (value < 0) {
      throw const MalformedPlanLimitException(
        'Plan limit value cannot be negative.',
      );
    }
    if (!unlimited && value == 0) {
      throw const MalformedPlanLimitException(
        'A finite plan limit must be greater than zero.',
      );
    }
    return PlanLimit._(unlimited: unlimited, value: unlimited ? 0 : value);
  }

  factory PlanLimit.unlimited() => const PlanLimit._(unlimited: true, value: 0);

  factory PlanLimit.finite(int value) =>
      PlanLimit(unlimited: false, value: value);

  factory PlanLimit.fromMap(Map<String, dynamic> map,
      {String field = 'limit'}) {
    if (map['unlimited'] is! bool || !map.containsKey('value')) {
      throw MalformedPlanLimitException(
        '$field must contain a boolean unlimited flag and integer value.',
      );
    }
    return PlanLimit(
      unlimited: map['unlimited'] as bool,
      value: _strictInt(map['value'], field),
    );
  }

  final bool unlimited;
  final int value;

  Map<String, dynamic> toMap() => {'unlimited': unlimited, 'value': value};

  bool allows(int current, int delta) {
    if (current < 0) {
      throw const MalformedPlanLimitException(
        'Current usage cannot be negative.',
      );
    }
    final projected = current + delta;
    if (projected < 0) return false;
    return unlimited || projected <= value;
  }

  int? remaining(int current) {
    if (current < 0) {
      throw const MalformedPlanLimitException(
        'Current usage cannot be negative.',
      );
    }
    if (unlimited) return null;
    final result = value - current;
    return result < 0 ? 0 : result;
  }

  PlanLimit copyWith({bool? unlimited, int? value}) => PlanLimit(
        unlimited: unlimited ?? this.unlimited,
        value: value ?? this.value,
      );

  int get legacyValue => unlimited ? 0 : value;

  @override
  bool operator ==(Object other) =>
      other is PlanLimit &&
      other.unlimited == unlimited &&
      other.value == value;

  @override
  int get hashCode => Object.hash(unlimited, value);
}

class EntitlementLimits {
  const EntitlementLimits({
    required this.activeStudents,
    required this.rooms,
    required this.totalSeats,
    required this.shifts,
    required this.devices,
    required this.expenseEntriesPerMonth,
    required this.feePaymentsPerMonth,
    required this.maxSeatsPerRoom,
    required this.maxSeatCreatePerOperation,
  });

  factory EntitlementLimits.fromMap(Map<String, dynamic> map) {
    PlanLimit read(String key) {
      final value = map[key];
      if (value is! Map) {
        throw SubscriptionEntitlementUnavailableException(
          'Canonical entitlement is missing required limit $key.',
        );
      }
      return PlanLimit.fromMap(Map<String, dynamic>.from(value), field: key);
    }

    return EntitlementLimits(
      activeStudents: read('activeStudents'),
      rooms: read('rooms'),
      totalSeats: read('totalSeats'),
      shifts: read('shifts'),
      devices: read('devices'),
      expenseEntriesPerMonth: read('expenseEntriesPerMonth'),
      feePaymentsPerMonth: read('feePaymentsPerMonth'),
      maxSeatsPerRoom: read('maxSeatsPerRoom'),
      maxSeatCreatePerOperation: read('maxSeatCreatePerOperation'),
    );
  }

  static LegacyEntitlementLimits fromLegacyMap(Map<String, dynamic> map) {
    final normalized = <String>{};

    PlanLimit legacy(
      String primary, {
      String? fallback,
      int? missingFiniteDefault,
    }) {
      final hasPrimary = map.containsKey(primary);
      final hasFallback = fallback != null && map.containsKey(fallback);
      if (hasPrimary && hasFallback) {
        final primaryValue = _legacyInt(map[primary], primary);
        final fallbackValue = _legacyInt(map[fallback], fallback);
        if (primaryValue != fallbackValue) {
          throw ConflictingEntitlementFieldsException(
            'Conflicting entitlement fields: $primary and $fallback.',
          );
        }
      }
      if (!hasPrimary && !hasFallback) {
        normalized.add('$primary:missing');
        return missingFiniteDefault == null
            ? PlanLimit.unlimited()
            : PlanLimit.finite(missingFiniteDefault);
      }
      final source = hasPrimary ? primary : fallback!;
      final value = _legacyInt(map[source], source);
      if (source != primary) normalized.add('$source->$primary');
      if (value <= 0) {
        normalized.add('$source:nonPositive->unlimited');
        return PlanLimit.unlimited();
      }
      return PlanLimit.finite(value);
    }

    return LegacyEntitlementLimits(
      limits: EntitlementLimits(
        activeStudents: legacy('maxActiveStudents', fallback: 'studentLimit'),
        rooms: legacy('maxRooms'),
        totalSeats: legacy('maxTotalSeats'),
        shifts: legacy('maxShifts'),
        devices: legacy('maxDevices', fallback: 'deviceLimit'),
        expenseEntriesPerMonth: legacy('maxExpenseEntriesPerMonth'),
        feePaymentsPerMonth: legacy('maxFeePaymentsPerMonth'),
        maxSeatsPerRoom: legacy('maxSeatsPerRoom', missingFiniteDefault: 200),
        maxSeatCreatePerOperation:
            legacy('maxSeatCreatePerOperation', missingFiniteDefault: 200),
      ),
      normalizedFields: Set.unmodifiable(normalized),
    );
  }

  static LegacyEntitlementLimits fromPlanMap(Map<String, dynamic> map) {
    final rawCanonical = map['limits'];
    if (rawCanonical is! Map) return fromLegacyMap(map);
    final canonical = EntitlementLimits.fromMap(
      Map<String, dynamic>.from(rawCanonical),
    );

    void validate(PlanLimit limit, List<String> legacyKeys) {
      for (final key in legacyKeys.where(map.containsKey)) {
        final raw = _legacyInt(map[key], key);
        if (raw < 0) {
          throw MalformedPlanLimitException('$key cannot be negative.');
        }
        final legacy = raw == 0 ? PlanLimit.unlimited() : PlanLimit.finite(raw);
        if (legacy != limit) {
          throw ConflictingEntitlementFieldsException(
            'Canonical limit conflicts with legacy field $key.',
          );
        }
      }
    }

    validate(canonical.activeStudents, ['maxActiveStudents', 'studentLimit']);
    validate(canonical.rooms, ['maxRooms']);
    validate(canonical.totalSeats, ['maxTotalSeats']);
    validate(canonical.shifts, ['maxShifts']);
    validate(canonical.devices, ['maxDevices', 'deviceLimit']);
    validate(
      canonical.expenseEntriesPerMonth,
      ['maxExpenseEntriesPerMonth'],
    );
    validate(canonical.feePaymentsPerMonth, ['maxFeePaymentsPerMonth']);
    validate(canonical.maxSeatsPerRoom, ['maxSeatsPerRoom']);
    validate(
      canonical.maxSeatCreatePerOperation,
      ['maxSeatCreatePerOperation'],
    );
    return LegacyEntitlementLimits(
      limits: canonical,
      normalizedFields: const <String>{},
    );
  }

  final PlanLimit activeStudents;
  final PlanLimit rooms;
  final PlanLimit totalSeats;
  final PlanLimit shifts;
  final PlanLimit devices;
  final PlanLimit expenseEntriesPerMonth;
  final PlanLimit feePaymentsPerMonth;
  final PlanLimit maxSeatsPerRoom;
  final PlanLimit maxSeatCreatePerOperation;

  Map<String, dynamic> toMap() => {
        'activeStudents': activeStudents.toMap(),
        'rooms': rooms.toMap(),
        'totalSeats': totalSeats.toMap(),
        'shifts': shifts.toMap(),
        'devices': devices.toMap(),
        'expenseEntriesPerMonth': expenseEntriesPerMonth.toMap(),
        'feePaymentsPerMonth': feePaymentsPerMonth.toMap(),
        'maxSeatsPerRoom': maxSeatsPerRoom.toMap(),
        'maxSeatCreatePerOperation': maxSeatCreatePerOperation.toMap(),
      };

  @override
  bool operator ==(Object other) =>
      other is EntitlementLimits &&
      other.activeStudents == activeStudents &&
      other.rooms == rooms &&
      other.totalSeats == totalSeats &&
      other.shifts == shifts &&
      other.devices == devices &&
      other.expenseEntriesPerMonth == expenseEntriesPerMonth &&
      other.feePaymentsPerMonth == feePaymentsPerMonth &&
      other.maxSeatsPerRoom == maxSeatsPerRoom &&
      other.maxSeatCreatePerOperation == maxSeatCreatePerOperation;

  @override
  int get hashCode => Object.hash(
        activeStudents,
        rooms,
        totalSeats,
        shifts,
        devices,
        expenseEntriesPerMonth,
        feePaymentsPerMonth,
        maxSeatsPerRoom,
        maxSeatCreatePerOperation,
      );
}

class LegacyEntitlementLimits {
  const LegacyEntitlementLimits({
    required this.limits,
    required this.normalizedFields,
  });

  final EntitlementLimits limits;
  final Set<String> normalizedFields;
}

enum EntitlementFeature {
  whatsapp('whatsapp'),
  reports('reports'),
  attendance('attendance'),
  exportPdf('exportPdf'),
  exportExcel('exportExcel'),
  backup('backup'),
  wallet('wallet'),
  advancedAnalytics('advancedAnalytics'),
  receiptSharing('receiptSharing'),
  multiDevice('multiDevice'),
  studentApp('studentApp');

  const EntitlementFeature(this.key);
  final String key;
}

class CanonicalFeatureSet {
  CanonicalFeatureSet._(Map<EntitlementFeature, bool> values)
      : _values = Map.unmodifiable(values);

  factory CanonicalFeatureSet.disabled() => CanonicalFeatureSet._({
        for (final feature in EntitlementFeature.values) feature: false,
      });

  factory CanonicalFeatureSet.fromMap(Map<String, dynamic> map) {
    final values = <EntitlementFeature, bool>{};
    for (final feature in EntitlementFeature.values) {
      final aliases = _featureAliases[feature] ?? const <String>[];
      final present = <String>[
        if (map.containsKey(feature.key)) feature.key,
        ...aliases.where(map.containsKey),
      ];
      final canonicalValue = _safeFeatureValue(map[feature.key]);
      if (map.containsKey(feature.key)) {
        for (final alias in present.skip(1)) {
          final aliasValue = _safeFeatureValue(map[alias]);
          if (aliasValue != canonicalValue) {
            throw ConflictingEntitlementFieldsException(
              'Conflicting feature fields: ${feature.key} and $alias.',
            );
          }
        }
        values[feature] = canonicalValue;
      } else {
        final enabledValues =
            present.map((key) => _safeFeatureValue(map[key])).toSet();
        if (enabledValues.length > 1) {
          throw ConflictingEntitlementFieldsException(
            'Conflicting legacy aliases for ${feature.key}.',
          );
        }
        values[feature] = enabledValues.isEmpty ? false : enabledValues.first;
      }
    }
    return CanonicalFeatureSet._(values);
  }

  final Map<EntitlementFeature, bool> _values;

  bool isEnabled(EntitlementFeature feature) => _values[feature] == true;

  bool isEnabledKey(String key) {
    for (final feature in EntitlementFeature.values) {
      if (feature.key == key) return isEnabled(feature);
    }
    return false;
  }

  Map<String, bool> toMap() => LinkedHashMap.of({
        for (final feature in EntitlementFeature.values)
          feature.key: isEnabled(feature),
      });

  @override
  bool operator ==(Object other) =>
      other is CanonicalFeatureSet && _mapEquals(toMap(), other.toMap());

  @override
  int get hashCode => Object.hashAll(toMap().values);
}

const Map<EntitlementFeature, List<String>> _featureAliases = {
  EntitlementFeature.whatsapp: [
    'whatsappReminder',
    'whatsappReminders',
    'canUseWhatsappReminder',
  ],
  EntitlementFeature.reports: ['reportsAnalytics', 'canUseReports'],
  EntitlementFeature.attendance: ['attendanceManagement'],
  EntitlementFeature.exportPdf: ['pdfExport', 'canExportPdf'],
  EntitlementFeature.exportExcel: ['excelExport'],
  EntitlementFeature.advancedAnalytics: ['analytics'],
  EntitlementFeature.studentApp: [
    'sunehaStudentApp',
    'studentAppListing',
    'studentDirectory',
  ],
};

bool _safeFeatureValue(dynamic value) => value is bool && value;

int _strictInt(dynamic value, String field) {
  if (value is int) return value;
  if (value is num && value.isFinite && value == value.roundToDouble()) {
    return value.toInt();
  }
  throw MalformedPlanLimitException('$field must be an integer.');
}

int _legacyInt(dynamic value, String field) {
  if (value == null) return 0;
  if (value is num && value.isFinite && value == value.roundToDouble()) {
    return value.toInt();
  }
  final parsed = int.tryParse(value.toString().trim());
  if (parsed != null) return parsed;
  throw MalformedPlanLimitException('Legacy field $field is malformed.');
}

bool _mapEquals(Map<dynamic, dynamic> a, Map<dynamic, dynamic> b) {
  if (a.length != b.length) return false;
  for (final entry in a.entries) {
    if (!b.containsKey(entry.key) || b[entry.key] != entry.value) return false;
  }
  return true;
}
