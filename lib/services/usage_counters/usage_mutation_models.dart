import 'dart:collection';

abstract final class UsageMutationSchema {
  static const int currentVersion = 1;
  static const int currentMutationVersion = 1;
}

enum MutationType {
  studentAdded,
  studentDeleted,
  studentActivated,
  studentDeactivated,
  roomAdded,
  roomDeleted,
  seatAdded,
  seatDeleted,
  shiftAdded,
  shiftDeleted,
  expenseCreated,
  expenseDeleted,
  feePaymentCreated,
  feePaymentDeleted,
  deviceRegistered,
  deviceRemoved;

  bool get isAccountScoped =>
      this == MutationType.deviceRegistered ||
      this == MutationType.deviceRemoved;

  bool get isMonthly =>
      this == MutationType.expenseCreated ||
      this == MutationType.expenseDeleted ||
      this == MutationType.feePaymentCreated ||
      this == MutationType.feePaymentDeleted;

  static MutationType fromValue(Object? value) {
    final text = value?.toString();
    for (final type in MutationType.values) {
      if (type.name == text) return type;
    }
    throw InvalidMutationTypeException(value);
  }
}

enum MutationResultStatus {
  applied,
  alreadyApplied,
  conflict,
  repairRequired,
  rejected;

  static MutationResultStatus fromValue(Object? value) {
    return _enumValue(values, value, field: 'status');
  }
}

enum RepairReason {
  counterVersionConflict,
  driftDetected,
  duplicateOperation,
  missingUsageDocument,
  invalidCounterState,
  manualReview;

  static RepairReason fromValue(Object? value) {
    return _enumValue(values, value, field: 'repairReason');
  }
}

enum RepairDecision {
  noRepair,
  retry,
  reconcile,
  manualReview,
  abort;

  static RepairDecision fromValue(Object? value) {
    return _enumValue(values, value, field: 'repairDecision');
  }
}

enum RepairResultStatus {
  notExecuted,
  succeeded,
  failed,
  rejected;

  static RepairResultStatus fromValue(Object? value) {
    return _enumValue(values, value, field: 'repairResultStatus');
  }
}

class UsageMutationException implements Exception {
  final String code;
  final String message;
  final Map<String, Object?> metadata;

  UsageMutationException(
    this.message, {
    this.code = 'usage-mutation-error',
    Map<String, Object?> metadata = const {},
  }) : metadata = UnmodifiableMapView(Map.of(metadata));

  @override
  String toString() => '$runtimeType($code): $message';
}

class InvalidMutationTypeException extends UsageMutationException {
  InvalidMutationTypeException(Object? value)
      : super(
          'Unsupported mutation type: $value',
          code: 'invalid-mutation-type',
          metadata: {'value': value},
        );
}

class DuplicateMutationException extends UsageMutationException {
  final Set<String> duplicateOperationIds;

  DuplicateMutationException(Iterable<String> operationIds)
      : duplicateOperationIds = Set.unmodifiable(operationIds),
        super(
          'Mutation batch contains duplicate operation IDs.',
          code: 'duplicate-mutation',
          metadata: {'operationIds': List<String>.of(operationIds)},
        );
}

class InvalidMutationBatchException extends UsageMutationException {
  InvalidMutationBatchException(super.message)
      : super(code: 'invalid-mutation-batch');
}

class CounterVersionConflictException extends UsageMutationException {
  final CounterVersionConflict conflict;

  CounterVersionConflictException(this.conflict)
      : super(
          'Expected counter version ${conflict.expectedCounterVersion}, '
          'but found ${conflict.actualCounterVersion}.',
          code: 'counter-version-conflict',
          metadata: conflict.toMap(),
        );
}

class UsageRepairRequiredException extends UsageMutationException {
  final RepairMetadata repair;

  UsageRepairRequiredException(this.repair)
      : super(
          'Usage repair is required: ${repair.reason.name}.',
          code: 'usage-repair-required',
          metadata: repair.toMap(),
        );
}

class MutationContext {
  final String ownerUid;
  final String? libraryId;
  final DateTime requestedAt;

  MutationContext({
    required this.ownerUid,
    this.libraryId,
    required DateTime requestedAt,
  }) : requestedAt = _trustedUtc(requestedAt, field: 'requestedAt') {
    _validateId(ownerUid, field: 'ownerUid');
    if (libraryId != null) _validateId(libraryId!, field: 'libraryId');
  }

