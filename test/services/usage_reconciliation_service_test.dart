import 'package:flutter_test/flutter_test.dart';
import 'package:my123/services/usage_counters/trusted_usage_clock.dart';
import 'package:my123/services/usage_counters/usage_reconciliation_service.dart';

void main() {
  group('UsageReconciliationService', () {
    test('mixed records produce correct totals', () {
      final service = UsageReconciliationService(
        trustedClock: FixedTrustedUsageClock(DateTime.utc(2026, 7, 18)),
      );

      final result = service.calculate(
        input: UsageReconciliationInput(
          students: const [
            {'studentType': 'demo', 'isDeleted': false},
            {'studentType': 'demo', 'isDeleted': true},
            {'studentType': 'seat booked', 'isDeleted': false},
          ],
          rooms: const [
            {'roomName': 'A'},
            {'roomName': 'B'},
          ],
          seats: const [
            {'status': 'empty', 'studentId': ''},
            {'status': 'paid', 'studentId': 's1'},
            {'status': 'pending', 'studentId': 's2'},
          ],
          shifts: const [
            {'isActive': true},
            {'isActive': false},
          ],
          expenses: [
            {'createdAt': DateTime.utc(2026, 7, 18)},
            {'createdAt': DateTime.utc(2026, 7, 19)},
          ],
          feeTransactions: [
            {
              'studentId': 's1',
              'amount': 500,
              'paymentStatus': 'full',
              'createdAt': DateTime.utc(2026, 7, 18),
            },
          ],
        ),
      );

      expect(result.current.demoStudents, 1);
      expect(result.current.rooms, 2);
      expect(result.current.totalSeats, 3);
      expect(result.current.allocatedSeats, 1);
      expect(result.current.availableSeats, 1);
      expect(result.current.activeShifts, 1);
      expect(result.monthly.periodKey, '202607');
      expect(result.monthly.expenseEntriesThisMonth, 2);
      expect(result.monthly.feePaymentsThisMonth, 1);
    });

    test('dry-run performs no writes and preserves inputs', () {
      final entitlementSnapshot = {'planId': 'pro', 'maxRooms': 5};
      final dashboardStats = {'totalStudents': 10};
      final service = UsageReconciliationService(
        trustedClock: FixedTrustedUsageClock(DateTime.utc(2026, 7, 18)),
      );

      final result = service.calculate(
        input: UsageReconciliationInput(
          entitlementSnapshot: entitlementSnapshot,
          dashboardStats: dashboardStats,
        ),
      );

      expect(result.dryRun, true);
      expect(entitlementSnapshot, {'planId': 'pro', 'maxRooms': 5});
      expect(dashboardStats, {'totalStudents': 10});
    });
  });
}
