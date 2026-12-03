import 'package:flutter/foundation.dart';

import '../models/student_model.dart';

enum OwnerDataChangeType {
  studentChanged,
  feePaymentRecorded,
  shiftFeeUpdated,
  seatAssignmentChanged,
  dueCyclesProcessed,
}

class OwnerDataChange {
  final OwnerDataChangeType type;
  final String ownerUid;
  final String? studentId;
  final String? changeId;
  final String? seatId;
  final String? shiftId;
  final StudentModel? updatedStudent;
  final List<StudentModel> updatedStudents;
  final int sequence;

  const OwnerDataChange({
    required this.type,
    required this.ownerUid,
    this.studentId,
    this.changeId,
    this.seatId,
    this.shiftId,
    this.updatedStudent,
    this.updatedStudents = const <StudentModel>[],
    required this.sequence,
  });
}

class OwnerDataChangeNotifier extends ChangeNotifier {
  OwnerDataChangeNotifier._();

  static final OwnerDataChangeNotifier instance = OwnerDataChangeNotifier._();

  OwnerDataChange? lastChange;
  int _sequence = 0;
  String? _lastAssignmentChangeId;

  void clearRuntimeSession() {
    lastChange = null;
    _lastAssignmentChangeId = null;
  }

  void notifyStudentChanged({
    required String ownerUid,
    String? studentId,
  }) {
    lastChange = OwnerDataChange(
      type: OwnerDataChangeType.studentChanged,
      ownerUid: ownerUid,
      studentId: studentId,
      sequence: ++_sequence,
    );
    notifyListeners();
  }

  void notifyFeePaymentRecorded({
    required String ownerUid,
    required String studentId,
    String? feeTransactionId,
    StudentModel? updatedStudent,
  }) {
    lastChange = OwnerDataChange(
      type: OwnerDataChangeType.feePaymentRecorded,
      ownerUid: ownerUid,
      studentId: studentId,
      changeId: feeTransactionId,
      updatedStudent: updatedStudent,
      sequence: ++_sequence,
    );
    notifyListeners();
  }

  void notifyShiftFeeUpdated({
    required String ownerUid,
    required String operationId,
    required Iterable<StudentModel> updatedStudents,
  }) {
    final uniqueStudents = <String, StudentModel>{
      for (final student in updatedStudents) student.id: student,
    }.values.toList(growable: false);
    lastChange = OwnerDataChange(
      type: OwnerDataChangeType.shiftFeeUpdated,
      ownerUid: ownerUid,
      changeId: operationId,
      updatedStudents: uniqueStudents,
      sequence: ++_sequence,
    );
    notifyListeners();
  }

  void notifySeatAssignmentChanged({
    required String ownerUid,
    required String studentId,
    required String changeId,
    String? seatId,
    String? shiftId,
  }) {
    final normalizedChangeId = changeId.trim();
    if (normalizedChangeId.isNotEmpty &&
        normalizedChangeId == _lastAssignmentChangeId) {
      return;
    }
    _lastAssignmentChangeId = normalizedChangeId;
    lastChange = OwnerDataChange(
      type: OwnerDataChangeType.seatAssignmentChanged,
      ownerUid: ownerUid,
      studentId: studentId,
      changeId: normalizedChangeId,
      seatId: seatId,
      shiftId: shiftId,
      sequence: ++_sequence,
    );
    notifyListeners();
  }

  /// Notifies active owner screens when automated billing creates or updates pending dues.
  void notifyDueCyclesProcessed({
    required String ownerUid,
    required int processedCount,
  }) {
    if (ownerUid.trim().isEmpty || processedCount <= 0) return;
    final nextSequence = ++_sequence;
    lastChange = OwnerDataChange(
      type: OwnerDataChangeType.dueCyclesProcessed,
      ownerUid: ownerUid,
      changeId: 'due-cycles:$processedCount:$nextSequence',
      sequence: nextSequence,
    );
    notifyListeners();
  }
}
