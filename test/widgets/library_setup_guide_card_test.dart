import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my123/widgets/library_setup_guide_card.dart';

void main() {
  Widget wrapCard({
    required LibrarySetupGuideCard card,
    Size size = const Size(390, 844),
    double textScale = 1.0,
  }) {
    return MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(
          size: size,
          textScaler: TextScaler.linear(textScale),
        ),
        child: Scaffold(
          body: SingleChildScrollView(child: card),
        ),
      ),
    );
  }

  group('LibrarySetupProgress', () {
    test('does not flash setup card while established library streams are still hydrating',
        () {
      // Brand-new library (0 seats) shows guide right away.
      expect(
        LibrarySetupProgress.shouldShowSetupGuide(
          totalSeats: 0,
          hasActiveShift: null,
          totalStudents: 0,
          hasInitialStudentsSnapshot: false,
        ),
        isTrue,
      );

      // Established library before _studentsSub emits first snapshot -> NO flash!
      expect(
        LibrarySetupProgress.shouldShowSetupGuide(
          totalSeats: 50,
          hasActiveShift: null,
          totalStudents: 0,
          hasInitialStudentsSnapshot: false,
        ),
        isFalse,
      );

      // Established library before _shiftsSub resolves -> NO flash!
      expect(
        LibrarySetupProgress.shouldShowSetupGuide(
          totalSeats: 50,
          hasActiveShift: null,
          totalStudents: 20,
          hasInitialStudentsSnapshot: true,
        ),
        isFalse,
      );

      // Partially setup library once streams settle -> shows guide.
      expect(
        LibrarySetupProgress.shouldShowSetupGuide(
          totalSeats: 50,
          hasActiveShift: false,
          totalStudents: 0,
          hasInitialStudentsSnapshot: true,
        ),
        isTrue,
      );

      // Established library before _statsSub emits first snapshot -> NO flash!
      expect(
        LibrarySetupProgress.shouldShowSetupGuide(
          totalSeats: 0,
          hasActiveShift: true,
          totalStudents: 20,
          hasInitialStudentsSnapshot: true,
          hasInitialStatsSnapshot: false,
        ),
        isFalse,
      );

      // Completed setup -> shows normal Seats Used card.
      expect(
        LibrarySetupProgress.shouldShowSetupGuide(
          totalSeats: 50,
          hasActiveShift: true,
          totalStudents: 1,
          hasInitialStudentsSnapshot: true,
        ),
        isFalse,
      );
    });

    test('computes completedCount, isComplete, and progressValue accurately', () {
      const zero = LibrarySetupProgress(
        hasRoomSeats: false,
        hasActiveShift: false,
        hasStudents: false,
      );
      expect(zero.completedCount, 0);
      expect(zero.isComplete, isFalse);
      expect(zero.progressValue, 0.08);

      const two = LibrarySetupProgress(
        hasRoomSeats: true,
        hasActiveShift: true,
        hasStudents: false,
      );
      expect(two.completedCount, 2);
      expect(two.isComplete, isFalse);
      expect(two.progressValue, closeTo(2 / 3, 0.001));

      const three = LibrarySetupProgress(
        hasRoomSeats: true,
        hasActiveShift: true,
        hasStudents: true,
      );
      expect(three.completedCount, 3);
      expect(three.isComplete, isTrue);
      expect(three.progressValue, 1.0);
    });
  });

  group('LibrarySetupGuideCard', () {
    testWidgets('shows compact progress pills, highlights next step CTA, and triggers callbacks',
        (tester) async {
      var roomTaps = 0;
      var shiftTaps = 0;
      var studentTaps = 0;

      await tester.pumpWidget(
        wrapCard(
          card: LibrarySetupGuideCard(
            progress: const LibrarySetupProgress(
              hasRoomSeats: true,
              hasActiveShift: false,
              hasStudents: false,
            ),
            onAddRoom: () => roomTaps++,
            onAddShift: () => shiftTaps++,
            onAddStudent: () => studentTaps++,
          ),
        ),
      );

      expect(find.text('Quick Library Setup'), findsOneWidget);
      expect(find.text('1/3 Done'), findsOneWidget);
      expect(find.text('1. Room'), findsOneWidget);
      expect(find.text('2. Shift'), findsOneWidget);
      expect(find.text('3. Student'), findsOneWidget);
      expect(find.text('Step 2: Create Shift'), findsOneWidget);
      expect(find.text('Add Shift'), findsOneWidget);

      // Tapping completed chip does nothing; primary CTA and pending chips work.
      await tester.tap(find.byKey(const Key('setup-step-room')));
      await tester.tap(find.byKey(const Key('setup-primary-cta')));
      await tester.tap(find.byKey(const Key('setup-step-student')));
      await tester.pump();

      expect(roomTaps, 0);
      expect(shiftTaps, 1);
      expect(studentTaps, 1);
    });

    testWidgets('enforces read-only subscription mode on step pills and primary CTA',
        (tester) async {
      var roomTaps = 0;
      var readOnlyTaps = 0;

      await tester.pumpWidget(
        wrapCard(
          card: LibrarySetupGuideCard(
            progress: const LibrarySetupProgress(
              hasRoomSeats: false,
              hasActiveShift: false,
              hasStudents: false,
            ),
            onAddRoom: () => roomTaps++,
            onAddShift: () {},
            onAddStudent: () {},
            isReadOnly: true,
            onReadOnlyTap: () => readOnlyTaps++,
          ),
        ),
      );

      expect(find.text('Subscription required'), findsOneWidget);
      expect(find.text('Plans'), findsOneWidget);

      await tester.tap(find.byKey(const Key('setup-primary-cta')));
      await tester.tap(find.byKey(const Key('setup-step-shift')));
      await tester.pump();

      expect(roomTaps, 0);
      expect(readOnlyTaps, 2);
    });

    testWidgets(
        'shows server time verification prompt when read-only is caused by pending time check',
        (tester) async {
      var roomTaps = 0;
      var readOnlyTaps = 0;
      var verifyTaps = 0;

      await tester.pumpWidget(
        wrapCard(
          card: LibrarySetupGuideCard(
            progress: const LibrarySetupProgress(
              hasRoomSeats: false,
              hasActiveShift: false,
              hasStudents: false,
            ),
            onAddRoom: () => roomTaps++,
            onAddShift: () {},
            onAddStudent: () {},
            isReadOnly: true,
            isTimeVerificationPending: true,
            onReadOnlyTap: () => readOnlyTaps++,
            onVerifyTimeTap: () => verifyTaps++,
          ),
        ),
      );

      expect(find.text('Verifying plan access'), findsOneWidget);
      expect(find.text('Verify'), findsOneWidget);
      expect(find.text('Subscription required'), findsNothing);

      await tester.tap(find.byKey(const Key('setup-primary-cta')));
      await tester.tap(find.byKey(const Key('setup-step-room')));
      await tester.pump();

      expect(roomTaps, 0);
      expect(readOnlyTaps, 0);
      expect(verifyTaps, 2);
    });

    testWidgets(
        'locks taps and shows Verifying indicator while verification is in flight',
        (tester) async {
      var verifyTaps = 0;

      await tester.pumpWidget(
        wrapCard(
          card: LibrarySetupGuideCard(
            progress: const LibrarySetupProgress(
              hasRoomSeats: false,
              hasActiveShift: false,
              hasStudents: false,
            ),
            onAddRoom: () {},
            onAddShift: () {},
            onAddStudent: () {},
            isReadOnly: true,
            isTimeVerificationPending: true,
            isVerifyingTime: true,
            onVerifyTimeTap: () => verifyTaps++,
          ),
        ),
      );

      expect(find.text('Verifying'), findsOneWidget);
      await tester.tap(find.byKey(const Key('setup-primary-cta')));
      await tester.tap(find.byKey(const Key('setup-step-room')));
      await tester.pump();

      expect(verifyTaps, 0);
    });

    for (final viewport in <({String label, Size size, double scale})>[
      (label: 'compact phone 320px', size: const Size(320, 640), scale: 1.35),
      (label: 'standard phone 360px', size: const Size(360, 780), scale: 1.0),
      (label: 'tablet 800px', size: const Size(800, 1024), scale: 1.0),
    ]) {
      testWidgets('renders compactly with zero overflow on ${viewport.label}',
          (tester) async {
        tester.view.physicalSize = viewport.size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          wrapCard(
            size: viewport.size,
            textScale: viewport.scale,
            card: LibrarySetupGuideCard(
              progress: const LibrarySetupProgress(
                hasRoomSeats: false,
                hasActiveShift: false,
                hasStudents: false,
              ),
              onAddRoom: () {},
              onAddShift: () {},
              onAddStudent: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('Quick Library Setup'), findsOneWidget);
        final cardSize = tester.getSize(find.byType(LibrarySetupGuideCard));
        expect(cardSize.height, lessThan(250));
      });
    }
  });
}
