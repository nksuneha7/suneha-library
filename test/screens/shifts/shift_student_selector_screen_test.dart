import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my123/models/shift_fee_models.dart';
import 'package:my123/screens/shifts/shift_student_selector_screen.dart';
import 'package:my123/services/shift_fee_service.dart';

ShiftFeeStudent _student(String id, String name, double fee) {
  return ShiftFeeStudent(
    id: id,
    name: name,
    shiftId: 'shift-1',
    feeAmount: fee,
    feeMode: '',
    isDeleted: false,
  );
}

class _PagedFakeService implements ShiftFeeDataSource {
  _PagedFakeService(
    this.students, {
    this.loadError,
  });

  final List<ShiftFeeStudent> students;
  final Object? loadError;
  int unfilteredCalls = 0;

  @override
  String createOperationId(String shiftId) => 'operation-1234567890';

  @override
  Future<List<ShiftFeeStudent>> loadAllEligibleStudents({
    required String shiftId,
    Source source = Source.server,
  }) async {
    final error = loadError;
    if (error != null) throw error;
    return students;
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
    if (search.trim().isNotEmpty) {
      final term = search.trim().toLowerCase();
      return ShiftFeeStudentPage(
        students: students
            .where((student) => student.name.toLowerCase().startsWith(term))
            .toList(),
        lastDocument: null,
        hasMore: false,
      );
    }
    unfilteredCalls++;
    return ShiftFeeStudentPage(
      students: unfilteredCalls == 1 ? [students.first] : [students.last],
      lastDocument: null,
      hasMore: unfilteredCalls == 1,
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
  }) {
    throw UnimplementedError();
  }
}

void main() {
  testWidgets('multi-page and search changes preserve selected student IDs',
      (tester) async {
    tester.view.physicalSize = const Size(320, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final service = _PagedFakeService([
      _student('amit', 'Amit', 600),
      _student('rahul', 'Rahul', 500),
    ]);
    Set<String>? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: FilledButton(
              onPressed: () async {
                result = await Navigator.push<Set<String>>(
                  context,
                  MaterialPageRoute(
                    builder: (_) => ShiftStudentSelectorScreen(
                      shiftId: 'shift-1',
                      oldShiftDefaultFee: 600,
                      initiallySelectedIds: const {},
                      service: service,
                    ),
                  ),
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Search students...'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('shift-student-amit')));
    await tester.pump();
    expect(find.text('1 student selected'), findsOneWidget);

    await tester.tap(find.text('Load more'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.tap(find.byKey(const ValueKey('shift-student-rahul')));
    await tester.pump();
    expect(find.text('2 students selected'), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('shift-student-search')),
      'Rah',
    );
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey('shift-student-amit')), findsNothing);
    expect(find.byKey(const ValueKey('shift-student-rahul')), findsOneWidget);
    expect(find.text('2 students selected'), findsOneWidget);

    await tester.tap(find.byKey(const Key('finish-student-selection')));
    await tester.pumpAndSettle();
    expect(result, {'amit', 'rahul'});
    expect(tester.takeException(), isNull);
  });

  testWidgets('Select all and Clear remain independent compact actions',
      (tester) async {
    final service = _PagedFakeService([
      _student('amit', 'Amit', 600),
      _student('rahul', 'Rahul', 500),
    ]);
    await tester.pumpWidget(
      MaterialApp(
        home: ShiftStudentSelectorScreen(
          shiftId: 'shift-1',
          oldShiftDefaultFee: 600,
          initiallySelectedIds: const {'off-page'},
          service: service,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('select-visible-students')));
    await tester.pump();
    expect(find.text('2 students selected'), findsOneWidget);

    await tester.tap(find.byKey(const Key('clear-selected-students-top')));
    await tester.pump();
    expect(find.text('0 students selected'), findsOneWidget);
  });

  testWidgets(
    'selector missing-index state has Retry and Back and hides raw Firebase data',
    (tester) async {
      final service = _PagedFakeService(
        const [],
        loadError: FirebaseException(
          plugin: 'cloud_firestore',
          code: 'failed-precondition',
          message:
              'Create index at https://console.firebase.google.com/project/'
              'my123-99994/firestore/indexes?create_composite=secret-token',
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: ShiftStudentSelectorScreen(
            shiftId: 'shift-1',
            oldShiftDefaultFee: 600,
            initiallySelectedIds: const {},
            service: service,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Student list unavailable'), findsOneWidget);
      expect(find.byKey(const Key('retry-selector-load')), findsOneWidget);
      expect(find.byKey(const Key('back-from-selector-load')), findsOneWidget);
      expect(
          find.textContaining('SHIFT_STUDENT_INDEX_REQUIRED'), findsOneWidget);
      expect(find.textContaining('firebase.google.com'), findsNothing);
      expect(find.textContaining('my123-99994'), findsNothing);
      expect(find.textContaining('secret-token'), findsNothing);
      expect(find.textContaining('failed-precondition'), findsNothing);
      expect(find.text('0 students selected'), findsOneWidget);
    },
  );
}
