import 'package:flutter_test/flutter_test.dart';
import 'package:my123/models/attendance_models.dart';
import 'package:my123/models/student_model.dart';
import 'package:my123/services/library_message_formatter.dart';

StudentModel _makeStudent({
  String id = 'stu_1',
  String code = 'STD-0001',
  String name = 'Rahul Kumar',
  String shiftId = 'Morning / Batch 1',
  String shiftName = 'Morning',
}) {
  return StudentModel.empty().copyWith(
    id: id,
    studentCode: code,
    studentName: name,
    shiftId: shiftId,
    shiftName: shiftName,
    roomId: 'room_1',
    roomName: 'Hall A',
    seatId: 'A-04',
    seatDocId: 'room_1_4',
    studentType: 'booked',
  );
}

void main() {
  group('AttendanceDateUtils', () {
    test('converts UTC near midnight into accurate IST calendar date', () {
      // 2026-12-03 19:00 UTC == 2026-12-04 00:30 IST
      final istDate = AttendanceDateUtils.istDateFromUtc(
        DateTime.utc(2026, 12, 3, 19, 0),
      );
      expect(istDate, DateTime(2026, 12, 4));
      expect(AttendanceDateUtils.formatDateKey(istDate), '2026-12-04');
      expect(AttendanceDateUtils.formatMonthKey(istDate), '2026-12');
    });

    test('parseDateKey accepts valid dates and rejects impossible dates', () {
      expect(
        AttendanceDateUtils.parseDateKey('2026-12-03'),
        DateTime(2026, 12, 3),
      );
      expect(AttendanceDateUtils.parseDateKey('2026-02-30'), isNull);
      expect(AttendanceDateUtils.parseDateKey('2026-13-01'), isNull);
      expect(AttendanceDateUtils.parseDateKey('not-a-date'), isNull);
    });

    test('buildRecordId normalizes shiftKey safely without double underscores', () {
      final id = AttendanceDateUtils.buildRecordId(
        dateKey: '2026-12-03',
        shiftKey: 'Morning / Batch__1',
        studentId: 'stu_1',
      );
      expect(id, '2026-12-03__morning_batch_1__stu_1');
      expect(AttendanceDateUtils.normalizeShiftKey(''), 'default');
    });

    test('formatTime12hFromUtc and formatDurationMinutes format cleanly', () {
      // 06:18 IST == 00:48 UTC
      final t = AttendanceDateUtils.formatTime12hFromUtc(
        DateTime.utc(2026, 12, 3, 0, 48),
      );
      expect(t, '06:18 AM');
      expect(AttendanceDateUtils.formatDurationMinutes(0), '');
      expect(AttendanceDateUtils.formatDurationMinutes(45), '45m');
      expect(AttendanceDateUtils.formatDurationMinutes(120), '2h');
      expect(AttendanceDateUtils.formatDurationMinutes(318), '5h 18m');
    });
  });

  group('AttendanceRecordModel & AttendanceDailySummaryModel', () {
    test('toUpdateMap omits immutable protected fields', () {
      final record = AttendanceRecordModel.fromStudent(
        ownerUid: 'owner_1',
        libraryId: 'default_library',
        student: _makeStudent(),
        dateKey: '2026-12-03',
        status: AttendanceStatus.present,
        checkState: AttendanceCheckState.inside,
        checkInAt: DateTime.utc(2026, 12, 3, 1, 0),
      );

      final createMap = record.toCreateMap(useServerTimestamps: false);
      expect(createMap['ownerUid'], 'owner_1');
      expect(createMap['libraryId'], 'default_library');
      expect(createMap['studentId'], 'stu_1');
      expect(createMap['dateKey'], '2026-12-03');
      expect(createMap['monthKey'], '2026-12');
      expect(createMap.containsKey('createdAt'), isTrue);

      final updateMap = record.toUpdateMap(useServerTimestamps: false);
      expect(updateMap.containsKey('ownerUid'), isFalse);
      expect(updateMap.containsKey('libraryId'), isFalse);
      expect(updateMap.containsKey('createdAt'), isFalse);
      expect(updateMap.containsKey('studentId'), isFalse);
      expect(updateMap.containsKey('dateKey'), isFalse);
      expect(updateMap.containsKey('monthKey'), isFalse);
      expect(updateMap['status'], 'present');
    });

    test('summary transitions stay exact across mark, checkout, edit, and clear', () {
      var summary = AttendanceDailySummaryModel.empty(
        ownerUid: 'owner_1',
        libraryId: 'default_library',
        dateKey: '2026-12-03',
      );

      final markedInside = AttendanceRecordModel.fromStudent(
        ownerUid: 'owner_1',
        libraryId: 'default_library',
        student: _makeStudent(shiftId: 'morning'),
        dateKey: '2026-12-03',
        status: AttendanceStatus.present,
        checkState: AttendanceCheckState.inside,
      );
      summary = summary.applyTransition(previous: null, next: markedInside);
      expect(summary.presentCount, 1);
      expect(summary.insideCount, 1);
      expect(summary.checkedOutCount, 0);
      expect(summary.markedCount, 1);
      expect(summary.byShift['morning']?['present'], 1);

      final checkedOut = markedInside.copyWith(
        checkState: AttendanceCheckState.checkedOut,
        totalDurationMinutes: 240,
      );
      summary = summary.applyTransition(previous: markedInside, next: checkedOut);
      expect(summary.presentCount, 1);
      expect(summary.insideCount, 0);
      expect(summary.checkedOutCount, 1);

      final editedAbsent = checkedOut.copyWith(
        status: AttendanceStatus.absent,
        checkState: AttendanceCheckState.none,
        totalDurationMinutes: 0,
      );
      summary = summary.applyTransition(previous: checkedOut, next: editedAbsent);
      expect(summary.presentCount, 0);
      expect(summary.absentCount, 1);
      expect(summary.checkedOutCount, 0);
      expect(summary.markedCount, 1);
      expect(summary.byShift['morning']?['present'], isNull);
      expect(summary.byShift['morning']?['absent'], 1);

      // Clear / unmark
      summary = summary.applyTransition(previous: editedAbsent, next: null);
      expect(summary.absentCount, 0);
      expect(summary.markedCount, 0);
      expect(summary.byShift, isEmpty);
    });
  });

  group('AttendanceSettingsModel & Formatter', () {
    test('builds structured Desk QR URI payload', () {
      const settings = AttendanceSettingsModel(
        ownerUid: 'owner_xyz',
        libraryId: 'default_library',
        qrSecret: 'SecRet123456',
        qrVersion: 2,
        qrMode: AttendanceQrMode.printedGps,
      );
      final uri = Uri.parse(settings.buildDeskQrPayload());
      expect(uri.scheme, 'suneha');
      expect(uri.host, 'attendance');
      expect(uri.queryParameters['lib'], 'owner_xyz');
      expect(uri.queryParameters['v'], '2');
      expect(uri.queryParameters['k'], 'SecRet123456');
      expect(uri.queryParameters['m'], 'printed_gps');
    });

    test('formats WhatsApp absent reminder safely', () {
      final text = LibraryMessageFormatter.attendanceAbsentReminder(
        libraryName: 'Suneha Library',
        studentName: 'Rahul Kumar',
        dateLabel: '03 Dec 2026',
        shiftName: 'Morning',
      );
      expect(text, contains('Rahul Kumar'));
      expect(text, contains('03 Dec 2026'));
      expect(text, contains('Morning'));
      expect(text, contains('Suneha Library'));
    });
  });
}
