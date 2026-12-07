import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my123/screens/student_app_setup_screen.dart';
import 'package:my123/screens/student_requests_screen.dart';
import 'package:my123/services/student_app_directory_service.dart';

void main() {
  testWidgets(
    'StudentRequestsScreen supports 1-tap admission approve, seat claim link, reject & filtering on 320dp 130% text',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 740));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final requests = <OwnerJoinRequestItem>[
        const OwnerJoinRequestItem(
          id: 'req_seat_1',
          publicLibraryId: 'lib_1',
          studentUid: 'stu_auth_7',
          globalStudentCode: 'SNH-0007',
          studentEmail: 'pooja@gmail.com',
          studentName: 'Pooja Verma',
          studentPhone: '9876543299',
          requestedShiftId: 'shift_morn',
          requestedShift: 'Morning: 06:00 AM - 12:00 PM',
          requestedFee: 700,
          requestedBillingCycleDays: 30,
          requestedRoomId: 'room_a',
          requestedRoomName: 'AC Cabin',
          requestedSeatDocId: 'room_a_4',
          requestedSeatNumber: 'S-04',
          status: 'pending',
        ),
        const OwnerJoinRequestItem(
          id: 'req_claim_1',
          publicLibraryId: 'lib_claim',
          requestType: 'seat_claim',
          studentUid: 'auth_claim_1',
          globalStudentCode: 'SNH-0077',
          studentEmail: 'rahul@gmail.com',
          studentName: 'Rahul Kumar',
          studentPhone: '9876543210',
          claimedStudentCode: 'STD-0001',
          claimedSeatNumber: 'A-4',
          requestedShift: 'Existing Seat',
          requestedSeatNumber: 'A-4',
          claimMatchLevel: 'exact',
          matchedStudentDocId: 'stu_doc_1',
          matchedStudentName: 'Rahul Kumar',
          matchedStudentCode: 'STD-0001',
          matchedSeatNumber: 'A-04',
          matchedRoomName: 'Hall A',
          matchedPhoneHint: '••••3210',
          status: 'pending',
        ),
      ];

      OwnerJoinRequestItem? quickApproved;
      String? approvedReqId;
      String? approvedStudentDocId;

      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: const TextScaler.linear(1.3),
            ),
            child: child!,
          ),
          home: StudentRequestsScreen(
            isReadOnlyOverride: false,
            loadRequestsFn: () async => requests,
            quickApproveRequestFn: (req) async {
              quickApproved = req;
              requests[0] = OwnerJoinRequestItem(
                id: req.id,
                publicLibraryId: req.publicLibraryId,
                studentUid: req.studentUid,
                globalStudentCode: req.globalStudentCode,
                studentEmail: req.studentEmail,
                studentName: req.studentName,
                studentPhone: req.studentPhone,
                requestedShift: req.requestedShift,
                status: 'approved',
                assignedStudentDocId: 'doc_pooja',
                assignedStudentCode: 'STD-0010',
                assignedSeatNumber: 'S-04',
              );
              return 'doc_pooja';
            },
            approveRequestFn: (requestId, studentId) async {
              approvedReqId = requestId;
              approvedStudentDocId = studentId;
              requests[1] = OwnerJoinRequestItem(
                id: requestId,
                publicLibraryId: 'lib_claim',
                requestType: 'seat_claim',
                studentUid: 'auth_claim_1',
                globalStudentCode: 'SNH-0077',
                studentEmail: 'rahul@gmail.com',
                studentName: 'Rahul Kumar',
                studentPhone: '9876543210',
                requestedShift: 'Existing Seat',
                status: 'approved',
                assignedStudentDocId: studentId,
                assignedStudentCode: 'STD-0001',
                assignedSeatNumber: 'A-04',
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 1-tap Approve New Admission request
      expect(find.text('Pooja Verma'), findsOneWidget);
      await tester
          .tap(find.byKey(const ValueKey('approve-request-req_seat_1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('one-tap-approve-button')));
      await tester.pumpAndSettle();
      expect(quickApproved?.id, 'req_seat_1');

      // Let confirmation SnackBar dismiss before scrolling & tapping next card
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      // 1-tap Confirm & Link Seat Claim request
      expect(find.text('EXISTING SEAT LINK'), findsOneWidget);
      expect(
        find.textContaining('Verified Match: Rahul Kumar'),
        findsOneWidget,
      );
      await tester.dragUntilVisible(
        find.byKey(const ValueKey('approve-request-req_claim_1')),
        find.byType(ListView).first,
        const Offset(0, -140),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byKey(const ValueKey('approve-request-req_claim_1')),
      );
      await tester.pumpAndSettle();
      await tester
          .tap(find.byKey(const ValueKey('approve-request-req_claim_1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('confirm-seat-claim-button')));
      await tester.pumpAndSettle();

      expect(approvedReqId, 'req_claim_1');
      expect(approvedStudentDocId, 'stu_doc_1');

      // Approved filter shows both processed records cleanly
      await tester.ensureVisible(find.text('Approved (2)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Approved (2)'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Admitted: STD-0010'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'StudentRequestsScreen supports dark theme tablet wrap layout & legacy initialTabIndex: 1 routing',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(900, 760));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      String? rejectedId;
      String? rejectedReason;

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(
            useMaterial3: true,
            brightness: Brightness.dark,
            colorScheme: ColorScheme.fromSeed(
              seedColor: const Color(0xff7c3aed),
              brightness: Brightness.dark,
            ),
          ),
          home: StudentAppSetupScreen(
            initialTabIndex: 1,
            isReadOnlyOverride: false,
            loadRequestsFn: () async => const [
              OwnerJoinRequestItem(
                id: 'req_rej_1',
                publicLibraryId: 'lib_1',
                studentUid: 'stu_3',
                globalStudentCode: 'SNH-0099',
                studentEmail: 'aman@example.com',
                studentName: 'Aman Singh',
                studentPhone: '9876543000',
                requestedShift: 'Full Day',
                status: 'pending',
              ),
            ],
            rejectRequestFn: (id, note) async {
              rejectedId = id;
              rejectedReason = note;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Student Requests'), findsOneWidget);
      expect(find.text('Aman Singh'), findsOneWidget);
      await tester.tap(find.widgetWithText(OutlinedButton, 'Reject'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Selected shift seats are full right now'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Reject'));
      await tester.pumpAndSettle();

      expect(rejectedId, 'req_rej_1');
      expect(rejectedReason, 'Selected shift seats are full right now');
      expect(tester.takeException(), isNull);
    },
  );
}
