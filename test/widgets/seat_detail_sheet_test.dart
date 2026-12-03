import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my123/models/seat_assignment_model.dart';
import 'package:my123/widgets/seat_detail_sheet.dart';

SeatAssignmentModel assignment({
  required String id,
  required String studentId,
  required String name,
  required String code,
  required String shift,
  required int start,
}) {
  return SeatAssignmentModel(
    assignmentId: id,
    ownerUid: 'owner',
    libraryId: 'default_library',
    studentId: studentId,
    studentCode: code,
    studentName: name,
    seatId: 'seat-1',
    seatNumber: 'S-01',
    roomId: 'room-1',
    roomName: 'Reading Hall',
    shiftId: shift.toLowerCase(),
    shiftName: shift,
    shiftStartTime: '$start:00 AM',
    shiftEndTime: '${start + 4}:00 PM',
    startMinutes: start * 60,
    endMinutes: (start + 4) * 60,
    isActive: true,
  );
}

Map<String, dynamic> student(String name, String code, {double pending = 200}) {
  return {
    'studentName': name,
    'studentCode': code,
    'studentCodeNumber': int.parse(code.split('-').last),
    'studentType': 'booked',
    'phoneNumber': '9999999999',
    'pendingFee': pending,
    'feeAmount': 700,
    'currentCycleFee': 700,
    'advanceBalance': 100,
    'totalPaid': 1200,
    'dueDate': '15/08/2026',
  };
}

Widget subject({
  required Stream<List<SeatAssignmentModel>> assignmentsStream,
  required Future<Map<String, dynamic>?> Function(String) loader,
  void Function(String)? onPay,
  void Function(String)? onShift,
  String legacyStudentId = '',
}) {
  return MaterialApp(
    home: Scaffold(
      body: SeatDetailSheet(
        ownerUid: 'owner',
        libraryId: 'default_library',
        seatId: 'seat-1',
        seatNumber: 'S-01',
        roomName: 'Reading Hall',
        legacyStudentId: legacyStudentId,
        assignmentsStream: assignmentsStream,
        studentLoader: loader,
        onViewStudent: (_, __) {},
        onPayFee: (id, _) => onPay?.call(id),
        onChangeSeat: (_, __) {},
        onChangeShift: (id, _) => onShift?.call(id),
      ),
    ),
  );
}

