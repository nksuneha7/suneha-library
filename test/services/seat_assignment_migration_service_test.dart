import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my123/services/seat_assignment_migration_service.dart';

void main() {
  const service = SeatAssignmentMigrationService();
  final shifts = <String, Map<String, dynamic>>{
    'morning': {
      'isActive': true,
      'startTime': '8:00 AM',
      'endTime': '12:00 PM',
    },
    'evening': {
      'isActive': true,
      'startTime': '4:00 PM',
      'endTime': '8:00 PM',
    },
    'overlap': {
      'isActive': true,
      'startTime': '11:00 AM',
      'endTime': '2:00 PM',
    },
  };
  final seats = <String, Map<String, dynamic>>{
    'seat-1': {'roomId': 'room-1', 'studentId': ''},
  };

  Map<String, dynamic> student(
    String id,
    int created, {
    String shiftId = '',
    String seatId = '',
  }) => <String, dynamic>{
        'id': id,
        'createdAt': Timestamp.fromMillisecondsSinceEpoch(created),
        'shiftId': shiftId,
        'seatDocId': seatId,
        'pendingFee': 200,
        'totalPaid': 300,
      };

  test('dry-run mapping is deterministic and never mutates financial data', () {
    final input = [student('later', 2), student('first', 1)];
    final before = input.map(Map<String, dynamic>.from).toList();
    final first = service.dryRun(
      students: input,
      deletedStudents: const [],
      shifts: shifts,
      seats: seats,
    );
    final second = service.dryRun(
      students: input,
      deletedStudents: const [],
      shifts: shifts,
      seats: seats,
    );
    expect(first.studentCodeMapping, {'first': 'STD-0001', 'later': 'STD-0002'});
    expect(second.studentCodeMapping, first.studentCodeMapping);
    expect(input, before);
  });

  test('deleted Students consume a code number', () {
    final report = service.dryRun(
      students: [student('active', 2)],
      deletedStudents: [student('deleted', 1)..['isDeleted'] = true],
      shifts: shifts,
      seats: seats,
    );
    expect(report.studentCodeMapping['deleted'], 'STD-0001');
    expect(report.studentCodeMapping['active'], 'STD-0002');
    expect(report.conflicts, isEmpty);
  });

  test('detects duplicate and overlapping same-Seat assignments', () {
    final report = service.dryRun(
      students: [
        student('one', 1, shiftId: 'morning', seatId: 'seat-1'),
        student('two', 2, shiftId: 'morning', seatId: 'seat-1'),
        student('three', 3, shiftId: 'overlap', seatId: 'seat-1'),
        student('four', 4, shiftId: 'evening', seatId: 'seat-1'),
      ],
      deletedStudents: const [],
      shifts: shifts,
      seats: seats,
    );
    final types = report.conflicts.map((item) => item.type);
    expect(types, contains('duplicate_seat_shift'));
    expect(types, contains('overlapping_seat_shift'));
  });

  test('detects missing Shift, missing Seat and orphan legacy reference', () {
    final report = service.dryRun(
      students: [
        student('missing-shift', 1, shiftId: 'missing', seatId: 'seat-1'),
        student('missing-seat', 2, shiftId: 'morning', seatId: 'seat-2'),
      ],
      deletedStudents: const [],
      shifts: shifts,
      seats: {
        ...seats,
        'legacy': {'studentId': 'orphan'},
      },
    );
    final types = report.conflicts.map((item) => item.type);
    expect(types, containsAll(['missing_shift', 'missing_seat', 'orphan_legacy_seat']));
  });

  test('detects a mismatched legacy Seat reference', () {
    final report = service.dryRun(
      students: [
        student('student-1', 1, shiftId: 'morning', seatId: 'seat-1'),
      ],
      deletedStudents: const [],
      shifts: shifts,
      seats: {
        ...seats,
        'seat-2': {'studentId': 'student-1'},
      },
    );
    expect(
      report.conflicts.map((item) => item.type),
      contains('legacy_seat_mismatch'),
    );
  });
}
