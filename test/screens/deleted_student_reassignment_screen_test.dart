import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my123/screens/deleted_student_reassignment_screen.dart';
import 'package:my123/services/deleted_student_restore_service.dart';

import '../support/fake_deleted_student_restore_data_source.dart';

void main() {
  const morning = RestoreShiftOption(
    id: 'shift-1',
    name: 'Morning',
    startTime: '08:00',
    endTime: '12:00',
  );
  const roomA = RestoreRoomOption(id: 'room-a', name: 'Room A');
  const seat12 = RestoreSeatOption(
    id: 'seat-12',
    roomId: 'room-a',
    label: '12',
  );

  Future<void> pumpScreen(
    WidgetTester tester,
    FakeDeletedStudentRestoreDataSource source,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: DeletedStudentReassignmentScreen(
          student: testRestoredStudent(),
          dataSource: source,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> selectAssignment(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('restore-shift-selector')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(morning.label).last);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('restore-room-selector')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(roomA.name).last);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('restore-seat-selector')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Seat 12').last);
    await tester.pumpAndSettle();
  }

  Future<void> scrollToSave(WidgetTester tester) async {
    await tester.drag(find.byType(ListView), const Offset(0, -650));
    await tester.pumpAndSettle();
  }

  testWidgets('only supplied active manually-created Shifts are selectable',
      (tester) async {
    final source = FakeDeletedStudentRestoreDataSource()
      ..shifts = const [morning]
      ..rooms = const [roomA];
    await pumpScreen(tester, source);

    await tester.tap(find.byKey(const Key('restore-shift-selector')));
    await tester.pumpAndSettle();

    expect(find.text(morning.label), findsWidgets);
    expect(find.textContaining('Inactive'), findsNothing);
  });

  testWidgets('Seat options are requested and filtered by Room plus Shift',
      (tester) async {
    final source = FakeDeletedStudentRestoreDataSource()
      ..shifts = const [morning]
      ..rooms = const [roomA]
      ..seats = const [
        seat12,
        RestoreSeatOption(id: 'seat-22', roomId: 'room-b', label: '22'),
      ];
    await pumpScreen(tester, source);

    await tester.tap(find.byKey(const Key('restore-shift-selector')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(morning.label).last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('restore-room-selector')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(roomA.name).last);
    await tester.pumpAndSettle();

    expect(source.requestedShiftId, 'shift-1');
    expect(source.requestedRoomId, 'room-a');
    await tester.tap(find.byKey(const Key('restore-seat-selector')));
    await tester.pumpAndSettle();
    expect(find.text('Seat 12'), findsWidgets);
    expect(find.text('Seat 22'), findsNothing);
  });

  testWidgets('successful reassignment preserves Student Code and finances',
      (tester) async {
    final source = FakeDeletedStudentRestoreDataSource()
      ..shifts = const [morning]
      ..rooms = const [roomA]
      ..seats = const [seat12];
    await pumpScreen(tester, source);
    await selectAssignment(tester);
    await scrollToSave(tester);

    await tester.tap(find.byKey(const Key('save-restored-assignment')));
    await tester.pumpAndSettle();

    final captured = source.studentPassedToAssignment!;
    expect(source.assignCalls, 1);
    expect(captured.studentCode, 'STD-0001');
    expect(captured.feeAmount, 700);
    expect(captured.currentCycleFee, 700);
    expect(captured.feeMode, 'shiftDefault');
    expect(captured.pendingFee, 200);
    expect(captured.advanceBalance, 100);
    expect(captured.totalPaid, 1400);
    expect(captured.dueDate, '10/08/2026');
  });

  testWidgets(
      'target conflict keeps Student unassigned and refreshes only Seats',
      (tester) async {
    final source = FakeDeletedStudentRestoreDataSource()
      ..shifts = const [morning]
      ..rooms = const [roomA]
      ..seats = const [seat12]
      ..assignError = Exception('Seat assignment conflict');
    await pumpScreen(tester, source);
    await selectAssignment(tester);
    await scrollToSave(tester);
    final loadsBeforeSave = source.seatLoadCalls;

    await tester.tap(find.byKey(const Key('save-restored-assignment')));
    await tester.pumpAndSettle();

    expect(source.assignCalls, 1);
    expect(source.seatLoadCalls, loadsBeforeSave + 1);
    expect(
      find.text(
        'This Seat was just assigned to another Student. Select another Seat.',
      ),
      findsOneWidget,
    );
    expect(find.byType(DeletedStudentReassignmentScreen), findsOneWidget);
    expect(source.studentPassedToAssignment!.seatDocId, isEmpty);
    expect(source.studentPassedToAssignment!.shiftId, isEmpty);
  });

  testWidgets('no Shift, Room or Seat is selected silently', (tester) async {
    final source = FakeDeletedStudentRestoreDataSource()
      ..shifts = const [morning]
      ..rooms = const [roomA]
      ..seats = const [seat12];
    await pumpScreen(tester, source);

    expect(find.text('Not selected'), findsNWidgets(3));
    expect(source.seatLoadCalls, 0);
    await scrollToSave(tester);
    await tester.tap(find.byKey(const Key('save-restored-assignment')));
    await tester.pump();
    expect(source.assignCalls, 0);
    expect(
      find.text('Select an active Shift, Room and available Seat.'),
      findsOneWidget,
    );
  });
}
