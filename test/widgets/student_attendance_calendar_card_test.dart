import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my123/models/attendance_models.dart';
import 'package:my123/models/student_model.dart';
import 'package:my123/widgets/student_attendance_calendar_card.dart';

StudentModel _student() {
  return StudentModel.empty().copyWith(
    id: 'stu_1',
    studentCode: 'STD-0001',
    studentName: 'Rahul Kumar',
    shiftId: 'morning',
    shiftName: 'Morning',
    seatId: 'A-04',
  );
}

List<AttendanceRecordModel> _decemberRecords(StudentModel st) {
  return [
    AttendanceRecordModel.fromStudent(
      ownerUid: 'owner_1',
      libraryId: 'default_library',
      student: st,
      dateKey: '2026-12-01',
      status: AttendanceStatus.present,
      checkState: AttendanceCheckState.checkedOut,
      checkInAt: DateTime.utc(2026, 12, 1, 1, 0),
      checkOutAt: DateTime.utc(2026, 12, 1, 6, 30),
      totalDurationMinutes: 330,
    ),
    AttendanceRecordModel.fromStudent(
      ownerUid: 'owner_1',
      libraryId: 'default_library',
      student: st,
      dateKey: '2026-12-02',
      status: AttendanceStatus.absent,
      checkState: AttendanceCheckState.none,
    ),
    AttendanceRecordModel.fromStudent(
      ownerUid: 'owner_1',
      libraryId: 'default_library',
      student: st,
      dateKey: '2026-12-03',
      status: AttendanceStatus.late,
      checkState: AttendanceCheckState.inside,
      checkInAt: DateTime.utc(2026, 12, 3, 1, 15),
    ),
  ];
}

void main() {
  testWidgets('renders 1-month calendar, switches months, and updates day',
      (tester) async {
    final student = _student();
    final loadedMonths = <String>[];

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(12),
            child: StudentAttendanceCalendarCard(
              student: student,
              initialTodayIst: DateTime(2026, 12, 3),
              isReadOnlyOverride: false,
              loadMonthRecordsFn: (studentId, monthKey) async {
                loadedMonths.add(monthKey);
                if (monthKey == '2026-12') return _decemberRecords(student);
                if (monthKey == '2026-11') {
                  return [
                    AttendanceRecordModel.fromStudent(
                      ownerUid: 'owner_1',
                      libraryId: 'default_library',
                      student: student,
                      dateKey: '2026-11-28',
                      status: AttendanceStatus.present,
                    ),
                  ];
                }
                return const <AttendanceRecordModel>[];
              },
              onMarkStatusFn: (date, status) async {
                return AttendanceRecordModel.fromStudent(
                  ownerUid: 'owner_1',
                  libraryId: 'default_library',
                  student: student,
                  dateKey: AttendanceDateUtils.formatDateKey(date),
                  status: status,
                );
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(loadedMonths, ['2026-12']);
    expect(find.text('Attendance Calendar'), findsOneWidget);
    expect(find.text('67%'), findsOneWidget); // 2 present-like / 3 marked

    // Tap day 2 (Absent) and verify detail box updates
    await tester.ensureVisible(find.text('2').first);
    await tester.tap(find.text('2').first);
    await tester.pump();
    await tester.ensureVisible(find.text('Wed, 02 Dec 2026'));
    expect(find.text('Wed, 02 Dec 2026'), findsOneWidget);

    // Edit day 2 to Present
    await tester.ensureVisible(find.text('Edit'));
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, 'Present'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('100%'));
    expect(find.text('100%'), findsOneWidget);

    // Switch to List View and verify entry displays
    await tester.ensureVisible(find.byIcon(Icons.view_list_rounded));
    await tester.tap(find.byIcon(Icons.view_list_rounded));
    await tester.pump();
    expect(find.text('02 Dec 2026'), findsOneWidget);

    // Switch back to Calendar and go to previous month (Nov 2026)
    await tester.ensureVisible(find.byIcon(Icons.calendar_view_month_rounded));
    await tester.tap(find.byIcon(Icons.calendar_view_month_rounded));
    await tester.pump();
    await tester.ensureVisible(find.byIcon(Icons.chevron_left_rounded));
    await tester.tap(find.byIcon(Icons.chevron_left_rounded));
    await tester.pumpAndSettle();

    expect(loadedMonths, contains('2026-11'));
    expect(find.text('November 2026'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('hides edit controls in read-only mode', (tester) async {
    final student = _student();

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: StudentAttendanceCalendarCard(
              student: student,
              initialTodayIst: DateTime(2026, 12, 3),
              isReadOnlyOverride: true,
              loadMonthRecordsFn: (_, __) async => _decemberRecords(student),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Edit'), findsNothing);
    expect(find.text('Mark'), findsNothing);
  });
}
