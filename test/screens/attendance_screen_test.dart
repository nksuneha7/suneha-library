import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my123/models/attendance_models.dart';
import 'package:my123/models/student_model.dart';
import 'package:my123/screens/attendance/attendance_screen.dart';
import 'package:my123/screens/attendance/desk_qr_poster_pdf.dart';
import 'package:my123/screens/attendance/library_desk_qr_screen.dart';
import 'package:my123/services/library_branding_service.dart';

StudentModel _student({
  required String id,
  required String code,
  required String name,
  required String shiftId,
  required String shiftName,
  String roomName = 'Hall A',
  String seatId = 'A-01',
  String studentType = 'booked',
}) {
  return StudentModel.empty().copyWith(
    id: id,
    studentCode: code,
    studentName: name,
    shiftId: shiftId,
    shiftName: shiftName,
    roomId: 'room_1',
    roomName: roomName,
    seatId: seatId,
    seatDocId: '${roomName}_$seatId',
    studentType: studentType,
    phoneNumber: '9876543210',
  );
}

DailyAttendanceSnapshot _buildSnapshot({
  Map<String, AttendanceRecordModel>? records,
}) {
  final today = DateTime(2026, 12, 3);
  final s1 = _student(
    id: 'stu_1',
    code: 'STD-0001',
    name: 'Rahul Kumar',
    shiftId: 'morning',
    shiftName: 'Morning',
    seatId: 'A-04',
  );
  final s2 = _student(
    id: 'stu_2',
    code: 'STD-0002',
    name: 'Priya Sharma',
    shiftId: 'evening',
    shiftName: 'Evening',
    roomName: 'Hall B',
    seatId: 'B-02',
  );
  final s3 = _student(
    id: 'stu_3',
    code: 'STD-0003',
    name: 'Aman Demo',
    shiftId: 'morning',
    shiftName: 'Morning',
    roomName: '',
    seatId: '',
    studentType: 'demo',
  );

  final map = records ??
      <String, AttendanceRecordModel>{
        'stu_1::morning': AttendanceRecordModel.fromStudent(
          ownerUid: 'owner_1',
          libraryId: 'default_library',
          student: s1,
          dateKey: '2026-12-03',
          status: AttendanceStatus.present,
          checkState: AttendanceCheckState.inside,
          checkInAt: DateTime.utc(2026, 12, 3, 1, 0),
        ),
      };

  return DailyAttendanceSnapshot(
    dateKey: '2026-12-03',
    istDate: today,
    todayIst: today,
    isTimeVerified: true,
    students: [s1, s2, s3],
    shifts: const [
      AttendanceShiftOption(
        id: 'morning',
        shiftKey: 'morning',
        name: 'Morning',
      ),
      AttendanceShiftOption(
        id: 'evening',
        shiftKey: 'evening',
        name: 'Evening',
      ),
    ],
    rooms: const ['Hall A', 'Hall B'],
    recordsByStudentAndShift: map,
    historicalOrphanRecords: const <AttendanceRecordModel>[],
    summary: AttendanceDailySummaryModel.fromRecords(
      ownerUid: 'owner_1',
      libraryId: 'default_library',
      dateKey: '2026-12-03',
      records: map.values,
    ),
  );
}

