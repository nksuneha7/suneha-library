import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my123/models/seat_assignment_model.dart';
import 'package:my123/models/shift_preset.dart';
import 'package:my123/screens/shifts/add_shift_screen.dart';

void main() {
  TextField fieldByKey(WidgetTester tester, String key) {
    return tester.widget<TextField>(find.byKey(Key(key)));
  }

  Widget wrapScreen({
    required Widget child,
    Size size = const Size(390, 844),
    double textScaleFactor = 1.0,
  }) {
    return MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(
          size: size,
          textScaler: TextScaler.linear(textScaleFactor),
        ),
        child: child,
      ),
    );
  }

  group('defaultShiftPresets', () {
    test('contains expected 5 presets with requested times', () {
      expect(
        defaultShiftPresets.map((p) => p.name).toList(),
        ['Morning', 'Evening', 'Full Day', 'Night', 'Day Night'],
      );

      final morning = defaultShiftPresets[0];
      expect(morning.startTime, '7:00 AM');
      expect(morning.endTime, '12:30 PM');

      final evening = defaultShiftPresets[1];
      expect(evening.startTime, '12:30 PM');
      expect(evening.endTime, '7:00 PM');

      final fullDay = defaultShiftPresets[2];
      expect(fullDay.startTime, '7:00 AM');
      expect(fullDay.endTime, '7:00 PM');

      final night = defaultShiftPresets[3];
      expect(night.startTime, '7:00 PM');
      expect(night.endTime, '7:00 AM');

      final dayNight = defaultShiftPresets[4];
      expect(dayNight.startTime, '12:00 AM');
      expect(dayNight.endTime, '11:59 PM');
    });

    test('all preset timings are valid ShiftTimeRanges and Day Night overlaps all', () {
      final parsed = {
        for (final preset in defaultShiftPresets)
          preset.id: ShiftTimeRange.parse(
            start: preset.startTime,
            end: preset.endTime,
          ),
      };

      expect(parsed['night']!.crossesMidnight, isTrue);
      expect(parsed['morning']!.overlaps(parsed['evening']!), isFalse);
      expect(parsed['full_day']!.overlaps(parsed['night']!), isFalse);

      final dayNight = parsed['day_night']!;
      expect(dayNight.overlaps(parsed['morning']!), isTrue);
      expect(dayNight.overlaps(parsed['evening']!), isTrue);
      expect(dayNight.overlaps(parsed['full_day']!), isTrue);
      expect(dayNight.overlaps(parsed['night']!), isTrue);
    });

    test('parseShiftTimeOfDay parses 12h and 24h formats', () {
      expect(
        parseShiftTimeOfDay('7:00 AM'),
        const TimeOfDay(hour: 7, minute: 0),
      );
      expect(
        parseShiftTimeOfDay('12:30 PM'),
        const TimeOfDay(hour: 12, minute: 30),
      );
      expect(
        parseShiftTimeOfDay('7:00 PM'),
        const TimeOfDay(hour: 19, minute: 0),
      );
      expect(
        parseShiftTimeOfDay('12:00 AM'),
        const TimeOfDay(hour: 0, minute: 0),
      );
      expect(
        parseShiftTimeOfDay('19:30'),
        const TimeOfDay(hour: 19, minute: 30),
      );
      expect(parseShiftTimeOfDay(''), isNull);
    });
  });

  group('AddShiftScreen', () {
    testWidgets('shows only shift names on preset chips and autofills fields on tap',
        (tester) async {
      await tester.pumpWidget(
        wrapScreen(
          child: AddShiftScreen(
            onSaveShift: ({
              required shiftName,
              required startTime,
              required endTime,
              required defaultMonthlyFee,
              required defaultBillingCycleDays,
            }) async {},
          ),
        ),
      );

      for (final preset in defaultShiftPresets) {
        final chipFinder = find.byKey(Key('preset-shift-${preset.id}'));
        expect(chipFinder, findsOneWidget);
        expect(
          find.descendant(of: chipFinder, matching: find.text(preset.name)),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: chipFinder,
            matching: find.textContaining(preset.startTime),
          ),
          findsNothing,
        );
      }

      await tester.tap(find.byKey(const Key('preset-shift-morning')));
      await tester.pump();
      expect(fieldByKey(tester, 'shift-name-field').controller!.text, 'Morning');
      expect(
        fieldByKey(tester, 'shift-start-time-field').controller!.text,
        '7:00 AM',
      );
      expect(
        fieldByKey(tester, 'shift-end-time-field').controller!.text,
        '12:30 PM',
      );
      expect(
        fieldByKey(tester, 'shift-default-cycle-field').controller!.text,
        '30',
      );

      await tester.tap(find.byKey(const Key('preset-shift-evening')));
      await tester.pump();
      expect(fieldByKey(tester, 'shift-name-field').controller!.text, 'Evening');
      expect(
        fieldByKey(tester, 'shift-start-time-field').controller!.text,
        '12:30 PM',
      );
      expect(
        fieldByKey(tester, 'shift-end-time-field').controller!.text,
        '7:00 PM',
      );

      await tester.tap(find.byKey(const Key('preset-shift-full_day')));
      await tester.pump();
      expect(
        fieldByKey(tester, 'shift-name-field').controller!.text,
        'Full Day',
      );
      expect(
        fieldByKey(tester, 'shift-start-time-field').controller!.text,
        '7:00 AM',
      );
      expect(
        fieldByKey(tester, 'shift-end-time-field').controller!.text,
        '7:00 PM',
      );

      await tester.tap(find.byKey(const Key('preset-shift-night')));
      await tester.pump();
      expect(fieldByKey(tester, 'shift-name-field').controller!.text, 'Night');
      expect(
        fieldByKey(tester, 'shift-start-time-field').controller!.text,
        '7:00 PM',
      );
      expect(
        fieldByKey(tester, 'shift-end-time-field').controller!.text,
        '7:00 AM',
      );

      await tester.tap(find.byKey(const Key('preset-shift-day_night')));
      await tester.pump();
      expect(
        fieldByKey(tester, 'shift-name-field').controller!.text,
        'Day Night',
      );
      expect(
        fieldByKey(tester, 'shift-start-time-field').controller!.text,
        '12:00 AM',
      );
      expect(
        fieldByKey(tester, 'shift-end-time-field').controller!.text,
        '11:59 PM',
      );
    });

    testWidgets('owner can freely edit preset values and save customized shift',
        (tester) async {
      String? savedName;
      String? savedStart;
      String? savedEnd;
      double? savedFee;
      int? savedCycle;
      var poppedResult = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () async {
                  final result = await Navigator.push<bool>(
                    context,
                    MaterialPageRoute(
                      builder: (_) => AddShiftScreen(
                        onSaveShift: ({
                          required shiftName,
                          required startTime,
                          required endTime,
                          required defaultMonthlyFee,
                          required defaultBillingCycleDays,
                        }) async {
                          savedName = shiftName;
                          savedStart = startTime;
                          savedEnd = endTime;
                          savedFee = defaultMonthlyFee;
                          savedCycle = defaultBillingCycleDays;
                        },
                      ),
                    ),
                  );
                  poppedResult = result ?? false;
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('preset-shift-morning')));
      await tester.pump();

      await tester.enterText(
        find.byKey(const Key('shift-name-field')),
        'Morning Batch 1',
      );
      await tester.enterText(
        find.byKey(const Key('shift-default-fee-field')),
        '800',
      );
      await tester.enterText(
        find.byKey(const Key('shift-default-cycle-field')),
        '15',
      );

      // Update end time via picker (Switch to keyboard input mode and enter 1:00 PM)
      await tester.tap(find.byKey(const Key('shift-end-time-field')));
      await tester.pumpAndSettle();
      final keyboardIcon = find.byWidgetPredicate(
        (widget) =>
            widget is Icon &&
            (widget.icon == Icons.keyboard_outlined ||
                widget.icon == Icons.keyboard),
      );
      await tester.tap(keyboardIcon);
      await tester.pumpAndSettle();
      final timeInputs = find.byType(TextFormField);
      await tester.enterText(timeInputs.at(0), '1');
      await tester.enterText(timeInputs.at(1), '00');
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();

      expect(
        fieldByKey(tester, 'shift-end-time-field').controller!.text,
        '1:00 PM',
      );

      // Re-selecting another preset keeps owner-edited cycle days (15).
      await tester.tap(find.byKey(const Key('preset-shift-evening')));
      await tester.pump();
      expect(
        fieldByKey(tester, 'shift-default-cycle-field').controller!.text,
        '15',
      );

      // Re-apply Morning and customize name + end time + fee before saving.
      await tester.tap(find.byKey(const Key('preset-shift-morning')));
      await tester.pump();
      await tester.enterText(
        find.byKey(const Key('shift-name-field')),
        'Morning Batch 1',
      );
      await tester.tap(find.byKey(const Key('shift-end-time-field')));
      await tester.pumpAndSettle();
      await tester.tap(keyboardIcon);
      await tester.pumpAndSettle();
      await tester.enterText(timeInputs.at(0), '1');
      await tester.enterText(timeInputs.at(1), '00');
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byKey(const Key('save-shift-button')));
      await tester.tap(find.byKey(const Key('save-shift-button')));
      await tester.pumpAndSettle();

      expect(savedName, 'Morning Batch 1');
      expect(savedStart, '7:00 AM');
      expect(savedEnd, '1:00 PM');
      expect(savedFee, 800.0);
      expect(savedCycle, 15);
      expect(poppedResult, isTrue);
    });

    testWidgets('validates missing fee without breaking existing validation',
        (tester) async {
      var saveCalled = false;

      await tester.pumpWidget(
        wrapScreen(
          child: AddShiftScreen(
            onSaveShift: ({
              required shiftName,
              required startTime,
              required endTime,
              required defaultMonthlyFee,
              required defaultBillingCycleDays,
            }) async {
              saveCalled = true;
            },
          ),
        ),
      );

      await tester.tap(find.byKey(const Key('preset-shift-full_day')));
      await tester.pump();

      await tester.ensureVisible(find.byKey(const Key('save-shift-button')));
      await tester.tap(find.byKey(const Key('save-shift-button')));
      await tester.pump();

      expect(saveCalled, isFalse);
      expect(find.text('Enter a valid default monthly fee'), findsOneWidget);
    });

    for (final testCase in <({String label, Size size, double scale})>[
      (label: 'compact phone 320px', size: const Size(320, 640), scale: 1.3),
      (label: 'standard phone 360px', size: const Size(360, 780), scale: 1.0),
      (label: 'tablet 800px', size: const Size(800, 1024), scale: 1.0),
    ]) {
      testWidgets('renders cleanly with zero overflow on ${testCase.label}',
          (tester) async {
        tester.view.physicalSize = testCase.size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          wrapScreen(
            size: testCase.size,
            textScaleFactor: testCase.scale,
            child: AddShiftScreen(
              onSaveShift: ({
                required shiftName,
                required startTime,
                required endTime,
                required defaultMonthlyFee,
                required defaultBillingCycleDays,
              }) async {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        for (final preset in defaultShiftPresets) {
          expect(find.text(preset.name), findsOneWidget);
        }
      });
    }
  });
}
