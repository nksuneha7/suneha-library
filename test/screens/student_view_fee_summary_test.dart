import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my123/models/student_model.dart';
import 'package:my123/screens/add_student_screen.dart';
import 'package:my123/screens/student_view_screen.dart';

StudentModel _student({
  double currentCycleFee = 600,
  double recurringFee = 500,
  double totalPaid = 600,
  double pending = 0,
  double wallet = 0,
}) {
  return StudentModel.empty().copyWith(
    id: 'student-1',
    studentName: 'Rahul Kumar',
    fatherName: 'Ramesh Kumar',
    phoneNumber: '9999999999',
    seatId: 'A-1',
    roomName: 'Main Hall',
    studentType: 'booked',
    feeAmount: recurringFee,
    currentCycleFee: currentCycleFee,
    totalPaid: totalPaid,
    pendingFeeAmount: pending,
    advanceBalance: wallet,
    isPending: pending > 0,
    validityDays: 30,
    joinDate: '10/08/2026',
    dueDate: '10/09/2026',
  );
}

Future<void> _pump(WidgetTester tester, StudentModel student) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(useMaterial3: true),
      home: StudentViewScreen(
        student: student,
        trustedNowUtc: DateTime.utc(2026, 8, 1),
        refreshOnOpen: false,
      ),
    ),
  );
  await tester.pump();
}

void main() {
  testWidgets('separates current cycle fee from upcoming recurring fee',
      (tester) async {
    await _pump(tester, _student());

    expect(find.text('Fee Overview'), findsOneWidget);
    expect(find.text('Current Cycle Fee'), findsOneWidget);
    expect(find.text('₹600'), findsOneWidget);
    expect(find.text('Upcoming Fee Change'), findsOneWidget);
    expect(
      find.text('From the next due date, the monthly fee will be ₹500.'),
      findsOneWidget,
    );
  });

  testWidgets('matching recurring and current fee hides upcoming change',
      (tester) async {
    await _pump(
      tester,
      _student(currentCycleFee: 500, recurringFee: 500),
    );

    expect(find.byKey(const Key('upcoming-fee-change')), findsNothing);
  });

  testWidgets('header shows lifetime total paid instead of fee status',
      (tester) async {
    await _pump(tester, _student(totalPaid: 3600));

    expect(find.text('Total Paid ₹3,600'), findsOneWidget);
    expect(find.text('Due Soon'), findsNothing);
  });

  testWidgets('pending and wallet values use authoritative student fields',
      (tester) async {
    await _pump(tester, _student(pending: 200, wallet: 125));

    expect(find.text('Current Pending'), findsOneWidget);
    expect(find.text('₹200'), findsOneWidget);
    expect(find.text('Wallet Balance'), findsOneWidget);
    expect(find.text('₹125'), findsOneWidget);
  });

  testWidgets('small phone Student View has no horizontal overflow',
      (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await _pump(tester, _student());

    expect(tester.takeException(), isNull);
  });

  testWidgets('edit button from Student Profile opens AddStudentScreen flow',
      (tester) async {
    await _pump(tester, _student());

    await tester.tap(find.byTooltip('Edit Student'));
    await tester.pumpAndSettle();

    final addStudentFinder = find.byType(AddStudentScreen);
    expect(addStudentFinder, findsOneWidget);
    final widget = tester.widget<AddStudentScreen>(addStudentFinder);
    expect(widget.student?.id, 'student-1');
    expect(find.text('Edit Student'), findsOneWidget);
  });

  testWidgets('saving from Student Profile edit reloads latest student details',
      (tester) async {
    final initial = _student();
    final updated = initial.copyWith(
      studentName: 'Rahul Updated',
      seatId: 'B-12',
    );
    var loadCalls = 0;
    final editedStudentIds = <String>[];

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(useMaterial3: true),
        home: StudentViewScreen(
          student: initial,
          trustedNowUtc: DateTime.utc(2026, 8, 1),
          refreshOnOpen: false,
          loadStudentById: (id) async {
            loadCalls++;
            expect(id, 'student-1');
            return updated;
          },
          editStudentBuilder: (student) {
            editedStudentIds.add(student.studentName);
            return Scaffold(
              body: ElevatedButton(
                onPressed: () => Navigator.pop(tester.element(find.text('Save Fake')), true),
                child: const Text('Save Fake'),
              ),
            );
          },
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Rahul Kumar'), findsOneWidget);

    await tester.tap(find.text('Edit Details'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Save Fake'));
    await tester.pumpAndSettle();

    expect(loadCalls, 1);
    expect(find.text('Rahul Updated'), findsOneWidget);

    await tester.tap(find.byTooltip('Edit Student'));
    await tester.pumpAndSettle();
    expect(editedStudentIds, ['Rahul Kumar', 'Rahul Updated']);
  });
}
