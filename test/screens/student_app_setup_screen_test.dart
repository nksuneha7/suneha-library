import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:my123/screens/student_app_setup_screen.dart';
import 'package:my123/services/student_app_directory_service.dart';

void main() {
  testWidgets(
    'Student App Setup renders all spec sections with real data, copies ID, detects GPS, edits profile & publishes cleanly',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      String? copiedClipboardText;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          final args = call.arguments as Map?;
          copiedClipboardText = args?['text']?.toString();
        }
        return null;
      });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, null);
      });

      StudentAppSetupConfig currentCfg = const StudentAppSetupConfig(
        publicLibraryId: 'lib_1',
        libraryCode: 'SUN00001',
        subscriptionActive: true,
        isPublished: false,
        shareShifts: false,
        shareRooms: false,
        name: 'Suneha Study Hub',
        description: 'Silent cabins with AC & RO water',
        address: 'Tonk Road',
        city: 'Jaipur',
        state: 'Rajasthan',
        pincode: '302015',
        contactPhone: '9876543210',
        timings: '6:00 AM – 10:00 PM',
        facilities: ['Wi-Fi', 'CCTV'],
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
          ),
        ],
        totalSeats: 40,
        availableSeats: 12,
      );

      StudentAppSetupConfig? savedPayload;

      await tester.pumpWidget(
        MaterialApp(
          home: StudentAppSetupScreen(
            isReadOnlyOverride: false,
            loadSetupFn: () async => currentCfg,
            loadRequestsFn: () async => const <OwnerJoinRequestItem>[],
            saveListingFn: (next) async {
              savedPayload = next;
              currentCfg = next;
              return next;
            },
            detectLocationFn: () async => (lat: 26.8512, lng: 75.8045),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 1. AppBar & Welcome section
      expect(find.text('Student App'), findsOneWidget);
      expect(find.text('Connect your library with students'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('student-app-requests-bell')),
        findsOneWidget,
      );
      expect(find.text('Make Your Library Visible'), findsOneWidget);

      // 2. Publishing card + Copy ID + Draft badge
      expect(find.text('Draft'), findsOneWidget);
      expect(find.text('ID: SUN00001'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('copy-library-id-button')));
      await tester.pumpAndSettle();
      expect(copiedClipboardText, 'SUN00001');

      // 3. Public Library Profile live fields
      expect(find.text('Public Library Profile'), findsOneWidget);
      expect(find.text('Suneha Study Hub'), findsWidgets);
      expect(find.text('12 / 40 seats vacant'), findsOneWidget);

      ScaffoldMessenger.of(
        tester.element(find.byType(StudentAppSetupScreen)),
      ).clearSnackBars();
      await tester.pumpAndSettle();

      // Detect GPS directly from Public Library Profile
      await tester.dragUntilVisible(
        find.byKey(const ValueKey('detect-gps-button')),
        find.byType(ListView).first,
        const Offset(0, -160),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('detect-gps-button')));
      await tester.pumpAndSettle();
      expect(find.textContaining('GPS Pinned'), findsOneWidget);

      ScaffoldMessenger.of(
        tester.element(find.byType(StudentAppSetupScreen)),
      ).clearSnackBars();
      await tester.pumpAndSettle();

      // Open Edit sheet -> update fee & enable Shift/Room sharing
      await tester.dragUntilVisible(
        find.byKey(const ValueKey('edit-public-profile-button')),
        find.byType(ListView).first,
        const Offset(0, 160),
      );
      await tester.pumpAndSettle();
      await tester
          .tap(find.byKey(const ValueKey('edit-public-profile-button')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Monthly Fees (₹)'),
        '750',
      );
      await tester.ensureVisible(
        find.byKey(const ValueKey('toggle-share-shifts')),
      );
      await tester.tap(find.byKey(const ValueKey('toggle-share-shifts')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byKey(const ValueKey('save-profile-sheet-button')),
      );
      await tester.tap(find.byKey(const ValueKey('save-profile-sheet-button')));
      await tester.pumpAndSettle();
      expect(savedPayload?.monthlyFee, 750);
      expect(savedPayload?.shareShifts, isTrue);

      // 4. Student Joining Settings & How It Works sections
      await tester.dragUntilVisible(
        find.byKey(const ValueKey('toggle-accept-requests')),
        find.byType(ListView).first,
        const Offset(0, -160),
      );
      await tester.pumpAndSettle();
      expect(find.text('Student Joining Settings'), findsOneWidget);
      expect(find.text('Owner approval required'), findsOneWidget);
      await tester.dragUntilVisible(
        find.text('How It Works'),
        find.byType(ListView).first,
        const Offset(0, -160),
      );
      await tester.pumpAndSettle();
      expect(find.text('1. Students discover your library.'), findsOneWidget);
      expect(find.text('2. Students send a join request.'), findsOneWidget);
      expect(find.text('3. Owner approves the request.'), findsOneWidget);

      // 5. Sticky Bottom Preview & Publish Library action
      await tester
          .tap(find.byKey(const ValueKey('preview-student-app-button')));
      await tester.pumpAndSettle();
      expect(find.text('Suneha Student Preview'), findsOneWidget);
      Navigator.pop(tester.element(find.text('Suneha Student Preview')));
      await tester.pumpAndSettle();

      ScaffoldMessenger.of(
        tester.element(find.byType(StudentAppSetupScreen)),
      ).clearSnackBars();
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('save-student-app-listing-button')),
      );
      await tester.pumpAndSettle();

      expect(savedPayload?.isPublished, isTrue);
      expect(find.text('Published'), findsWidgets);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Notification bell navigates to Student Requests screen & Plan Upgrade Required banner renders safely',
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

      await tester.tap(
        find.byKey(const ValueKey('student-app-requests-bell')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Student Requests'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Optional photos in Edit Profile upload cleanly and render without overflow on 320dp 130% text & Dark tablet',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 740));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      StudentAppSetupConfig currentCfg = const StudentAppSetupConfig(
        publicLibraryId: 'lib_photos',
        libraryCode: 'SUN123',
        subscriptionActive: true,
        isPublished: true,
        name: 'Suneha Photo Hub',
        city: 'Patna',
        totalSeats: 30,
        availableSeats: 10,
      );

      int pickSeq = 0;
      final pickedSources = <ImageSource>[];
      StudentAppSetupConfig? savedCfg;

      Widget buildApp(ThemeData theme, {double textScale = 1.0}) {
        return MaterialApp(
          theme: theme,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(textScale),
            ),
            child: child!,
          ),
          home: StudentAppSetupScreen(
            isReadOnlyOverride: false,
            loadSetupFn: () async => currentCfg,
            pickAndUploadPhotoFn: (source) async {
              pickedSources.add(source);
              pickSeq += 1;
              return 'https://firebasestorage.googleapis.com/v0/b/my123-99994.firebasestorage.app/o/library_listing_photos%2Fphoto_$pickSeq.jpg?alt=media&token=t$pickSeq';
            },
            saveListingFn: (next) async {
              savedCfg = next;
              currentCfg = next;
              return next;
            },
          ),
        );
      }

      await tester.pumpWidget(buildApp(ThemeData.light(), textScale: 1.3));
      await tester.pumpAndSettle();

      await tester.dragUntilVisible(
        find.byKey(const ValueKey('edit-public-profile-button')),
        find.byType(ListView).first,
        const Offset(0, -140),
      );
      await tester.pumpAndSettle();
      await tester
          .tap(find.byKey(const ValueKey('edit-public-profile-button')));
      await tester.pumpAndSettle();

      // Upload 2 photos (Gallery + Camera), promote #2, save
      await tester.tap(find.byKey(const ValueKey('add-library-photo-button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('photo-source-gallery')));
      await tester.pumpAndSettle();
      expect(find.text('1/4'), findsOneWidget);

      await tester.ensureVisible(
        find.byKey(const ValueKey('add-library-photo-button')),
      );
      await tester.tap(find.byKey(const ValueKey('add-library-photo-button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('photo-source-camera')));
      await tester.pumpAndSettle();
      expect(find.text('2/4'), findsOneWidget);
      expect(pickedSources, [ImageSource.gallery, ImageSource.camera]);

      await tester
          .ensureVisible(find.byKey(const ValueKey('set-cover-photo-1')));
      await tester.tap(find.byKey(const ValueKey('set-cover-photo-1')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byKey(const ValueKey('save-profile-sheet-button')),
      );
      await tester.tap(find.byKey(const ValueKey('save-profile-sheet-button')));
      await tester.pumpAndSettle();

      expect(savedCfg?.coverPhotoUrl, contains('photo_2.jpg'));
      expect(savedCfg?.photoUrls.length, 2);
      expect(find.text('COVER'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Verify Tablet 900dp + Dark Theme layout
      await tester.binding.setSurfaceSize(const Size(900, 760));
      await tester.pumpWidget(
        buildApp(
          ThemeData(
            useMaterial3: true,
            brightness: Brightness.dark,
            colorScheme: ColorScheme.fromSeed(
              seedColor: const Color(0xff2563eb),
              brightness: Brightness.dark,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Suneha Photo Hub'), findsWidgets);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Library ID can be edited directly from Set Student App and saved cleanly',
    (tester) async {
      StudentAppSetupConfig? savedCfg;
      await tester.pumpWidget(
        MaterialApp(
          home: StudentAppSetupScreen(
            isReadOnlyOverride: false,
            loadSetupFn: () async => const StudentAppSetupConfig(
              publicLibraryId: 'lib_id_edit',
              libraryCode: 'SUN00001',
              isPublished: true,
              subscriptionActive: true,
              planIncludesStudentApp: true,
              name: 'Suneha Prime',
              city: 'Hisar',
            ),
            saveListingFn: (cfg) async {
              savedCfg = cfg;
              return cfg;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('ID: SUN00001'), findsOneWidget);
      await tester
          .tap(find.byKey(const ValueKey('quick-edit-library-id-button')));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const ValueKey('edit-public-library-id-field')),
        'HISAR-STUDY-1',
      );
      await tester.ensureVisible(
        find.byKey(const ValueKey('save-profile-sheet-button')),
      );
      await tester.tap(find.byKey(const ValueKey('save-profile-sheet-button')));
      await tester.pumpAndSettle();

      expect(savedCfg?.libraryCode, 'HISAR-STUDY-1');
      expect(find.text('ID: HISAR-STUDY-1'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
