import 'package:flutter_test/flutter_test.dart';
import 'package:my123/models/student_model.dart';
import 'package:my123/services/owner_data_change_notifier.dart';

void main() {
  test('duplicate Seat assignment notification is emitted only once', () {
    final notifier = OwnerDataChangeNotifier.instance;
    var calls = 0;
    void listener() => calls++;
    notifier.addListener(listener);
    addTearDown(() => notifier.removeListener(listener));

    notifier.notifySeatAssignmentChanged(
      ownerUid: 'owner-1',
      studentId: 'student-1',
      seatId: 'seat-1',
      shiftId: 'morning',
      changeId: 'assignment-op-1',
    );
    notifier.notifySeatAssignmentChanged(
      ownerUid: 'owner-1',
      studentId: 'student-1',
      seatId: 'seat-1',
      shiftId: 'morning',
      changeId: 'assignment-op-1',
    );

    expect(calls, 1);
    expect(notifier.lastChange?.type, OwnerDataChangeType.seatAssignmentChanged);
    expect(notifier.lastChange?.studentId, 'student-1');
  });

  test('student change event carries owner scope and increments sequence', () {
    final notifier = OwnerDataChangeNotifier.instance;
    var notifications = 0;

    void listener() {
      notifications++;
    }

    notifier.addListener(listener);
    addTearDown(() => notifier.removeListener(listener));

    notifier.notifyStudentChanged(
      ownerUid: 'owner-a',
      studentId: 'student-1',
    );

    final first = notifier.lastChange;

    final updatedStudent = StudentModel.empty().copyWith(
      id: 'student-1',
      pendingFeeAmount: 250,
      totalPaid: 750,
      isPending: true,
    );

    notifier.notifyFeePaymentRecorded(
      ownerUid: 'owner-a',
      studentId: 'student-1',
      feeTransactionId: 'payment-1',
      updatedStudent: updatedStudent,
    );

    final second = notifier.lastChange;

    expect(notifications, 2);
    expect(first?.type, OwnerDataChangeType.studentChanged);
    expect(first?.ownerUid, 'owner-a');
    expect(first?.studentId, 'student-1');
    expect(second?.type, OwnerDataChangeType.feePaymentRecorded);
    expect(second?.ownerUid, 'owner-a');
    expect(second?.studentId, 'student-1');
    expect(second?.changeId, 'payment-1');
    expect(second?.updatedStudent, same(updatedStudent));
    expect(second!.sequence, greaterThan(first!.sequence));
  });

  test('Shift fee event deduplicates Students and notifies exactly once', () {
    final notifier = OwnerDataChangeNotifier.instance;
    var notifications = 0;

    void listener() {
      notifications++;
    }

    notifier.addListener(listener);
    addTearDown(() => notifier.removeListener(listener));

    final first = StudentModel.empty().copyWith(
      id: 'student-1',
      feeAmount: 700,
      feeMode: StudentModel.feeModeShiftDefault,
      pendingFeeAmount: 200,
      validityDays: 45,
    );
    final duplicate = first.copyWith(feeAmount: 750);
    final second = StudentModel.empty().copyWith(
      id: 'student-2',
      feeAmount: 700,
      feeMode: StudentModel.feeModeShiftDefault,
    );

    notifier.notifyShiftFeeUpdated(
      ownerUid: 'owner-a',
      operationId: 'operation-a',
      updatedStudents: [first, duplicate, second],
    );

    final event = notifier.lastChange;
    expect(notifications, 1);
    expect(event?.type, OwnerDataChangeType.shiftFeeUpdated);
    expect(event?.ownerUid, 'owner-a');
    expect(event?.changeId, 'operation-a');
    expect(event?.updatedStudents.map((value) => value.id), [
      'student-1',
      'student-2',
    ]);
    expect(event?.updatedStudents.first.feeAmount, 750);
    expect(event?.updatedStudents.first.pendingFee, 200);
    expect(event?.updatedStudents.first.validityDays, 45);
  });

  test('logout clears owner-specific change and deduplication state', () {
    final notifier = OwnerDataChangeNotifier.instance;
    notifier.notifySeatAssignmentChanged(
      ownerUid: 'owner-a',
      studentId: 'student-a',
      changeId: 'shared-operation-id',
    );

    notifier.clearRuntimeSession();

    expect(notifier.lastChange, isNull);
    notifier.notifySeatAssignmentChanged(
      ownerUid: 'owner-b',
      studentId: 'student-b',
      changeId: 'shared-operation-id',
    );
    expect(notifier.lastChange?.ownerUid, 'owner-b');
  });

  test('dueCyclesProcessed notifies active listeners and skips non-positive counts',
      () {
    final notifier = OwnerDataChangeNotifier.instance;
    notifier.clearRuntimeSession();
    var calls = 0;
    void listener() => calls++;
    notifier.addListener(listener);
    addTearDown(() {
      notifier.removeListener(listener);
      notifier.clearRuntimeSession();
    });

    notifier.notifyDueCyclesProcessed(ownerUid: 'owner-a', processedCount: 0);
    notifier.notifyDueCyclesProcessed(ownerUid: '', processedCount: 3);
    expect(calls, 0);

    notifier.notifyDueCyclesProcessed(ownerUid: 'owner-a', processedCount: 4);
    expect(calls, 1);
    expect(notifier.lastChange?.type, OwnerDataChangeType.dueCyclesProcessed);
    expect(notifier.lastChange?.ownerUid, 'owner-a');
  });
}