void main() {
  testWidgets('marks student status, filters by shift, and unmarks cleanly',
      (tester) async {
    var statusCalls = 0;
    var clearCalls = 0;
    final snap = _buildSnapshot();

    await tester.pumpWidget(
      MaterialApp(
        home: AttendanceScreen(
          initialSnapshot: snap,
          isReadOnlyOverride: false,
          markStatusFn: ({
            required StudentModel student,
            required DateTime targetIstDate,
            required AttendanceStatus status,
          }) async {
            statusCalls++;
            return AttendanceRecordModel.fromStudent(
              ownerUid: 'owner_1',
              libraryId: 'default_library',
              student: student,
              dateKey: '2026-12-03',
              status: status,
              checkState: status.isPresentLike
                  ? AttendanceCheckState.inside
                  : AttendanceCheckState.none,
            );
          },
          clearRecordFn: ({
            required AttendanceRecordModel record,
            required DateTime targetIstDate,
          }) async {
            clearCalls++;
          },
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Rahul Kumar'), findsOneWidget);
    expect(find.text('Priya Sharma'), findsOneWidget);
    expect(find.text('Demo'), findsOneWidget);
    expect(find.text('2 unmarked'), findsOneWidget);

    // Filter by Evening shift
    await tester.tap(find.text('Evening'));
    await tester.pump();
    expect(find.text('Priya Sharma'), findsOneWidget);
    expect(find.text('Rahul Kumar'), findsNothing);

    // Mark Priya Sharma as Absent
    await tester.tap(find.text('A').first);
    await tester.pumpAndSettle();
    expect(statusCalls, 1);
    expect(find.text('0 unmarked'), findsOneWidget);

    // Tap Absent again to clear/unmark
    await tester.tap(find.text('A').first);
    await tester.pumpAndSettle();
    expect(clearCalls, 1);
    expect(find.text('1 unmarked'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('blocks edits in read-only mode when subscription expired',
      (tester) async {
    var writeCalled = false;

    await tester.pumpWidget(
      MaterialApp(
        home: AttendanceScreen(
          initialSnapshot: _buildSnapshot(),
          isReadOnlyOverride: true,
          markStatusFn: ({
            required StudentModel student,
            required DateTime targetIstDate,
            required AttendanceStatus status,
          }) async {
            writeCalled = true;
            return AttendanceRecordModel.fromStudent(
              ownerUid: 'owner_1',
              libraryId: 'default_library',
              student: student,
              dateKey: '2026-12-03',
              status: status,
            );
          },
        ),
      ),
    );
    await tester.pump();

    expect(
      find.text(
        'Subscription expired — View only mode. Renew plan to mark or edit attendance.',
      ),
      findsOneWidget,
    );

    await tester.tap(find.text('P').last);
    await tester.pump();
    expect(writeCalled, isFalse);
  });

  testWidgets(
      'bulk marks remaining unmarked students Present after confirmation',
      (tester) async {
    List<StudentModel>? bulkStudents;

    await tester.pumpWidget(
      MaterialApp(
        home: AttendanceScreen(
          initialSnapshot: _buildSnapshot(),
          isReadOnlyOverride: false,
          loadRegisterFn: ({DateTime? targetIstDate}) async => _buildSnapshot(),
          markRemainingPresentFn: ({
            required List<StudentModel> students,
            required DateTime targetIstDate,
          }) async {
            bulkStudents = students;
            return students.length;
          },
        ),
      ),
    );
    await tester.pump();

    await tester.tap(find.text('Mark Remaining Present'));
    await tester.pumpAndSettle();
    expect(find.text('Mark Remaining Present?'), findsOneWidget);

    await tester.tap(find.text('Mark 2 Present'));
    await tester.pumpAndSettle();

    expect(bulkStudents, isNotNull);
    expect(bulkStudents!.map((s) => s.id), containsAll(['stu_2', 'stu_3']));
  });

  testWidgets('renders cleanly with zero overflow on narrow 320px phone width',
      (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        home: AttendanceScreen(
          initialSnapshot: _buildSnapshot(),
          isReadOnlyOverride: false,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Rahul Kumar'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('LibraryDeskQrScreen displays QR version and saves settings',
      (tester) async {
    AttendanceSettingsModel? savedModel;
    var regenerated = false;

    await tester.pumpWidget(
      MaterialApp(
        home: LibraryDeskQrScreen(
          initialSettings: const AttendanceSettingsModel(
            ownerUid: 'owner_1',
            libraryId: 'default_library',
            qrSecret: 'InitialSecret1234',
            qrVersion: 1,
          ),
          saveSettingsFn: (
            settings, {
            bool regenerateSecret = false,
          }) async {
            savedModel = settings;
            regenerated = regenerateSecret;
            return settings;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('QR v1'), findsOneWidget);
    await tester.drag(find.byType(ListView), const Offset(0, -500));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView), const Offset(0, -500));
    await tester.pumpAndSettle();
    expect(find.text('Single-Phone Device Lock (Anti-Proxy)'), findsOneWidget);
    await tester.ensureVisible(find.text('Save Settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save Settings'));
    await tester.pumpAndSettle();

    expect(savedModel, isNotNull);
    expect(savedModel!.requireSingleDeviceLock, isTrue);
    expect(regenerated, isFalse);
    expect(tester.takeException(), isNull);
  });

  test('DeskQrPosterPdfBuilder builds valid PDF with info and logo fallback',
      () async {
    const gpsSettings = AttendanceSettingsModel(
      ownerUid: 'owner_1',
      libraryId: 'default_library',
      qrSecret: 'PosterSecret9876',
      qrVersion: 2,
      qrMode: AttendanceQrMode.printedGps,
      allowedRadiusMeters: 120,
      minCheckoutGapMinutes: 15,
      allowMultipleSessionsPerDay: true,
      requireSingleDeviceLock: true,
    );
    final infoWithInvalidLogo = LibraryPosterInfo(
      libraryName:
          'NK Central Digital Library — Main Campus & Competitive Hall Branch',
      libraryCode: 'NKSUNEHA',
      address:
          '2nd Floor, Station Road • Near Central Bus Stand, Main Market Circle, Sector 4, Dist. Sikar, Rajasthan 332001',
      phone: '+91 9876543210',
      timings: '6:00 AM – 10:00 PM',
      logoBytes: Uint8List.fromList(<int>[1, 2, 3, 4]),
    );

    final gpsPdf = await DeskQrPosterPdfBuilder.buildBytes(
      settings: gpsSettings,
      info: infoWithInvalidLogo,
    );
    expect(gpsPdf.length, greaterThan(500));
    expect(ascii.decode(gpsPdf.sublist(0, 5)), '%PDF-');
    expect(latin1.decode(gpsPdf, allowInvalid: true), contains('/Count 1'));

    const simpleSettings = AttendanceSettingsModel(
      ownerUid: 'owner_1',
      libraryId: 'default_library',
      qrSecret: 'SimpleSecret5432',
      qrVersion: 1,
      qrMode: AttendanceQrMode.printedSimple,
      minCheckoutGapMinutes: 0,
      allowMultipleSessionsPerDay: false,
      requireSingleDeviceLock: false,
    );
    const minimalInfo = LibraryPosterInfo(
      libraryName: 'Suneha Study Hub',
    );

    final simplePdf = await DeskQrPosterPdfBuilder.buildBytes(
      settings: simpleSettings,
      info: minimalInfo,
    );
    expect(simplePdf.length, greaterThan(500));
    expect(ascii.decode(simplePdf.sublist(0, 5)), '%PDF-');
    expect(latin1.decode(simplePdf, allowInvalid: true), contains('/Count 1'));
  });

  testWidgets(
      'LibraryDeskQrScreen renders app-themed poster card on 360dp and 320dp',
      (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    const settings = AttendanceSettingsModel(
      ownerUid: 'owner_1',
      libraryId: 'default_library',
      qrSecret: 'SecretCode1234',
      qrVersion: 3,
      qrMode: AttendanceQrMode.printedGps,
      allowedRadiusMeters: 100,
    );
    const posterInfo = LibraryPosterInfo(
      libraryName: 'NK Library Main',
      libraryCode: 'NKSUNEHA',
      address: 'Main Market Road, Sector 4',
      phone: '9876543210',
      timings: '6:00 AM - 10:00 PM',
    );

    await tester.pumpWidget(
      MaterialApp(
        home: LibraryDeskQrScreen(
          initialSettings: settings,
          initialPosterInfo: posterInfo,
          loadSettingsFn: () async => settings,
          loadPosterInfoFn: () async => posterInfo,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('OFFICIAL DESK QR'), findsOneWidget);
    expect(find.text('NK Library Main'), findsOneWidget);
    expect(find.text('ID: NKSUNEHA'), findsOneWidget);
    expect(find.textContaining('Main Market Road, Sector 4'), findsOneWidget);
    expect(find.textContaining('9876543210'), findsOneWidget);
    expect(find.textContaining('6:00 AM - 10:00 PM'), findsOneWidget);
    expect(find.text('1st Scan: Entry'), findsOneWidget);
    expect(find.text('2nd Scan: Exit'), findsOneWidget);
    expect(find.text('Download / Share PDF'), findsOneWidget);
    expect(find.text('Preview PDF'), findsOneWidget);
    expect(find.text('Print Poster'), findsOneWidget);
    expect(tester.takeException(), isNull);

    tester.view.physicalSize = const Size(320, 800);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
