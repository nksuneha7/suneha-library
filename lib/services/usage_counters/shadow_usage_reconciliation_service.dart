import 'canonical_usage_models.dart';
import 'shadow_usage_reconciliation_models.dart';
import 'shadow_usage_recount.dart';
import 'shadow_usage_repository.dart';
import 'trusted_usage_clock.dart';

class ShadowUsageReconciliationService {
  static const int currentMigrationVersion = 1;

  final ShadowUsageRepository repository;
  final TrustedUsageClock trustedClock;
  final ShadowUsageRecountCalculator calculator;

  const ShadowUsageReconciliationService({
    required this.repository,
    required this.trustedClock,
    this.calculator = const ShadowUsageRecountCalculator(),
  });

  Future<ShadowUsageReconciliationResult> reconcile({
    required String ownerUid,
    required String libraryId,
  }) async {
    ShadowUsageSnapshot? previous;
    CalculatedShadowUsage? calculated;
    final periodKey = trustedClock.currentPeriodKey();
    try {
      previous = await repository.readStoredUsage(
        ownerUid: ownerUid,
        libraryId: libraryId,
        periodKey: periodKey,
      );
      final input = await repository.readAuthoritativeUsage(
        ownerUid: ownerUid,
        libraryId: libraryId,
        periodKey: periodKey,
      );
      final rawCalculated = calculator.calculate(input);
      final changes = _changes(previous, rawCalculated);
      final driftDetected = changes.isNotEmpty;
      final previousAccountVersion = previous.account?.counterVersion ?? 0;
      final previousLibraryVersion = previous.library?.counterVersion ?? 0;
      final accountChanged = changes.any((change) => change.scope == 'account');
      final libraryChanged = changes.any(
        (change) => change.scope == 'library' || change.scope == 'monthly',
      );
      final nextAccountVersion = previous.account == null || accountChanged
          ? previousAccountVersion + 1
          : previousAccountVersion;
      final nextLibraryVersion = previous.library == null || libraryChanged
          ? previousLibraryVersion + 1
          : previousLibraryVersion;
      final previousState = previous.library?.migrationState ??
          previous.account?.migrationState ??
          MigrationState.notStarted;
      final nextState = _nextSuccessfulState(
        previousState,
        driftDetected: driftDetected,
      );
      final trustedNow = trustedClock.trustedNow().toUtc();
      calculated = CalculatedShadowUsage(
        account: rawCalculated.account.copyWith(
          migrationVersion: currentMigrationVersion,
          migrationState: nextState,
          counterVersion: nextAccountVersion,
          updatedAt: trustedNow,
          lastReconciledAt: trustedNow,
        ),
        library: rawCalculated.library.copyWith(
          migrationVersion: currentMigrationVersion,
          migrationState: nextState,
          counterVersion: nextLibraryVersion,
          driftDetected: driftDetected,
          updatedAt: trustedNow,
          lastReconciledAt: trustedNow,
        ),
        monthly: rawCalculated.monthly.copyWith(
          createdAt: previous.monthly?.createdAt ?? trustedNow,
          updatedAt: trustedNow,
          lastReconciledAt: trustedNow,
        ),
      );

      await repository.publish(
        ShadowUsagePublication(
          ownerUid: ownerUid,
          libraryId: libraryId,
          periodKey: periodKey,
          calculated: calculated,
          expectedAccountCounterVersion: previousAccountVersion,
          expectedLibraryCounterVersion: previousLibraryVersion,
        ),
      );
      return ShadowUsageReconciliationResult(
        previousUsage: previous,
        calculatedUsage: calculated,
        changedFields: changes,
        driftDetected: driftDetected,
        previousAccountCounterVersion: previousAccountVersion,
        nextAccountCounterVersion: nextAccountVersion,
        previousLibraryCounterVersion: previousLibraryVersion,
        nextLibraryCounterVersion: nextLibraryVersion,
        migrationTransition: MigrationTransition(
          previous: previousState,
          next: nextState,
        ),
        published: true,
      );
    } catch (error) {
      final errors = <ShadowReconciliationError>[_errorFrom(error)];
      try {
        await repository.markFailed(
          ownerUid: ownerUid,
          libraryId: libraryId,
          migrationVersion: currentMigrationVersion,
        );
      } catch (markFailedError) {
        errors.add(
          ShadowReconciliationError(
            code: 'failed-metadata-not-published',
            message: markFailedError.toString(),
            source: 'usage_documents',
          ),
        );
      }
      final previousState = previous?.library?.migrationState ??
          previous?.account?.migrationState ??
          MigrationState.notStarted;
      return ShadowUsageReconciliationResult(
        previousUsage: previous,
        calculatedUsage: calculated,
        driftDetected: false,
        previousAccountCounterVersion: previous?.account?.counterVersion ?? 0,
        nextAccountCounterVersion: previous?.account?.counterVersion ?? 0,
        previousLibraryCounterVersion: previous?.library?.counterVersion ?? 0,
        nextLibraryCounterVersion: previous?.library?.counterVersion ?? 0,
        migrationTransition: MigrationTransition(
          previous: previousState,
          next: MigrationState.failed,
        ),
        errors: errors,
        published: false,
      );
    }
  }

