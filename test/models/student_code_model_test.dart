import 'package:flutter_test/flutter_test.dart';
import 'package:my123/models/student_model.dart';

void main() {
  test('legacy Student without code remains readable', () {
    final student = StudentModel.fromMap('legacy', {
      'studentName': 'Legacy Student',
      'studentType': 'booked',
      'feeAmount': 500,
    });
    expect(student.studentCode, isEmpty);
    expect(student.studentCodeNumber, 0);
  });

  test('edit and Seat/Shift copy preserve immutable Student Code', () {
    final student = StudentModel.fromMap('student-1', {
      'studentCode': 'STD-0042',
      'studentCodeNumber': 42,
      'studentName': 'Amit',
      'studentType': 'booked',
      'seatDocId': 'seat-1',
      'seatId': 'S-1',
      'shiftId': 'morning',
      'feeAmount': 700,
    });
    final changed = student.copyWith(
      studentName: 'Amit Kumar',
      seatDocId: 'seat-2',
      shiftId: 'evening',
    );
    expect(changed.studentCode, 'STD-0042');
    expect(changed.studentCodeNumber, 42);
    expect(changed.toMapForUpdate(), isNot(contains('studentCode')));
  });
}
