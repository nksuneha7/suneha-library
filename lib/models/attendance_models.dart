import 'dart:math' as math;

import 'package:cloud_firestore/cloud_firestore.dart';

import 'student_model.dart';

enum AttendanceStatus {
  present('present', 'Present', 'P'),
  absent('absent', 'Absent', 'A'),
  late('late', 'Late', 'L'),
  leave('leave', 'Leave', 'LV');

  const AttendanceStatus(this.key, this.label, this.shortCode);

  final String key;
  final String label;
  final String shortCode;

  bool get isPresentLike =>
      this == AttendanceStatus.present || this == AttendanceStatus.late;

  static AttendanceStatus? tryParse(dynamic raw) {
    final normalized = (raw ?? '').toString().trim().toLowerCase();
    for (final value in AttendanceStatus.values) {
      if (value.key == normalized) return value;
    }
    return null;
  }

  static AttendanceStatus fromKey(
    dynamic raw, {
    AttendanceStatus fallback = AttendanceStatus.present,
  }) {
    return tryParse(raw) ?? fallback;
  }
}

enum AttendanceCheckState {
  none('none', 'Marked'),
  inside('inside', 'Inside'),
  checkedOut('checked_out', 'Checked Out');

  const AttendanceCheckState(this.key, this.label);

  final String key;
  final String label;

  static AttendanceCheckState fromKey(
    dynamic raw, {
    AttendanceCheckState fallback = AttendanceCheckState.none,
  }) {
    final normalized = (raw ?? '').toString().trim().toLowerCase();
    for (final value in AttendanceCheckState.values) {
      if (value.key == normalized) return value;
    }
    return fallback;
  }
}

enum AttendanceMarkedSource {
  ownerManual('owner_manual', 'Owner'),
  ownerBulk('owner_bulk', 'Bulk'),
  ownerQr('owner_qr', 'Owner QR'),
  studentQr('student_qr', 'Student QR'),
  kiosk('kiosk', 'Kiosk');

  const AttendanceMarkedSource(this.key, this.label);

  final String key;
  final String label;

  static AttendanceMarkedSource fromKey(
    dynamic raw, {
    AttendanceMarkedSource fallback = AttendanceMarkedSource.ownerManual,
  }) {
    final normalized = (raw ?? '').toString().trim().toLowerCase();
    for (final value in AttendanceMarkedSource.values) {
      if (value.key == normalized) return value;
    }
    return fallback;
  }
}

enum AttendanceQrMode {
  printedSimple('printed_simple', 'Printed Desk QR'),
  printedGps('printed_gps', 'Printed QR + GPS Location'),
  rotating('rotating', 'Rotating Dynamic QR');

  const AttendanceQrMode(this.key, this.label);

  final String key;
  final String label;

  static AttendanceQrMode fromKey(dynamic raw) {
    final normalized = (raw ?? '').toString().trim().toLowerCase();
    for (final value in AttendanceQrMode.values) {
      if (value.key == normalized) return value;
    }
    return AttendanceQrMode.printedSimple;
  }
}

class AttendanceDateUtils {
  const AttendanceDateUtils._();

  static const Duration istOffset = Duration(hours: 5, minutes: 30);

  static const List<String> _weekdays = <String>[
    'Mon',
    'Tue',
    'Wed',
    'Thu',
    'Fri',
    'Sat',
    'Sun',
  ];

