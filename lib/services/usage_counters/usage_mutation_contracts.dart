import 'usage_mutation_models.dart';

/// Future execution boundary. Stage 3.2C intentionally provides no concrete
/// implementation and no production caller.
abstract interface class UsageMutationExecutor {
  Future<MutationResult> execute(UsageMutation mutation);

  Future<MutationResult> executeBatch(MutationBatch batch);
}

/// Persistence contract for a future transactional implementation.
/// No Firestore dependency or implementation is provided in this stage.
abstract interface class UsageMutationRepository {
  Future<bool> containsOperation(
    MutationContext context,
    String operationId,
  );

  Future<int?> readCounterVersion(MutationContext context);

  Future<void> stageMutation(UsageMutation mutation);

  Future<void> stageBatch(MutationBatch batch);

  Future<void> stageRepairPlan(RepairPlan plan);
}

/// Atomic boundary that a future datastore adapter must implement.
abstract interface class UsageMutationTransaction {
  Future<T> run<T>(
    Future<T> Function(UsageMutationRepository repository) operation,
  );
}

/// Repair execution remains a future-stage concern.
abstract interface class UsageRepairExecutor {
  Future<RepairResult> execute(RepairPlan plan);
}
