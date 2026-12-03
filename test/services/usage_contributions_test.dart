import 'package:flutter_test/flutter_test.dart';
import 'package:my123/services/usage_counters/trusted_usage_clock.dart';
import 'package:my123/services/usage_counters/usage_contributions.dart';

void main() {
  group('demo student contribution', () {
    test('non-deleted demo contributes 1', () {
      final contribution = UsageContributionCalculator.demoStudent({
        'studentType': 'demo',
        'isDeleted': false,
      });

      expect(contribution.demoStudents, 1);
    });

    test('deleted demo contributes 0', () {
      final contribution = UsageContributionCalculator.demoStudent({
        'studentType': 'demo',
        'isDeleted': true,
      });

      expect(contribution.demoStudents, 0);
    });

    test('normal student contributes 0', () {
      final contribution = UsageContributionCalculator.demoStudent({
        'studentType': 'seat booked',
        'isDeleted': false,
      });

      expect(contribution.demoStudents, 0);
    });
  });

  group('room contribution', () {
    test('existing room contributes 1', () {
      expect(UsageContributionCalculator.room({'roomName': 'A'}).rooms, 1);
    });

    test('deleted or nonexistent room contributes 0', () {
      expect(UsageContributionCalculator.room(null).rooms, 0);
    });
  });

  group('seat contribution', () {
    test('available seat contributes totalSeats 1 and availableSeats 1', () {
      final contribution = UsageContributionCalculator.seat({
        'status': 'empty',
        'studentId': '',
      });

      expect(contribution.totalSeats, 1);
      expect(contribution.allocatedSeats, 0);
      expect(contribution.availableSeats, 1);
    });

    test('allocated seat contributes totalSeats 1 and allocatedSeats 1', () {
      final contribution = UsageContributionCalculator.seat({
        'status': 'paid',
        'studentId': 'student-1',
      });

      expect(contribution.totalSeats, 1);
      expect(contribution.allocatedSeats, 1);
      expect(contribution.availableSeats, 0);
    });

    test('pending or reserved seat is not allocated or automatically available',
        () {
      for (final status in ['pending', 'reserved']) {
        final contribution = UsageContributionCalculator.seat({
          'status': status,
          'studentId': 'student-1',
        });

        expect(contribution.totalSeats, 1);
        expect(contribution.allocatedSeats, 0);
        expect(contribution.availableSeats, 0);
      }
    });

    test('deleted or nonexistent seat contributes zero', () {
      final contribution = UsageContributionCalculator.seat(null);

      expect(contribution.totalSeats, 0);
      expect(contribution.allocatedSeats, 0);
      expect(contribution.availableSeats, 0);
    });
  });

  group('shift contribution', () {
    test('active shift contributes 1', () {
      expect(UsageContributionCalculator.shift({'isActive': true}).activeShifts,
          1);
    });

    test('inactive shift contributes 0', () {
      expect(
          UsageContributionCalculator.shift({'isActive': false}).activeShifts,
          0);
    });

    test('deleted or nonexistent shift contributes 0', () {
      expect(UsageContributionCalculator.shift(null).activeShifts, 0);
    });
  });

  group('deltas', () {
    test('add, update, delete and restore deltas', () {
      expect(
        UsageDeltaCalculator.roomDelta(oldData: null, newData: {'id': 'r'})
            .rooms,
        1,
      );
      expect(
        UsageDeltaCalculator.roomDelta(oldData: {'id': 'r'}, newData: null)
            .rooms,
        -1,
      );
      expect(
        UsageDeltaCalculator.demoStudentDelta(
          oldData: {'studentType': 'demo', 'isDeleted': true},
          newData: {'studentType': 'demo', 'isDeleted': false},
        ).demoStudents,
        1,
      );
    });

    test('allocated-to-available and available-to-allocated transitions', () {
      final allocatedToAvailable = UsageDeltaCalculator.seatDelta(
        oldData: {'status': 'paid', 'studentId': 's1'},
        newData: {'status': 'empty', 'studentId': ''},
      );
      final availableToAllocated = UsageDeltaCalculator.seatDelta(
        oldData: {'status': 'empty', 'studentId': ''},
        newData: {'status': 'booked', 'studentId': 's1'},
      );

      expect(allocatedToAvailable.allocatedSeats, -1);
      expect(allocatedToAvailable.availableSeats, 1);
      expect(availableToAllocated.allocatedSeats, 1);
      expect(availableToAllocated.availableSeats, -1);
    });

    test('active-to-inactive shift transition', () {
      final delta = UsageDeltaCalculator.shiftDelta(
        oldData: {'isActive': true},
        newData: {'isActive': false},
      );

      expect(delta.activeShifts, -1);
    });
  });

  group('monthly helpers', () {
    test('trusted timestamp generates deterministic YYYYMM', () {
      final clock = FixedTrustedUsageClock(DateTime.utc(2026, 7, 31, 23, 59));

      expect(clock.currentPeriodKey(), '202607');
    });

    test('expense creation counts 1 and non-create operations count 0', () {
      final create = MonthlyUsageContributionCalculator.expenseOperation(
        periodKey: '202607',
        operation: UsageOperationKind.create,
        data: {'createdAt': DateTime.utc(2026, 7, 18)},
      );
      final edit = MonthlyUsageContributionCalculator.expenseOperation(
        periodKey: '202607',
        operation: UsageOperationKind.update,
        data: {'createdAt': DateTime.utc(2026, 7, 18)},
      );
      final delete = MonthlyUsageContributionCalculator.expenseOperation(
        periodKey: '202607',
        operation: UsageOperationKind.delete,
        data: {'createdAt': DateTime.utc(2026, 7, 18)},
      );

      expect(create.expenseEntriesThisMonth, 1);
      expect(edit.expenseEntriesThisMonth, 0);
      expect(delete.expenseEntriesThisMonth, 0);
    });

    test('fee transaction creation counts 1 and reversal counts 0', () {
      final data = {
        'studentId': 'student-1',
        'amount': 500,
        'paymentStatus': 'partial',
        'createdAt': DateTime.utc(2026, 7, 18),
      };
      final create = MonthlyUsageContributionCalculator.feeTransactionOperation(
        periodKey: '202607',
        operation: UsageOperationKind.create,
        data: data,
      );
      final reversal =
          MonthlyUsageContributionCalculator.feeTransactionOperation(
        periodKey: '202607',
        operation: UsageOperationKind.reversal,
        data: data,
      );

      expect(create.feePaymentsThisMonth, 1);
      expect(reversal.feePaymentsThisMonth, 0);
    });
  });
}
