import 'package:cloud_firestore/cloud_firestore.dart';

class DeletedStudentRecord {
  const DeletedStudentRecord({
    required this.id,
    required this.isStudentRecord,
    required this.studentName,
    required this.studentCode,
    required this.phoneNumber,
    required this.deletedAt,
    required this.roomName,
    required this.seatLabel,
    required this.shiftName,
    required this.pendingFee,
    required this.studentTypeLabel,
  });

  final String id;
  final bool isStudentRecord;
  final String studentName;
  final String studentCode;
  final String phoneNumber;
  final DateTime? deletedAt;
  final String roomName;
  final String seatLabel;
  final String shiftName;
  final double? pendingFee;
  final String studentTypeLabel;

  factory DeletedStudentRecord.fromMap(
    String id,
    Map<String, dynamic> map,
  ) {
    final module = _text(map['module']).toLowerCase();
    final hasStudentShape = _hasText(map['studentName']) ||
        _hasText(map['studentCode']) ||
        _hasText(map['phoneNumber']) ||
        _hasText(map['studentType']);
    final rawType = _text(map['studentType']).toLowerCase();
    final previous = map['previousAssignmentSnapshot'] is Map
        ? Map<String, dynamic>.from(
            map['previousAssignmentSnapshot'] as Map,
          )
        : const <String, dynamic>{};

    return DeletedStudentRecord(
      id: id.trim(),
      isStudentRecord:
          module == 'students' || (module.isEmpty && hasStudentShape),
      studentName: _displayText(map['studentName'], 'Unnamed Student'),
      studentCode: _displayText(map['studentCode'], 'Student Code unavailable'),
      phoneNumber: _displayText(map['phoneNumber'], 'Mobile unavailable'),
      deletedAt: _date(map['deletedAt']),
      roomName: _firstDisplayText(
        [map['roomName'], previous['roomName']],
        'Room unavailable',
      ),
      seatLabel: _firstDisplayText(
        [map['seatId'], map['seatNo'], previous['seatId']],
        'Seat unavailable',
      ),
      shiftName: _firstDisplayText(
        [map['shiftName'], previous['shiftName']],
        'Shift unavailable',
      ),
      pendingFee: _money(
        map['pendingFee'] ?? map['pendingAmount'] ?? map['totalPending'],
      ),
      studentTypeLabel: switch (rawType) {
        'demo' => 'Demo Student',
        'booked' || 'seat booked' => 'Seat Student',
        'left' => 'Former Student',
        _ => 'Student',
      },
    );
  }

  String get deletedDateLabel {
    final value = deletedAt;
    if (value == null) return 'Date unavailable';
    final day = value.day.toString().padLeft(2, '0');
    final month = value.month.toString().padLeft(2, '0');
    return '$day/$month/${value.year}';
  }

  static bool _hasText(dynamic value) => _text(value).isNotEmpty;

  static String _text(dynamic value) {
    final text = value?.toString().trim() ?? '';
    return text.toLowerCase() == 'null' ? '' : text;
  }

  static String _displayText(dynamic value, String fallback) {
    final text = _text(value);
    return text.isEmpty ? fallback : text;
  }

  static String _firstDisplayText(
    Iterable<dynamic> values,
    String fallback,
  ) {
    for (final value in values) {
      final text = _text(value);
      if (text.isNotEmpty) return text;
    }
    return fallback;
  }

  static DateTime? _date(dynamic value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    if (value is int) return DateTime.fromMillisecondsSinceEpoch(value);
    return DateTime.tryParse(_text(value));
  }

  static double? _money(dynamic value) {
    final parsed = value is num
        ? value.toDouble()
        : double.tryParse(value?.toString().trim() ?? '');
    if (parsed == null || !parsed.isFinite) return null;
    return parsed < 0 ? 0 : parsed;
  }
}
