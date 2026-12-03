import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/seat_assignment_model.dart';
import 'student_code_service.dart';

class SeatAssignmentMigrationConflict {
  const SeatAssignmentMigrationConflict({
    required this.type,
    required this.studentId,
    required this.message,
  });

  final String type;
  final String studentId;
  final String message;
}

class SeatAssignmentMigrationReport {
  const SeatAssignmentMigrationReport({
    required this.studentCodeMapping,
    required this.conflicts,
    required this.highestCodeNumber,
  });

  final Map<String, String> studentCodeMapping;
  final List<SeatAssignmentMigrationConflict> conflicts;
  final int highestCodeNumber;

  bool get canApply => conflicts.isEmpty;
}

class SeatAssignmentMigrationService {
  const SeatAssignmentMigrationService();

  SeatAssignmentMigrationReport dryRun({
    required Iterable<Map<String, dynamic>> students,
    required Iterable<Map<String, dynamic>> deletedStudents,
    required Map<String, Map<String, dynamic>> shifts,
    required Map<String, Map<String, dynamic>> seats,
  }) {
    final records = <Map<String, dynamic>>[
      ...students.map(Map<String, dynamic>.from),
      ...deletedStudents.map(
        (record) => Map<String, dynamic>.from(record)..['isDeleted'] = true,
      ),
    ]..sort(_compareStudentRecords);

    final mapping = <String, String>{};
    final conflicts = <SeatAssignmentMigrationConflict>[];
    var highest = 0;
    for (final record in records) {
      final id = _id(record);
      final existingNumber = _intValue(record['studentCodeNumber']);
      final existingCode = (record['studentCode'] ?? '').toString().trim();
      if (existingNumber > 0 &&
          existingCode == StudentCodeService.format(existingNumber)) {
        if (mapping.containsValue(existingCode)) {
          conflicts.add(SeatAssignmentMigrationConflict(
            type: 'duplicate_student_code',
            studentId: id,
            message: '$existingCode is already assigned.',
          ));
        }
        mapping[id] = existingCode;
        if (existingNumber > highest) highest = existingNumber;
      }
    }

    for (final record in records) {
      final id = _id(record);
      if (mapping.containsKey(id)) continue;
      highest += 1;
      mapping[id] = StudentCodeService.format(highest);
    }

    final occupiedBySeat = <String, List<_DryAssignment>>{};
    for (final record in records.where((item) => item['isDeleted'] != true)) {
      final studentId = _id(record);
      final seatId = (record['seatDocId'] ?? '').toString().trim();
      final shiftId = (record['shiftId'] ?? '').toString().trim();
      if (seatId.isEmpty && shiftId.isEmpty) continue;
      if (seatId.isEmpty || !seats.containsKey(seatId)) {
        conflicts.add(SeatAssignmentMigrationConflict(
          type: 'missing_seat',
          studentId: studentId,
          message: 'The referenced physical Seat does not exist.',
        ));
        continue;
      }
      final shift = shifts[shiftId];
      if (shiftId.isEmpty || shift == null) {
        conflicts.add(SeatAssignmentMigrationConflict(
          type: 'missing_shift',
          studentId: studentId,
          message: 'The referenced manually-created Shift does not exist.',
        ));
        continue;
      }
      if (shift['isActive'] != true) {
        conflicts.add(SeatAssignmentMigrationConflict(
          type: 'inactive_shift',
          studentId: studentId,
          message: 'The referenced Shift is inactive.',
        ));
        continue;
      }
      ShiftTimeRange range;
      try {
        range = ShiftTimeRange.parse(
          start: (shift['startTime'] ?? '').toString(),
          end: (shift['endTime'] ?? '').toString(),
        );
      } on FormatException {
        conflicts.add(SeatAssignmentMigrationConflict(
          type: 'invalid_shift_time',
          studentId: studentId,
          message: 'The referenced Shift has an invalid time range.',
        ));
        continue;
      }

      final assignments = occupiedBySeat.putIfAbsent(seatId, () => []);
      for (final existing in assignments) {
        if (existing.shiftId == shiftId) {
          conflicts.add(SeatAssignmentMigrationConflict(
            type: 'duplicate_seat_shift',
            studentId: studentId,
            message: 'Another Student already uses this Seat and Shift.',
          ));
        } else if (existing.range.overlaps(range)) {
          conflicts.add(SeatAssignmentMigrationConflict(
            type: 'overlapping_seat_shift',
            studentId: studentId,
            message: 'Another Student uses this Seat during an overlapping Shift.',
          ));
        }
      }
      assignments.add(_DryAssignment(shiftId: shiftId, range: range));
    }

    for (final entry in seats.entries) {
      final legacyStudentId = (entry.value['studentId'] ?? '').toString().trim();
      if (legacyStudentId.isEmpty) continue;
      final matching = records
          .where((record) => _id(record) == legacyStudentId)
          .toList(growable: false);
      if (matching.isEmpty) {
        conflicts.add(SeatAssignmentMigrationConflict(
          type: 'orphan_legacy_seat',
          studentId: legacyStudentId,
          message: 'Seat ${entry.key} references a missing Student.',
        ));
      } else {
        final studentSeatId =
            (matching.first['seatDocId'] ?? '').toString().trim();
        if (studentSeatId.isNotEmpty && studentSeatId != entry.key) {
          conflicts.add(SeatAssignmentMigrationConflict(
            type: 'legacy_seat_mismatch',
            studentId: legacyStudentId,
            message:
                'Seat ${entry.key} and the Student record reference different physical Seats.',
          ));
        }
      }
    }

    return SeatAssignmentMigrationReport(
      studentCodeMapping: Map.unmodifiable(mapping),
      conflicts: List.unmodifiable(conflicts),
      highestCodeNumber: highest,
    );
  }
}

class _DryAssignment {
  const _DryAssignment({required this.shiftId, required this.range});

  final String shiftId;
  final ShiftTimeRange range;
}

String _id(Map<String, dynamic> value) =>
    (value['id'] ?? value['originalId'] ?? '').toString().trim();

int _compareStudentRecords(Map<String, dynamic> left, Map<String, dynamic> right) {
  final byTime = _milliseconds(left['createdAt'])
      .compareTo(_milliseconds(right['createdAt']));
  return byTime != 0 ? byTime : _id(left).compareTo(_id(right));
}

int _milliseconds(dynamic value) {
  if (value is Timestamp) return value.millisecondsSinceEpoch;
  if (value is DateTime) return value.millisecondsSinceEpoch;
  if (value is int) return value;
  return DateTime.tryParse(value?.toString() ?? '')?.millisecondsSinceEpoch ?? 0;
}

int _intValue(dynamic value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '') ?? 0;
}
