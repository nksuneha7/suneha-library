import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my123/models/shift_fee_models.dart';
import 'package:my123/screens/shifts/edit_shift_screen.dart';
import 'package:my123/screens/shifts/shift_fee_propagation_screen.dart';
import 'package:my123/services/shift_fee_service.dart';
import 'package:my123/services/shift_schedule_update_service.dart';

ShiftFeeStudent _student(String id, double fee, {String feeMode = ''}) {
  return ShiftFeeStudent(
    id: id,
    name: 'Student $id',
    shiftId: 'shift-1',
    feeAmount: fee,
    feeMode: feeMode,
    isDeleted: false,
  );
}

class _FakeShiftFeeService implements ShiftFeeDataSource {
  _FakeShiftFeeService(
    this.students, {
    this.loadError,
    this.applyError,
  });

  final List<ShiftFeeStudent> students;
  final Object? loadError;
  final Object? applyError;
  ShiftFeeSelection? appliedSelection;
  int applyCalls = 0;

  @override
  String createOperationId(String shiftId) => 'operation-1234567890';

  @override
  Future<List<ShiftFeeStudent>> loadAllEligibleStudents({
    required String shiftId,
    Source source = Source.server,
  }) async {
    final error = loadError;
    if (error != null) throw error;
    return students.where((student) => student.shiftId == shiftId).toList();
  }

  @override
  Future<ShiftFeeStudentPage> loadStudentPage({
    required String shiftId,
    String search = '',
    int limit = 40,
    DocumentSnapshot<Map<String, dynamic>>? startAfter,
  }) async {
    final error = loadError;
    if (error != null) throw error;
    final normalized = search.trim().toLowerCase();
    final page = students
        .where((student) => student.shiftId == shiftId)
        .where(
          (student) =>
              normalized.isEmpty ||
              student.name.toLowerCase().startsWith(normalized),
        )
        .toList();
    return ShiftFeeStudentPage(
      students: page,
      lastDocument: null,
      hasMore: false,
    );
  }

  @override
  Future<ShiftFeeApplyResult> applyShiftFeeChange({
    required String operationId,
    required String shiftId,
    required String shiftName,
    required String startTime,
    required String endTime,
    required double? expectedOldDefaultFee,
    required double newDefaultFee,
    required int newDefaultBillingCycleDays,
    required ShiftFeeSelection selection,
    required String previewSignature,
  }) async {
    applyCalls++;
    appliedSelection = selection;
    final error = applyError;
    if (error != null) throw error;
    return ShiftFeeApplyResult(
      operationId: operationId,
      affectedStudents: const [],
      uniqueAffectedCount: selection.hasExistingSelection ? 2 : 0,
      alreadyCompleted: false,
    );
  }
}

class _FakeShiftScheduleService implements ShiftScheduleDataSource {
  @override
  Future<ShiftScheduleUpdateResult?> resumePendingUpdate({
    required String ownerUid,
    required String libraryId,
    required String shiftId,
  }) async =>
      null;

  @override
  Future<ShiftScheduleUpdateResult> updateShift({
    required String ownerUid,
    required String libraryId,
    required String shiftId,
    required String shiftName,
    required String startTime,
    required String endTime,
    Map<String, Object?> additionalShiftFields = const <String, Object?>{},
  }) async =>
      const ShiftScheduleUpdateResult(
        operationId: '',
        updatedAssignments: 0,
        resumed: false,
      );

  @override
  Future<void> validateShiftTiming({
    required String ownerUid,
    required String libraryId,
    required String shiftId,
    required String startTime,
    required String endTime,
  }) async {}
}

Widget _screen(
  ShiftFeeDataSource service, {
  double? oldFee = 600,
}) {
  return ShiftFeePropagationScreen(
    shiftId: 'shift-1',
    shiftName: 'Morning shift',
    startTime: '7:00 AM',
    endTime: '1:00 PM',
    oldDefaultMonthlyFee: oldFee,
    newDefaultMonthlyFee: 700,
    newDefaultBillingCycleDays: 30,
    service: service,
  );
}

Widget _app(
  Widget child, {
  double textScale = 1,
}) {
  return MaterialApp(
    theme: ThemeData(useMaterial3: true),
    builder: (context, content) => MediaQuery(
      data: MediaQuery.of(context).copyWith(
        textScaler: TextScaler.linear(textScale),
      ),
      child: content!,
    ),
    home: child,
  );
}