  factory MutationContext.fromMap(Map<String, dynamic> map) {
    return MutationContext(
      ownerUid: (map['ownerUid'] ?? map['uid'] ?? '').toString(),
      libraryId: _nullableText(map['libraryId'] ?? map['library']),
      requestedAt: _readTrustedDate(
        map['requestedAt'] ?? map['timestamp'],
        field: 'requestedAt',
      ),
    );
  }

  Map<String, dynamic> toMap() => {
        'ownerUid': ownerUid,
        'libraryId': libraryId,
        'requestedAt': requestedAt,
      };

  MutationContext copyWith({
    String? ownerUid,
    Object? libraryId = _unchanged,
    DateTime? requestedAt,
  }) {
    return MutationContext(
      ownerUid: ownerUid ?? this.ownerUid,
      libraryId: identical(libraryId, _unchanged)
          ? this.libraryId
          : libraryId as String?,
      requestedAt: requestedAt ?? this.requestedAt,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is MutationContext &&
      ownerUid == other.ownerUid &&
      libraryId == other.libraryId &&
      requestedAt == other.requestedAt;

  @override
  int get hashCode => Object.hash(ownerUid, libraryId, requestedAt);
}

class MutationOperation {
  final int mutationVersion;
  final String operationId;
  final MutationType type;
  final DateTime occurredAt;
  final Map<String, Object?> metadata;

  MutationOperation({
    this.mutationVersion = UsageMutationSchema.currentMutationVersion,
    required this.operationId,
    required this.type,
    required DateTime occurredAt,
    Map<String, Object?> metadata = const {},
  })  : occurredAt = _trustedUtc(occurredAt, field: 'occurredAt'),
        metadata = UnmodifiableMapView(Map.of(metadata)) {
    _validatePositive('mutationVersion', mutationVersion);
    _validateId(operationId, field: 'operationId');
  }

  factory MutationOperation.fromMap(Map<String, dynamic> map) {
    return MutationOperation(
      mutationVersion: _readInt(
        map['mutationVersion'],
        field: 'mutationVersion',
        fallback: UsageMutationSchema.currentMutationVersion,
      ),
      operationId: (map['operationId'] ?? map['id'] ?? '').toString(),
      type: MutationType.fromValue(map['type'] ?? map['mutationType']),
      occurredAt: _readTrustedDate(
        map['occurredAt'] ?? map['timestamp'],
        field: 'occurredAt',
      ),
      metadata: _readMetadata(map['metadata']),
    );
  }

  Map<String, dynamic> toMap() => {
        'mutationVersion': mutationVersion,
        'operationId': operationId,
        'type': type.name,
        'occurredAt': occurredAt,
        'metadata': Map<String, Object?>.of(metadata),
      };

  MutationOperation copyWith({
    int? mutationVersion,
    String? operationId,
    MutationType? type,
    DateTime? occurredAt,
    Map<String, Object?>? metadata,
  }) {
    return MutationOperation(
      mutationVersion: mutationVersion ?? this.mutationVersion,
      operationId: operationId ?? this.operationId,
      type: type ?? this.type,
      occurredAt: occurredAt ?? this.occurredAt,
      metadata: metadata ?? this.metadata,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is MutationOperation &&
      mutationVersion == other.mutationVersion &&
      operationId == other.operationId &&
      type == other.type &&
      occurredAt == other.occurredAt &&
      _mapEquals(metadata, other.metadata);

  @override
  int get hashCode => Object.hash(
        mutationVersion,
        operationId,
        type,
        occurredAt,
        _mapHash(metadata),
      );
}

class CounterVersionExpectation {
  final int expectedCounterVersion;
  final int nextCounterVersion;

  CounterVersionExpectation({
    required this.expectedCounterVersion,
    required this.nextCounterVersion,
  }) {
    _validateNonNegative('expectedCounterVersion', expectedCounterVersion);
    if (nextCounterVersion != expectedCounterVersion + 1) {
      throw UsageMutationException(
        'nextCounterVersion must equal expectedCounterVersion + 1.',
        code: 'invalid-counter-version-transition',
      );
    }
  }

  factory CounterVersionExpectation.fromMap(Map<String, dynamic> map) {
    return CounterVersionExpectation(
      expectedCounterVersion: _readInt(
        map['expectedCounterVersion'] ?? map['expected'],
        field: 'expectedCounterVersion',
      ),
      nextCounterVersion: _readInt(
        map['nextCounterVersion'] ?? map['next'],
        field: 'nextCounterVersion',
      ),
    );
  }

  Map<String, dynamic> toMap() => {
        'expectedCounterVersion': expectedCounterVersion,
        'nextCounterVersion': nextCounterVersion,
      };

  CounterVersionExpectation copyWith({
    int? expectedCounterVersion,
    int? nextCounterVersion,
  }) {
    return CounterVersionExpectation(
      expectedCounterVersion:
          expectedCounterVersion ?? this.expectedCounterVersion,
      nextCounterVersion: nextCounterVersion ?? this.nextCounterVersion,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is CounterVersionExpectation &&
      expectedCounterVersion == other.expectedCounterVersion &&
      nextCounterVersion == other.nextCounterVersion;

  @override
  int get hashCode => Object.hash(expectedCounterVersion, nextCounterVersion);
}

class RepairMetadata {
  final RepairReason reason;
  final RepairDecision decision;
  final DateTime detectedAt;
  final Map<String, Object?> details;

  RepairMetadata({
    required this.reason,
    required this.decision,
    required DateTime detectedAt,
    Map<String, Object?> details = const {},
  })  : detectedAt = _trustedUtc(detectedAt, field: 'detectedAt'),
        details = UnmodifiableMapView(Map.of(details));

  factory RepairMetadata.fromMap(Map<String, dynamic> map) {
    return RepairMetadata(
      reason: RepairReason.fromValue(map['reason']),
      decision: RepairDecision.fromValue(map['decision']),
      detectedAt: _readTrustedDate(map['detectedAt'], field: 'detectedAt'),
      details: _readMetadata(map['details']),
    );
  }

  Map<String, dynamic> toMap() => {
        'reason': reason.name,
        'decision': decision.name,
        'detectedAt': detectedAt,
        'details': Map<String, Object?>.of(details),
      };

  RepairMetadata copyWith({
    RepairReason? reason,
    RepairDecision? decision,
    DateTime? detectedAt,
    Map<String, Object?>? details,
  }) {
    return RepairMetadata(
      reason: reason ?? this.reason,
      decision: decision ?? this.decision,
      detectedAt: detectedAt ?? this.detectedAt,
      details: details ?? this.details,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is RepairMetadata &&
      reason == other.reason &&
      decision == other.decision &&
      detectedAt == other.detectedAt &&
      _mapEquals(details, other.details);

  @override
  int get hashCode =>
      Object.hash(reason, decision, detectedAt, _mapHash(details));
}

class CounterVersionConflict {
  final int expectedCounterVersion;
  final int actualCounterVersion;
  final int nextCounterVersion;
  final DateTime detectedAt;
  final RepairMetadata? repair;

  CounterVersionConflict({
    required this.expectedCounterVersion,
    required this.actualCounterVersion,
    required this.nextCounterVersion,
    required DateTime detectedAt,
    this.repair,
  }) : detectedAt = _trustedUtc(detectedAt, field: 'detectedAt') {
    _validateNonNegative('expectedCounterVersion', expectedCounterVersion);
    _validateNonNegative('actualCounterVersion', actualCounterVersion);
    _validateNonNegative('nextCounterVersion', nextCounterVersion);
  }

  factory CounterVersionConflict.fromMap(Map<String, dynamic> map) {
    return CounterVersionConflict(
      expectedCounterVersion: _readInt(
        map['expectedCounterVersion'],
        field: 'expectedCounterVersion',
      ),
      actualCounterVersion: _readInt(
        map['actualCounterVersion'],
        field: 'actualCounterVersion',
      ),
      nextCounterVersion: _readInt(
        map['nextCounterVersion'],
        field: 'nextCounterVersion',
      ),
      detectedAt: _readTrustedDate(map['detectedAt'], field: 'detectedAt'),
      repair: map['repair'] is Map
          ? RepairMetadata.fromMap(_stringMap(map['repair']))
          : null,
    );
  }

  Map<String, dynamic> toMap() => {
        'expectedCounterVersion': expectedCounterVersion,
        'actualCounterVersion': actualCounterVersion,
        'nextCounterVersion': nextCounterVersion,
        'detectedAt': detectedAt,
        'repair': repair?.toMap(),
      };

  CounterVersionConflict copyWith({
    int? expectedCounterVersion,
    int? actualCounterVersion,
    int? nextCounterVersion,
    DateTime? detectedAt,
    Object? repair = _unchanged,
  }) {
    return CounterVersionConflict(
      expectedCounterVersion:
          expectedCounterVersion ?? this.expectedCounterVersion,
      actualCounterVersion: actualCounterVersion ?? this.actualCounterVersion,
      nextCounterVersion: nextCounterVersion ?? this.nextCounterVersion,
      detectedAt: detectedAt ?? this.detectedAt,
      repair: identical(repair, _unchanged)
          ? this.repair
          : repair as RepairMetadata?,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is CounterVersionConflict &&
      expectedCounterVersion == other.expectedCounterVersion &&
      actualCounterVersion == other.actualCounterVersion &&
      nextCounterVersion == other.nextCounterVersion &&
      detectedAt == other.detectedAt &&
      repair == other.repair;

  @override
  int get hashCode => Object.hash(
        expectedCounterVersion,
        actualCounterVersion,
        nextCounterVersion,
        detectedAt,
        repair,
      );
}

class UsageMutation {
  final int schemaVersion;
  final MutationContext context;
  final MutationOperation operation;
  final CounterVersionExpectation? counterVersion;

  UsageMutation({
    this.schemaVersion = UsageMutationSchema.currentVersion,
    required this.context,
    required this.operation,
    this.counterVersion,
  }) {
    _validateSchema(schemaVersion);
    _validateScope(context, [operation]);
  }

  factory UsageMutation.fromMap(Map<String, dynamic> map) {
    _validateSchemaMap(map);
    return UsageMutation(
      context: MutationContext.fromMap(_stringMap(map['context'])),
      operation: MutationOperation.fromMap(
        _stringMap(map['operation'] ?? map['mutation']),
      ),
      counterVersion: map['counterVersion'] is Map
          ? CounterVersionExpectation.fromMap(
              _stringMap(map['counterVersion']),
            )
          : null,
    );
  }

  Map<String, dynamic> toMap() => {
        'schemaVersion': schemaVersion,
        'context': context.toMap(),
        'operation': operation.toMap(),
        'counterVersion': counterVersion?.toMap(),
      };

  UsageMutation copyWith({
    int? schemaVersion,
    MutationContext? context,
    MutationOperation? operation,
    Object? counterVersion = _unchanged,
  }) {
    return UsageMutation(
      schemaVersion: schemaVersion ?? this.schemaVersion,
      context: context ?? this.context,
      operation: operation ?? this.operation,
      counterVersion: identical(counterVersion, _unchanged)
          ? this.counterVersion
          : counterVersion as CounterVersionExpectation?,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is UsageMutation &&
      schemaVersion == other.schemaVersion &&
      context == other.context &&
      operation == other.operation &&
      counterVersion == other.counterVersion;

  @override
  int get hashCode =>
      Object.hash(schemaVersion, context, operation, counterVersion);
}

class MutationBatch {
  final int schemaVersion;
  final String batchId;
  final MutationContext context;
  final List<MutationOperation> operations;
  final CounterVersionExpectation? counterVersion;

  MutationBatch({
    this.schemaVersion = UsageMutationSchema.currentVersion,
    required this.batchId,
    required this.context,
    required Iterable<MutationOperation> operations,
    this.counterVersion,
  }) : operations = List.unmodifiable(operations) {
    _validateSchema(schemaVersion);
    _validateId(batchId, field: 'batchId');
    if (this.operations.isEmpty) {
      throw InvalidMutationBatchException(
        'Mutation batch must contain at least one operation.',
      );
    }
    final seen = <String>{};
    final duplicates = <String>{};
    for (final operation in this.operations) {
      if (!seen.add(operation.operationId)) {
        duplicates.add(operation.operationId);
      }
    }
    if (duplicates.isNotEmpty) throw DuplicateMutationException(duplicates);
    _validateScope(context, this.operations);
  }

  factory MutationBatch.fromMap(Map<String, dynamic> map) {
    _validateSchemaMap(map);
    final rawOperations = map['operations'] ?? map['mutations'];
    if (rawOperations is! List) {
      throw InvalidMutationBatchException('operations must be a list.');
    }
    return MutationBatch(
      batchId: (map['batchId'] ?? map['id'] ?? '').toString(),
      context: MutationContext.fromMap(_stringMap(map['context'])),
      operations: rawOperations.map(
        (value) => MutationOperation.fromMap(_stringMap(value)),
      ),
      counterVersion: map['counterVersion'] is Map
          ? CounterVersionExpectation.fromMap(
              _stringMap(map['counterVersion']),
            )
          : null,
    );
  }

  Map<String, dynamic> toMap() => {
        'schemaVersion': schemaVersion,
        'batchId': batchId,
        'context': context.toMap(),
        'operations': operations.map((operation) => operation.toMap()).toList(),
        'counterVersion': counterVersion?.toMap(),
      };

  MutationBatch copyWith({
    int? schemaVersion,
    String? batchId,
    MutationContext? context,
    Iterable<MutationOperation>? operations,
    Object? counterVersion = _unchanged,
  }) {
    return MutationBatch(
      schemaVersion: schemaVersion ?? this.schemaVersion,
      batchId: batchId ?? this.batchId,
      context: context ?? this.context,
      operations: operations ?? this.operations,
      counterVersion: identical(counterVersion, _unchanged)
          ? this.counterVersion
          : counterVersion as CounterVersionExpectation?,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is MutationBatch &&
      schemaVersion == other.schemaVersion &&
      batchId == other.batchId &&
      context == other.context &&
      _listEquals(operations, other.operations) &&
      counterVersion == other.counterVersion;

  @override
  int get hashCode => Object.hash(
        schemaVersion,
        batchId,
        context,
        Object.hashAll(operations),
        counterVersion,
      );
}

class MutationResult {
  final int schemaVersion;
  final MutationResultStatus status;
  final List<String> operationIds;
  final int? resultingCounterVersion;
  final CounterVersionConflict? conflict;
  final RepairMetadata? repair;

  MutationResult({
    this.schemaVersion = UsageMutationSchema.currentVersion,
    required this.status,
    required Iterable<String> operationIds,
    this.resultingCounterVersion,
    this.conflict,
    this.repair,
  }) : operationIds = List.unmodifiable(operationIds) {
    _validateSchema(schemaVersion);
    if (this.operationIds.isEmpty) {
      throw UsageMutationException(
        'Mutation result must identify at least one operation.',
        code: 'invalid-mutation-result',
      );
    }
    for (final id in this.operationIds) {
      _validateId(id, field: 'operationId');
    }
    if (resultingCounterVersion != null) {
      _validateNonNegative(
        'resultingCounterVersion',
        resultingCounterVersion!,
      );
    }
    if (status == MutationResultStatus.conflict && conflict == null) {
      throw UsageMutationException(
        'A conflict result requires conflict metadata.',
        code: 'missing-conflict-metadata',
      );
    }
    if (status == MutationResultStatus.repairRequired && repair == null) {
      throw UsageMutationException(
        'A repairRequired result requires repair metadata.',
        code: 'missing-repair-metadata',
      );
    }
  }

  factory MutationResult.fromMap(Map<String, dynamic> map) {
    _validateSchemaMap(map);
    final rawIds = map['operationIds'];
    if (rawIds is! List) {
      throw UsageMutationException(
        'operationIds must be a list.',
        code: 'invalid-mutation-result',
      );
    }
    return MutationResult(
      status: MutationResultStatus.fromValue(map['status']),
      operationIds: rawIds.map((value) => value.toString()),
      resultingCounterVersion: _readNullableInt(
        map['resultingCounterVersion'],
        field: 'resultingCounterVersion',
      ),
      conflict: map['conflict'] is Map
          ? CounterVersionConflict.fromMap(_stringMap(map['conflict']))
          : null,
      repair: map['repair'] is Map
          ? RepairMetadata.fromMap(_stringMap(map['repair']))
          : null,
    );
  }

  Map<String, dynamic> toMap() => {
        'schemaVersion': schemaVersion,
        'status': status.name,
        'operationIds': List<String>.of(operationIds),
        'resultingCounterVersion': resultingCounterVersion,
        'conflict': conflict?.toMap(),
        'repair': repair?.toMap(),
      };

  MutationResult copyWith({
    int? schemaVersion,
    MutationResultStatus? status,
    Iterable<String>? operationIds,
    Object? resultingCounterVersion = _unchanged,
    Object? conflict = _unchanged,
    Object? repair = _unchanged,
  }) {
    return MutationResult(
      schemaVersion: schemaVersion ?? this.schemaVersion,
      status: status ?? this.status,
      operationIds: operationIds ?? this.operationIds,
      resultingCounterVersion: identical(resultingCounterVersion, _unchanged)
          ? this.resultingCounterVersion
          : resultingCounterVersion as int?,
      conflict: identical(conflict, _unchanged)
          ? this.conflict
          : conflict as CounterVersionConflict?,
      repair: identical(repair, _unchanged)
          ? this.repair
          : repair as RepairMetadata?,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is MutationResult &&
      schemaVersion == other.schemaVersion &&
      status == other.status &&
      _listEquals(operationIds, other.operationIds) &&
      resultingCounterVersion == other.resultingCounterVersion &&
      conflict == other.conflict &&
      repair == other.repair;

  @override
  int get hashCode => Object.hash(
        schemaVersion,
        status,
        Object.hashAll(operationIds),
        resultingCounterVersion,
        conflict,
        repair,
      );
}

class RepairPlan {
  final int schemaVersion;
  final String repairId;
  final MutationContext context;
  final RepairReason reason;
  final RepairDecision decision;
  final List<String> operationIds;
  final int? expectedCounterVersion;
  final int? actualCounterVersion;
  final DateTime createdAt;
  final Map<String, Object?> metadata;

  RepairPlan({
    this.schemaVersion = UsageMutationSchema.currentVersion,
    required this.repairId,
    required this.context,
    required this.reason,
    required this.decision,
    Iterable<String> operationIds = const [],
    this.expectedCounterVersion,
    this.actualCounterVersion,
    required DateTime createdAt,
    Map<String, Object?> metadata = const {},
  })  : operationIds = List.unmodifiable(operationIds),
        createdAt = _trustedUtc(createdAt, field: 'createdAt'),
        metadata = UnmodifiableMapView(Map.of(metadata)) {
    _validateSchema(schemaVersion);
    _validateId(repairId, field: 'repairId');
    for (final id in this.operationIds) {
      _validateId(id, field: 'operationId');
    }
    if (expectedCounterVersion != null) {
      _validateNonNegative(
        'expectedCounterVersion',
        expectedCounterVersion!,
      );
    }
    if (actualCounterVersion != null) {
      _validateNonNegative('actualCounterVersion', actualCounterVersion!);
    }
  }

  factory RepairPlan.fromMap(Map<String, dynamic> map) {
    _validateSchemaMap(map);
    final rawIds = map['operationIds'];
    return RepairPlan(
      repairId: (map['repairId'] ?? map['id'] ?? '').toString(),
      context: MutationContext.fromMap(_stringMap(map['context'])),
      reason: RepairReason.fromValue(map['reason']),
      decision: RepairDecision.fromValue(map['decision']),
      operationIds:
          rawIds is List ? rawIds.map((value) => value.toString()) : const [],
      expectedCounterVersion: _readNullableInt(
        map['expectedCounterVersion'],
        field: 'expectedCounterVersion',
      ),
      actualCounterVersion: _readNullableInt(
        map['actualCounterVersion'],
        field: 'actualCounterVersion',
      ),
      createdAt: _readTrustedDate(map['createdAt'], field: 'createdAt'),
      metadata: _readMetadata(map['metadata']),
    );
  }

  Map<String, dynamic> toMap() => {
        'schemaVersion': schemaVersion,
        'repairId': repairId,
        'context': context.toMap(),
        'reason': reason.name,
        'decision': decision.name,
        'operationIds': List<String>.of(operationIds),
        'expectedCounterVersion': expectedCounterVersion,
        'actualCounterVersion': actualCounterVersion,
        'createdAt': createdAt,
        'metadata': Map<String, Object?>.of(metadata),
      };

  RepairPlan copyWith({
    int? schemaVersion,
    String? repairId,
    MutationContext? context,
    RepairReason? reason,
    RepairDecision? decision,
    Iterable<String>? operationIds,
    Object? expectedCounterVersion = _unchanged,
    Object? actualCounterVersion = _unchanged,
    DateTime? createdAt,
    Map<String, Object?>? metadata,
  }) {
    return RepairPlan(
      schemaVersion: schemaVersion ?? this.schemaVersion,
      repairId: repairId ?? this.repairId,
      context: context ?? this.context,
      reason: reason ?? this.reason,
      decision: decision ?? this.decision,
      operationIds: operationIds ?? this.operationIds,
      expectedCounterVersion: identical(expectedCounterVersion, _unchanged)
          ? this.expectedCounterVersion
          : expectedCounterVersion as int?,
      actualCounterVersion: identical(actualCounterVersion, _unchanged)
          ? this.actualCounterVersion
          : actualCounterVersion as int?,
      createdAt: createdAt ?? this.createdAt,
      metadata: metadata ?? this.metadata,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is RepairPlan &&
      schemaVersion == other.schemaVersion &&
      repairId == other.repairId &&
      context == other.context &&
      reason == other.reason &&
      decision == other.decision &&
      _listEquals(operationIds, other.operationIds) &&
      expectedCounterVersion == other.expectedCounterVersion &&
      actualCounterVersion == other.actualCounterVersion &&
      createdAt == other.createdAt &&
      _mapEquals(metadata, other.metadata);

  @override
  int get hashCode => Object.hashAll([
        schemaVersion,
        repairId,
        context,
        reason,
        decision,
        Object.hashAll(operationIds),
        expectedCounterVersion,
        actualCounterVersion,
        createdAt,
        _mapHash(metadata),
      ]);
}

class RepairResult {
  final int schemaVersion;
  final String repairId;
  final RepairResultStatus status;
  final int? resultingCounterVersion;
  final DateTime? completedAt;
  final String? message;

  RepairResult({
    this.schemaVersion = UsageMutationSchema.currentVersion,
    required this.repairId,
    required this.status,
    this.resultingCounterVersion,
    DateTime? completedAt,
    this.message,
  }) : completedAt = completedAt == null
            ? null
            : _trustedUtc(completedAt, field: 'completedAt') {
    _validateSchema(schemaVersion);
    _validateId(repairId, field: 'repairId');
    if (resultingCounterVersion != null) {
      _validateNonNegative(
        'resultingCounterVersion',
        resultingCounterVersion!,
      );
    }
  }

  factory RepairResult.fromMap(Map<String, dynamic> map) {
    _validateSchemaMap(map);
    return RepairResult(
      repairId: (map['repairId'] ?? map['id'] ?? '').toString(),
      status: RepairResultStatus.fromValue(map['status']),
      resultingCounterVersion: _readNullableInt(
        map['resultingCounterVersion'],
        field: 'resultingCounterVersion',
      ),
      completedAt: map['completedAt'] == null
          ? null
          : _readTrustedDate(map['completedAt'], field: 'completedAt'),
      message: _nullableText(map['message']),
    );
  }

  Map<String, dynamic> toMap() => {
        'schemaVersion': schemaVersion,
        'repairId': repairId,
        'status': status.name,
        'resultingCounterVersion': resultingCounterVersion,
        'completedAt': completedAt,
        'message': message,
      };

  RepairResult copyWith({
    int? schemaVersion,
    String? repairId,
    RepairResultStatus? status,
    Object? resultingCounterVersion = _unchanged,
    Object? completedAt = _unchanged,
    Object? message = _unchanged,
  }) {
    return RepairResult(
      schemaVersion: schemaVersion ?? this.schemaVersion,
      repairId: repairId ?? this.repairId,
      status: status ?? this.status,
      resultingCounterVersion: identical(resultingCounterVersion, _unchanged)
          ? this.resultingCounterVersion
          : resultingCounterVersion as int?,
      completedAt: identical(completedAt, _unchanged)
          ? this.completedAt
          : completedAt as DateTime?,
      message:
          identical(message, _unchanged) ? this.message : message as String?,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is RepairResult &&
      schemaVersion == other.schemaVersion &&
      repairId == other.repairId &&
      status == other.status &&
      resultingCounterVersion == other.resultingCounterVersion &&
      completedAt == other.completedAt &&
      message == other.message;

  @override
  int get hashCode => Object.hash(
        schemaVersion,
        repairId,
        status,
        resultingCounterVersion,
        completedAt,
        message,
      );
}

const Object _unchanged = Object();

void _validateSchemaMap(Map<String, dynamic> map) {
  final value = map['schemaVersion'];
  if (value == null) return;
  _validateSchema(_readInt(value, field: 'schemaVersion'));
}

void _validateSchema(int value) {
  if (value != UsageMutationSchema.currentVersion) {
    throw UsageMutationException(
      'Unsupported usage mutation schema version: $value',
      code: 'unsupported-mutation-schema',
    );
  }
}

void _validateScope(
  MutationContext context,
  Iterable<MutationOperation> operations,
) {
  for (final operation in operations) {
    if (operation.type.isAccountScoped && context.libraryId != null) {
      throw UsageMutationException(
        '${operation.type.name} must use account scope.',
        code: 'invalid-mutation-scope',
      );
    }
    if (!operation.type.isAccountScoped && context.libraryId == null) {
      throw UsageMutationException(
        '${operation.type.name} requires a libraryId.',
        code: 'invalid-mutation-scope',
      );
    }
  }
}

void _validateId(String value, {required String field}) {
  if (value.isEmpty ||
      value != value.trim() ||
      value.contains('/') ||
      value.length > 200 ||
      value.codeUnits.any((unit) => unit < 32 || unit == 127)) {
    throw UsageMutationException(
      '$field must be a non-empty Firestore-compatible identifier.',
      code: 'invalid-identifier',
      metadata: {'field': field},
    );
  }
}

void _validatePositive(String field, int value) {
  if (value <= 0) {
    throw UsageMutationException(
      '$field must be positive.',
      code: 'invalid-mutation-version',
    );
  }
}

void _validateNonNegative(String field, int value) {
  if (value < 0) {
    throw UsageMutationException(
      '$field cannot be negative.',
      code: 'invalid-counter-version',
    );
  }
}

DateTime _trustedUtc(DateTime value, {required String field}) {
  if (!value.isUtc) {
    throw UsageMutationException(
      '$field must be supplied as trusted UTC time.',
      code: 'untrusted-mutation-timestamp',
    );
  }
  return value;
}

DateTime _readTrustedDate(Object? value, {required String field}) {
  if (value is DateTime) return _trustedUtc(value, field: field);
  try {
    final dynamic converted = (value as dynamic).toDate();
    if (converted is DateTime) return converted.toUtc();
  } catch (_) {
    // The value is not a Firestore Timestamp-like object.
  }
  throw UsageMutationException(
    '$field must be a trusted UTC DateTime or Timestamp.',
    code: 'invalid-mutation-timestamp',
  );
}

int _readInt(Object? value, {required String field, int? fallback}) {
  if (value == null && fallback != null) return fallback;
  if (value is int) return value;
  if (value is num && value.isFinite && value == value.roundToDouble()) {
    return value.toInt();
  }
  throw UsageMutationException(
    '$field must be an integer.',
    code: 'invalid-integer',
  );
}

int? _readNullableInt(Object? value, {required String field}) {
  if (value == null) return null;
  return _readInt(value, field: field);
}

Map<String, Object?> _readMetadata(Object? value) {
  if (value == null) return const {};
  if (value is Map) return Map<String, Object?>.from(value);
  throw UsageMutationException(
    'Metadata must be a map.',
    code: 'invalid-mutation-metadata',
  );
}

Map<String, dynamic> _stringMap(Object? value) {
  if (value is Map) return Map<String, dynamic>.from(value);
  throw UsageMutationException(
    'Expected a map.',
    code: 'invalid-mutation-map',
  );
}

String? _nullableText(Object? value) {
  if (value == null) return null;
  return value.toString();
}

T _enumValue<T extends Enum>(
  List<T> values,
  Object? value, {
  required String field,
}) {
  final text = value?.toString();
  for (final item in values) {
    if (item.name == text) return item;
  }
  throw UsageMutationException(
    'Unsupported $field: $value',
    code: 'invalid-enum-value',
  );
}

bool _listEquals<T>(List<T> left, List<T> right) {
  if (identical(left, right)) return true;
  if (left.length != right.length) return false;
  for (var index = 0; index < left.length; index++) {
    if (left[index] != right[index]) return false;
  }
  return true;
}

bool _mapEquals(Map<Object?, Object?> left, Map<Object?, Object?> right) {
  if (identical(left, right)) return true;
  if (left.length != right.length) return false;
  for (final entry in left.entries) {
    if (!right.containsKey(entry.key) || right[entry.key] != entry.value) {
      return false;
    }
  }
  return true;
}

int _mapHash(Map<Object?, Object?> map) {
  return Object.hashAllUnordered(
    map.entries.map((entry) => Object.hash(entry.key, entry.value)),
  );
}
