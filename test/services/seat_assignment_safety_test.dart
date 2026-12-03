import 'package:flutter_test/flutter_test.dart';
import 'package:my123/services/seat_assignment_service.dart';
import 'package:my123/services/shift_schedule_update_service.dart';

void main() {
  test('Seat move strips identity and finance fields from an unsafe patch', () {
    final result = sanitizeAssignmentMovePatch(
      <String, dynamic>{
        'studentName': 'Updated name',
        'studentCode': 'STD-9999',
        'studentCodeLower': 'std-9999',
        'studentCodeNumber': 9999,
        'currentCycleFee': 900,
        'feeAmount': 800,
        'feeMode': 'custom',
        'pendingFee': 700,
        'advanceBalance': 600,
        'totalPaid': 500,
        'nextDueDate': 'changed',
        'receipts': <Object>[],
        'lastSeatChange': const <String, Object>{'seat': 'S-2'},
      },
      preserveFinancialFields: true,
    );

    expect(result['studentName'], 'Updated name');
    expect(result['lastSeatChange'], isNotNull);
    expect(result, isNot(contains('studentCode')));
    expect(result, isNot(contains('currentCycleFee')));
    expect(result, isNot(contains('feeAmount')));
    expect(result, isNot(contains('feeMode')));
    expect(result, isNot(contains('pendingFee')));
    expect(result, isNot(contains('advanceBalance')));
    expect(result, isNot(contains('totalPaid')));
    expect(result, isNot(contains('nextDueDate')));
    expect(result, isNot(contains('receipts')));
  });

  test('general Student edit may retain explicit non-identity fee fields', () {
    final result = sanitizeAssignmentMovePatch(
      <String, dynamic>{
        'studentCode': 'STD-9999',
        'feeAmount': 800,
        'feeMode': 'custom',
      },
      preserveFinancialFields: false,
    );

    expect(result, isNot(contains('studentCode')));
    expect(result['feeAmount'], 800);
    expect(result['feeMode'], 'custom');
  });

  test('restore result exposes an explicit reassignment-required state', () {
    const result = StudentRestoreResult(
      studentId: 'student-1',
      status: StudentRestoreStatus.reassignmentRequired,
      assignmentId: '',
    );

    expect(result.reassignmentRequired, isTrue);
    expect(result.ownerMessage, contains('new Room, Seat or Shift'));
  });

  test('Shift timing conflict message reports the affected assignment count',
      () {
    const error = ShiftScheduleConflictException(3);

    expect(error.message, contains('3 existing Seat assignments'));
    expect(error.message, contains('move the affected Students first'));
  });

  test('Shift schedule chunks stay comfortably below transaction limits', () {
    expect(
        ShiftScheduleUpdateService.assignmentChunkSize, lessThanOrEqualTo(35));
  });
}
