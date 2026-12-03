class CurrentUsageCounters {
  static const int currentSchemaVersion = 1;

  final int schemaVersion;
  final int demoStudents;
  final int rooms;
  final int totalSeats;
  final int allocatedSeats;
  final int availableSeats;
  final int activeShifts;
  final DateTime? updatedAt;
  final DateTime? lastReconciledAt;

  const CurrentUsageCounters({
    this.schemaVersion = currentSchemaVersion,
    this.demoStudents = 0,
    this.rooms = 0,
    this.totalSeats = 0,
    this.allocatedSeats = 0,
    this.availableSeats = 0,
    this.activeShifts = 0,
    this.updatedAt,
    this.lastReconciledAt,
  });

  factory CurrentUsageCounters.fromMap(Map<String, dynamic> map) {
    return CurrentUsageCounters(
      schemaVersion:
          _readInt(map['schemaVersion'], fallback: currentSchemaVersion),
      demoStudents: _readCounter(map['demoStudents']),
      rooms: _readCounter(map['rooms']),
      totalSeats: _readCounter(map['totalSeats']),
      allocatedSeats: _readCounter(map['allocatedSeats']),
      availableSeats: _readCounter(map['availableSeats']),
      activeShifts: _readCounter(map['activeShifts']),
      updatedAt: _readDate(map['updatedAt']),
      lastReconciledAt: _readDate(map['lastReconciledAt']),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'schemaVersion': schemaVersion,
      'demoStudents': demoStudents,
      'rooms': rooms,
      'totalSeats': totalSeats,
      'allocatedSeats': allocatedSeats,
      'availableSeats': availableSeats,
      'activeShifts': activeShifts,
      if (updatedAt != null) 'updatedAt': updatedAt,
      if (lastReconciledAt != null) 'lastReconciledAt': lastReconciledAt,
    };
  }

  CurrentUsageCounters copyWith({
    int? schemaVersion,
    int? demoStudents,
    int? rooms,
    int? totalSeats,
    int? allocatedSeats,
    int? availableSeats,
    int? activeShifts,
    DateTime? updatedAt,
    DateTime? lastReconciledAt,
  }) {
    return CurrentUsageCounters(
      schemaVersion: schemaVersion ?? this.schemaVersion,
      demoStudents: _clampCounter(demoStudents ?? this.demoStudents),
      rooms: _clampCounter(rooms ?? this.rooms),
      totalSeats: _clampCounter(totalSeats ?? this.totalSeats),
      allocatedSeats: _clampCounter(allocatedSeats ?? this.allocatedSeats),
      availableSeats: _clampCounter(availableSeats ?? this.availableSeats),
      activeShifts: _clampCounter(activeShifts ?? this.activeShifts),
      updatedAt: updatedAt ?? this.updatedAt,
      lastReconciledAt: lastReconciledAt ?? this.lastReconciledAt,
    );
  }

  CurrentUsageCounters plus(CurrentUsageCounters other) {
    return copyWith(
      demoStudents: demoStudents + other.demoStudents,
      rooms: rooms + other.rooms,
      totalSeats: totalSeats + other.totalSeats,
      allocatedSeats: allocatedSeats + other.allocatedSeats,
      availableSeats: availableSeats + other.availableSeats,
      activeShifts: activeShifts + other.activeShifts,
    );
  }

  CurrentUsageCounters minus(CurrentUsageCounters other) {
    return copyWith(
      demoStudents: demoStudents - other.demoStudents,
      rooms: rooms - other.rooms,
      totalSeats: totalSeats - other.totalSeats,
      allocatedSeats: allocatedSeats - other.allocatedSeats,
      availableSeats: availableSeats - other.availableSeats,
      activeShifts: activeShifts - other.activeShifts,
    );
  }

  @override
  bool operator ==(Object other) {
    return other is CurrentUsageCounters &&
        other.schemaVersion == schemaVersion &&
        other.demoStudents == demoStudents &&
        other.rooms == rooms &&
        other.totalSeats == totalSeats &&
        other.allocatedSeats == allocatedSeats &&
        other.availableSeats == availableSeats &&
        other.activeShifts == activeShifts &&
        other.updatedAt == updatedAt &&
        other.lastReconciledAt == lastReconciledAt;
  }

  @override
  int get hashCode => Object.hash(
        schemaVersion,
        demoStudents,
        rooms,
        totalSeats,
        allocatedSeats,
        availableSeats,
        activeShifts,
        updatedAt,
        lastReconciledAt,
      );
}

