import 'dart:collection';

import 'canonical_usage_models.dart';

class ShadowUsageDataException implements Exception {
  final String code;
  final String message;
  final String? collection;
  final String? documentId;

  const ShadowUsageDataException({
    required this.code,
    required this.message,
    this.collection,
    this.documentId,
  });

  @override
  String toString() => 'ShadowUsageDataException($code): $message';
}

class ShadowUsageCounterVersionConflictException implements Exception {
  final int expectedAccountVersion;
  final int actualAccountVersion;
  final int expectedLibraryVersion;
  final int actualLibraryVersion;

  const ShadowUsageCounterVersionConflictException({
    required this.expectedAccountVersion,
    required this.actualAccountVersion,
    required this.expectedLibraryVersion,
    required this.actualLibraryVersion,
  });

  @override
  String toString() =>
      'Shadow usage counter version changed during reconciliation.';
}

class ScopedUsageDocument {
  final String id;
  final Map<String, dynamic> data;

  ScopedUsageDocument({required this.id, required Map<String, dynamic> data})
      : data = UnmodifiableMapView(Map.of(data));
}

class AuthoritativeUsageInput {
  final String ownerUid;
  final String libraryId;
  final String periodKey;
  final int registeredDevices;
  final int rooms;
  final int activeShifts;
  final int expenseEntriesThisMonth;
  final List<ScopedUsageDocument> students;
  final List<ScopedUsageDocument> seats;
  final List<ScopedUsageDocument> feeTransactions;

  AuthoritativeUsageInput({
    required this.ownerUid,
    required this.libraryId,
    required this.periodKey,
    required this.registeredDevices,
    required this.rooms,
    required this.activeShifts,
    required this.expenseEntriesThisMonth,
    Iterable<ScopedUsageDocument> students = const [],
    Iterable<ScopedUsageDocument> seats = const [],
    Iterable<ScopedUsageDocument> feeTransactions = const [],
  })  : students = List.unmodifiable(students),
        seats = List.unmodifiable(seats),
        feeTransactions = List.unmodifiable(feeTransactions);
}

class ShadowUsageSnapshot {
  final AccountUsage? account;
  final LibraryUsage? library;
  final MonthlyUsage? monthly;

  const ShadowUsageSnapshot({this.account, this.library, this.monthly});
}

class CalculatedShadowUsage {
  final AccountUsage account;
  final LibraryUsage library;
  final MonthlyUsage monthly;

  const CalculatedShadowUsage({
    required this.account,
    required this.library,
    required this.monthly,
  });
}

class UsageFieldChange {
  final String scope;
  final String field;
  final int? previousValue;
  final int calculatedValue;

  const UsageFieldChange({
    required this.scope,
    required this.field,
    required this.previousValue,
    required this.calculatedValue,
  });

  @override
  bool operator ==(Object other) =>
      other is UsageFieldChange &&
      scope == other.scope &&
      field == other.field &&
      previousValue == other.previousValue &&
      calculatedValue == other.calculatedValue;

  @override
  int get hashCode => Object.hash(scope, field, previousValue, calculatedValue);
}

class MigrationTransition {
  final MigrationState previous;
  final MigrationState next;

  const MigrationTransition({required this.previous, required this.next});
}

class ShadowReconciliationError {
  final String code;
  final String message;
  final String? source;
  final String? documentId;

  const ShadowReconciliationError({
    required this.code,
    required this.message,
    this.source,
    this.documentId,
  });
}

class ShadowUsagePublication {
  final String ownerUid;
  final String libraryId;
  final String periodKey;
  final CalculatedShadowUsage calculated;
  final int expectedAccountCounterVersion;
  final int expectedLibraryCounterVersion;

  const ShadowUsagePublication({
    required this.ownerUid,
    required this.libraryId,
    required this.periodKey,
    required this.calculated,
    required this.expectedAccountCounterVersion,
    required this.expectedLibraryCounterVersion,
  });
}

class ShadowUsageReconciliationResult {
  final ShadowUsageSnapshot? previousUsage;
  final CalculatedShadowUsage? calculatedUsage;
  final List<UsageFieldChange> changedFields;
  final bool driftDetected;
  final int previousAccountCounterVersion;
  final int nextAccountCounterVersion;
  final int previousLibraryCounterVersion;
  final int nextLibraryCounterVersion;
  final MigrationTransition? migrationTransition;
  final List<ShadowReconciliationError> errors;
  final bool published;

  ShadowUsageReconciliationResult({
    required this.previousUsage,
    required this.calculatedUsage,
    Iterable<UsageFieldChange> changedFields = const [],
    required this.driftDetected,
    required this.previousAccountCounterVersion,
    required this.nextAccountCounterVersion,
    required this.previousLibraryCounterVersion,
    required this.nextLibraryCounterVersion,
    required this.migrationTransition,
    Iterable<ShadowReconciliationError> errors = const [],
    required this.published,
  })  : changedFields = List.unmodifiable(changedFields),
        errors = List.unmodifiable(errors);

  bool get succeeded => published && errors.isEmpty;
}
