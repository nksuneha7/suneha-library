import 'package:flutter_test/flutter_test.dart';
import 'package:my123/models/seat_assignment_model.dart';

void main() {
  group('Shift time overlap', () {
    ShiftTimeRange range(String start, String end) =>
        ShiftTimeRange.parse(start: start, end: end);

    test('same and partially overlapping ranges conflict', () {
      expect(
          range('8:00 AM', '12:00 PM').overlaps(range('8:00 AM', '12:00 PM')),
          isTrue);
      expect(
          range('8:00 AM', '12:00 PM').overlaps(range('11:00 AM', '2:00 PM')),
          isTrue);
    });

    test('adjacent and non-overlapping ranges are allowed', () {
      expect(
          range('8:00 AM', '12:00 PM').overlaps(range('12:00 PM', '4:00 PM')),
          isFalse);
      expect(range('8:00 AM', '12:00 PM').overlaps(range('4:00 PM', '8:00 PM')),
          isFalse);
    });

    test('overnight ranges overlap on both sides of midnight', () {
      final night = range('10:00 PM', '2:00 AM');
      expect(night.overlaps(range('11:00 PM', '11:30 PM')), isTrue);
      expect(night.overlaps(range('1:00 AM', '3:00 AM')), isTrue);
      expect(night.overlaps(range('2:00 AM', '6:00 AM')), isFalse);
    });
  });

  test('assignment IDs are deterministic per Shift and physical Seat', () {
    expect(seatAssignmentId('morning', 'seat-1'), 'morning__seat-1');
  });

  test('shared schedule helper blocks same Shift and overlapping time', () {
    final morning = SeatScheduleEntry(
      assignmentId: 'morning__seat-1',
      studentId: 'student-1',
      shiftId: 'morning',
      range: ShiftTimeRange.parse(start: '8:00 AM', end: '12:00 PM'),
    );
    expect(
      hasSeatScheduleConflict(
        existing: [morning],
        requestedShiftId: 'morning',
        requestedRange: ShiftTimeRange.parse(start: '4:00 PM', end: '8:00 PM'),
      ),
      isTrue,
    );
    expect(
      hasSeatScheduleConflict(
        existing: [morning],
        requestedShiftId: 'overlap',
        requestedRange: ShiftTimeRange.parse(start: '11:00 AM', end: '2:00 PM'),
      ),
      isTrue,
    );
    expect(
      hasSeatScheduleConflict(
        existing: [morning],
        requestedShiftId: 'evening',
        requestedRange: ShiftTimeRange.parse(start: '4:00 PM', end: '8:00 PM'),
      ),
      isFalse,
    );
  });

  test('pending Shift edit range participates in assignment conflicts', () {
    final entry = SeatScheduleEntry.fromMap('morning__seat-1', {
      'studentId': 'student-1',
      'shiftId': 'morning',
      'startMinutes': 480,
      'endMinutes': 720,
      'pendingStartMinutes': 600,
      'pendingEndMinutes': 840,
      'pendingOperationId': 'operation-1',
    });
    expect(
      hasSeatScheduleConflict(
        existing: [entry],
        requestedShiftId: 'afternoon',
        requestedRange: const ShiftTimeRange(
          startMinutes: 780,
          endMinutes: 900,
        ),
      ),
      isTrue,
    );
  });
}
