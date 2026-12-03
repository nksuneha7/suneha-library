import 'package:cloud_firestore/cloud_firestore.dart';

import 'trusted_usage_clock.dart';

enum MigrationState {
  notStarted,
  shadow,
  verified,
  enforced,
  failed;

  static MigrationState fromValue(
    Object? value, {
    bool allowMissing = false,
  }) {
    if (value == null && allowMissing) return MigrationState.notStarted;
    final text = value?.toString();
    for (final state in MigrationState.values) {
      if (state.name == text) return state;
    }
    throw UsageDocumentValidationException(
      'Unsupported migrationState: $value',
    );
  }
}

class UsageDocumentValidationException implements Exception {
  final String message;

  const UsageDocumentValidationException(this.message);

  @override
  String toString() => 'UsageDocumentValidationException: $message';
}

class UsageDocumentSchemaException extends UsageDocumentValidationException {
  const UsageDocumentSchemaException(super.message);
}

abstract final class UsageDocumentSchema {
  static const int currentVersion = 2;
  static const Set<int> supportedLegacyVersions = {1};
}

class AccountUsage {
  final int schemaVersion;
  final int migrationVersion;
  final MigrationState migrationState;
  final int registeredDevices;
  final int counterVersion;
  final DateTime? updatedAt;
  final DateTime? lastReconciledAt;

  const AccountUsage._({
    required this.schemaVersion,
    required this.migrationVersion,
    required this.migrationState,
    required this.registeredDevices,
    required this.counterVersion,
    required this.updatedAt,
    required this.lastReconciledAt,
  });

  factory AccountUsage({
    int schemaVersion = UsageDocumentSchema.currentVersion,
    int migrationVersion = 0,
    MigrationState migrationState = MigrationState.notStarted,
    int registeredDevices = 0,
    int counterVersion = 0,
    DateTime? updatedAt,
    DateTime? lastReconciledAt,
  }) {
    _validateSchema(schemaVersion);
    _validateNonNegative('migrationVersion', migrationVersion);
    _validateNonNegative('registeredDevices', registeredDevices);
    _validateNonNegative('counterVersion', counterVersion);
    return AccountUsage._(
      schemaVersion: schemaVersion,
      migrationVersion: migrationVersion,
      migrationState: migrationState,
      registeredDevices: registeredDevices,
      counterVersion: counterVersion,
      updatedAt: updatedAt,
      lastReconciledAt: lastReconciledAt,
    );
  }

  factory AccountUsage.fromMap(Map<String, dynamic>? map) {
    if (map == null || map.isEmpty) return AccountUsage();
    final schemaVersion = _readSchemaVersion(map);
    final canonical = schemaVersion == UsageDocumentSchema.currentVersion;
    if (canonical) {
      _requireKeys(map, const {
        'schemaVersion',
        'migrationVersion',
        'migrationState',
        'registeredDevices',
        'counterVersion',
        'updatedAt',
        'lastReconciledAt',
      });
    }
    return AccountUsage(
      schemaVersion: UsageDocumentSchema.currentVersion,
      migrationVersion: _readInt(
        map['migrationVersion'],
        field: 'migrationVersion',
        fallback: 0,
      ),
      migrationState: MigrationState.fromValue(
        map['migrationState'],
        allowMissing: !canonical,
      ),
      registeredDevices: _readInt(
        map['registeredDevices'],
        field: 'registeredDevices',
        fallback: 0,
      ),
      counterVersion: _readInt(
        map['counterVersion'],
        field: 'counterVersion',
        fallback: 0,
      ),
      updatedAt: _readDate(map['updatedAt'], field: 'updatedAt'),
      lastReconciledAt: _readDate(
        map['lastReconciledAt'],
        field: 'lastReconciledAt',
      ),
    );
  }

  Map<String, dynamic> toMap() => {
        'schemaVersion': schemaVersion,
        'migrationVersion': migrationVersion,
        'migrationState': migrationState.name,
        'registeredDevices': registeredDevices,
        'counterVersion': counterVersion,
        'updatedAt': updatedAt,
        'lastReconciledAt': lastReconciledAt,
      };

