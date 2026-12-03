import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my123/models/deleted_student_record.dart';

void main() {
  group('DeletedStudentRecord', () {
    test('parses canonical Student archive without exposing technical IDs', () {
      final record = DeletedStudentRecord.fromMap('student-1', {
        'module': 'students',
        'studentName': 'Rahul Kumar',
        'studentCode': 'STD-0001',
        'phoneNumber': '9876543210',
        'deletedAt': Timestamp.fromDate(DateTime.utc(2026, 8, 1)),
        'roomName': 'Room A',
        'seatId': '12',
        'seatDocId': 'technical-seat-document-id',
        'shiftName': 'Morning',
        'shiftId': 'technical-shift-id',
        'pendingFee': 200,
        'studentType': 'booked',
      });

      expect(record.isStudentRecord, isTrue);
      expect(record.studentCode, 'STD-0001');
      expect(record.seatLabel, '12');
      expect(record.shiftName, 'Morning');
      expect(record.pendingFee, 200);
      expect(record.deletedDateLabel, '01/08/2026');
      expect(record.studentTypeLabel, 'Seat Student');
    });

    test('legacy Student archive uses safe display fallbacks', () {
      final record = DeletedStudentRecord.fromMap('legacy-student', {
        'studentName': 'Legacy Student',
        'studentType': 'demo',
        'previousAssignmentSnapshot': {
          'roomName': 'Old Room',
          'seatId': '4',
          'shiftName': 'Old Shift',
        },
      });

      expect(record.isStudentRecord, isTrue);
      expect(record.studentCode, 'Student Code unavailable');
      expect(record.phoneNumber, 'Mobile unavailable');
      expect(record.roomName, 'Old Room');
      expect(record.seatLabel, '4');
      expect(record.shiftName, 'Old Shift');
      expect(record.deletedDateLabel, 'Date unavailable');
      expect(record.pendingFee, isNull);
    });

    test('unrelated deleted module is not classified as a Student', () {
      final record = DeletedStudentRecord.fromMap('expense-1', {
        'module': 'expenses',
        'studentName': 'Text from a malformed expense',
      });

      expect(record.isStudentRecord, isFalse);
    });
  });
}
