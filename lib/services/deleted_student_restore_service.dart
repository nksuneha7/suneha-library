import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/deleted_student_record.dart';
import '../models/seat_assignment_model.dart';
import '../models/student_model.dart';
import 'firestore_service.dart';
import 'seat_assignment_service.dart';

class DeletedStudentPage {
  const DeletedStudentPage({
    required this.items,
    required this.nextCursor,
    required this.hasMore,
  });

  final List<DeletedStudentRecord> items;
  final Object? nextCursor;
  final bool hasMore;
}

class RestoreShiftOption {
  const RestoreShiftOption({
    required this.id,
    required this.name,
    required this.startTime,
    required this.endTime,
  });

  final String id;
  final String name;
  final String startTime;
  final String endTime;

  String get label => '$name ($startTime - $endTime)';
}

class RestoreRoomOption {
  const RestoreRoomOption({required this.id, required this.name});

  final String id;
  final String name;
}

class RestoreSeatOption {
  const RestoreSeatOption({
    required this.id,
    required this.roomId,
    required this.label,
  });

  final String id;
  final String roomId;
  final String label;
}

abstract class DeletedStudentRestoreDataSource {
  Future<DeletedStudentPage> loadDeletedStudents({
    int limit = 25,
    Object? startAfter,
  });

  Future<StudentRestoreResult> restoreStudent(String studentId);

  Future<StudentModel?> loadStudent(String studentId);

  Future<List<RestoreShiftOption>> loadActiveShifts();

  Future<List<RestoreRoomOption>> loadRooms();

  Future<List<RestoreSeatOption>> loadAvailableSeats({
    required String roomId,
    required String shiftId,
  });

  Future<StudentModel?> assignRestoredStudent({
    required StudentModel student,
    required RestoreShiftOption shift,
    required RestoreRoomOption room,
    required RestoreSeatOption seat,
  });
}

class FirebaseDeletedStudentRestoreDataSource
    implements DeletedStudentRestoreDataSource {
  FirebaseDeletedStudentRestoreDataSource({FirestoreService? firestoreService})
      : _service = firestoreService ?? FirestoreService.instance;

  final FirestoreService _service;

  @override
  Future<DeletedStudentPage> loadDeletedStudents({
    int limit = 25,
    Object? startAfter,
  }) async {
    Query<Map<String, dynamic>> query = _service.deletedRecordsRef
        .where('module', isEqualTo: 'students')
        .limit(limit);
    if (startAfter is DocumentSnapshot<Map<String, dynamic>>) {
      query = query.startAfterDocument(startAfter);
    }
    final snapshot = await query.get(const GetOptions(source: Source.server));
    final items = snapshot.docs
        .map(
          (document) => DeletedStudentRecord.fromMap(
            document.id,
            document.data(),
          ),
        )
        .where((record) => record.isStudentRecord)
        .toList(growable: false)
      ..sort((left, right) {
        final leftDate =
            left.deletedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
        final rightDate =
            right.deletedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
        return rightDate.compareTo(leftDate);
      });
    return DeletedStudentPage(
      items: items,
      nextCursor: snapshot.docs.isEmpty ? startAfter : snapshot.docs.last,
      hasMore: snapshot.docs.length == limit,
    );
  }

  @override
  Future<StudentRestoreResult> restoreStudent(String studentId) {
    return _service.restoreStudent(studentId);
  }

  @override
  Future<StudentModel?> loadStudent(String studentId) {
    return _service.getStudentById(studentId);
  }

  @override
  Future<List<RestoreShiftOption>> loadActiveShifts() async {
    final snapshot = await _service.shiftsRef
        .where('isActive', isEqualTo: true)
        .get(const GetOptions(source: Source.server));
    final shifts = <RestoreShiftOption>[];
    for (final document in snapshot.docs) {
      final data = document.data();
      final name = _text(data['shiftName']);
      final start = _text(data['startTime']);
      final end = _text(data['endTime']);
      if (name.isEmpty || start.isEmpty || end.isEmpty) continue;
      try {
        ShiftTimeRange.parse(start: start, end: end);
      } on FormatException {
        continue;
      }
      shifts.add(
        RestoreShiftOption(
          id: document.id,
          name: name,
          startTime: start,
          endTime: end,
        ),
      );
    }
    shifts.sort((left, right) => left.name.compareTo(right.name));
    return List<RestoreShiftOption>.unmodifiable(shifts);
  }

  @override
  Future<List<RestoreRoomOption>> loadRooms() async {
    final snapshot = await _service.roomsRef.get(
      const GetOptions(source: Source.server),
    );
    final rooms = <RestoreRoomOption>[];
    for (final document in snapshot.docs) {
      final data = document.data();
      if (data['isActive'] == false) continue;
      final name = _text(data['roomName']);
      if (name.isEmpty) continue;
      rooms.add(RestoreRoomOption(id: document.id, name: name));
    }
    rooms.sort((left, right) => left.name.compareTo(right.name));
    return List<RestoreRoomOption>.unmodifiable(rooms);
  }

  @override
  Future<List<RestoreSeatOption>> loadAvailableSeats({
    required String roomId,
    required String shiftId,
  }) async {
    final seats = await _service.availableSeatsForShift(
      roomId: roomId,
      shiftId: shiftId,
    );
    return seats
        .map(
          (seat) => RestoreSeatOption(
            id: _text(seat['seatDocId']).isNotEmpty
                ? _text(seat['seatDocId'])
                : _text(seat['id']),
            roomId: _text(seat['roomId']),
            label: _seatLabel(seat),
          ),
        )
        .where(
          (seat) =>
              seat.id.isNotEmpty &&
              seat.roomId == roomId &&
              seat.label.isNotEmpty,
        )
        .toList(growable: false);
  }

  @override
  Future<StudentModel?> assignRestoredStudent({
    required StudentModel student,
    required RestoreShiftOption shift,
    required RestoreRoomOption room,
    required RestoreSeatOption seat,
  }) async {
    await _service.changeStudentSeat(
      studentId: student.id,
      studentName: student.studentName,
      studentMobile: student.phoneNumber,
      oldRoomId: student.roomId,
      oldSeatId: student.seatDocId,
      oldSeatNo: student.seatId,
      oldRoomName: student.roomName,
      newRoomId: room.id,
      newRoomName: room.name,
      newSeatId: seat.id,
      newSeatNo: seat.label,
      shiftId: shift.id,
    );
    return _service.getStudentById(student.id);
  }

  static String _seatLabel(Map<String, dynamic> map) {
    for (final key in const ['seatNo', 'sheetNo', 'seatLabel', 'seatId']) {
      final value = _text(map[key]);
      if (value.isNotEmpty) return value;
    }
    return '';
  }

  static String _text(dynamic value) {
    final text = value?.toString().trim() ?? '';
    return text.toLowerCase() == 'null' ? '' : text;
  }
}
