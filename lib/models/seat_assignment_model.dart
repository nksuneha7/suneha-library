import 'package:cloud_firestore/cloud_firestore.dart';

class ShiftTimeRange {
  const ShiftTimeRange({
    required this.startMinutes,
    required this.endMinutes,
  });

  final int startMinutes;
  final int endMinutes;

  bool get crossesMidnight => endMinutes <= startMinutes;

  static ShiftTimeRange parse({
    required String start,
    required String end,
  }) {
    final startMinutes = _parseMinutes(start);
    final endMinutes = _parseMinutes(end);
    if (startMinutes == endMinutes) {
      throw const FormatException('A Shift must have a non-zero duration.');
    }
    return ShiftTimeRange(
      startMinutes: startMinutes,
      endMinutes: endMinutes,
    );
  }

  bool overlaps(ShiftTimeRange other) {
    for (final left in _segments) {
      for (final right in other._segments) {
        if (left.$1 < right.$2 && right.$1 < left.$2) return true;
      }
    }
    return false;
  }

  List<(int, int)> get _segments => crossesMidnight
      ? <(int, int)>[(startMinutes, 1440), (0, endMinutes)]
      : <(int, int)>[(startMinutes, endMinutes)];

  static int _parseMinutes(String raw) {
    final text = raw.trim().toUpperCase();
    final match =
        RegExp(r'^(\d{1,2}):(\d{2})(?:\s*([AP]M))?$').firstMatch(text);
    if (match == null) throw FormatException('Invalid Shift time: $raw');
    var hour = int.parse(match.group(1)!);
    final minute = int.parse(match.group(2)!);
    final period = match.group(3);
    if (minute > 59) throw FormatException('Invalid Shift time: $raw');
    if (period == null) {
      if (hour > 23) throw FormatException('Invalid Shift time: $raw');
    } else {
      if (hour < 1 || hour > 12) {
        throw FormatException('Invalid Shift time: $raw');
      }
      if (period == 'AM') {
        if (hour == 12) hour = 0;
      } else if (hour != 12) {
        hour += 12;
      }
    }
    return (hour * 60) + minute;
  }
}

class SeatScheduleEntry {
  const SeatScheduleEntry({
    required this.assignmentId,
    required this.studentId,
    required this.shiftId,
    required this.range,
    this.pendingRange,
    this.pendingOperationId = '',
  });

  final String assignmentId;
  final String studentId;
  final String shiftId;
  final ShiftTimeRange range;
  final ShiftTimeRange? pendingRange;
  final String pendingOperationId;

  factory SeatScheduleEntry.fromMap(
      String assignmentId, Map<String, dynamic> map) {
    final pendingOperationId =
        (map['pendingOperationId'] ?? '').toString().trim();
    final hasPendingRange = pendingOperationId.isNotEmpty &&
        map['pendingStartMinutes'] is num &&
        map['pendingEndMinutes'] is num;
    return SeatScheduleEntry(
      assignmentId: assignmentId,
      studentId: (map['studentId'] ?? '').toString().trim(),
      shiftId: (map['shiftId'] ?? '').toString().trim(),
      range: ShiftTimeRange(
        startMinutes: _intValue(map['startMinutes']),
        endMinutes: _intValue(map['endMinutes']),
      ),
      pendingRange: hasPendingRange
          ? ShiftTimeRange(
              startMinutes: _intValue(map['pendingStartMinutes']),
              endMinutes: _intValue(map['pendingEndMinutes']),
            )
          : null,
      pendingOperationId: pendingOperationId,
    );
  }

  Map<String, dynamic> toMap() => <String, dynamic>{
        'studentId': studentId,
        'shiftId': shiftId,
        'startMinutes': range.startMinutes,
        'endMinutes': range.endMinutes,
        'crossesMidnight': range.crossesMidnight,
      };
}

class SeatAssignmentModel {
  const SeatAssignmentModel({
    required this.assignmentId,
    required this.ownerUid,
    required this.libraryId,
    required this.studentId,
    required this.studentCode,
    required this.studentName,
    required this.seatId,
    required this.seatNumber,
    required this.roomId,
    required this.roomName,
    required this.shiftId,
    required this.shiftName,
    required this.shiftStartTime,
    required this.shiftEndTime,
    required this.startMinutes,
    required this.endMinutes,
    required this.isActive,
    this.createdAt,
    this.updatedAt,
  });

  final String assignmentId;
  final String ownerUid;
  final String libraryId;
  final String studentId;
  final String studentCode;
  final String studentName;
  final String seatId;
  final String seatNumber;
  final String roomId;
  final String roomName;
  final String shiftId;
  final String shiftName;
  final String shiftStartTime;
  final String shiftEndTime;
  final int startMinutes;
  final int endMinutes;
  final bool isActive;
  final Timestamp? createdAt;
  final Timestamp? updatedAt;

  ShiftTimeRange get range =>
      ShiftTimeRange(startMinutes: startMinutes, endMinutes: endMinutes);

  factory SeatAssignmentModel.fromFirestore(
    String id,
    Map<String, dynamic> map,
  ) {
    return SeatAssignmentModel(
      assignmentId: (map['assignmentId'] ?? id).toString().trim(),
      ownerUid: (map['ownerUid'] ?? '').toString().trim(),
      libraryId: (map['libraryId'] ?? '').toString().trim(),
      studentId: (map['studentId'] ?? '').toString().trim(),
      studentCode: (map['studentCode'] ?? '').toString().trim(),
      studentName: (map['studentName'] ?? '').toString().trim(),
      seatId: (map['seatId'] ?? '').toString().trim(),
      seatNumber: (map['seatNumber'] ?? '').toString().trim(),
      roomId: (map['roomId'] ?? '').toString().trim(),
      roomName: (map['roomName'] ?? '').toString().trim(),
      shiftId: (map['shiftId'] ?? '').toString().trim(),
      shiftName: (map['shiftName'] ?? '').toString().trim(),
      shiftStartTime: (map['shiftStartTime'] ?? '').toString().trim(),
      shiftEndTime: (map['shiftEndTime'] ?? '').toString().trim(),
      startMinutes: _intValue(map['startMinutes']),
      endMinutes: _intValue(map['endMinutes']),
      isActive: map['isActive'] == true,
      createdAt:
          map['createdAt'] is Timestamp ? map['createdAt'] as Timestamp : null,
      updatedAt:
          map['updatedAt'] is Timestamp ? map['updatedAt'] as Timestamp : null,
    );
  }
}

int _intValue(dynamic value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '') ?? 0;
}

String seatAssignmentId(String shiftId, String seatId) {
  final normalizedShift = shiftId.trim();
  final normalizedSeat = seatId.trim();
  if (normalizedShift.isEmpty || normalizedSeat.isEmpty) {
    throw ArgumentError('Shift and Seat IDs are required.');
  }
  return '${normalizedShift}__$normalizedSeat';
}

bool hasSeatScheduleConflict({
  required Iterable<SeatScheduleEntry> existing,
  required String requestedShiftId,
  required ShiftTimeRange requestedRange,
}) {
  final normalizedShift = requestedShiftId.trim();
  return existing.any(
    (entry) =>
        entry.shiftId == normalizedShift ||
        entry.range.overlaps(requestedRange) ||
        (entry.pendingRange?.overlaps(requestedRange) ?? false),
  );
}
