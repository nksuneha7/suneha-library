import 'trusted_usage_clock.dart';
import 'usage_contributions.dart';
import 'usage_counter_models.dart';

class UsageReconciliationInput {
  final Iterable<Map<String, dynamic>> students;
  final Iterable<Map<String, dynamic>> rooms;
  final Iterable<Map<String, dynamic>> seats;
  final Iterable<Map<String, dynamic>> shifts;
  final Iterable<Map<String, dynamic>> expenses;
  final Iterable<Map<String, dynamic>> feeTransactions;
  final Map<String, dynamic>? entitlementSnapshot;
  final Map<String, dynamic>? dashboardStats;

  const UsageReconciliationInput({
    this.students = const [],
    this.rooms = const [],
    this.seats = const [],
    this.shifts = const [],
    this.expenses = const [],
    this.feeTransactions = const [],
    this.entitlementSnapshot,
    this.dashboardStats,
  });
}

class UsageReconciliationResult {
  final CurrentUsageCounters current;
  final MonthlyUsageCounters monthly;
  final bool dryRun;

  const UsageReconciliationResult({
    required this.current,
    required this.monthly,
    required this.dryRun,
  });
}

class UsageReconciliationService {
  final TrustedUsageClock trustedClock;

  const UsageReconciliationService({required this.trustedClock});

  UsageReconciliationResult calculate({
    required UsageReconciliationInput input,
    bool dryRun = true,
  }) {
    final periodKey = trustedClock.currentPeriodKey();

    final current = UsageContributionCalculator.currentFromDocuments(
      students: input.students,
      rooms: input.rooms,
      seats: input.seats,
      shifts: input.shifts,
    );

    var monthly = MonthlyUsageCounters.empty(periodKey);

    for (final expense in input.expenses) {
      monthly = monthly.plus(
        MonthlyUsageContributionCalculator.expenseOperation(
          periodKey: periodKey,
          operation: UsageOperationKind.create,
          data: expense,
        ),
      );
    }

    for (final feeTransaction in input.feeTransactions) {
      monthly = monthly.plus(
        MonthlyUsageContributionCalculator.feeTransactionOperation(
          periodKey: periodKey,
          operation: UsageOperationKind.create,
          data: feeTransaction,
        ),
      );
    }

    return UsageReconciliationResult(
      current: current,
      monthly: monthly,
      dryRun: dryRun,
    );
  }
}
