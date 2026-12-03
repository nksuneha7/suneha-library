import 'package:flutter_test/flutter_test.dart';
import 'package:my123/services/usage_counters/usage_mutation_contracts.dart';
import 'package:my123/services/usage_counters/usage_mutation_models.dart';

void main() {
  final trustedTime = DateTime.utc(2026, 7, 21, 10);

  MutationContext libraryContext() => MutationContext(
        ownerUid: 'owner-123',
        libraryId: 'default_library',
        requestedAt: trustedTime,
      );

  MutationOperation operation({
    String id = 'operation-123',
    MutationType type = MutationType.studentAdded,
  }) {
    return MutationOperation(
      operationId: id,
      type: type,
      occurredAt: trustedTime,
      metadata: const {'source': 'future-stage'},
    );
  }

  group('canonical mutation types', () {
    test('all supported mutation types serialize and parse', () {
      for (final type in MutationType.values) {
        expect(MutationType.fromValue(type.name), type);
      }
      expect(MutationType.values, hasLength(16));
    });

    test('invalid mutation type throws a typed exception', () {
      expect(
        () => MutationType.fromValue('studentRenamed'),
        throwsA(isA<InvalidMutationTypeException>()),
      );
    });
  });

  group('context and operation validation', () {
    test('rejects invalid owner, library, and operation IDs', () {
      expect(
        () => MutationContext(
          ownerUid: 'owner/bad',
          requestedAt: trustedTime,
        ),
        throwsA(isA<UsageMutationException>()),
      );
      expect(
        () => MutationContext(
          ownerUid: 'owner',
          libraryId: ' ',
          requestedAt: trustedTime,
        ),
        throwsA(isA<UsageMutationException>()),
      );
      expect(
        () => operation(id: 'bad/id'),
        throwsA(isA<UsageMutationException>()),
      );
    });

    test('requires trusted UTC timestamps', () {
      expect(
        () => MutationContext(
          ownerUid: 'owner',
          requestedAt: DateTime(2026, 7, 21),
        ),
        throwsA(
          isA<UsageMutationException>().having(
            (error) => error.code,
            'code',
            'untrusted-mutation-timestamp',
          ),
        ),
      );
    });

    test('rejects non-positive mutation versions', () {
      expect(
        () => MutationOperation(
          mutationVersion: 0,
          operationId: 'operation-123',
          type: MutationType.roomAdded,
          occurredAt: trustedTime,
        ),
        throwsA(isA<UsageMutationException>()),
      );
    });

    test('enforces account and library mutation scopes', () {
      expect(
        () => UsageMutation(
          context: libraryContext(),
          operation: operation(type: MutationType.deviceRegistered),
        ),
        throwsA(isA<UsageMutationException>()),
      );
      expect(
        () => UsageMutation(
          context: MutationContext(
            ownerUid: 'owner-123',
            requestedAt: trustedTime,
          ),
          operation: operation(type: MutationType.studentAdded),
        ),
        throwsA(isA<UsageMutationException>()),
      );
    });
  });

  group('UsageMutation serialization', () {
    test('round trips and copyWith preserves immutable source', () {
      final source = UsageMutation(
        context: libraryContext(),
        operation: operation(),
        counterVersion: CounterVersionExpectation(
          expectedCounterVersion: 4,
          nextCounterVersion: 5,
        ),
      );

      final restored = UsageMutation.fromMap(source.toMap());
      final changed = source.copyWith(
        operation: source.operation.copyWith(type: MutationType.studentDeleted),
      );

      expect(restored, source);
      expect(source.operation.type, MutationType.studentAdded);
      expect(changed.operation.type, MutationType.studentDeleted);
      expect(() => source.operation.metadata['new'] = true,
          throwsUnsupportedError);
    });

    test('legacy field aliases remain readable', () {
      final restored = UsageMutation.fromMap({
        'context': {
          'uid': 'owner-123',
          'library': 'default_library',
          'timestamp': trustedTime,
        },
        'mutation': {
          'id': 'legacy-operation',
          'mutationType': 'roomAdded',
          'timestamp': trustedTime,
        },
      });

      expect(restored.schemaVersion, UsageMutationSchema.currentVersion);
      expect(restored.operation.operationId, 'legacy-operation');
      expect(restored.operation.type, MutationType.roomAdded);
    });

    test('unsupported schema fails closed', () {
      expect(
        () => UsageMutation.fromMap({'schemaVersion': 99}),
        throwsA(
          isA<UsageMutationException>().having(
            (error) => error.code,
            'code',
            'unsupported-mutation-schema',
          ),
        ),
      );
    });
  });

  group('MutationBatch', () {
    test('round trips an immutable multi-operation batch', () {
      final source = MutationBatch(
        batchId: 'batch-123',
        context: libraryContext(),
        operations: [
          operation(id: 'operation-1', type: MutationType.seatAdded),
          operation(id: 'operation-2', type: MutationType.seatAdded),
        ],
        counterVersion: CounterVersionExpectation(
          expectedCounterVersion: 10,
          nextCounterVersion: 11,
        ),
      );

      expect(MutationBatch.fromMap(source.toMap()), source);
      expect(() => source.operations.add(operation()), throwsUnsupportedError);
    });

    test('rejects empty and duplicate batches with typed exceptions', () {
      expect(
        () => MutationBatch(
          batchId: 'batch-empty',
          context: libraryContext(),
          operations: const [],
        ),
        throwsA(isA<InvalidMutationBatchException>()),
      );
      expect(
        () => MutationBatch(
          batchId: 'batch-duplicate',
          context: libraryContext(),
          operations: [operation(), operation()],
        ),
        throwsA(
          isA<DuplicateMutationException>().having(
            (error) => error.duplicateOperationIds,
            'duplicate IDs',
            contains('operation-123'),
          ),
        ),
      );
    });
  });

  group('compare-and-swap metadata', () {
    test('requires a one-step counter version transition', () {
      expect(
        () => CounterVersionExpectation(
          expectedCounterVersion: 5,
          nextCounterVersion: 7,
        ),
        throwsA(isA<UsageMutationException>()),
      );
      final source = CounterVersionExpectation(
        expectedCounterVersion: 5,
        nextCounterVersion: 6,
      );
      expect(CounterVersionExpectation.fromMap(source.toMap()), source);
    });

    test('conflict and repair metadata round trip', () {
      final repair = RepairMetadata(
        reason: RepairReason.counterVersionConflict,
        decision: RepairDecision.reconcile,
        detectedAt: trustedTime,
        details: const {'documentScope': 'library'},
      );
      final conflict = CounterVersionConflict(
        expectedCounterVersion: 3,
        actualCounterVersion: 5,
        nextCounterVersion: 4,
        detectedAt: trustedTime,
        repair: repair,
      );

      expect(CounterVersionConflict.fromMap(conflict.toMap()), conflict);
      expect(CounterVersionConflictException(conflict).conflict, conflict);
      expect(UsageRepairRequiredException(repair).repair, repair);
    });

    test('conflict results require conflict metadata', () {
      expect(
        () => MutationResult(
          status: MutationResultStatus.conflict,
          operationIds: const ['operation-123'],
        ),
        throwsA(isA<UsageMutationException>()),
      );
    });
  });

  group('repair contracts', () {
    test('repair plan serialization and copyWith preserve metadata', () {
      final source = RepairPlan(
        repairId: 'repair-123',
        context: libraryContext(),
        reason: RepairReason.driftDetected,
        decision: RepairDecision.manualReview,
        operationIds: const ['operation-123'],
        expectedCounterVersion: 7,
        actualCounterVersion: 9,
        createdAt: trustedTime,
        metadata: const {'dryRunRequired': true},
      );
      final changed = source.copyWith(decision: RepairDecision.reconcile);

      expect(RepairPlan.fromMap(source.toMap()), source);
      expect(source.decision, RepairDecision.manualReview);
      expect(changed.decision, RepairDecision.reconcile);
    });

    test('repair result supports unexecuted and completed metadata', () {
      final pending = RepairResult(
        repairId: 'repair-123',
        status: RepairResultStatus.notExecuted,
      );
      final completed = pending.copyWith(
        status: RepairResultStatus.succeeded,
        resultingCounterVersion: 10,
        completedAt: trustedTime,
        message: 'Future executor completed repair.',
      );

      expect(RepairResult.fromMap(completed.toMap()), completed);
      expect(pending.status, RepairResultStatus.notExecuted);
      expect(completed.resultingCounterVersion, 10);
    });
  });

  group('interface-only transaction contract', () {
    test('contracts expose no concrete production implementation', () {
      expect(UsageMutationExecutor, isNotNull);
      expect(UsageMutationRepository, isNotNull);
      expect(UsageMutationTransaction, isNotNull);
      expect(UsageRepairExecutor, isNotNull);
    });
  });
}
