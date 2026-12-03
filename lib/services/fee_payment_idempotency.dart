import 'pending_fee_submission.dart';

const int feePaymentIdempotencySchemaVersion = 1;

enum FeePaymentCreateOutcome { created, alreadyCommitted }

class FeePaymentStoredResultData {
  const FeePaymentStoredResultData({
    required this.studentId,
    required this.cashAmount,
    required this.walletUsed,
    required this.remainingPending,
    required this.resultStudentData,
  });

  final String studentId;
  final double cashAmount;
  final double walletUsed;
  final double remainingPending;
  final Map<String, dynamic> resultStudentData;

  factory FeePaymentStoredResultData.fromMap(Map<String, dynamic> stored) {
    final studentId = (stored['studentId'] ?? '').toString();
    final rawStudent = stored['resultStudentData'];
    if (studentId.isEmpty || rawStudent is! Map) {
      throw const FeePaymentStoredResultException();
    }
    return FeePaymentStoredResultData(
      studentId: studentId,
      cashAmount: normalizeFeePaymentMoney(stored['cashAmount']),
      walletUsed: normalizeFeePaymentMoney(stored['walletUsed']),
      remainingPending: normalizeFeePaymentMoney(stored['remainingPending']),
      resultStudentData: Map<String, dynamic>.from(rawStudent),
    );
  }
}

class FeePaymentImmutableIdentity {
  const FeePaymentImmutableIdentity({
    required this.paymentId,
    required this.ownerUid,
    required this.libraryId,
    required this.studentId,
    required this.requestedCashAmount,
    required this.requestedWalletAmount,
    required this.allowAdvance,
    this.schemaVersion = feePaymentIdempotencySchemaVersion,
  });

  final int schemaVersion;
  final String paymentId;
  final String ownerUid;
  final String libraryId;
  final String studentId;
  final double requestedCashAmount;
  final double requestedWalletAmount;
  final bool allowAdvance;

  factory FeePaymentImmutableIdentity.fromRequest({
    required String paymentId,
    required String ownerUid,
    required String libraryId,
    required String studentId,
    required dynamic requestedCashAmount,
    required dynamic requestedWalletAmount,
    required bool allowAdvance,
  }) {
    validateFeePaymentId(paymentId);
    return FeePaymentImmutableIdentity(
      paymentId: paymentId,
      ownerUid: ownerUid,
      libraryId: libraryId,
      studentId: studentId,
      requestedCashAmount: normalizeFeePaymentMoney(requestedCashAmount),
      requestedWalletAmount: normalizeFeePaymentMoney(requestedWalletAmount),
      allowAdvance: allowAdvance,
    );
  }

  Map<String, dynamic> toMap() => {
        'idempotencySchemaVersion': schemaVersion,
        'paymentId': paymentId,
        'ownerUid': ownerUid,
        'libraryId': libraryId,
        'studentId': studentId,
        'requestedCashAmount': requestedCashAmount,
        'requestedWalletAmount': requestedWalletAmount,
        'allowAdvance': allowAdvance,
      };

  bool matchesStored(Map<String, dynamic> stored) {
    return stored['idempotencySchemaVersion'] == schemaVersion &&
        stored['paymentId'] == paymentId &&
        stored['ownerUid'] == ownerUid &&
        stored['libraryId'] == libraryId &&
        stored['studentId'] == studentId &&
        normalizeFeePaymentMoney(stored['requestedCashAmount']) ==
            requestedCashAmount &&
        normalizeFeePaymentMoney(stored['requestedWalletAmount']) ==
            requestedWalletAmount &&
        stored['allowAdvance'] == allowAdvance;
  }

  void validateReplay(Map<String, dynamic> stored) {
    if (!matchesStored(stored)) {
      throw const FeePaymentIdempotencyConflictException();
    }
  }
}

void validateFeePaymentId(String paymentId) {
  if (!RegExp(r'^[A-Za-z0-9]{20}$').hasMatch(paymentId)) {
    throw const InvalidFeePaymentIdException();
  }
}

Future<void> runFeePaymentCreatedSideEffects({
  required FeePaymentCreateOutcome outcome,
  required Future<void> Function() logActivity,
  required void Function() notifyOwnerDataChanged,
}) async {
  if (outcome != FeePaymentCreateOutcome.created) return;
  await logActivity();
  notifyOwnerDataChanged();
}

class InvalidFeePaymentIdException implements Exception {
  const InvalidFeePaymentIdException();

  @override
  String toString() =>
      'InvalidFeePaymentIdException: paymentId must be a 20-character '
      'Firestore-safe high-entropy ID.';
}

class FeePaymentIdempotencyConflictException implements Exception {
  const FeePaymentIdempotencyConflictException();

  @override
  String toString() =>
      'FeePaymentIdempotencyConflictException: paymentId was already used '
      'with different immutable payment data.';
}

class FeePaymentStoredResultException implements Exception {
  const FeePaymentStoredResultException();

  @override
  String toString() =>
      'FeePaymentStoredResultException: the committed payment does not contain '
      'the authoritative result snapshot required for safe replay.';
}
