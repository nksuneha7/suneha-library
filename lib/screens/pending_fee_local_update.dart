import '../models/student_model.dart';

enum PendingFeeLocalUpdateKind {
  updated,
  inserted,
  removed,
  notFound,
  duplicate,
}

class PendingFeeLocalUpdatePlan {
  const PendingFeeLocalUpdatePlan({
    required this.kind,
    required this.paymentId,
    required this.studentId,
    this.index,
    this.updatedStudent,
    this.updatedTotalPendingStudents,
    this.updatedTotalPendingAmount,
  });

  final PendingFeeLocalUpdateKind kind;
  final String paymentId;
  final String studentId;
  final int? index;
  final StudentModel? updatedStudent;
  final int? updatedTotalPendingStudents;
  final double? updatedTotalPendingAmount;

  bool get changesList =>
      kind == PendingFeeLocalUpdateKind.updated ||
      kind == PendingFeeLocalUpdateKind.inserted ||
      kind == PendingFeeLocalUpdateKind.removed;

  void applyTo(List<StudentModel> students) {
    if (!changesList) return;

    if (kind == PendingFeeLocalUpdateKind.inserted) {
      final replacement = updatedStudent;

      if (replacement == null) return;

      students.removeWhere(
        (student) => student.id == studentId,
      );

      students.insert(0, replacement);
      return;
    }

    final plannedIndex = index;
    final currentIndex = plannedIndex != null &&
            plannedIndex >= 0 &&
            plannedIndex < students.length &&
            students[plannedIndex].id == studentId
        ? plannedIndex
        : students.indexWhere((student) => student.id == studentId);
    if (currentIndex < 0) return;

    if (kind == PendingFeeLocalUpdateKind.removed) {
      students.removeAt(currentIndex);
      return;
    }

    final replacement = updatedStudent;
    if (replacement != null) {
      students[currentIndex] = replacement;
    }
  }
}

PendingFeeLocalUpdatePlan planPendingFeeLocalUpdate({
  required List<StudentModel> students,
  required Set<String> appliedPaymentIds,
  required String paymentId,
  required String studentId,
  required StudentModel updatedStudent,
  required int? totalPendingStudents,
  required double? totalPendingAmount,
}) {
  if (appliedPaymentIds.contains(paymentId)) {
    return PendingFeeLocalUpdatePlan(
      kind: PendingFeeLocalUpdateKind.duplicate,
      paymentId: paymentId,
      studentId: studentId,
    );
  }

  final updatedPending = updatedStudent.pendingFee;

  final remainsPending =
      !updatedStudent.isDemo && updatedStudent.isPending && updatedPending > 0;

  final index = students.indexWhere(
    (student) => student.id == studentId,
  );

  if (index < 0) {
    if (!remainsPending) {
      return PendingFeeLocalUpdatePlan(
        kind: PendingFeeLocalUpdateKind.notFound,
        paymentId: paymentId,
        studentId: studentId,
      );
    }

    return PendingFeeLocalUpdatePlan(
      kind: PendingFeeLocalUpdateKind.inserted,
      paymentId: paymentId,
      studentId: studentId,
      updatedStudent: updatedStudent,
      updatedTotalPendingStudents:
          totalPendingStudents == null ? null : totalPendingStudents + 1,
      updatedTotalPendingAmount: totalPendingAmount == null
          ? null
          : totalPendingAmount + updatedPending,
    );
  }

  final previousPending = students[index].pendingFee;
  int? nextCount = totalPendingStudents;
  if (nextCount != null && previousPending > 0 && !remainsPending) {
    nextCount = nextCount > 0 ? nextCount - 1 : 0;
  }

  double? nextAmount = totalPendingAmount;
  if (nextAmount != null) {
    final adjusted =
        nextAmount - previousPending + (remainsPending ? updatedPending : 0);
    nextAmount = adjusted > 0 ? adjusted : 0;
  }

  return PendingFeeLocalUpdatePlan(
    kind: remainsPending
        ? PendingFeeLocalUpdateKind.updated
        : PendingFeeLocalUpdateKind.removed,
    paymentId: paymentId,
    studentId: studentId,
    index: index,
    updatedStudent: remainsPending ? updatedStudent : null,
    updatedTotalPendingStudents: nextCount,
    updatedTotalPendingAmount: nextAmount,
  );
}
