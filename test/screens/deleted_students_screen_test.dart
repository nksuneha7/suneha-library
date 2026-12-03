import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my123/models/deleted_student_record.dart';
import 'package:my123/screens/deleted_student_reassignment_screen.dart';
import 'package:my123/screens/deleted_students_screen.dart';
import 'package:my123/services/seat_assignment_service.dart';

import '../support/fake_deleted_student_restore_data_source.dart';

void main() {
  Future<void> pumpScreen(
    WidgetTester tester,
    FakeDeletedStudentRestoreDataSource source,
  ) async {
    await tester.pumpWidget(
      MaterialApp(home: DeletedStudentsScreen(dataSource: source)),
    );
    await tester.pumpAndSettle();
  }

  Future<void> confirmRestore(WidgetTester tester, String id) async {
    await tester.tap(find.byKey(Key('restore-$id')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byKey(const Key('confirm-restore-student')));
    await tester.pump();
  }

  testWidgets('restore action appears only for deleted Student records',
      (tester) async {
    final source = FakeDeletedStudentRestoreDataSource()
      ..records = [
        testDeletedStudent(),
        testDeletedStudent(
          id: 'expense-1',
          name: 'Unrelated record',
          isStudent: false,
        ),
      ];

    await pumpScreen(tester, source);

    expect(find.byKey(const Key('restore-student-1')), findsOneWidget);
    expect(find.byKey(const Key('restore-expense-1')), findsNothing);
    expect(find.text('Unrelated record'), findsNothing);
  });

  testWidgets('confirmation shows Student name, Code and old assignment',
      (tester) async {
    final source = FakeDeletedStudentRestoreDataSource()
      ..records = [testDeletedStudent()];
    await pumpScreen(tester, source);

    await tester.tap(find.byKey(const Key('restore-student-1')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.textContaining('Rahul Kumar (STD-0001)'), findsOneWidget);
    expect(find.text('Room A'), findsWidgets);
    expect(find.text('12'), findsWidgets);
    expect(find.text('Morning'), findsWidgets);
  });

  testWidgets('repeated restore taps are blocked while request is pending',
      (tester) async {
    final completer = Completer<StudentRestoreResult>();
    final source = FakeDeletedStudentRestoreDataSource()
      ..records = [testDeletedStudent()]
      ..restoreCompleter = completer;
    await pumpScreen(tester, source);

    await confirmRestore(tester, 'student-1');
    await tester.pump();

    final button = tester.widget<IconButton>(
      find.byKey(const Key('restore-student-1')),
    );
    expect(button.onPressed, isNull);
    expect(source.restoreCalls, 1);

    completer.complete(source.restoreResult);
    await tester.pumpAndSettle();
    expect(source.restoreCalls, 1);
  });

  testWidgets('successful original assignment removes only restored row',
      (tester) async {
    final source = FakeDeletedStudentRestoreDataSource()
      ..records = [
        testDeletedStudent(),
        testDeletedStudent(id: 'student-2', name: 'Second Student'),
      ]
      ..student = testRestoredStudent();
    await pumpScreen(tester, source);

    await confirmRestore(tester, 'student-1');
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('deleted-student-student-1')), findsNothing);
    expect(find.byKey(const Key('deleted-student-student-2')), findsOneWidget);
    expect(source.restoreCalls, 1);
  });

  testWidgets('assignment conflict opens reassignment-required UI safely',
      (tester) async {
    final source = FakeDeletedStudentRestoreDataSource()
      ..records = [testDeletedStudent()]
      ..student = testRestoredStudent()
      ..restoreResult = const StudentRestoreResult(
        studentId: 'student-1',
        status: StudentRestoreStatus.reassignmentRequired,
        assignmentId: '',
      );
    await pumpScreen(tester, source);

    await confirmRestore(tester, 'student-1');
    await tester.pumpAndSettle();

    expect(find.byType(DeletedStudentReassignmentScreen), findsOneWidget);
    expect(
      find.textContaining('previous Seat or Shift is no longer available'),
      findsOneWidget,
    );
  });

  testWidgets('missing or inactive old Shift leaves safe empty Shift selector',
      (tester) async {
    final source = FakeDeletedStudentRestoreDataSource()
      ..records = [testDeletedStudent()]
      ..student = testRestoredStudent()
      ..shifts = const []
      ..restoreResult = const StudentRestoreResult(
        studentId: 'student-1',
        status: StudentRestoreStatus.reassignmentRequired,
        assignmentId: '',
      );
    await pumpScreen(tester, source);

    await confirmRestore(tester, 'student-1');
    await tester.pumpAndSettle();

    expect(
      find.text('No active manually-created Shift is available.'),
      findsOneWidget,
    );
  });

  testWidgets('legacy deleted Student with missing fields does not crash',
      (tester) async {
    final legacy = DeletedStudentRecord.fromMap('legacy-1', {
      'module': 'students',
      'studentName': 'Legacy Student',
    });
    final source = FakeDeletedStudentRestoreDataSource()..records = [legacy];

    await pumpScreen(tester, source);

    expect(find.text('Legacy Student'), findsOneWidget);
    expect(find.textContaining('Student Code unavailable'), findsOneWidget);
    expect(find.byKey(const Key('restore-legacy-1')), findsOneWidget);
  });

  testWidgets('failed restore keeps the local row available', (tester) async {
    final source = FakeDeletedStudentRestoreDataSource()
      ..records = [testDeletedStudent()]
      ..restoreError = Exception(
        'Student Code migration is required before this Student can be restored.',
      );
    await pumpScreen(tester, source);

    await confirmRestore(tester, 'student-1');
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('deleted-student-student-1')), findsOneWidget);
    expect(find.textContaining('Student Code migration'), findsOneWidget);
  });
}
