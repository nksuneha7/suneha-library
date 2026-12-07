import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my123/screens/student_app_setup_screen.dart';
import 'package:my123/services/student_app_directory_service.dart';

void main() {
  testWidgets(
    'Set Student App detects GPS, publishes library listing, and approves join request',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(430, 1400));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      StudentAppSetupConfig currentCfg = const StudentAppSetupConfig(
        publicLibraryId: 'lib_1',
        libraryCode: 'SUN00001',
        subscriptionActive: true,
        isPublished: false,
        name: 'Suneha Study Hub',
        city: 'Jaipur',
        address: 'Tonk Road',
        contactPhone: '9876543210',
        facilities: ['Wi-Fi'],
        shifts: ['Morning: 06:00 AM - 12:00 PM'],
        totalSeats: 40,
        availableSeats: 12,
      );

      final requests = <OwnerJoinRequestItem>[
        const OwnerJoinRequestItem(
          id: 'req_1',
          publicLibraryId: 'lib_1',
          studentUid: 'stu_auth_1',
          globalStudentCode: 'SNH-0001',
          studentEmail: 'rahul@gmail.com',
          studentName: 'Rahul Kumar',
          studentPhone: '9876543210',
          requestedShift: 'Morning',
          notes: 'Window seat preferred',
          status: 'pending',
        ),
      ];

      String? approvedReqId;
      String? approvedStudentId;
      StudentAppSetupConfig? savedPayload;

      await tester.pumpWidget(
        MaterialApp(
          home: StudentAppSetupScreen(
            isReadOnlyOverride: false,
            loadSetupFn: () async => currentCfg,
            saveListingFn: (next) async {
              savedPayload = next;
              currentCfg = next;
              return next;
            },
            loadRequestsFn: () async => requests,
            detectLocationFn: () async => (lat: 26.8512, lng: 75.8045),
            admitNewStudentFn: (req) async => 'doc_stu_new',
            approveRequestFn: (reqId, studentId) async {
              approvedReqId = reqId;
              approvedStudentId = studentId;
              requests[0] = OwnerJoinRequestItem(
                id: reqId,
                publicLibraryId: 'lib_1',
                studentUid: 'stu_auth_1',
                globalStudentCode: 'SNH-0001',
                studentEmail: 'rahul@gmail.com',
                studentName: 'Rahul Kumar',
                studentPhone: '9876543210',
                requestedShift: 'Morning',
                status: 'approved',
                assignedStudentDocId: studentId,
                assignedStudentCode: 'STD-0005',
                assignedSeatNumber: 'A-12',
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Enable Show My Library in Student App
      await tester.tap(find.text('Show My Library in Student App'));
      await tester.pump();

      final verticalScrollable = find
          .descendant(
            of: find.byType(ListView),
            matching: find.byType(Scrollable),
          )
          .first;

      // Detect GPS
      await tester.scrollUntilVisible(
        find.text('Detect GPS'),
        250,
        scrollable: verticalScrollable,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Detect GPS'));
      await tester.pumpAndSettle();
      expect(find.text('26.851200'), findsOneWidget);

      // Dismiss GPS SnackBar then verify Student App Preview & Save button
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Preview in Suneha Student App'),
        250,
        scrollable: verticalScrollable,
      );
      expect(find.text('Preview in Suneha Student App'), findsOneWidget);
      expect(find.text('GPS Ready'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('save-student-app-listing-button')),
        250,
        scrollable: verticalScrollable,
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('save-student-app-listing-button')),
      );
      await tester.pumpAndSettle();

      expect(savedPayload, isNotNull);
      expect(savedPayload!.isPublished, isTrue);
      expect(savedPayload!.lat, closeTo(26.8512, 0.0001));

      // Switch to Join Requests tab (shows 1 pending)
      await tester.tap(find.text('Join Requests (1)'));
      await tester.pumpAndSettle();

      expect(find.text('Rahul Kumar'), findsOneWidget);
      await tester.tap(find.text('Approve & Admit'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('New Admission (Assign Seat & Fee)'));
      await tester.pumpAndSettle();

      expect(approvedReqId, 'req_1');
      expect(approvedStudentId, 'doc_stu_new');
    },
  );

  testWidgets(
    'shows clear Plan Upgrade Required banner when Super Admin disables Student App on plan',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          home: StudentAppSetupScreen(
            loadSetupFn: () async => const StudentAppSetupConfig(
              publicLibraryId: 'lib_2',
              subscriptionActive: true,
              planIncludesStudentApp: false,
              planName: 'Basic Plan',
              name: 'My Study Library',
              city: 'Patna',
              isPublished: true,
            ),
            loadRequestsFn: () async => const <OwnerJoinRequestItem>[],
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('Plan Upgrade Required for Student App'),
        findsOneWidget,
      );
      expect(find.text('View Plans'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('My Study Library'),
        200,
        scrollable: find
            .descendant(
              of: find.byType(ListView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pumpAndSettle();
      expect(find.text('My Study Library'), findsWidgets);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Set Shift & Set Room switches reveal added Shifts/Rooms dropdowns and support 1-tap Approve',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 820));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      StudentAppSetupConfig? savedCfg;
      OwnerJoinRequestItem? quickApprovedReq;
      final requests = <OwnerJoinRequestItem>[
        const OwnerJoinRequestItem(
          id: 'req_seat_1',
          publicLibraryId: 'lib_1',
          studentUid: 'stu_auth_7',
          globalStudentCode: 'SNH-0007',
          studentEmail: 'pooja@gmail.com',
          studentName: 'Pooja Verma',
          studentPhone: '9876543299',
          fatherName: 'Mahesh Verma',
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
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: StudentAppSetupScreen(
            isReadOnlyOverride: false,
            loadSetupFn: () async => const StudentAppSetupConfig(
              publicLibraryId: 'lib_1',
              subscriptionActive: true,
              isPublished: true,
              shareShifts: false,
              shareRooms: false,
              name: 'Suneha Study Hub',
              city: 'Jaipur',
              shiftOptions: [
                ShiftListingOption(
                  id: 'shift_morn',
                  shiftName: 'Morning',
                  timings: '06:00 AM - 12:00 PM',
                  monthlyFee: 700,
                  billingCycleDays: 30,
                ),
              ],
              roomOptions: [
                RoomListingOption(
                  id: 'room_a',
                  roomName: 'AC Cabin',
                  roomCode: 'AC',
                  totalSeats: 20,
                  vacantSeats: 8,
                  seatCountForShifts: {'shift_morn': 8},
                ),
              ],
            ),
            saveListingFn: (next) async {
              savedCfg = next;
              return next;
            },
            loadRequestsFn: () async => requests,
            quickApproveRequestFn: (req) async {
              quickApprovedReq = req;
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
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Initially dropdowns are hidden while switches are OFF
      expect(find.byKey(const ValueKey('owner-shifts-dropdown')), findsNothing);
      expect(find.byKey(const ValueKey('owner-rooms-dropdown')), findsNothing);

      // Turn ON Set Shift and Set Room -> added Shifts & Rooms dropdowns appear automatically
      await tester.tap(find.byKey(const ValueKey('toggle-share-shifts')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('toggle-share-rooms')));
      await tester.pumpAndSettle();

      expect(
          find.byKey(const ValueKey('owner-shifts-dropdown')), findsOneWidget);
      expect(
          find.byKey(const ValueKey('owner-rooms-dropdown')), findsOneWidget);
      expect(
          find.textContaining('Morning (06:00 AM - 12:00 PM)'), findsWidgets);
      expect(find.textContaining('AC Cabin (AC)'), findsWidgets);

      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('save-student-app-listing-button')),
        250,
        scrollable: find
            .descendant(
              of: find.byType(ListView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('save-student-app-listing-button')),
      );
      await tester.pumpAndSettle();

      expect(savedCfg?.shareShifts, isTrue);
      expect(savedCfg?.shareRooms, isTrue);

      // Switch to Join Requests tab and perform 1-tap Approve
      await tester.tap(find.text('Join Requests (1)'));
      await tester.pumpAndSettle();

      expect(find.text('Pooja Verma'), findsOneWidget);
      expect(find.textContaining('AC Cabin · Seat S-04'), findsOneWidget);
      await tester
          .tap(find.byKey(const ValueKey('approve-request-req_seat_1')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('one-tap-approve-button')));
      await tester.pumpAndSettle();

      expect(quickApprovedReq?.id, 'req_seat_1');
      expect(quickApprovedReq?.requestedSeatDocId, 'room_a_4');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'renders responsively at 320dp with 130% text scale, tablet 900dp, and dark theme with quick Save Now bar',
    (tester) async {
      const sampleCfg = StudentAppSetupConfig(
        publicLibraryId: 'lib_resp',
        libraryCode: 'SUNRESP',
        subscriptionActive: true,
        isPublished: true,
        shareShifts: true,
        shareRooms: true,
        name: 'Suneha Royal Study Hub',
        city: 'Fatehabad',
        pincode: '125050',
        monthlyFee: 600,
        lat: 29.51,
        lng: 75.45,
        totalSeats: 100,
        availableSeats: 42,
        facilities: ['Wi-Fi', 'Air conditioning'],
        shiftOptions: [
          ShiftListingOption(
            id: 'sh_1',
            shiftName: 'Morning',
            timings: '07:00 - 12:00',
            monthlyFee: 400,
          ),
        ],
        roomOptions: [
          RoomListingOption(
            id: 'rm_1',
            roomName: 'Main Hall',
            roomCode: 'M',
            totalSeats: 100,
            vacantSeats: 42,
          ),
        ],
      );
      const sampleRequests = <OwnerJoinRequestItem>[
        OwnerJoinRequestItem(
          id: 'req_r1',
          publicLibraryId: 'lib_resp',
          studentUid: 'stu_r1',
          globalStudentCode: 'SNH-9001',
          studentEmail: 'amit@example.com',
          studentName: 'Amit Sharma Long Name Layout Test',
          studentPhone: '9876543211',
          requestedShiftId: 'sh_1',
          requestedShift: 'Morning',
          requestedFee: 400,
          requestedRoomId: 'rm_1',
          requestedRoomName: 'Main Hall',
          requestedSeatDocId: 'rm_1_10',
          requestedSeatNumber: 'M-10',
          status: 'pending',
        ),
      ];

      // 1) Compact 320dp phone at 130% font scale + Light Royal Violet Theme
      await tester.binding.setSurfaceSize(const Size(320, 720));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      StudentAppSetupConfig? quickSavedCfg;
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(
            useMaterial3: true,
            colorScheme: ColorScheme.fromSeed(
              seedColor: const Color(0xff6d28d9),
            ),
            scaffoldBackgroundColor: const Color(0xfff8f5ff),
          ),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: const TextScaler.linear(1.3),
            ),
            child: child!,
          ),
          home: StudentAppSetupScreen(
            isReadOnlyOverride: false,
            loadSetupFn: () async => sampleCfg,
            loadRequestsFn: () async => sampleRequests,
            saveListingFn: (next) async {
              quickSavedCfg = next;
              return next;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Modify a switch -> Unsaved quick save bar appears and saves without scrolling
      await tester.tap(find.text('Show My Library in Student App'));
      await tester.pumpAndSettle();
      expect(find.text('You have unsaved changes'), findsOneWidget);
      await tester.tap(find.text('Save Now'));
      await tester.pumpAndSettle();
      expect(quickSavedCfg?.isPublished, isFalse);

      await tester.tap(find.text('Join Requests (1)'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Amit Sharma'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // 2) Tablet 900dp two-column + Dark theme (fresh instance for Tab 0 & Tab 1)
      await tester.binding.setSurfaceSize(const Size(900, 760));
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(
            useMaterial3: true,
            brightness: Brightness.dark,
            colorScheme: ColorScheme.fromSeed(
              seedColor: const Color(0xff6d28d9),
              brightness: Brightness.dark,
            ),
          ),
          home: StudentAppSetupScreen(
            key: const ValueKey('tablet-dark-setup'),
            isReadOnlyOverride: false,
            loadSetupFn: () async => sampleCfg,
            loadRequestsFn: () async => sampleRequests,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Preview in Suneha Student App'), findsOneWidget);
      await tester.tap(find.text('Join Requests (1)'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Amit Sharma'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
