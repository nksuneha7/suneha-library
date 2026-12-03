import 'dart:async';

import 'package:my123/models/deleted_student_record.dart';
import 'package:my123/models/student_model.dart';
import 'package:my123/services/deleted_student_restore_service.dart';
import 'package:my123/services/seat_assignment_service.dart';

class FakeDeletedStudentRestoreDataSource
    implements DeletedStudentRestoreDataSource {
  List<DeletedStudentRecord> records = const [];
  List<RestoreShiftOption> shifts = const [];
  List<RestoreRoomOption> rooms = const [];
  List<RestoreSeatOption> seats = const [];
  StudentModel? student;
  StudentModel? assignedStudent;
  StudentRestoreResult restoreResult = const StudentRestoreResult(
    studentId: 'student-1',
    status: StudentRestoreStatus.restoredWithAssignment,
    assignmentId: 'shift-1__seat-1',
  );
  Completer<StudentRestoreResult>? restoreCompleter;
  Completer<StudentModel?>? assignCompleter;
  Object? restoreError;
  Object? assignError;
  int restoreCalls = 0;
  int assignCalls = 0;
  int seatLoadCalls = 0;
  String? requestedRoomId;
  String? requestedShiftId;
  StudentModel? studentPassedToAssignment;

  @override
  Future<DeletedStudentPage> loadDeletedStudents({
    int limit = 25,
    Object? startAfter,
  }) async {
    return DeletedStudentPage(
      items: records,
      nextCursor: null,
      hasMore: false,
    );
  }

  @override
  Future<StudentRestoreResult> restoreStudent(String studentId) async {
    restoreCalls++;
    if (restoreError != null) throw restoreError!;
    final pending = restoreCompleter;
    if (pending != null) return pending.future;
    return restoreResult;
  }

  @override
  Future<StudentModel?> loadStudent(String studentId) async => student;

  @override
  Future<List<RestoreShiftOption>> loadActiveShifts() async => shifts;

  @override
  Future<List<RestoreRoomOption>> loadRooms() async => rooms;

  @override
  Future<List<RestoreSeatOption>> loadAvailableSeats({
    required String roomId,
    required String shiftId,
  }) async {
    seatLoadCalls++;
    requestedRoomId = roomId;
    requestedShiftId = shiftId;
    return seats;
  }

  @override
  Future<StudentModel?> assignRestoredStudent({
    required StudentModel student,
    required RestoreShiftOption shift,
    required RestoreRoomOption room,
    required RestoreSeatOption seat,
  }) async {
    assignCalls++;
    studentPassedToAssignment = student;
    if (assignError != null) throw assignError!;
    final pending = assignCompleter;
    if (pending != null) return pending.future;
    return assignedStudent ?? student;
  }
}

DeletedStudentRecord testDeletedStudent({
  String id = 'student-1',
  String name = 'Rahul Kumar',
  String code = 'STD-0001',
  bool isStudent = true,
}) {
  return DeletedStudentRecord(
    id: id,
    isStudentRecord: isStudent,
    studentName: name,
    studentCode: code,
    phoneNumber: '9876543210',
    deletedAt: DateTime.utc(2026, 8, 1),
    roomName: 'Room A',
    seatLabel: '12',
    shiftName: 'Morning',
    pendingFee: 200,
    studentTypeLabel: 'Seat Student',
  );
}

StudentModel testRestoredStudent() {
  return StudentModel.empty().copyWith(
    id: 'student-1',
    studentName: 'Rahul Kumar',
    studentCode: 'STD-0001',
    studentCodeNumber: 1,
    phoneNumber: '9876543210',
    studentType: 'booked',
    feeAmount: 700,
    currentCycleFee: 700,
    feeMode: StudentModel.feeModeShiftDefault,
    pendingFeeAmount: 200,
    advanceBalance: 100,
    totalPaid: 1400,
    dueDate: '10/08/2026',
    validityDays: 30,
  );
}
