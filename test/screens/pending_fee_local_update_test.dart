import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my123/models/student_model.dart';
import 'package:my123/screens/pending_fee_local_update.dart';
import 'package:my123/services/firestore_service.dart';

StudentModel student({
  required String id,
  required double pending,
  double totalPaid = 0,
  double advanceBalance = 0,
  bool? isPending,
  Timestamp? nextDueDate,
}) {
  return StudentModel.empty().copyWith(
    id: id,
    studentName: 'Student $id',
    studentType: 'booked',
    pendingFeeAmount: pending,
    totalPaid: totalPaid,
    advanceBalance: advanceBalance,
    isPending: isPending ?? pending > 0,
    nextDueDate: nextDueDate,
  );
}

class TargetedUpdateHarness extends StatefulWidget {
  const TargetedUpdateHarness({super.key});

  @override
  State<TargetedUpdateHarness> createState() => TargetedUpdateHarnessState();
}

class TargetedUpdateHarnessState extends State<TargetedUpdateHarness> {
  final ScrollController scrollController = ScrollController();
  final Object paginationCursor = Object();
  final Set<String> appliedPaymentIds = <String>{};
  final List<StudentModel> students = List<StudentModel>.generate(
    30,
    (index) => student(id: '$index', pending: 100 + index.toDouble()),
  );
  final bool hasMore = true;
  final String searchText = 'student';

  void applyTargetedUpdate() {
    final current = students[15];
    final plan = planPendingFeeLocalUpdate(
      students: students,
      appliedPaymentIds: appliedPaymentIds,
      paymentId: 'payment-state',
      studentId: current.id,
      updatedStudent: current.copyWith(
        pendingFeeAmount: 0,
        isPending: false,
      ),
      totalPendingStudents: 30,
      totalPendingAmount: 3435,
    );
    appliedPaymentIds.add(plan.paymentId);
    setState(() => plan.applyTo(students));
  }

  @override
  void dispose() {
    scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      home: Scaffold(
        floatingActionButton: FloatingActionButton(
          key: const Key('apply-targeted-update'),
          onPressed: applyTargetedUpdate,
        ),
        body: ListView.builder(
          controller: scrollController,
          itemExtent: 60,
          itemCount: students.length,
          itemBuilder: (context, index) => Text(students[index].id),
        ),
      ),
    );
  }
}

