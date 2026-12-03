import 'package:cloud_firestore/cloud_firestore.dart';

import 'student_model.dart';

double normalizeRecurringFee(dynamic value) {
  final parsed = value is num
      ? value.toDouble()
      : double.tryParse(value?.toString().trim() ?? '');
  if (parsed == null || !parsed.isFinite) return 0;
  return (parsed * 100).roundToDouble() / 100;
}

int? positiveIntOrNull(dynamic value) {
  final parsed = value is int
      ? value
      : value is num
          ? value.toInt()
          : int.tryParse(value?.toString().trim() ?? '');
  return parsed != null && parsed > 0 ? parsed : null;
}

String formatShiftFeeInput(double value) {
  final normalized = normalizeRecurringFee(value);
  return normalized.toStringAsFixed(normalized % 1 == 0 ? 0 : 2);
}

String resolveStudentFeeMode({
  required double studentFeeAmount,
  required double? shiftDefaultMonthlyFee,
}) {
  if (shiftDefaultMonthlyFee == null || shiftDefaultMonthlyFee <= 0) {
    return StudentModel.feeModeCustom;
  }
  return normalizeRecurringFee(studentFeeAmount) ==
          normalizeRecurringFee(shiftDefaultMonthlyFee)
      ? StudentModel.feeModeShiftDefault
      : StudentModel.feeModeCustom;
}

Map<String, dynamic> buildShiftCreateData({
  required String shiftId,
  required String ownerUid,
  required String libraryId,
  required String shiftName,
  required String startTime,
  required String endTime,
  required double defaultMonthlyFee,
  required int defaultBillingCycleDays,
  required Object createdAt,
  required Object updatedAt,
}) {
  final normalizedFee = normalizeRecurringFee(defaultMonthlyFee);
  if (normalizedFee <= 0) {
    throw ArgumentError.value(defaultMonthlyFee, 'defaultMonthlyFee');
  }
  if (defaultBillingCycleDays <= 0) {
    throw ArgumentError.value(
      defaultBillingCycleDays,
      'defaultBillingCycleDays',
    );
  }
  final normalizedName = shiftName.trim();
  return <String, dynamic>{
    'id': shiftId,
    'ownerUid': ownerUid,
    'libraryId': libraryId,
    'shiftName': normalizedName,
    'shiftNameLower': normalizedName.toLowerCase(),
    'startTime': startTime.trim(),
    'endTime': endTime.trim(),
    'defaultMonthlyFee': normalizedFee,
    'defaultBillingCycleDays': defaultBillingCycleDays,
    'studentsCount': 0,
    'isActive': true,
    'createdAt': createdAt,
    'updatedAt': updatedAt,
  };
}

Map<String, dynamic> buildShiftFeeStudentPatch({
  required double newFee,
  required Object updatedAt,
}) {
  return <String, dynamic>{
    'feeAmount': normalizeRecurringFee(newFee),
    'feeMode': StudentModel.feeModeShiftDefault,
    'updatedAt': updatedAt,
  };
}

List<List<T>> chunkShiftFeeItems<T>(
  List<T> items, {
  required int chunkSize,
}) {
  if (chunkSize <= 0) {
    throw ArgumentError.value(chunkSize, 'chunkSize');
  }
  final chunks = <List<T>>[];
  for (var offset = 0; offset < items.length; offset += chunkSize) {
    final end = (offset + chunkSize).clamp(0, items.length);
    chunks.add(List<T>.unmodifiable(items.sublist(offset, end)));
  }
  return List<List<T>>.unmodifiable(chunks);
}

class ShiftFeeDefaults {
  const ShiftFeeDefaults({
    required this.monthlyFee,
    required this.billingCycleDays,
  });

  final double? monthlyFee;
  final int? billingCycleDays;

  bool get hasMonthlyFee => monthlyFee != null && monthlyFee! > 0;
  bool get hasBillingCycleDays =>
      billingCycleDays != null && billingCycleDays! > 0;
  bool get isFullyConfigured => hasMonthlyFee && hasBillingCycleDays;

  factory ShiftFeeDefaults.fromMap(Map<String, dynamic> data) {
    final fee = normalizeRecurringFee(data['defaultMonthlyFee']);
    return ShiftFeeDefaults(
      monthlyFee: fee > 0 ? fee : null,
      billingCycleDays: positiveIntOrNull(data['defaultBillingCycleDays']),
    );
  }
}

enum ShiftFeeStudentKind {
  shiftDefault,
  custom,
}

class ShiftFeeStudent {
  const ShiftFeeStudent({
    required this.id,
    required this.name,
    required this.shiftId,
    required this.feeAmount,
    required this.feeMode,
    required this.isDeleted,
    this.updatedAt,
  });

  final String id;
  final String name;
  final String shiftId;
  final double feeAmount;
  final String feeMode;
  final bool isDeleted;
  final Timestamp? updatedAt;

  factory ShiftFeeStudent.fromFirestore(
    String id,
    Map<String, dynamic> data,
  ) {
    return ShiftFeeStudent(
      id: id,
      name: (data['studentName'] ?? data['name'] ?? '').toString().trim(),
      shiftId: (data['shiftId'] ?? '').toString().trim(),
      feeAmount: normalizeRecurringFee(
        data['feeAmount'] ?? data['monthlyFee'],
      ),
      feeMode: (data['feeMode'] ?? '').toString().trim(),
      isDeleted: data['isDeleted'] == true,
      updatedAt: data['updatedAt'] is Timestamp
          ? data['updatedAt'] as Timestamp
          : null,
    );
  }