void main() {
  testWidgets('no assignment shows Seat available', (tester) async {
    await tester.pumpWidget(subject(
      assignmentsStream: Stream.value(const []),
      loader: (_) async => null,
    ));
    await tester.pump();
    expect(find.text('Seat available'), findsOneWidget);
  });

  testWidgets('legacy occupied Seat is never silently shown available',
      (tester) async {
    await tester.pumpWidget(subject(
      assignmentsStream: Stream.value(const []),
      loader: (_) async => null,
      legacyStudentId: 'legacy-student',
    ));
    await tester.pump();
    expect(find.text('Legacy assignment needs reconciliation'), findsOneWidget);
    expect(find.text('Seat available'), findsNothing);
  });

  testWidgets('one assignment auto-selects and loads only that Student',
      (tester) async {
    final loaded = <String>[];
    await tester.pumpWidget(subject(
      assignmentsStream: Stream.value([
        assignment(
          id: 'morning__seat-1',
          studentId: 'student-1',
          name: 'Rahul',
          code: 'STD-0001',
          shift: 'Morning',
          start: 8,
        ),
      ]),
      loader: (id) async {
        loaded.add(id);
        return student('Rahul', 'STD-0001');
      },
    ));
    await tester.pumpAndSettle();
    expect(loaded, ['student-1']);
    expect(find.text('STD-0001'), findsOneWidget);
    expect(find.text('₹700'), findsOneWidget);
    expect(find.text('₹200'), findsOneWidget);
    expect(find.text('₹100'), findsOneWidget);
    expect(find.text('₹1200'), findsOneWidget);
  });

  testWidgets('multiple assignments show Student, code, Shift and timing',
      (tester) async {
    final assignments = _twoAssignments();
    await tester.pumpWidget(subject(
      assignmentsStream: Stream.value(assignments),
      loader: (_) async => student('Rahul', 'STD-0001'),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    expect(find.textContaining('Rahul · STD-0001'), findsWidgets);
    expect(find.textContaining('Morning · 8:00 AM–12:00 PM'), findsWidgets);
    expect(find.textContaining('Amit · STD-0002'), findsOneWidget);
  });

  testWidgets('dropdown selects correct Student and caches loaded details',
      (tester) async {
    final loads = <String, int>{};
    await tester.pumpWidget(subject(
      assignmentsStream: Stream.value(_twoAssignments()),
      loader: (id) async {
        loads[id] = (loads[id] ?? 0) + 1;
        return id == 'student-1'
            ? student('Rahul', 'STD-0001')
            : student('Amit', 'STD-0002');
      },
    ));
    await tester.pumpAndSettle();
    await _select(tester, 'Amit · STD-0002');
    expect(find.text('Amit'), findsOneWidget);
    expect(find.text('STD-0002'), findsOneWidget);
    await _select(tester, 'Rahul · STD-0001');
    expect(find.text('Rahul'), findsOneWidget);
    expect(loads, {'student-1': 1, 'student-2': 1});
  });

  testWidgets('switching dropdown does not resubscribe assignment query',
      (tester) async {
    var listens = 0;
    late StreamController<List<SeatAssignmentModel>> controller;
    controller = StreamController<List<SeatAssignmentModel>>(
      onListen: () {
        listens++;
        controller.add(_twoAssignments());
      },
    );
    addTearDown(controller.close);
    await tester.pumpWidget(subject(
      assignmentsStream: controller.stream,
      loader: (id) async => id == 'student-1'
          ? student('Rahul', 'STD-0001')
          : student('Amit', 'STD-0002'),
    ));
    await tester.pumpAndSettle();
    await _select(tester, 'Amit · STD-0002');
    await _select(tester, 'Rahul · STD-0001');
    expect(listens, 1);
  });

  testWidgets('Pay Fee and Change Shift pass internal studentId',
      (tester) async {
    String? paidStudentId;
    String? shiftStudentId;
    await tester.pumpWidget(subject(
      assignmentsStream: Stream.value(_twoAssignments()),
      loader: (id) async => id == 'student-1'
          ? student('Rahul', 'STD-0001')
          : student('Amit', 'STD-0002'),
      onPay: (id) => paidStudentId = id,
      onShift: (id) => shiftStudentId = id,
    ));
    await tester.pumpAndSettle();
    await _select(tester, 'Amit · STD-0002');
    final payButton = find.widgetWithText(OutlinedButton, 'Pay Fee');
    await tester.ensureVisible(payButton);
    await tester.tap(payButton);
    final shiftButton = find.widgetWithText(OutlinedButton, 'Change Shift');
    await tester.ensureVisible(shiftButton);
    await tester.tap(shiftButton);
    expect(paidStudentId, 'student-2');
    expect(shiftStudentId, 'student-2');
  });

  testWidgets('paid Student has disabled Pay Fee action', (tester) async {
    await tester.pumpWidget(subject(
      assignmentsStream: Stream.value([_twoAssignments().first]),
      loader: (_) async => student('Rahul', 'STD-0001', pending: 0),
    ));
    await tester.pumpAndSettle();
    final button = tester.widget<OutlinedButton>(
      find.widgetWithText(OutlinedButton, 'Pay Fee'),
    );
    expect(button.onPressed, isNull);
  });

  testWidgets('missing or deleted Student assignment does not crash',
      (tester) async {
    await tester.pumpWidget(subject(
      assignmentsStream: Stream.value([_twoAssignments().first]),
      loader: (_) async => null,
    ));
    await tester.pumpAndSettle();
    expect(find.text('Student unavailable'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('small Android layout has no overflow', (tester) async {
    tester.view.physicalSize = const Size(360, 520);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(subject(
      assignmentsStream: Stream.value([_twoAssignments().first]),
      loader: (_) async => student('Rahul', 'STD-0001'),
    ));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}

List<SeatAssignmentModel> _twoAssignments() => [
      assignment(
        id: 'morning__seat-1',
        studentId: 'student-1',
        name: 'Rahul',
        code: 'STD-0001',
        shift: 'Morning',
        start: 8,
      ),
      assignment(
        id: 'evening__seat-1',
        studentId: 'student-2',
        name: 'Amit',
        code: 'STD-0002',
        shift: 'Evening',
        start: 4,
      ),
    ];

Future<void> _select(WidgetTester tester, String label) async {
  await tester.tap(find.byType(DropdownButtonFormField<String>));
  await tester.pumpAndSettle();
  await tester.tap(find.textContaining(label).last);
  await tester.pumpAndSettle();
}