  AccountUsage copyWith({
    int? schemaVersion,
    int? migrationVersion,
    MigrationState? migrationState,
    int? registeredDevices,
    int? counterVersion,
    Object? updatedAt = _unchanged,
    Object? lastReconciledAt = _unchanged,
  }) {
    return AccountUsage(
      schemaVersion: schemaVersion ?? this.schemaVersion,
      migrationVersion: migrationVersion ?? this.migrationVersion,
      migrationState: migrationState ?? this.migrationState,
      registeredDevices: registeredDevices ?? this.registeredDevices,
      counterVersion: counterVersion ?? this.counterVersion,
      updatedAt: identical(updatedAt, _unchanged)
          ? this.updatedAt
          : updatedAt as DateTime?,
      lastReconciledAt: identical(lastReconciledAt, _unchanged)
          ? this.lastReconciledAt
          : lastReconciledAt as DateTime?,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is AccountUsage &&
      schemaVersion == other.schemaVersion &&
      migrationVersion == other.migrationVersion &&
      migrationState == other.migrationState &&
      registeredDevices == other.registeredDevices &&
      counterVersion == other.counterVersion &&
      updatedAt == other.updatedAt &&
      lastReconciledAt == other.lastReconciledAt;

  @override
  int get hashCode => Object.hash(
        schemaVersion,
        migrationVersion,
        migrationState,
        registeredDevices,
        counterVersion,
        updatedAt,
        lastReconciledAt,
      );
}

class LibraryUsage {
  final int schemaVersion;
  final int migrationVersion;
  final MigrationState migrationState;
  final int activeStudents;
  final int demoStudents;
  final int rooms;
  final int totalSeats;
  final int allocatedSeats;
  final int availableSeats;
  final int activeShifts;
  final int counterVersion;
  final bool driftDetected;
  final DateTime? updatedAt;
  final DateTime? lastReconciledAt;

  const LibraryUsage._({
    required this.schemaVersion,
    required this.migrationVersion,
    required this.migrationState,
    required this.activeStudents,
    required this.demoStudents,
    required this.rooms,
    required this.totalSeats,
    required this.allocatedSeats,
    required this.availableSeats,
    required this.activeShifts,
    required this.counterVersion,
    required this.driftDetected,
    required this.updatedAt,
    required this.lastReconciledAt,
  });

  factory LibraryUsage({
    int schemaVersion = UsageDocumentSchema.currentVersion,
    int migrationVersion = 0,
    MigrationState migrationState = MigrationState.notStarted,
    int activeStudents = 0,
    int demoStudents = 0,
    int rooms = 0,
    int totalSeats = 0,
    int allocatedSeats = 0,
    int availableSeats = 0,
    int activeShifts = 0,
    int counterVersion = 0,
    bool driftDetected = false,
    DateTime? updatedAt,
    DateTime? lastReconciledAt,
  }) {
    _validateSchema(schemaVersion);
    for (final entry in {
      'migrationVersion': migrationVersion,
      'activeStudents': activeStudents,
      'demoStudents': demoStudents,
      'rooms': rooms,
      'totalSeats': totalSeats,
      'allocatedSeats': allocatedSeats,
      'availableSeats': availableSeats,
      'activeShifts': activeShifts,
      'counterVersion': counterVersion,
    }.entries) {
      _validateNonNegative(entry.key, entry.value);
    }
    return LibraryUsage._(
      schemaVersion: schemaVersion,
      migrationVersion: migrationVersion,
      migrationState: migrationState,
      activeStudents: activeStudents,
      demoStudents: demoStudents,
      rooms: rooms,
      totalSeats: totalSeats,
      allocatedSeats: allocatedSeats,
      availableSeats: availableSeats,
      activeShifts: activeShifts,
      counterVersion: counterVersion,
      driftDetected: driftDetected,
      updatedAt: updatedAt,
      lastReconciledAt: lastReconciledAt,
    );
  }

  factory LibraryUsage.fromMap(Map<String, dynamic>? map) {
    if (map == null || map.isEmpty) return LibraryUsage();
    final schemaVersion = _readSchemaVersion(map);
    final canonical = schemaVersion == UsageDocumentSchema.currentVersion;
    if (canonical) {
      _requireKeys(map, const {
        'schemaVersion',
        'migrationVersion',
        'migrationState',
        'activeStudents',
        'demoStudents',
        'rooms',
        'totalSeats',
        'allocatedSeats',
        'availableSeats',
        'activeShifts',
        'counterVersion',
        'driftDetected',
        'updatedAt',
        'lastReconciledAt',
      });
    }
    return LibraryUsage(
      migrationVersion: _legacyInt(map, 'migrationVersion'),
      migrationState: MigrationState.fromValue(
        map['migrationState'],
        allowMissing: !canonical,
      ),
      activeStudents: _legacyInt(map, 'activeStudents'),
      demoStudents: _legacyInt(map, 'demoStudents'),
      rooms: _legacyInt(map, 'rooms'),
      totalSeats: _legacyInt(map, 'totalSeats'),
      allocatedSeats: _legacyInt(map, 'allocatedSeats'),
      availableSeats: _legacyInt(map, 'availableSeats'),
      activeShifts: _legacyInt(map, 'activeShifts'),
      counterVersion: _legacyInt(map, 'counterVersion'),
      driftDetected: _readBool(
        map['driftDetected'],
        field: 'driftDetected',
        fallback: false,
      ),
      updatedAt: _readDate(map['updatedAt'], field: 'updatedAt'),
      lastReconciledAt: _readDate(
        map['lastReconciledAt'],
        field: 'lastReconciledAt',
      ),
    );
  }

  Map<String, dynamic> toMap() => {
        'schemaVersion': schemaVersion,
        'migrationVersion': migrationVersion,
        'migrationState': migrationState.name,
        'activeStudents': activeStudents,
        'demoStudents': demoStudents,
        'rooms': rooms,
        'totalSeats': totalSeats,
        'allocatedSeats': allocatedSeats,
        'availableSeats': availableSeats,
        'activeShifts': activeShifts,
        'counterVersion': counterVersion,
        'driftDetected': driftDetected,
        'updatedAt': updatedAt,
        'lastReconciledAt': lastReconciledAt,
      };

  LibraryUsage copyWith({
    int? schemaVersion,
    int? migrationVersion,
    MigrationState? migrationState,
    int? activeStudents,
    int? demoStudents,
    int? rooms,
    int? totalSeats,
    int? allocatedSeats,
    int? availableSeats,
    int? activeShifts,
    int? counterVersion,
    bool? driftDetected,
    Object? updatedAt = _unchanged,
    Object? lastReconciledAt = _unchanged,
  }) {
    return LibraryUsage(
      schemaVersion: schemaVersion ?? this.schemaVersion,
      migrationVersion: migrationVersion ?? this.migrationVersion,
      migrationState: migrationState ?? this.migrationState,
      activeStudents: activeStudents ?? this.activeStudents,
      demoStudents: demoStudents ?? this.demoStudents,
      rooms: rooms ?? this.rooms,
      totalSeats: totalSeats ?? this.totalSeats,
      allocatedSeats: allocatedSeats ?? this.allocatedSeats,
      availableSeats: availableSeats ?? this.availableSeats,
      activeShifts: activeShifts ?? this.activeShifts,
      counterVersion: counterVersion ?? this.counterVersion,
      driftDetected: driftDetected ?? this.driftDetected,
      updatedAt: identical(updatedAt, _unchanged)
          ? this.updatedAt
          : updatedAt as DateTime?,
      lastReconciledAt: identical(lastReconciledAt, _unchanged)
          ? this.lastReconciledAt
          : lastReconciledAt as DateTime?,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is LibraryUsage &&
      schemaVersion == other.schemaVersion &&
      migrationVersion == other.migrationVersion &&
      migrationState == other.migrationState &&
      activeStudents == other.activeStudents &&
      demoStudents == other.demoStudents &&
      rooms == other.rooms &&
      totalSeats == other.totalSeats &&
      allocatedSeats == other.allocatedSeats &&
      availableSeats == other.availableSeats &&
      activeShifts == other.activeShifts &&
      counterVersion == other.counterVersion &&
      driftDetected == other.driftDetected &&
      updatedAt == other.updatedAt &&
      lastReconciledAt == other.lastReconciledAt;

  @override
  int get hashCode => Object.hashAll([
        schemaVersion,
        migrationVersion,
        migrationState,
        activeStudents,
        demoStudents,
        rooms,
        totalSeats,
        allocatedSeats,
        availableSeats,
        activeShifts,
        counterVersion,
        driftDetected,
        updatedAt,
        lastReconciledAt,
      ]);
}

class MonthlyUsage {
  final int schemaVersion;
  final String periodKey;
  final int expenseEntriesThisMonth;
  final int feePaymentsThisMonth;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final DateTime? lastReconciledAt;

  const MonthlyUsage._({
    required this.schemaVersion,
    required this.periodKey,
    required this.expenseEntriesThisMonth,
    required this.feePaymentsThisMonth,
    required this.createdAt,
    required this.updatedAt,
    required this.lastReconciledAt,
  });

  factory MonthlyUsage({
    int schemaVersion = UsageDocumentSchema.currentVersion,
    required String periodKey,
    int expenseEntriesThisMonth = 0,
    int feePaymentsThisMonth = 0,
    DateTime? createdAt,
    DateTime? updatedAt,
    DateTime? lastReconciledAt,
  }) {
    _validateSchema(schemaVersion);
    if (!UsagePeriodKey.isValid(periodKey)) {
      throw UsageDocumentValidationException(
        'periodKey must be a valid UTC YYYYMM value: $periodKey',
      );
    }
    _validateNonNegative(
      'expenseEntriesThisMonth',
      expenseEntriesThisMonth,
    );
    _validateNonNegative('feePaymentsThisMonth', feePaymentsThisMonth);
    return MonthlyUsage._(
      schemaVersion: schemaVersion,
      periodKey: periodKey,
      expenseEntriesThisMonth: expenseEntriesThisMonth,
      feePaymentsThisMonth: feePaymentsThisMonth,
      createdAt: createdAt,
      updatedAt: updatedAt,
      lastReconciledAt: lastReconciledAt,
    );
  }

  factory MonthlyUsage.fromMap(
    Map<String, dynamic>? map, {
    String? missingDocumentPeriodKey,
  }) {
    if (map == null || map.isEmpty) {
      if (missingDocumentPeriodKey == null) {
        throw const UsageDocumentValidationException(
          'A period key is required when the monthly document is missing.',
        );
      }
      return MonthlyUsage(periodKey: missingDocumentPeriodKey);
    }
    final schemaVersion = _readSchemaVersion(map);
    final canonical = schemaVersion == UsageDocumentSchema.currentVersion;
    if (canonical) {
      _requireKeys(map, const {
        'schemaVersion',
        'periodKey',
        'expenseEntriesThisMonth',
        'feePaymentsThisMonth',
        'createdAt',
        'updatedAt',
        'lastReconciledAt',
      });
    }
    return MonthlyUsage(
      periodKey:
          (map['periodKey'] ?? missingDocumentPeriodKey ?? '').toString(),
      expenseEntriesThisMonth: _legacyInt(
        map,
        'expenseEntriesThisMonth',
      ),
      feePaymentsThisMonth: _legacyInt(map, 'feePaymentsThisMonth'),
      createdAt: _readDate(map['createdAt'], field: 'createdAt'),
      updatedAt: _readDate(map['updatedAt'], field: 'updatedAt'),
      lastReconciledAt: _readDate(
        map['lastReconciledAt'],
        field: 'lastReconciledAt',
      ),
    );
  }

  Map<String, dynamic> toMap() => {
        'schemaVersion': schemaVersion,
        'periodKey': periodKey,
        'expenseEntriesThisMonth': expenseEntriesThisMonth,
        'feePaymentsThisMonth': feePaymentsThisMonth,
        'createdAt': createdAt,
        'updatedAt': updatedAt,
        'lastReconciledAt': lastReconciledAt,
      };

  MonthlyUsage copyWith({
    int? schemaVersion,
    String? periodKey,
    int? expenseEntriesThisMonth,
    int? feePaymentsThisMonth,
    Object? createdAt = _unchanged,
    Object? updatedAt = _unchanged,
    Object? lastReconciledAt = _unchanged,
  }) {
    return MonthlyUsage(
      schemaVersion: schemaVersion ?? this.schemaVersion,
      periodKey: periodKey ?? this.periodKey,
      expenseEntriesThisMonth:
          expenseEntriesThisMonth ?? this.expenseEntriesThisMonth,
      feePaymentsThisMonth: feePaymentsThisMonth ?? this.feePaymentsThisMonth,
      createdAt: identical(createdAt, _unchanged)
          ? this.createdAt
          : createdAt as DateTime?,
      updatedAt: identical(updatedAt, _unchanged)
          ? this.updatedAt
          : updatedAt as DateTime?,
      lastReconciledAt: identical(lastReconciledAt, _unchanged)
          ? this.lastReconciledAt
          : lastReconciledAt as DateTime?,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is MonthlyUsage &&
      schemaVersion == other.schemaVersion &&
      periodKey == other.periodKey &&
      expenseEntriesThisMonth == other.expenseEntriesThisMonth &&
      feePaymentsThisMonth == other.feePaymentsThisMonth &&
      createdAt == other.createdAt &&
      updatedAt == other.updatedAt &&
      lastReconciledAt == other.lastReconciledAt;

  @override
  int get hashCode => Object.hash(
        schemaVersion,
        periodKey,
        expenseEntriesThisMonth,
        feePaymentsThisMonth,
        createdAt,
        updatedAt,
        lastReconciledAt,
      );
}

const Object _unchanged = Object();

int _readSchemaVersion(Map<String, dynamic> map) {
  final raw = map['schemaVersion'];
  if (raw == null) return 1;
  final version = _readInt(raw, field: 'schemaVersion');
  _validateSchema(version);
  return version;
}

void _validateSchema(int version) {
  if (version != UsageDocumentSchema.currentVersion &&
      !UsageDocumentSchema.supportedLegacyVersions.contains(version)) {
    throw UsageDocumentSchemaException(
      'Unsupported usage schema version: $version',
    );
  }
}

int _legacyInt(Map<String, dynamic> map, String field) {
  return _readInt(map[field], field: field, fallback: 0);
}

int _readInt(Object? value, {required String field, int? fallback}) {
  if (value == null && fallback != null) return fallback;
  if (value is int) return value;
  if (value is num && value.isFinite && value == value.roundToDouble()) {
    return value.toInt();
  }
  throw UsageDocumentValidationException('$field must be an integer.');
}

bool _readBool(Object? value, {required String field, bool? fallback}) {
  if (value == null && fallback != null) return fallback;
  if (value is bool) return value;
  throw UsageDocumentValidationException('$field must be a boolean.');
}

DateTime? _readDate(Object? value, {required String field}) {
  if (value == null) return null;
  if (value is Timestamp) return value.toDate().toUtc();
  if (value is DateTime) return value;
  throw UsageDocumentValidationException(
    '$field must be a Firestore Timestamp, DateTime, or null.',
  );
}

void _validateNonNegative(String field, int value) {
  if (value < 0) {
    throw UsageDocumentValidationException('$field cannot be negative.');
  }
}

void _requireKeys(Map<String, dynamic> map, Set<String> requiredKeys) {
  final missing = requiredKeys.where((key) => !map.containsKey(key)).toList();
  if (missing.isNotEmpty) {
    throw UsageDocumentValidationException(
      'Canonical usage document is missing: ${missing.join(', ')}',
    );
  }
}
