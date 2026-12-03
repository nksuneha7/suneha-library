import 'package:flutter_test/flutter_test.dart';
import 'package:my123/services/trusted_due_date_policy.dart';

void main() {
  test('phone date cannot make a future server due date pending', () {
    final trustedNow = DateTime.utc(2026, 7, 27, 23, 59);
    final futureDue = DateTime(2026, 7, 28);

    expect(isDueAt(dueDate: futureDue, trustedNowUtc: trustedNow), isFalse);
  });

  test('due transition is valid at the UTC date boundary', () {
    final due = DateTime(2026, 7, 28);

    expect(
      isDueAt(
        dueDate: due,
        trustedNowUtc: DateTime.utc(2026, 7, 28),
      ),
      isTrue,
    );
  });

  test('trusted overdue days do not change with a phone clock input', () {
    final due = DateTime(2026, 7, 20);
    final trustedNow = DateTime.utc(2026, 7, 27, 18);

    expect(
      overdueDaysAt(dueDate: due, trustedNowUtc: trustedNow),
      7,
    );
  });

  test('future due dates never produce negative overdue days', () {
    expect(
      overdueDaysAt(
        dueDate: DateTime(2026, 8, 1),
        trustedNowUtc: DateTime.utc(2026, 7, 27),
      ),
      0,
    );
  });
}