  static MigrationState _nextSuccessfulState(
    MigrationState previous, {
    required bool driftDetected,
  }) {
    return switch (previous) {
      MigrationState.notStarted => MigrationState.shadow,
      MigrationState.shadow =>
        driftDetected ? MigrationState.shadow : MigrationState.verified,
      MigrationState.failed => MigrationState.shadow,
      MigrationState.verified => MigrationState.verified,
      MigrationState.enforced => MigrationState.enforced,
    };
  }

  static List<UsageFieldChange> _changes(
    ShadowUsageSnapshot previous,
    CalculatedShadowUsage calculated,
  ) {
    final changes = <UsageFieldChange>[];
    void compare(String scope, String field, int? before, int after) {
      if (before != after) {
        changes.add(
          UsageFieldChange(
            scope: scope,
            field: field,
            previousValue: before,
            calculatedValue: after,
          ),
        );
      }
    }

    compare(
      'account',
      'registeredDevices',
      previous.account?.registeredDevices,
      calculated.account.registeredDevices,
    );
    compare(
      'library',
      'activeStudents',
      previous.library?.activeStudents,
      calculated.library.activeStudents,
    );
    compare(
      'library',
      'demoStudents',
      previous.library?.demoStudents,
      calculated.library.demoStudents,
    );
    compare(
      'library',
      'rooms',
      previous.library?.rooms,
      calculated.library.rooms,
    );
    compare(
      'library',
      'totalSeats',
      previous.library?.totalSeats,
      calculated.library.totalSeats,
    );
    compare(
      'library',
      'allocatedSeats',
      previous.library?.allocatedSeats,
      calculated.library.allocatedSeats,
    );
    compare(
      'library',
      'availableSeats',
      previous.library?.availableSeats,
      calculated.library.availableSeats,
    );
    compare(
      'library',
      'activeShifts',
      previous.library?.activeShifts,
      calculated.library.activeShifts,
    );
    compare(
      'monthly',
      'expenseEntriesThisMonth',
      previous.monthly?.expenseEntriesThisMonth,
      calculated.monthly.expenseEntriesThisMonth,
    );
    compare(
      'monthly',
      'feePaymentsThisMonth',
      previous.monthly?.feePaymentsThisMonth,
      calculated.monthly.feePaymentsThisMonth,
    );
    return changes;
  }

  static ShadowReconciliationError _errorFrom(Object error) {
    if (error is ShadowUsageDataException) {
      return ShadowReconciliationError(
        code: error.code,
        message: error.message,
        source: error.collection,
        documentId: error.documentId,
      );
    }
    if (error is ShadowUsageCounterVersionConflictException) {
      return ShadowReconciliationError(
        code: 'counter-version-conflict',
        message: error.toString(),
        source: 'usage_documents',
      );
    }
    return ShadowReconciliationError(
      code: 'reconciliation-failed',
      message: error.toString(),
    );
  }
}
