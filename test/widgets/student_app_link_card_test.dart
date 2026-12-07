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
    seatId: 'A-04',
  );
}

void main() {
  testWidgets(
      'shows Owner Approval guidance without 6-digit code when not connected',
      (tester) async {
    var openedRequests = false;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StudentAppLinkCard(
            student: _student(),
            isReadOnlyOverride: false,
            loadLinkStatusFn: (_) async =>
                const StudentAppLinkStatus.unlinked(),
            onOpenApprovalRequests: () => openedRequests = true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Not Connected'), findsOneWidget);
    expect(find.text('Owner Approval Verification'), findsOneWidget);
    expect(find.textContaining('6-Digit Link Code'), findsNothing);
    expect(find.textContaining('A-04'), findsOneWidget);
    expect(find.textContaining('STD-0001'), findsOneWidget);

    await tester
        .tap(find.byKey(const ValueKey('open-approval-requests-button')));
    await tester.pumpAndSettle();
    expect(openedRequests, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'displays linked device lock, allows Reset Phone Lock & Unlink cleanly',
      (tester) async {
    var resetCalled = false;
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
              hasBoundDevice: true,
              boundDeviceLabel: 'Samsung M34 (••••8F2A)',
            ),
            resetDeviceFn: (_) async {
              resetCalled = true;
            },
            unlinkFn: (_) async {
              unlinked = true;
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Connected & Verified'), findsOneWidget);
    expect(find.text('rahul@gmail.com'), findsOneWidget);
    expect(find.text('Student App ID: SNH-0001'), findsOneWidget);
    expect(find.textContaining('Samsung M34 (••••8F2A)'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('reset-student-device-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Reset Phone'));
    await tester.pumpAndSettle();

    expect(resetCalled, isTrue);
    expect(find.textContaining('next Desk QR scan'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('unlink-student-app-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ElevatedButton, 'Unlink'));
    await tester.pumpAndSettle();

    expect(unlinked, isTrue);
    expect(find.text('Not Connected'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'renders responsively at 320dp with 130% scale and hides mutating actions in read-only mode',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 680));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(useMaterial3: true),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: const TextScaler.linear(1.3),
          ),
          child: child!,
        ),
        home: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(12),
            child: StudentAppLinkCard(
              student: _student(),
              isReadOnlyOverride: true,
              loadLinkStatusFn: (_) async => const StudentAppLinkStatus(
                isLinked: true,
                studentAuthUid: 'auth_stu_1',
                globalStudentCode: 'SNH-0001',
                studentEmail: 'rahul@gmail.com',
                hasBoundDevice: true,
                boundDeviceLabel: 'Redmi Note 13 (••••4A1B)',
              ),
              onOpenApprovalRequests: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('reset-student-device-button')),
        findsNothing);
    expect(
        find.byKey(const ValueKey('unlink-student-app-button')), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