  ShiftFeeStudentKind classify(double oldShiftDefaultFee) {
    if (feeMode == StudentModel.feeModeShiftDefault) {
      return ShiftFeeStudentKind.shiftDefault;
    }
    if (feeMode == StudentModel.feeModeCustom) {
      return ShiftFeeStudentKind.custom;
    }
    return normalizeRecurringFee(feeAmount) ==
            normalizeRecurringFee(oldShiftDefaultFee)
        ? ShiftFeeStudentKind.shiftDefault
        : ShiftFeeStudentKind.custom;
  }

  StudentModel applyTo(StudentModel student, double newFee) {
    return student.copyWith(
      feeAmount: normalizeRecurringFee(newFee),
      feeMode: StudentModel.feeModeShiftDefault,
    );
  }
}

class ShiftFeeSelection {
  ShiftFeeSelection({
    this.includeDefaultFeeStudents = false,
    this.includeCustomFeeStudents = false,
    Iterable<String> manuallySelectedStudentIds = const <String>[],
    this.futureOnlyConfirmed = false,
  }) : manuallySelectedStudentIds = Set.unmodifiable(
          manuallySelectedStudentIds.where((id) => id.trim().isNotEmpty),
        );

  final bool includeDefaultFeeStudents;
  final bool includeCustomFeeStudents;
  final Set<String> manuallySelectedStudentIds;
  final bool futureOnlyConfirmed;

  bool get hasExistingSelection =>
      includeDefaultFeeStudents ||
      includeCustomFeeStudents ||
      manuallySelectedStudentIds.isNotEmpty;
}

class ShiftFeePreview {
  ShiftFeePreview({
    required this.students,
    required this.defaultFeeStudentIds,
    required this.customFeeStudentIds,
    required this.manuallySelectedStudentIds,
    required this.affectedStudentIds,
    required this.duplicateSelectionCount,
    required this.signature,
  });

  final List<ShiftFeeStudent> students;
  final Set<String> defaultFeeStudentIds;
  final Set<String> customFeeStudentIds;
  final Set<String> manuallySelectedStudentIds;
  final Set<String> affectedStudentIds;
  final int duplicateSelectionCount;
  final String signature;

  int get totalEligibleStudents => students.length;
  int get defaultFeeStudentCount => defaultFeeStudentIds.length;
  int get customFeeStudentCount => customFeeStudentIds.length;
  int get manualSelectionCount => manuallySelectedStudentIds.length;
  int get uniqueAffectedCount => affectedStudentIds.length;
  int get unchangedCount => totalEligibleStudents - uniqueAffectedCount;
}

ShiftFeePreview buildShiftFeePreview({
  required Iterable<ShiftFeeStudent> students,
  required double? oldShiftDefaultFee,
  required ShiftFeeSelection selection,
}) {
  final eligible = students
      .where((student) => !student.isDeleted)
      .toList(growable: false)
    ..sort((left, right) => left.id.compareTo(right.id));

  final defaultIds = <String>{};
  final customIds = <String>{};

  if (oldShiftDefaultFee != null && oldShiftDefaultFee > 0) {
    for (final student in eligible) {
      switch (student.classify(oldShiftDefaultFee)) {
        case ShiftFeeStudentKind.shiftDefault:
          defaultIds.add(student.id);
          break;
        case ShiftFeeStudentKind.custom:
          customIds.add(student.id);
          break;
      }
    }
  }

  final eligibleIds = eligible.map((student) => student.id).toSet();
  final manualIds =
      selection.manuallySelectedStudentIds.intersection(eligibleIds);
  final selectedWithDuplicates = <String>[
    if (selection.includeDefaultFeeStudents) ...defaultIds,
    if (selection.includeCustomFeeStudents) ...customIds,
    ...manualIds,
  ];
  final affectedIds = selectedWithDuplicates.toSet();
  final signatureParts = eligible.map((student) {
    final updatedAt = student.updatedAt;
    return [
      student.id,
      normalizeRecurringFee(student.feeAmount).toStringAsFixed(2),
      student.feeMode,
      updatedAt?.seconds ?? 0,
      updatedAt?.nanoseconds ?? 0,
    ].join(':');
  }).join('|');

  return ShiftFeePreview(
    students: List.unmodifiable(eligible),
    defaultFeeStudentIds: Set.unmodifiable(defaultIds),
    customFeeStudentIds: Set.unmodifiable(customIds),
    manuallySelectedStudentIds: Set.unmodifiable(manualIds),
    affectedStudentIds: Set.unmodifiable(affectedIds),
    duplicateSelectionCount: selectedWithDuplicates.length - affectedIds.length,
    signature: signatureParts,
  );
}

class ShiftFeeStudentPage {
  const ShiftFeeStudentPage({
    required this.students,
    required this.lastDocument,
    required this.hasMore,
  });

  final List<ShiftFeeStudent> students;
  final DocumentSnapshot<Map<String, dynamic>>? lastDocument;
  final bool hasMore;
}

class ShiftFeeApplyResult {
  const ShiftFeeApplyResult({
    required this.operationId,
    required this.affectedStudents,
    required this.uniqueAffectedCount,
    required this.alreadyCompleted,
  });

  final String operationId;
  final List<StudentModel> affectedStudents;
  final int uniqueAffectedCount;
  final bool alreadyCompleted;
}

class ShiftFeePreviewStaleException implements Exception {
  const ShiftFeePreviewStaleException();

  @override
  String toString() =>
      'Student fee data changed after the preview. Refresh the summary.';
}

class ShiftFeeOperationConflictException implements Exception {
  const ShiftFeeOperationConflictException(this.message);

  final String message;

  @override
  String toString() => message;
}