void main() {
  testWidgets(
    'compact loaded state shows counts and sticky CTA on a 320dp phone',
    (tester) async {
      tester.view.physicalSize = const Size(320, 760);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final service = _FakeShiftFeeService([
        _student('default', 600),
        _student('custom', 500),
      ]);

      await tester.pumpWidget(_app(_screen(service), textScale: 1.4));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Update Shift Fee'), findsOneWidget);
      expect(find.text('Morning shift'), findsOneWidget);
      final premiumHeader = tester.widget<Container>(
        find.byKey(const Key('shift-fee-premium-header')),
      );
      expect(
        (premiumHeader.decoration! as BoxDecoration).gradient,
        isNotNull,
      );
      expect(find.text('\u20b9700'), findsWidgets);
      await tester.scrollUntilVisible(
        find.byKey(const Key('default-fee-group')),
        120,
      );
      expect(tester.takeException(), isNull);
      expect(
        find.byKey(const ValueKey('option-trailing-Using default fee')),
        findsOneWidget,
      );
      expect(
        tester
            .widget<Text>(
              find.byKey(
                const ValueKey('option-trailing-Using default fee'),
              ),
            )
            .data,
        '1',
      );
      await tester.scrollUntilVisible(
        find.byKey(
          const ValueKey('option-trailing-Custom or discounted'),
        ),
        120,
      );
      expect(tester.takeException(), isNull);
      expect(
        tester
            .widget<Text>(
              find.byKey(
                const ValueKey('option-trailing-Custom or discounted'),
              ),
            )
            .data,
        '1',
      );

      final cta = find.byKey(const Key('apply-shift-fee'));
      expect(cta, findsOneWidget);
      expect(tester.getBottomRight(cta).dy, lessThanOrEqualTo(760));

      await tester.scrollUntilVisible(
        find.byKey(const Key('select-all-existing')),
        180,
      );
      expect(tester.takeException(), isNull);
      await tester.tap(find.byKey(const Key('select-all-existing')));
      await tester.pump();
      expect(tester.takeException(), isNull);

      expect(find.text('Existing students selected'), findsOneWidget);
      expect(find.text('Review 2 Students'), findsOneWidget);
      await tester.tap(find.byKey(const Key('apply-shift-fee')));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.text('Ready to update'), findsOneWidget);
      expect(find.text('Update Fee for 2 Students'), findsOneWidget);
      expect(service.applyCalls, 0);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('future-only selection updates only the Shift default',
      (tester) async {
    final service = _FakeShiftFeeService([_student('default', 600)]);
    await tester.pumpWidget(_app(_screen(service)));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.byKey(const Key('future-only-confirmation')),
      180,
    );
    final before = tester.widget<FilledButton>(
      find.byKey(const Key('apply-shift-fee')),
    );
    expect(before.onPressed, isNull);

    final confirmation = tester.widget<CheckboxListTile>(
      find.byKey(const Key('future-only-confirmation')),
    );
    confirmation.onChanged?.call(true);
    await tester.pump();
    expect(find.text('Update shift default'), findsOneWidget);
    await tester.tap(find.byKey(const Key('apply-shift-fee')));
    await tester.pumpAndSettle();

    expect(service.applyCalls, 1);
    expect(service.appliedSelection?.futureOnlyConfirmed, isTrue);
    expect(service.appliedSelection?.hasExistingSelection, isFalse);
  });

  testWidgets(
    'legacy Shift warning is compact and grouping is disabled but readable',
    (tester) async {
      final service = _FakeShiftFeeService([
        _student('legacy', 500),
      ]);
      await tester.pumpWidget(_app(_screen(service, oldFee: null)));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('legacy-shift-warning')), findsOneWidget);
      expect(
        find.text('Previous default fee is not configured'),
        findsOneWidget,
      );

      final defaultCheckbox = tester.widget<Checkbox>(
        find.descendant(
          of: find.byKey(const Key('default-fee-group')),
          matching: find.byType(Checkbox),
        ),
      );
      expect(defaultCheckbox.onChanged, isNull);
      expect(find.text('Unavailable'), findsOneWidget);

      final readableSubtitle = tester.widget<Text>(
        find.text('Unavailable until a previous default fee exists').first,
      );
      expect(readableSubtitle.style?.color?.a ?? 0, greaterThan(0.47));
      await tester.scrollUntilVisible(
        find.byKey(const Key('custom-fee-group')),
        120,
      );
      final customCheckbox = tester.widget<Checkbox>(
        find.descendant(
          of: find.byKey(const Key('custom-fee-group')),
          matching: find.byType(Checkbox),
        ),
      );
      expect(customCheckbox.onChanged, isNull);
      expect(
        tester
            .widget<Text>(
              find.byKey(
                const ValueKey('option-trailing-Custom or discounted'),
              ),
            )
            .data,
        'Unavailable',
      );
      expect(
        find.byKey(const Key('manual-fee-selection')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'missing index shows Retry and Back without URL, project ID or raw message',
    (tester) async {
      const rawUrl = 'https://console.firebase.google.com/project/my123-99994/'
          'firestore/indexes?create_composite=secret-token';
      final service = _FakeShiftFeeService(
        const [],
        loadError: FirebaseException(
          plugin: 'cloud_firestore',
          code: 'failed-precondition',
          message: 'The query requires an index. Create it here: $rawUrl',
        ),
      );
      await tester.pumpWidget(_app(_screen(service)));
      await tester.pumpAndSettle();

      expect(find.text('Student list unavailable'), findsOneWidget);
      expect(
        find.text(
          'The student list needs a database setup update. Please try again '
          'after the update is completed.',
        ),
        findsOneWidget,
      );
      expect(find.text('Retry'), findsOneWidget);
      expect(find.text('Back'), findsOneWidget);
      expect(
          find.textContaining('SHIFT_STUDENT_INDEX_REQUIRED'), findsOneWidget);
      expect(find.textContaining('firebase.google.com'), findsNothing);
      expect(find.textContaining('my123-99994'), findsNothing);
      expect(find.textContaining('secret-token'), findsNothing);
      expect(find.textContaining('failed-precondition'), findsNothing);
      expect(find.textContaining(rawUrl), findsNothing);
    },
  );

  testWidgets(
    'permission save failure is friendly and offers Retry and Back',
    (tester) async {
      const rawMessage = 'Missing or insufficient permissions for '
          'projects/my123-99994/databases/(default)/documents/private-path';
      final service = _FakeShiftFeeService(
        [_student('default', 600)],
        applyError: FirebaseException(
          plugin: 'cloud_firestore',
          code: 'permission-denied',
          message: rawMessage,
        ),
      );
      await tester.pumpWidget(_app(_screen(service)));
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.byKey(const Key('default-fee-group')),
        180,
      );
      final checkbox = tester.widget<Checkbox>(
        find.descendant(
          of: find.byKey(const Key('default-fee-group')),
          matching: find.byType(Checkbox),
        ),
      );
      checkbox.onChanged?.call(true);
      await tester.pump();

      await tester.tap(find.byKey(const Key('apply-shift-fee')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('apply-shift-fee')));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byKey(const Key('retry-shift-fee-save')),
        180,
      );

      expect(
        find.text('You do not have permission to perform this action.'),
        findsOneWidget,
      );
      expect(find.byKey(const Key('retry-shift-fee-save')), findsOneWidget);
      expect(find.byKey(const Key('back-from-shift-fee-save')), findsOneWidget);
      expect(find.textContaining('permission-denied'), findsNothing);
      expect(find.textContaining('my123-99994'), findsNothing);
      expect(find.textContaining('private-path'), findsNothing);
      expect(find.textContaining(rawMessage), findsNothing);
      expect(service.applyCalls, 1);

      tester
          .widget<FilledButton>(
            find.byKey(const Key('retry-shift-fee-save')),
          )
          .onPressed
          ?.call();
      await tester.pumpAndSettle();
      expect(service.applyCalls, 2);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('large text layout has no overflow and CTA remains visible',
      (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final service = _FakeShiftFeeService([
      _student('default', 600),
      _student('custom', 500),
    ]);

    await tester.pumpWidget(_app(_screen(service), textScale: 1.8));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    await tester.scrollUntilVisible(
      find.byKey(const Key('manual-fee-selection')),
      140,
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
    final cta = find.byKey(const Key('apply-shift-fee'));
    expect(cta, findsOneWidget);
    expect(tester.getBottomRight(cta).dy, lessThanOrEqualTo(800));
  });

  testWidgets('wide tablet layout keeps premium content constrained',
      (tester) async {
    tester.view.physicalSize = const Size(1024, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final service = _FakeShiftFeeService([
      _student('default', 600),
      _student('custom', 500),
    ]);

    await tester.pumpWidget(_app(_screen(service)));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('shift-fee-premium-header')), findsOneWidget);
    expect(find.byKey(const Key('apply-shift-fee')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('old Shift missing canonical defaults is not silently configured',
      (tester) async {
    final service = _FakeShiftFeeService(const []);
    await tester.pumpWidget(
      _app(
        EditShiftScreen(
          shiftId: 'legacy-shift',
          shiftData: const {
            'ownerUid': 'owner-a',
            'shiftName': 'Legacy Shift',
            'startTime': '7:00 AM',
            'endTime': '1:00 PM',
          },
          feeService: service,
          scheduleService: _FakeShiftScheduleService(),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Not configured.'), findsNWidgets(2));
    final feeField = tester.widget<TextField>(
      find.byKey(const Key('edit-shift-default-fee')),
    );
    final cycleField = tester.widget<TextField>(
      find.byKey(const Key('edit-shift-default-cycle')),
    );
    expect(feeField.controller?.text, isEmpty);
    expect(cycleField.controller?.text, isEmpty);
  });
}