class MonthlyUsageCounters {
  static const int currentSchemaVersion = 1;

  final int schemaVersion;
  final String periodKey;
  final int expenseEntriesThisMonth;
  final int feePaymentsThisMonth;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final DateTime? lastReconciledAt;

  const MonthlyUsageCounters({
    this.schemaVersion = currentSchemaVersion,
    required this.periodKey,
    this.expenseEntriesThisMonth = 0,
    this.feePaymentsThisMonth = 0,
    this.createdAt,
    this.updatedAt,
    this.lastReconciledAt,
  });

  factory MonthlyUsageCounters.empty(String periodKey) {
    return MonthlyUsageCounters(periodKey: periodKey);
  }

  factory MonthlyUsageCounters.fromMap(Map<String, dynamic> map) {
    return MonthlyUsageCounters(
      schemaVersion:
          _readInt(map['schemaVersion'], fallback: currentSchemaVersion),
      periodKey: (map['periodKey'] ?? '').toString(),
      expenseEntriesThisMonth: _readCounter(map['expenseEntriesThisMonth']),
      feePaymentsThisMonth: _readCounter(map['feePaymentsThisMonth']),
      createdAt: _readDate(map['createdAt']),
      updatedAt: _readDate(map['updatedAt']),
      lastReconciledAt: _readDate(map['lastReconciledAt']),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'schemaVersion': schemaVersion,
      'periodKey': periodKey,
      'expenseEntriesThisMonth': expenseEntriesThisMonth,
      'feePaymentsThisMonth': feePaymentsThisMonth,
      if (createdAt != null) 'createdAt': createdAt,
      if (updatedAt != null) 'updatedAt': updatedAt,
      if (lastReconciledAt != null) 'lastReconciledAt': lastReconciledAt,
    };
  }

  MonthlyUsageCounters copyWith({
    int? schemaVersion,
    String? periodKey,
    int? expenseEntriesThisMonth,
    int? feePaymentsThisMonth,
    DateTime? createdAt,
    DateTime? updatedAt,
    DateTime? lastReconciledAt,
  }) {
    return MonthlyUsageCounters(
      schemaVersion: schemaVersion ?? this.schemaVersion,
      periodKey: periodKey ?? this.periodKey,
      expenseEntriesThisMonth: _clampCounter(
          expenseEntriesThisMonth ?? this.expenseEntriesThisMonth),
      feePaymentsThisMonth:
          _clampCounter(feePaymentsThisMonth ?? this.feePaymentsThisMonth),
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      lastReconciledAt: lastReconciledAt ?? this.lastReconciledAt,
    );
  }

  MonthlyUsageCounters plus(MonthlyUsageCounters other) {
    return copyWith(
      expenseEntriesThisMonth:
          expenseEntriesThisMonth + other.expenseEntriesThisMonth,
      feePaymentsThisMonth: feePaymentsThisMonth + other.feePaymentsThisMonth,
    );
  }

  @override
  bool operator ==(Object other) {
    return other is MonthlyUsageCounters &&
        other.schemaVersion == schemaVersion &&
        other.periodKey == periodKey &&
        other.expenseEntriesThisMonth == expenseEntriesThisMonth &&
        other.feePaymentsThisMonth == feePaymentsThisMonth &&
        other.createdAt == createdAt &&
        other.updatedAt == updatedAt &&
        other.lastReconciledAt == lastReconciledAt;
  }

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

int _readCounter(dynamic value) => _clampCounter(_readInt(value));

int _readInt(dynamic value, {int fallback = 0}) {
  if (value is int) return value;
  if (value is num) return value.round();
  return int.tryParse((value ?? '').toString()) ?? fallback;
}

int _clampCounter(int value) => value < 0 ? 0 : value;

DateTime? _readDate(dynamic value) {
  if (value == null) return null;
  if (value is DateTime) return value;
  final dynamic maybeTimestamp = value;
  try {
    final dynamic date = maybeTimestamp.toDate();
    if (date is DateTime) return date;
  } catch (_) {
    // Not a Firestore Timestamp-like value.
  }
  if (value is int) return DateTime.fromMillisecondsSinceEpoch(value);
  if (value is String) return DateTime.tryParse(value);
  return null;
}
