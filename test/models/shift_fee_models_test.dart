import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my123/models/shift_fee_models.dart';
import 'package:my123/models/student_model.dart';

ShiftFeeStudent student({
  required String id,
  required double fee,
  String feeMode = '',
  bool isDeleted = false,
  int updatedAtSeconds = 1,
}) {
  return ShiftFeeStudent(
    id: id,
    name: 'Student $id',
    shiftId: 'shift-1',
    feeAmount: fee,
    feeMode: feeMode,
    isDeleted: isDeleted,
    updatedAt: Timestamp(updatedAtSeconds, 0),
  );
}

void main() {
  group('Shift fee defaults', () {
    test('reads only canonical configured values', () {
      final configured = ShiftFeeDefaults.fromMap({
        'defaultMonthlyFee': 600,
        'defaultBillingCycleDays': 45,
      });
      final legacyOnly = ShiftFeeDefaults.fromMap({
        'monthlyFee': 700,
        'billingCycleDays': 30,
      });

      expect(configured.monthlyFee, 600);
      expect(configured.billingCycleDays, 45);
      expect(configured.isFullyConfigured, isTrue);
      expect(legacyOnly.monthlyFee, isNull);
      expect(legacyOnly.billingCycleDays, isNull);
      expect(legacyOnly.isFullyConfigured, isFalse);
    });
  });

  group('Student fee mode', () {
    test('fee equality alone classifies a legacy Student as Shift default', () {
      expect(
        student(id: 'same-cycle-30', fee: 600).classify(600),
        ShiftFeeStudentKind.shiftDefault,
      );
      expect(
        student(id: 'same-cycle-45', fee: 600).classify(600),
        ShiftFeeStudentKind.shiftDefault,
      );
      expect(
        student(id: 'discounted', fee: 500).classify(600),
        ShiftFeeStudentKind.custom,
      );
    });

    test('an explicit canonical fee mode wins for existing Students', () {
      expect(
        student(
          id: 'explicit-default',
          fee: 500,
          feeMode: StudentModel.feeModeShiftDefault,
        ).classify(600),
        ShiftFeeStudentKind.shiftDefault,
      );
      expect(
        student(
          id: 'explicit-custom',
          fee: 600,
          feeMode: StudentModel.feeModeCustom,
        ).classify(600),
        ShiftFeeStudentKind.custom,
      );
    });

    test('Student form fee edits restore default or custom mode', () {
      expect(
        resolveStudentFeeMode(
          studentFeeAmount: 600,
          shiftDefaultMonthlyFee: 600,
        ),
        StudentModel.feeModeShiftDefault,
      );
      expect(
        resolveStudentFeeMode(
          studentFeeAmount: 500,
          shiftDefaultMonthlyFee: 600,
        ),
        StudentModel.feeModeCustom,
      );
      expect(
        resolveStudentFeeMode(
          studentFeeAmount: 600,
          shiftDefaultMonthlyFee: null,
        ),
        StudentModel.feeModeCustom,
      );
    });
  });

  group('Authoritative selection preview', () {
    final students = <ShiftFeeStudent>[
      student(id: 'default', fee: 600),
      student(id: 'custom', fee: 500),
      student(id: 'manual', fee: 450),
      student(id: 'deleted', fee: 600, isDeleted: true),
    ];

    test('unions groups and manual IDs, deduplicating by document ID', () {
      final preview = buildShiftFeePreview(
        students: students,
        oldShiftDefaultFee: 600,
        selection: ShiftFeeSelection(
          includeDefaultFeeStudents: true,
          includeCustomFeeStudents: true,
          manuallySelectedStudentIds: const {'default', 'manual', 'deleted'},
        ),
      );

      expect(preview.affectedStudentIds, {'default', 'custom', 'manual'});
      expect(preview.uniqueAffectedCount, 3);
      expect(preview.duplicateSelectionCount, 2);
      expect(preview.totalEligibleStudents, 3);
      expect(preview.unchangedCount, 0);
      expect(preview.students.map((value) => value.id), isNot(contains('deleted')));
    });

    test('manual selection keeps multiple eligible IDs only', () {
      final preview = buildShiftFeePreview(
        students: students,
        oldShiftDefaultFee: 600,
        selection: ShiftFeeSelection(
          manuallySelectedStudentIds: const {
            'default',
            'custom',
            'missing',
            'deleted',
          },
        ),
      );

      expect(preview.manuallySelectedStudentIds, {'default', 'custom'});
      expect(preview.affectedStudentIds, {'default', 'custom'});
    });

    test('student state changes make the preview signature stale', () {
      final original = buildShiftFeePreview(
        students: students,
        oldShiftDefaultFee: 600,
        selection: ShiftFeeSelection(includeDefaultFeeStudents: true),
      );
      final changed = buildShiftFeePreview(
        students: [
          student(id: 'default', fee: 601, updatedAtSeconds: 2),
          ...students.skip(1),
        ],
        oldShiftDefaultFee: 600,
        selection: ShiftFeeSelection(includeDefaultFeeStudents: true),
      );

      expect(changed.signature, isNot(original.signature));
    });
  });

  test('propagation patch contains exactly the approved Student fields', () {
    final marker = Object();
    final patch = buildShiftFeeStudentPatch(
      newFee: 700.004,
      updatedAt: marker,
    );

    expect(patch.keys.toSet(), {'feeAmount', 'feeMode', 'updatedAt'});
    expect(patch['feeAmount'], 700);
    expect(patch['feeMode'], StudentModel.feeModeShiftDefault);
    expect(patch['updatedAt'], same(marker));
    for (final protectedField in const [
      'currentCycleFee',
      'pendingFee',
      'pendingAmount',
      'totalPending',
      'nextDueDate',
      'dueDate',
      'dueDateKey',
      'validityDays',
      'paidFee',
      'totalPaid',
      'initialPaid',
      'advanceBalance',
      'walletBalance',
      'lastBillingCycleKey',
      'lastCycleFeeAdded',
      'lastWalletAdjusted',
      'lastBillingProcessedAt',
    ]) {
      expect(patch, isNot(contains(protectedField)));
    }
  });

  test('large target sets are split below the Firestore write limit', () {
    final targets = List<int>.generate(361, (index) => index);
    final chunks = chunkShiftFeeItems(targets, chunkSize: 180);

    expect(chunks.map((chunk) => chunk.length), [180, 180, 1]);
    expect(chunks.expand((chunk) => chunk).toList(), targets);
    expect(
      () => chunkShiftFeeItems(targets, chunkSize: 0),
      throwsArgumentError,
    );
  });

  test('Shift create data saves only canonical fee and cycle defaults', () {
    final createdAt = Object();
    final updatedAt = Object();
    final data = buildShiftCreateData(
      shiftId: 'shift-1',
      ownerUid: 'owner-1',
      libraryId: 'default_library',
      shiftName: ' Morning ',
      startTime: ' 7:00 AM ',
      endTime: ' 1:00 PM ',
      defaultMonthlyFee: 600.004,
      defaultBillingCycleDays: 45,
      createdAt: createdAt,
      updatedAt: updatedAt,
    );

    expect(data['defaultMonthlyFee'], 600);
    expect(data['defaultBillingCycleDays'], 45);
    expect(data['shiftName'], 'Morning');
    expect(data['shiftNameLower'], 'morning');
    expect(data['createdAt'], same(createdAt));
    expect(data['updatedAt'], same(updatedAt));
    expect(data, isNot(contains('monthlyFee')));
    expect(data, isNot(contains('billingCycleDays')));
  });

  test('Shift defaults produce one-time form text that remains owner-editable',
      () {
    final defaults = ShiftFeeDefaults.fromMap({
      'defaultMonthlyFee': 600,
      'defaultBillingCycleDays': 45,
    });
    var feeText = formatShiftFeeInput(defaults.monthlyFee!);
    var cycleText = defaults.billingCycleDays.toString();

    expect(feeText, '600');
    expect(cycleText, '45');
    feeText = '550';
    cycleText = '60';
    expect(feeText, '550');
    expect(cycleText, '60');
    expect(
      resolveStudentFeeMode(
        studentFeeAmount: double.parse(feeText),
        shiftDefaultMonthlyFee: defaults.monthlyFee,
      ),
      StudentModel.feeModeCustom,
    );
  });

  test('StudentModel persists canonical feeMode without duplicate fields', () {
    final model = StudentModel.fromMap('student-1', {
      'studentName': 'Amit',
      'studentType': 'booked',
      'feeAmount': 600,
      'feeMode': 'shiftDefault',
      'validityDays': 45,
      'pendingFee': 200,
    });
    final saved = model.toMapForUpdate();

    expect(model.feeMode, StudentModel.feeModeShiftDefault);
    expect(saved['feeMode'], StudentModel.feeModeShiftDefault);
    expect(saved['feeAmount'], 600);
    expect(saved['validityDays'], 45);
    expect(saved, isNot(contains('monthlyFee')));
    expect(saved, isNot(contains('billingCycleDays')));
  });
}
