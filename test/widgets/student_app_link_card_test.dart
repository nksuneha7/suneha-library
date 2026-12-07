import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my123/models/student_model.dart';
import 'package:my123/services/attendance_service.dart';
import 'package:my123/widgets/student_app_link_card.dart';

StudentModel _student() {
  return StudentModel.empty().copyWith(
    id: 'stu_1',
    studentCode: 'STD-0001',
    studentName: 'Rahul Kumar',
  );
}

void main() {
  testWidgets('generates 6-digit link code when not connected', (tester) async {
    String? requestedStudentId;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StudentAppLinkCard(
            student: _student(),
            isReadOnlyOverride: false,
            loadLinkStatusFn: (_) async =>
                const StudentAppLinkStatus.unlinked(),
            createLinkCodeFn: (id) async {
              requestedStudentId = id;
              return const StudentLinkCodeResult(
                code: '482910',
                expiresAtMs: 999999999,
              );
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Not Connected'), findsOneWidget);
    await tester.tap(find.text('Generate 6-Digit Link Code'));
    await tester.pumpAndSettle();

    expect(requestedStudentId, 'stu_1');
    expect(find.text('482910'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('displays linked student info and allows owner unlink',
      (tester) async {
    var unlinked = false;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StudentAppLinkCard(
            student: _student(),
            isReadOnlyOverride: false,
            loadLinkStatusFn: (_) async => const StudentAppLinkStatus(
              isLinked: true,
              studentAuthUid: 'auth_stu_1',
              globalStudentCode: 'SNH-0001',
              studentEmail: 'rahul@gmail.com',
            ),
            unlinkFn: (_) async {
              unlinked = true;
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Connected'), findsOneWidget);
    expect(find.text('rahul@gmail.com'), findsOneWidget);
    expect(find.text('Student App ID: SNH-0001'), findsOneWidget);

    await tester.tap(find.text('Unlink'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ElevatedButton, 'Unlink'));
    await tester.pumpAndSettle();

    expect(unlinked, isTrue);
    expect(find.text('Not Connected'), findsOneWidget);
  });

  testWidgets('hides unlink and disables link code generation when read-only',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StudentAppLinkCard(
            student: _student(),
            isReadOnlyOverride: true,
            loadLinkStatusFn: (_) async =>
                const StudentAppLinkStatus.unlinked(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final button = tester.widget<ElevatedButton>(
      find.byType(ElevatedButton),
    );
    expect(button.onPressed, isNull);
  });
}