void main() {
  test('full payment removes only the paid student', () {
    final paidStudent = student(id: 'paid', pending: 100);
    final untouchedA = student(id: 'a', pending: 200);
    final untouchedB = student(id: 'b', pending: 300);
    final students = <StudentModel>[paidStudent, untouchedA, untouchedB];

    final plan = planPendingFeeLocalUpdate(
      students: students,
      appliedPaymentIds: const <String>{},
      paymentId: 'payment-full',
      studentId: 'paid',
      updatedStudent: paidStudent.copyWith(
        pendingFeeAmount: 0,
        totalPaid: 100,
        isPending: false,
      ),
      totalPendingStudents: 3,
      totalPendingAmount: 600,
    );

    expect(plan.kind, PendingFeeLocalUpdateKind.removed);
    plan.applyTo(students);

    expect(students, hasLength(2));
    expect(students.map((item) => item.id), <String>['a', 'b']);
    expect(students[0], same(untouchedA));
    expect(students[1], same(untouchedB));
    expect(plan.updatedTotalPendingStudents, 2);
    expect(plan.updatedTotalPendingAmount, 500);
  });

  test('partial payment replaces only the paid student', () {
    final paidStudent = student(id: 'paid', pending: 100, totalPaid: 200);
    final untouchedA = student(id: 'a', pending: 200);
    final untouchedB = student(id: 'b', pending: 300);
    final updatedPaidStudent = paidStudent.copyWith(
      pendingFeeAmount: 40,
      totalPaid: 260,
      isPending: true,
    );
    final students = <StudentModel>[paidStudent, untouchedA, untouchedB];

    final plan = planPendingFeeLocalUpdate(
      students: students,
      appliedPaymentIds: const <String>{},
      paymentId: 'payment-partial',
      studentId: 'paid',
      updatedStudent: updatedPaidStudent,
      totalPendingStudents: 3,
      totalPendingAmount: 600,
    );

    expect(plan.kind, PendingFeeLocalUpdateKind.updated);
    plan.applyTo(students);

    expect(students, hasLength(3));
    expect(students[0], same(updatedPaidStudent));
    expect(students[1], same(untouchedA));
    expect(students[2], same(untouchedB));
    expect(plan.updatedTotalPendingStudents, 3);
    expect(plan.updatedTotalPendingAmount, 540);
  });

  testWidgets('targeted update preserves pagination search and scroll state',
      (tester) async {
    await tester.pumpWidget(const TargetedUpdateHarness());
    final state = tester.state<TargetedUpdateHarnessState>(
      find.byType(TargetedUpdateHarness),
    );
    final cursorBefore = state.paginationCursor;
    final hasMoreBefore = state.hasMore;
    final searchBefore = state.searchText;
    state.scrollController.jumpTo(480);
    await tester.pump();
    final scrollBefore = state.scrollController.offset;

    await tester.tap(find.byKey(const Key('apply-targeted-update')));
    await tester.pump();

    expect(state.paginationCursor, same(cursorBefore));
    expect(state.hasMore, hasMoreBefore);
    expect(state.searchText, searchBefore);
    expect(state.scrollController.offset, scrollBefore);
    expect(state.students.any((item) => item.id == '15'), isFalse);
  });

  test('failed payment leaves the local list unchanged', () async {
    final first = student(id: 'a', pending: 100);
    final second = student(id: 'b', pending: 200);
    final students = <StudentModel>[first, second];

    Future<void> submitAndApply(Future<StudentModel> submission) async {
      final updated = await submission;
      final plan = planPendingFeeLocalUpdate(
        students: students,
        appliedPaymentIds: const <String>{},
        paymentId: 'payment-failed',
        studentId: updated.id,
        updatedStudent: updated,
        totalPendingStudents: 2,
        totalPendingAmount: 300,
      );
      plan.applyTo(students);
    }

    await expectLater(
      submitAndApply(Future<StudentModel>.error(
        StateError('transaction rolled back'),
      )),
      throwsStateError,
    );

    expect(students, hasLength(2));
    expect(students[0], same(first));
    expect(students[1], same(second));
  });

  test('duplicate payment notification is a no-op', () {
    final paidStudent = student(id: 'paid', pending: 100);
    final untouched = student(id: 'other', pending: 200);
    final students = <StudentModel>[paidStudent, untouched];
    final appliedPaymentIds = <String>{};
    final updated = paidStudent.copyWith(
      pendingFeeAmount: 40,
      totalPaid: 60,
      isPending: true,
    );

    final first = planPendingFeeLocalUpdate(
      students: students,
      appliedPaymentIds: appliedPaymentIds,
      paymentId: 'payment-duplicate',
      studentId: 'paid',
      updatedStudent: updated,
      totalPendingStudents: 2,
      totalPendingAmount: 300,
    );
    appliedPaymentIds.add(first.paymentId);
    first.applyTo(students);
    final listAfterFirstUpdate = List<StudentModel>.of(students);

    final duplicate = planPendingFeeLocalUpdate(
      students: students,
      appliedPaymentIds: appliedPaymentIds,
      paymentId: 'payment-duplicate',
      studentId: 'paid',
      updatedStudent: updated,
      totalPendingStudents: first.updatedTotalPendingStudents,
      totalPendingAmount: first.updatedTotalPendingAmount,
    );
    duplicate.applyTo(students);

    expect(duplicate.kind, PendingFeeLocalUpdateKind.duplicate);
    expect(students[0], same(listAfterFirstUpdate[0]));
    expect(students[1], same(listAfterFirstUpdate[1]));
  });

  test('student no longer on the loaded page is not inserted', () {
    final untouched = student(id: 'other', pending: 200);
    final students = <StudentModel>[untouched];

    final plan = planPendingFeeLocalUpdate(
      students: students,
      appliedPaymentIds: const <String>{},
      paymentId: 'payment-not-found',
      studentId: 'missing',
      updatedStudent: student(id: 'missing', pending: 50),
      totalPendingStudents: 10,
      totalPendingAmount: 1000,
    );
    plan.applyTo(students);

    expect(plan.kind, PendingFeeLocalUpdateKind.notFound);
    expect(students, <StudentModel>[untouched]);
    expect(plan.updatedTotalPendingStudents, isNull);
    expect(plan.updatedTotalPendingAmount, isNull);
  });

  test('payment result exposes authoritative updated fee values', () {
    final nextDueDate = Timestamp.fromDate(DateTime(2026, 8, 24));
    final updated = student(
      id: 'paid',
      pending: 40,
      totalPaid: 960,
      advanceBalance: 25,
      isPending: true,
      nextDueDate: nextDueDate,
    ).copyWith(dueDate: '24/08/2026');
    final result = FeePaymentResult(
      studentId: 'paid',
      updatedStudent: updated,
      feeTransactionId: 'payment-result',
      cashAmount: 50,
      walletUsed: 10,
      remainingPending: 40,
    );

    expect(result.amountPaid, 60);
    expect(result.updatedPendingFee, 40);
    expect(result.updatedTotalPaid, 960);
    expect(result.updatedAdvanceBalance, 25);
    expect(result.updatedFeeStatus, 'pending');
    expect(result.updatedIsPending, isTrue);
    expect(result.updatedNextDueDate, nextDueDate);
    expect(result.updatedDueDate, '24/08/2026');
    expect(result.updatedDueDateKey, '2026-08-24');
    expect(result.updatedDueDateValues['dueDateKey'], '2026-08-24');
  });
}
