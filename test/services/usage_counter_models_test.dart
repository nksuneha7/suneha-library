import 'package:flutter_test/flutter_test.dart';
import 'package:my123/services/usage_counters/usage_counter_models.dart';

void main() {
  group('CurrentUsageCounters', () {
    test('missing fields default safely', () {
      final counters = CurrentUsageCounters.fromMap({});

      expect(counters.schemaVersion, CurrentUsageCounters.currentSchemaVersion);
      expect(counters.demoStudents, 0);
      expect(counters.rooms, 0);
      expect(counters.totalSeats, 0);
      expect(counters.allocatedSeats, 0);
      expect(counters.availableSeats, 0);
      expect(counters.activeShifts, 0);
    });

    test('negative current counters clamp to zero', () {
      final counters = CurrentUsageCounters.fromMap({
        'demoStudents': -1,
        'rooms': -2,
        'totalSeats': -3,
        'allocatedSeats': -4,
        'availableSeats': -5,
        'activeShifts': -6,
      });

      expect(counters.demoStudents, 0);
      expect(counters.rooms, 0);
      expect(counters.totalSeats, 0);
      expect(counters.allocatedSeats, 0);
      expect(counters.availableSeats, 0);
      expect(counters.activeShifts, 0);
    });

    test('serialization round trip', () {
      final source = CurrentUsageCounters(
        demoStudents: 2,
        rooms: 3,
        totalSeats: 20,
        allocatedSeats: 8,
        availableSeats: 10,
        activeShifts: 4,
        updatedAt: DateTime.utc(2026, 7, 18),
        lastReconciledAt: DateTime.utc(2026, 7, 18, 1),
      );

      final restored = CurrentUsageCounters.fromMap(source.toMap());

      expect(restored, source);
    });
  });

  group('MonthlyUsageCounters', () {
    test('negative monthly counters clamp to zero', () {
      final counters = MonthlyUsageCounters.fromMap({
        'periodKey': '202607',
        'expenseEntriesThisMonth': -10,
        'feePaymentsThisMonth': -20,
      });

      expect(counters.periodKey, '202607');
      expect(counters.expenseEntriesThisMonth, 0);
      expect(counters.feePaymentsThisMonth, 0);
    });

    test('serialization round trip', () {
      final source = MonthlyUsageCounters(
        periodKey: '202607',
        expenseEntriesThisMonth: 6,
        feePaymentsThisMonth: 9,
        createdAt: DateTime.utc(2026, 7),
        updatedAt: DateTime.utc(2026, 7, 18),
        lastReconciledAt: DateTime.utc(2026, 7, 18, 2),
      );

      final restored = MonthlyUsageCounters.fromMap(source.toMap());

      expect(restored, source);
    });
  });
}