  static const List<String> _shortMonths = <String>[
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  static const List<String> _fullMonths = <String>[
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];

  static DateTime istWallTimeFromUtc(DateTime utc) {
    final normalized = utc.toUtc().add(istOffset);
    return DateTime(
      normalized.year,
      normalized.month,
      normalized.day,
      normalized.hour,
      normalized.minute,
      normalized.second,
    );
  }

  static DateTime istDateFromUtc(DateTime utc) {
    final wall = istWallTimeFromUtc(utc);
    return DateTime(wall.year, wall.month, wall.day);
  }

  static DateTime dateOnly(DateTime dt) => DateTime(dt.year, dt.month, dt.day);

  static bool isSameDate(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  static bool isFutureDate(DateTime candidate, DateTime today) =>
      dateOnly(candidate).isAfter(dateOnly(today));

  static String formatDateKey(DateTime date) {
    final d = dateOnly(date);
    final m = d.month.toString().padLeft(2, '0');
    final day = d.day.toString().padLeft(2, '0');
    return '${d.year}-$m-$day';
  }

  static String formatMonthKey(DateTime date) {
    final d = dateOnly(date);
    return '${d.year}-${d.month.toString().padLeft(2, '0')}';
  }

  static DateTime? parseDateKey(String? raw) {
    final text = (raw ?? '').trim();
    final parts = text.split('-');
    if (parts.length != 3) return null;
    final y = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    final d = int.tryParse(parts[2]);
    if (y == null || m == null || d == null) return null;
    if (m < 1 || m > 12 || d < 1 || d > 31) return null;
    final parsed = DateTime(y, m, d);
    if (parsed.year != y || parsed.month != m || parsed.day != d) return null;
    return parsed;
  }

  static String formatDisplayDate(
    DateTime date, {
    DateTime? todayIst,
  }) {
    final d = dateOnly(date);
    final weekday = _weekdays[(d.weekday - 1).clamp(0, 6)];
    final day = d.day.toString().padLeft(2, '0');
    final mon = _shortMonths[(d.month - 1).clamp(0, 11)];
    final base = '$weekday, $day $mon ${d.year}';
    if (todayIst != null && isSameDate(d, todayIst)) {
      return '$base (Today)';
    }
    return base;
  }

  static String formatShortDate(DateTime date) {
    final d = dateOnly(date);
    final day = d.day.toString().padLeft(2, '0');
    final mon = _shortMonths[(d.month - 1).clamp(0, 11)];
    return '$day $mon ${d.year}';
  }

  static String formatMonthTitle(int year, int month) {
    final mon = _fullMonths[(month - 1).clamp(0, 11)];
    return '$mon $year';
  }

  static String formatTime12hFromUtc(DateTime? utc) {
    if (utc == null) return '';
    final wall = istWallTimeFromUtc(utc);
    final hour12 = wall.hour % 12 == 0 ? 12 : wall.hour % 12;
    final min = wall.minute.toString().padLeft(2, '0');
    final amPm = wall.hour >= 12 ? 'PM' : 'AM';
    return '${hour12.toString().padLeft(2, '0')}:$min $amPm';
  }

  static String formatDurationMinutes(int minutes) {
    if (minutes <= 0) return '';
    final h = minutes ~/ 60;
    final m = minutes % 60;
    if (h == 0) return '${m}m';
    if (m == 0) return '${h}h';
    return '${h}h ${m}m';
  }

  static String normalizeShiftKey(String rawShiftId) {
    final trimmed = rawShiftId.trim().toLowerCase();
    if (trimmed.isEmpty) return 'default';
    final sanitized = trimmed
        .replaceAll(RegExp(r'[^a-z0-9_-]+'), '_')
        .replaceAll(RegExp(r'_+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    if (sanitized.isEmpty) return 'default';
    return sanitized.length > 64 ? sanitized.substring(0, 64) : sanitized;
  }

  static String buildRecordId({
    required String dateKey,
    required String shiftKey,
    required String studentId,
  }) {
    final safeShift = normalizeShiftKey(shiftKey);
    final safeStudent = studentId.trim();
    return '${dateKey.trim()}__${safeShift}__$safeStudent';
  }

  static DateTime? parseTimestamp(dynamic value) {
    if (value == null) return null;
    if (value is Timestamp) return value.toDate().toUtc();
    if (value is DateTime) return value.toUtc();
    if (value is int) {
      return DateTime.fromMillisecondsSinceEpoch(value, isUtc: true);
    }
    if (value is num) {
      return DateTime.fromMillisecondsSinceEpoch(value.toInt(), isUtc: true);
    }
    if (value is String) {
      return DateTime.tryParse(value.trim())?.toUtc();
    }
    return null;
  }

  static int readInt(dynamic value, {int fallback = 0}) {
    if (value is int) return value;
    if (value is num) return value.isFinite ? value.toInt() : fallback;
    return int.tryParse(value?.toString().trim() ?? '') ?? fallback;
  }

  static double? readDoubleOrNull(dynamic value) {
    if (value == null) return null;
    if (value is num) return value.isFinite ? value.toDouble() : null;
    final parsed = double.tryParse(value.toString().trim());
    return parsed != null && parsed.isFinite ? parsed : null;
  }
}

class AttendanceSessionEntry {
  const AttendanceSessionEntry({
    required this.checkInAt,
    this.checkOutAt,
    this.source = AttendanceMarkedSource.ownerManual,
  });

  final DateTime checkInAt;
  final DateTime? checkOutAt;
  final AttendanceMarkedSource source;

  int durationMinutes({DateTime? fallbackEndUtc}) {
    final end = checkOutAt ?? fallbackEndUtc;
    if (end == null) return 0;
    final diff = end.toUtc().difference(checkInAt.toUtc()).inMinutes;
    return diff < 0 ? 0 : diff;
  }

  AttendanceSessionEntry copyWith({
    DateTime? checkInAt,
    DateTime? checkOutAt,
    bool clearCheckOutAt = false,
    AttendanceMarkedSource? source,
  }) {
    return AttendanceSessionEntry(
      checkInAt: checkInAt ?? this.checkInAt,
      checkOutAt: clearCheckOutAt ? null : (checkOutAt ?? this.checkOutAt),
      source: source ?? this.source,
    );
  }

  static AttendanceSessionEntry? fromDynamic(dynamic raw) {
    if (raw is! Map) return null;
    final checkIn = AttendanceDateUtils.parseTimestamp(raw['checkInAt']);
    if (checkIn == null) return null;
    return AttendanceSessionEntry(
      checkInAt: checkIn,
      checkOutAt: AttendanceDateUtils.parseTimestamp(raw['checkOutAt']),
      source: AttendanceMarkedSource.fromKey(raw['source']),
    );
  }

  Map<String, dynamic> toMap() {
    return <String, dynamic>{
      'checkInAt': Timestamp.fromDate(checkInAt.toUtc()),
      if (checkOutAt != null)
        'checkOutAt': Timestamp.fromDate(checkOutAt!.toUtc()),
      'source': source.key,
    };
  }
}

class AttendanceRecordModel {
  const AttendanceRecordModel({
    required this.id,
    required this.ownerUid,
    required this.libraryId,
    required this.studentId,
    required this.studentCode,
    required this.studentName,
    required this.shiftId,
    required this.shiftKey,
    required this.shiftName,
    required this.roomId,
    required this.roomName,
    required this.seatId,
    required this.seatDocId,
    required this.studentType,
    required this.dateKey,
    required this.monthKey,
    required this.status,
    required this.checkState,
    required this.markedSource,
    this.checkInAt,
    this.checkOutAt,
    this.totalDurationMinutes = 0,
    this.sessions = const <AttendanceSessionEntry>[],
    this.note = '',
    this.previousStatus,
    this.createdAt,
    this.updatedAt,
  });

  final String id;
  final String ownerUid;
  final String libraryId;
  final String studentId;
  final String studentCode;
  final String studentName;
  final String shiftId;
  final String shiftKey;
  final String shiftName;
  final String roomId;
  final String roomName;
  final String seatId;
  final String seatDocId;
  final String studentType;
  final String dateKey;
  final String monthKey;
  final AttendanceStatus status;
  final AttendanceCheckState checkState;
  final AttendanceMarkedSource markedSource;
  final DateTime? checkInAt;
  final DateTime? checkOutAt;
  final int totalDurationMinutes;
  final List<AttendanceSessionEntry> sessions;
  final String note;
  final AttendanceStatus? previousStatus;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  bool get isDemo => studentType.trim().toLowerCase() == 'demo';

  bool get isInside => checkState == AttendanceCheckState.inside;

  bool get isCheckedOut => checkState == AttendanceCheckState.checkedOut;

  int effectiveDurationMinutes({DateTime? nowUtc}) {
    if (totalDurationMinutes > 0 && checkState != AttendanceCheckState.inside) {
      return totalDurationMinutes;
    }
    if (sessions.isNotEmpty) {
      var sum = 0;
      for (final s in sessions) {
        sum += s.durationMinutes(
          fallbackEndUtc:
              checkState == AttendanceCheckState.inside ? nowUtc : null,
        );
      }
      if (sum > 0) return sum;
    }
    if (checkInAt != null) {
      final end = checkOutAt ??
          (checkState == AttendanceCheckState.inside ? nowUtc : null);
      if (end != null) {
        final mins = end.toUtc().difference(checkInAt!.toUtc()).inMinutes;
        return mins < 0 ? 0 : mins;
      }
    }
    return math.max(0, totalDurationMinutes);
  }

  AttendanceRecordModel copyWith({
    AttendanceStatus? status,
    AttendanceCheckState? checkState,
    AttendanceMarkedSource? markedSource,
    DateTime? checkInAt,
    bool clearCheckInAt = false,
    DateTime? checkOutAt,
    bool clearCheckOutAt = false,
    int? totalDurationMinutes,
    List<AttendanceSessionEntry>? sessions,
    String? note,
    AttendanceStatus? previousStatus,
    DateTime? updatedAt,
  }) {
    return AttendanceRecordModel(
      id: id,
      ownerUid: ownerUid,
      libraryId: libraryId,
      studentId: studentId,
      studentCode: studentCode,
      studentName: studentName,
      shiftId: shiftId,
      shiftKey: shiftKey,
      shiftName: shiftName,
      roomId: roomId,
      roomName: roomName,
      seatId: seatId,
      seatDocId: seatDocId,
      studentType: studentType,
      dateKey: dateKey,
      monthKey: monthKey,
      status: status ?? this.status,
      checkState: checkState ?? this.checkState,
      markedSource: markedSource ?? this.markedSource,
      checkInAt: clearCheckInAt ? null : (checkInAt ?? this.checkInAt),
      checkOutAt: clearCheckOutAt ? null : (checkOutAt ?? this.checkOutAt),
      totalDurationMinutes: totalDurationMinutes ?? this.totalDurationMinutes,
      sessions: sessions ?? this.sessions,
      note: note ?? this.note,
      previousStatus: previousStatus ?? this.previousStatus,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  factory AttendanceRecordModel.fromStudent({
    required String ownerUid,
    required String libraryId,
    required StudentModel student,
    required String dateKey,
    required AttendanceStatus status,
    AttendanceCheckState checkState = AttendanceCheckState.none,
    AttendanceMarkedSource markedSource = AttendanceMarkedSource.ownerManual,
    DateTime? checkInAt,
    DateTime? checkOutAt,
    int totalDurationMinutes = 0,
    List<AttendanceSessionEntry> sessions = const <AttendanceSessionEntry>[],
    String note = '',
  }) {
    final rawShiftId = student.shiftId.trim();
    final shiftKey = AttendanceDateUtils.normalizeShiftKey(rawShiftId);
    final recordId = AttendanceDateUtils.buildRecordId(
      dateKey: dateKey,
      shiftKey: shiftKey,
      studentId: student.id,
    );
    final monthKey = dateKey.length >= 7 ? dateKey.substring(0, 7) : dateKey;
    return AttendanceRecordModel(
      id: recordId,
      ownerUid: ownerUid,
      libraryId: libraryId,
      studentId: student.id.trim(),
      studentCode: student.studentCode.trim(),
      studentName: student.studentName.trim(),
      shiftId: rawShiftId,
      shiftKey: shiftKey,
      shiftName: student.shiftName.trim().isEmpty
          ? 'Default'
          : student.shiftName.trim(),
      roomId: student.roomId.trim(),
      roomName: student.roomName.trim(),
      seatId: student.seatId.trim(),
      seatDocId: student.seatDocId.trim(),
      studentType: student.studentType.trim(),
      dateKey: dateKey.trim(),
      monthKey: monthKey,
      status: status,
      checkState: checkState,
      markedSource: markedSource,
      checkInAt: checkInAt?.toUtc(),
      checkOutAt: checkOutAt?.toUtc(),
      totalDurationMinutes: math.max(0, totalDurationMinutes),
      sessions: sessions,
      note: note.trim(),
    );
  }

  factory AttendanceRecordModel.fromMap(String id, Map<String, dynamic> map) {
    final dateKey = (map['dateKey'] ?? '').toString().trim();
    final monthKeyRaw = (map['monthKey'] ?? '').toString().trim();
    final monthKey = monthKeyRaw.isNotEmpty
        ? monthKeyRaw
        : (dateKey.length >= 7 ? dateKey.substring(0, 7) : '');
    final shiftId = (map['shiftId'] ?? '').toString().trim();
    final shiftKeyRaw = (map['shiftKey'] ?? '').toString().trim();
    final shiftKey = shiftKeyRaw.isNotEmpty
        ? AttendanceDateUtils.normalizeShiftKey(shiftKeyRaw)
        : AttendanceDateUtils.normalizeShiftKey(shiftId);

    final rawSessions = map['sessions'];
    final sessions = <AttendanceSessionEntry>[];
    if (rawSessions is Iterable) {
      for (final item in rawSessions) {
        final parsed = AttendanceSessionEntry.fromDynamic(item);
        if (parsed != null) sessions.add(parsed);
      }
    }

    return AttendanceRecordModel(
      id: id,
      ownerUid: (map['ownerUid'] ?? '').toString().trim(),
      libraryId: (map['libraryId'] ?? 'default_library').toString().trim(),
      studentId: (map['studentId'] ?? '').toString().trim(),
      studentCode: (map['studentCode'] ?? '').toString().trim(),
      studentName: (map['studentName'] ?? '').toString().trim(),
      shiftId: shiftId,
      shiftKey: shiftKey,
      shiftName: (map['shiftName'] ?? '').toString().trim(),
      roomId: (map['roomId'] ?? '').toString().trim(),
      roomName: (map['roomName'] ?? '').toString().trim(),
      seatId: (map['seatId'] ?? '').toString().trim(),
      seatDocId: (map['seatDocId'] ?? '').toString().trim(),
      studentType: (map['studentType'] ?? 'booked').toString().trim(),
      dateKey: dateKey,
      monthKey: monthKey,
      status: AttendanceStatus.fromKey(map['status']),
      checkState: AttendanceCheckState.fromKey(map['checkState']),
      markedSource: AttendanceMarkedSource.fromKey(map['markedSource']),
      checkInAt: AttendanceDateUtils.parseTimestamp(map['checkInAt']),
      checkOutAt: AttendanceDateUtils.parseTimestamp(map['checkOutAt']),
      totalDurationMinutes: math.max(
        0,
        AttendanceDateUtils.readInt(map['totalDurationMinutes']),
      ),
      sessions: sessions,
      note: (map['note'] ?? '').toString().trim(),
      previousStatus: AttendanceStatus.tryParse(map['previousStatus']),
      createdAt: AttendanceDateUtils.parseTimestamp(map['createdAt']),
      updatedAt: AttendanceDateUtils.parseTimestamp(map['updatedAt']),
    );
  }

  Map<String, dynamic> toCreateMap({bool useServerTimestamps = true}) {
    final ts =
        useServerTimestamps ? FieldValue.serverTimestamp() : Timestamp.now();
    return <String, dynamic>{
      'ownerUid': ownerUid,
      'libraryId': libraryId,
      'studentId': studentId,
      'studentCode': studentCode,
      'studentName': studentName,
      'shiftId': shiftId,
      'shiftKey': shiftKey,
      'shiftName': shiftName,
      'roomId': roomId,
      'roomName': roomName,
      'seatId': seatId,
      'seatDocId': seatDocId,
      'studentType': studentType,
      'dateKey': dateKey,
      'monthKey': monthKey,
      'status': status.key,
      'checkState': checkState.key,
      'markedSource': markedSource.key,
      'checkInAt':
          checkInAt != null ? Timestamp.fromDate(checkInAt!.toUtc()) : null,
      'checkOutAt':
          checkOutAt != null ? Timestamp.fromDate(checkOutAt!.toUtc()) : null,
      'totalDurationMinutes': math.max(0, totalDurationMinutes),
      'sessions': sessions.map((e) => e.toMap()).toList(growable: false),
      'note': note,
      if (previousStatus != null) 'previousStatus': previousStatus!.key,
      'createdAt': ts,
      'updatedAt': ts,
    };
  }

  /// Update payload preserves immutable protected fields (`ownerUid`, `libraryId`,
  /// `createdAt`, `studentId`, `shiftKey`, `dateKey`, `monthKey`).
  Map<String, dynamic> toUpdateMap({bool useServerTimestamps = true}) {
    final ts =
        useServerTimestamps ? FieldValue.serverTimestamp() : Timestamp.now();
    return <String, dynamic>{
      'studentCode': studentCode,
      'studentName': studentName,
      'shiftId': shiftId,
      'shiftName': shiftName,
      'roomId': roomId,
      'roomName': roomName,
      'seatId': seatId,
      'seatDocId': seatDocId,
      'studentType': studentType,
      'status': status.key,
      'checkState': checkState.key,
      'markedSource': markedSource.key,
      'checkInAt':
          checkInAt != null ? Timestamp.fromDate(checkInAt!.toUtc()) : null,
      'checkOutAt':
          checkOutAt != null ? Timestamp.fromDate(checkOutAt!.toUtc()) : null,
      'totalDurationMinutes': math.max(0, totalDurationMinutes),
      'sessions': sessions.map((e) => e.toMap()).toList(growable: false),
      'note': note,
      if (previousStatus != null) 'previousStatus': previousStatus!.key,
      'updatedAt': ts,
    };
  }
}

class AttendanceDailySummaryModel {
  const AttendanceDailySummaryModel({
    required this.ownerUid,
    required this.libraryId,
    required this.dateKey,
    required this.monthKey,
    this.presentCount = 0,
    this.absentCount = 0,
    this.lateCount = 0,
    this.leaveCount = 0,
    this.insideCount = 0,
    this.checkedOutCount = 0,
    this.markedCount = 0,
    this.byShift = const <String, Map<String, int>>{},
  });

  final String ownerUid;
  final String libraryId;
  final String dateKey;
  final String monthKey;
  final int presentCount;
  final int absentCount;
  final int lateCount;
  final int leaveCount;
  final int insideCount;
  final int checkedOutCount;
  final int markedCount;
  final Map<String, Map<String, int>> byShift;

  factory AttendanceDailySummaryModel.empty({
    required String ownerUid,
    required String libraryId,
    required String dateKey,
  }) {
    final monthKey = dateKey.length >= 7 ? dateKey.substring(0, 7) : dateKey;
    return AttendanceDailySummaryModel(
      ownerUid: ownerUid,
      libraryId: libraryId,
      dateKey: dateKey,
      monthKey: monthKey,
    );
  }

  factory AttendanceDailySummaryModel.fromMap(
    String dateKey,
    Map<String, dynamic> map, {
    String fallbackOwnerUid = '',
    String fallbackLibraryId = 'default_library',
  }) {
    final resolvedDateKey = (map['dateKey'] ?? dateKey).toString().trim();
    final monthKeyRaw = (map['monthKey'] ?? '').toString().trim();
    final resolvedMonthKey = monthKeyRaw.isNotEmpty
        ? monthKeyRaw
        : (resolvedDateKey.length >= 7 ? resolvedDateKey.substring(0, 7) : '');

    final rawByShift = map['byShift'];
    final parsedByShift = <String, Map<String, int>>{};
    if (rawByShift is Map) {
      for (final entry in rawByShift.entries) {
        final shiftKey = entry.key.toString();
        final shiftStats = <String, int>{};
        if (entry.value is Map) {
          for (final statEntry in (entry.value as Map).entries) {
            shiftStats[statEntry.key.toString()] = math.max(
              0,
              AttendanceDateUtils.readInt(statEntry.value),
            );
          }
        }
        if (shiftStats.isNotEmpty) {
          parsedByShift[shiftKey] = shiftStats;
        }
      }
    }

    return AttendanceDailySummaryModel(
      ownerUid: (map['ownerUid'] ?? fallbackOwnerUid).toString().trim(),
      libraryId: (map['libraryId'] ?? fallbackLibraryId).toString().trim(),
      dateKey: resolvedDateKey,
      monthKey: resolvedMonthKey,
      presentCount:
          math.max(0, AttendanceDateUtils.readInt(map['presentCount'])),
      absentCount: math.max(0, AttendanceDateUtils.readInt(map['absentCount'])),
      lateCount: math.max(0, AttendanceDateUtils.readInt(map['lateCount'])),
      leaveCount: math.max(0, AttendanceDateUtils.readInt(map['leaveCount'])),
      insideCount: math.max(0, AttendanceDateUtils.readInt(map['insideCount'])),
      checkedOutCount:
          math.max(0, AttendanceDateUtils.readInt(map['checkedOutCount'])),
      markedCount: math.max(0, AttendanceDateUtils.readInt(map['markedCount'])),
      byShift: parsedByShift,
    );
  }

  factory AttendanceDailySummaryModel.fromRecords({
    required String ownerUid,
    required String libraryId,
    required String dateKey,
    required Iterable<AttendanceRecordModel> records,
  }) {
    var summary = AttendanceDailySummaryModel.empty(
      ownerUid: ownerUid,
      libraryId: libraryId,
      dateKey: dateKey,
    );
    for (final record in records) {
      summary = summary.applyTransition(previous: null, next: record);
    }
    return summary;
  }

  AttendanceDailySummaryModel applyTransition({
    required AttendanceRecordModel? previous,
    required AttendanceRecordModel? next,
  }) {
    var present = presentCount;
    var absent = absentCount;
    var late = lateCount;
    var leave = leaveCount;
    var inside = insideCount;
    var checkedOut = checkedOutCount;
    var marked = markedCount;

    final nextByShift = <String, Map<String, int>>{
      for (final e in byShift.entries) e.key: Map<String, int>.from(e.value),
    };

    void adjust(AttendanceRecordModel record, int delta) {
      switch (record.status) {
        case AttendanceStatus.present:
          present = math.max(0, present + delta);
        case AttendanceStatus.absent:
          absent = math.max(0, absent + delta);
        case AttendanceStatus.late:
          late = math.max(0, late + delta);
        case AttendanceStatus.leave:
          leave = math.max(0, leave + delta);
      }
      if (record.checkState == AttendanceCheckState.inside) {
        inside = math.max(0, inside + delta);
      } else if (record.checkState == AttendanceCheckState.checkedOut) {
        checkedOut = math.max(0, checkedOut + delta);
      }
      marked = math.max(0, marked + delta);

      final sKey = AttendanceDateUtils.normalizeShiftKey(record.shiftKey);
      final bucket = nextByShift.putIfAbsent(sKey, () => <String, int>{});
      final nextStatusVal =
          math.max(0, (bucket[record.status.key] ?? 0) + delta);
      if (nextStatusVal == 0) {
        bucket.remove(record.status.key);
      } else {
        bucket[record.status.key] = nextStatusVal;
      }
      if (bucket.isEmpty) {
        nextByShift.remove(sKey);
      }
    }

    if (previous != null) adjust(previous, -1);
    if (next != null) adjust(next, 1);

    return AttendanceDailySummaryModel(
      ownerUid: ownerUid,
      libraryId: libraryId,
      dateKey: dateKey,
      monthKey: monthKey,
      presentCount: present,
      absentCount: absent,
      lateCount: late,
      leaveCount: leave,
      insideCount: inside,
      checkedOutCount: checkedOut,
      markedCount: marked,
      byShift: nextByShift,
    );
  }

  Map<String, dynamic> toCreateMap({bool useServerTimestamps = true}) {
    final ts =
        useServerTimestamps ? FieldValue.serverTimestamp() : Timestamp.now();
    return <String, dynamic>{
      'ownerUid': ownerUid,
      'libraryId': libraryId,
      'dateKey': dateKey,
      'monthKey': monthKey,
      ...toUpdateMap(useServerTimestamps: useServerTimestamps),
      'createdAt': ts,
    };
  }

  Map<String, dynamic> toUpdateMap({bool useServerTimestamps = true}) {
    final ts =
        useServerTimestamps ? FieldValue.serverTimestamp() : Timestamp.now();
    return <String, dynamic>{
      'presentCount': math.max(0, presentCount),
      'absentCount': math.max(0, absentCount),
      'lateCount': math.max(0, lateCount),
      'leaveCount': math.max(0, leaveCount),
      'insideCount': math.max(0, insideCount),
      'checkedOutCount': math.max(0, checkedOutCount),
      'markedCount': math.max(0, markedCount),
      'byShift': byShift,
      'updatedAt': ts,
    };
  }
}

class AttendanceSettingsModel {
  const AttendanceSettingsModel({
    required this.ownerUid,
    required this.libraryId,
    required this.qrSecret,
    this.qrVersion = 1,
    this.qrMode = AttendanceQrMode.printedSimple,
    this.allowedRadiusMeters = 100,
    this.minCheckoutGapMinutes = 10,
    this.allowMultipleSessionsPerDay = true,
    this.requireSingleDeviceLock = true,
    this.libraryLat,
    this.libraryLng,
  });

  final String ownerUid;
  final String libraryId;
  final String qrSecret;
  final int qrVersion;
  final AttendanceQrMode qrMode;
  final int allowedRadiusMeters;
  final int minCheckoutGapMinutes;
  final bool allowMultipleSessionsPerDay;
  final bool requireSingleDeviceLock;
  final double? libraryLat;
  final double? libraryLng;

  String buildDeskQrPayload() {
    final uri = Uri(
      scheme: 'suneha',
      host: 'attendance',
      queryParameters: <String, String>{
        'lib': ownerUid,
        'lid': libraryId,
        'v': qrVersion.toString(),
        'k': qrSecret,
        'm': qrMode.key,
      },
    );
    return uri.toString();
  }

  AttendanceSettingsModel copyWith({
    String? qrSecret,
    int? qrVersion,
    AttendanceQrMode? qrMode,
    int? allowedRadiusMeters,
    int? minCheckoutGapMinutes,
    bool? allowMultipleSessionsPerDay,
    bool? requireSingleDeviceLock,
    double? libraryLat,
    double? libraryLng,
    bool clearLocation = false,
  }) {
    return AttendanceSettingsModel(
      ownerUid: ownerUid,
      libraryId: libraryId,
      qrSecret: qrSecret ?? this.qrSecret,
      qrVersion: qrVersion ?? this.qrVersion,
      qrMode: qrMode ?? this.qrMode,
      allowedRadiusMeters: allowedRadiusMeters ?? this.allowedRadiusMeters,
      minCheckoutGapMinutes:
          minCheckoutGapMinutes ?? this.minCheckoutGapMinutes,
      allowMultipleSessionsPerDay:
          allowMultipleSessionsPerDay ?? this.allowMultipleSessionsPerDay,
      requireSingleDeviceLock:
          requireSingleDeviceLock ?? this.requireSingleDeviceLock,
      libraryLat: clearLocation ? null : (libraryLat ?? this.libraryLat),
      libraryLng: clearLocation ? null : (libraryLng ?? this.libraryLng),
    );
  }

  static String generateSecureSecret({int length = 24}) {
    const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789';
    final random = math.Random.secure();
    return List<String>.generate(
      length,
      (_) => chars[random.nextInt(chars.length)],
    ).join();
  }

  factory AttendanceSettingsModel.defaultFor({
    required String ownerUid,
    String libraryId = 'default_library',
  }) {
    return AttendanceSettingsModel(
      ownerUid: ownerUid,
      libraryId: libraryId,
      qrSecret: generateSecureSecret(),
      qrVersion: 1,
      qrMode: AttendanceQrMode.printedSimple,
      allowedRadiusMeters: 100,
      minCheckoutGapMinutes: 10,
      allowMultipleSessionsPerDay: true,
      requireSingleDeviceLock: true,
    );
  }

  factory AttendanceSettingsModel.fromMap(
    Map<String, dynamic> map, {
    required String ownerUid,
    String libraryId = 'default_library',
  }) {
    final secret = (map['qrSecret'] ?? '').toString().trim();
    return AttendanceSettingsModel(
      ownerUid: (map['ownerUid'] ?? ownerUid).toString().trim(),
      libraryId: (map['libraryId'] ?? libraryId).toString().trim(),
      qrSecret: secret.length >= 8 ? secret : generateSecureSecret(),
      qrVersion: math.max(
        1,
        AttendanceDateUtils.readInt(map['qrVersion'], fallback: 1),
      ),
      qrMode: AttendanceQrMode.fromKey(map['qrMode']),
      allowedRadiusMeters: math.max(
        20,
        AttendanceDateUtils.readInt(map['allowedRadiusMeters'], fallback: 100),
      ),
      minCheckoutGapMinutes: math.max(
        0,
        AttendanceDateUtils.readInt(map['minCheckoutGapMinutes'], fallback: 10),
      ),
      allowMultipleSessionsPerDay: map['allowMultipleSessionsPerDay'] is bool
          ? map['allowMultipleSessionsPerDay'] as bool
          : true,
      requireSingleDeviceLock: map['requireSingleDeviceLock'] is bool
          ? map['requireSingleDeviceLock'] as bool
          : true,
      libraryLat: AttendanceDateUtils.readDoubleOrNull(map['libraryLat']),
      libraryLng: AttendanceDateUtils.readDoubleOrNull(map['libraryLng']),
    );
  }

  Map<String, dynamic> toCreateMap({bool useServerTimestamps = true}) {
    final ts =
        useServerTimestamps ? FieldValue.serverTimestamp() : Timestamp.now();
    return <String, dynamic>{
      'ownerUid': ownerUid,
      'libraryId': libraryId,
      ...toUpdateMap(useServerTimestamps: useServerTimestamps),
      'createdAt': ts,
    };
  }

  Map<String, dynamic> toUpdateMap({bool useServerTimestamps = true}) {
    final ts =
        useServerTimestamps ? FieldValue.serverTimestamp() : Timestamp.now();
    return <String, dynamic>{
      'qrSecret': qrSecret,
      'qrVersion': math.max(1, qrVersion),
      'qrMode': qrMode.key,
      'allowedRadiusMeters': math.max(20, allowedRadiusMeters),
      'minCheckoutGapMinutes': math.max(0, minCheckoutGapMinutes),
      'allowMultipleSessionsPerDay': allowMultipleSessionsPerDay,
      'requireSingleDeviceLock': requireSingleDeviceLock,
      'libraryLat': libraryLat,
      'libraryLng': libraryLng,
      'updatedAt': ts,
    };
  }
}

class AttendanceShiftOption {
  const AttendanceShiftOption({
    required this.id,
    required this.shiftKey,
    required this.name,
    this.timeLabel = '',
  });

  final String id;
  final String shiftKey;
  final String name;
  final String timeLabel;
}

class DailyAttendanceSnapshot {
  const DailyAttendanceSnapshot({
    required this.dateKey,
    required this.istDate,
    required this.todayIst,
    required this.isTimeVerified,
    required this.students,
    required this.shifts,
    required this.rooms,
    required this.recordsByStudentAndShift,
    required this.historicalOrphanRecords,
    required this.summary,
  });

  final String dateKey;
  final DateTime istDate;
  final DateTime todayIst;
  final bool isTimeVerified;
  final List<StudentModel> students;
  final List<AttendanceShiftOption> shifts;
  final List<String> rooms;
  final Map<String, AttendanceRecordModel> recordsByStudentAndShift;
  final List<AttendanceRecordModel> historicalOrphanRecords;
  final AttendanceDailySummaryModel summary;
}
