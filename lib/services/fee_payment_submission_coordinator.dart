import 'fee_payment_idempotency.dart';
import 'firestore_service.dart';
import 'friendly_error_message.dart';
import 'pending_fee_submission.dart';

typedef FeePaymentSubmitter = Future<FeePaymentCreateResult> Function(
  String paymentId,
);
typedef FeePaymentConfirmedResultHandler = Future<void> Function(
  FeePaymentCreateResult result,
);
typedef FeePaymentCommittedLookup = Future<Map<String, dynamic>?> Function(
  String paymentId,
);

enum PendingFeeReconciliationOutcome {
  noPending,
  notCommitted,
  committedAndCleared,
}

class PendingFeeReconciliationResult {
  const PendingFeeReconciliationResult({
    required this.outcome,
    this.paymentId,
    this.committedResult,
  });

  final PendingFeeReconciliationOutcome outcome;
  final String? paymentId;
  final FeePaymentStoredResultData? committedResult;
}

class FeePaymentSubmissionCoordinator {
  FeePaymentSubmissionCoordinator({
    PendingFeeSubmissionService? pendingSubmissions,
  }) : _pendingSubmissions =
            pendingSubmissions ?? PendingFeeSubmissionService.instance;

  static final FeePaymentSubmissionCoordinator instance =
      FeePaymentSubmissionCoordinator();

  final PendingFeeSubmissionService _pendingSubmissions;

  Future<FeePaymentCreateResult> submit({
    required String ownerUid,
    required String libraryId,
    required String studentId,
    required dynamic requestedCashAmount,
    required dynamic requestedWalletAmount,
    required bool allowAdvance,
    required FeePaymentSubmitter submitPayment,
    FeePaymentConfirmedResultHandler? beforePendingCleanup,
    FeePaymentCommittedLookup? lookupCommittedPayment,
  }) async {
    PendingFeeSubmission pending;
    try {
      pending = await _pendingSubmissions.prepare(
        ownerUid: ownerUid,
        libraryId: libraryId,
        studentId: studentId,
        requestedCashAmount: requestedCashAmount,
        requestedWalletAmount: requestedWalletAmount,
        allowAdvance: allowAdvance,
      );
    } on PendingFeeSubmissionConflictException {
      if (lookupCommittedPayment == null) {
        throw const PendingFeePaymentReconciliationException();
      }
      final reconciliation = await _reconcileForChangedInput(
        ownerUid: ownerUid,
        libraryId: libraryId,
        studentId: studentId,
        lookupCommittedPayment: lookupCommittedPayment,
      );
      if (reconciliation.outcome !=
          PendingFeeReconciliationOutcome.committedAndCleared) {
        throw const PendingFeePaymentReconciliationException();
      }
      pending = await _pendingSubmissions.prepare(
        ownerUid: ownerUid,
        libraryId: libraryId,
        studentId: studentId,
        requestedCashAmount: requestedCashAmount,
        requestedWalletAmount: requestedWalletAmount,
        allowAdvance: allowAdvance,
      );
    }

    final result = await submitPayment(pending.paymentId);
    if (result.outcome == FeePaymentCreateOutcome.created ||
        result.outcome == FeePaymentCreateOutcome.alreadyCommitted) {
      await beforePendingCleanup?.call(result);
      try {
        final removed = await _pendingSubmissions.remove(
          ownerUid: pending.ownerUid,
          libraryId: pending.libraryId,
          studentId: pending.studentId,
          paymentId: pending.paymentId,
        );
        if (!removed) {
          final current = await _pendingSubmissions.read(
            ownerUid: pending.ownerUid,
            libraryId: pending.libraryId,
            studentId: pending.studentId,
          );
          if (current == null || current.paymentId != pending.paymentId) {
            return result;
          }
          throw const PendingFeeCleanupVerificationException();
        }
      } catch (error) {
        if (lookupCommittedPayment != null) {
          try {
            final reconciliation = await reconcilePendingPayment(
              ownerUid: pending.ownerUid,
              libraryId: pending.libraryId,
              studentId: pending.studentId,
              lookupCommittedPayment: lookupCommittedPayment,
            );
            if (reconciliation.outcome ==
                PendingFeeReconciliationOutcome.committedAndCleared) {
              return result;
            }
          } catch (_) {
            // The committed result is preserved; surface recovery-required
            // state without claiming that the financial payment failed.
          }
        }
        throw ConfirmedFeePaymentCleanupException(
          paymentId: pending.paymentId,
          cause: error,
        );
      }
    }
    return result;
  }

  Future<PendingFeeReconciliationResult> reconcilePendingPayment({
    required String ownerUid,
    required String libraryId,
    required String studentId,
    required FeePaymentCommittedLookup lookupCommittedPayment,
  }) async {
    final pending = await _pendingSubmissions.read(
      ownerUid: ownerUid,
      libraryId: libraryId,
      studentId: studentId,
    );
    if (pending == null) {
      return const PendingFeeReconciliationResult(
        outcome: PendingFeeReconciliationOutcome.noPending,
      );
    }

    final stored = await lookupCommittedPayment(pending.paymentId);
    if (stored == null) {
      return PendingFeeReconciliationResult(
        outcome: PendingFeeReconciliationOutcome.notCommitted,
        paymentId: pending.paymentId,
      );
    }
    final identity = FeePaymentImmutableIdentity.fromRequest(
      paymentId: pending.paymentId,
      ownerUid: pending.ownerUid,
      libraryId: pending.libraryId,
      studentId: pending.studentId,
      requestedCashAmount: pending.requestedCashAmount,
      requestedWalletAmount: pending.requestedWalletAmount,
      allowAdvance: pending.allowAdvance,
    );
    identity.validateReplay(stored);
    final committedResult = FeePaymentStoredResultData.fromMap(stored);
    final removed = await _pendingSubmissions.remove(
      ownerUid: pending.ownerUid,
      libraryId: pending.libraryId,
      studentId: pending.studentId,
      paymentId: pending.paymentId,
    );
    if (!removed) throw const PendingFeeCleanupVerificationException();
    return PendingFeeReconciliationResult(
      outcome: PendingFeeReconciliationOutcome.committedAndCleared,
      paymentId: pending.paymentId,
      committedResult: committedResult,
    );
  }

  Future<PendingFeeReconciliationResult> _reconcileForChangedInput({
    required String ownerUid,
    required String libraryId,
    required String studentId,
    required FeePaymentCommittedLookup lookupCommittedPayment,
  }) async {
    try {
      return await reconcilePendingPayment(
        ownerUid: ownerUid,
        libraryId: libraryId,
        studentId: studentId,
        lookupCommittedPayment: lookupCommittedPayment,
      );
    } catch (error) {
      throw PendingFeePaymentReconciliationException(cause: error);
    }
  }
}

Map<String, String> feePaymentReceiptTransactionReferences(
  FeePaymentCreateResult result,
) =>
    {
      'id': result.feeTransactionId,
      'receiptNo': result.feeTransactionId,
      'feeTransactionId': result.feeTransactionId,
    };

String feePaymentSubmissionErrorMessage(
  Object error, {
  String fallback = 'Fee payment failed.',
}) {
  if (error is PendingFeePaymentReconciliationException) {
    return error.message;
  }
  if (error is ConfirmedFeePaymentCleanupException) {
    return error.message;
  }
  if (error is PendingFeeSubmissionStorageException) {
    return 'Saved payment recovery data is invalid or from an unsupported '
        'app version. Do not submit another payment until this record is '
        'recovered.';
  }
  final message = friendlyErrorMessage(error, fallback: fallback);
  final lower = error.toString().toLowerCase();
  final uncertain = lower.contains('timeout') ||
      lower.contains('network') ||
      lower.contains('unavailable') ||
      lower.contains('deadline-exceeded');
  if (!uncertain) return message;
  return '$message Your payment reference was saved. Retry with the same '
      'payment details.';
}

class PendingFeePaymentReconciliationException implements Exception {
  const PendingFeePaymentReconciliationException({this.cause});

  final Object? cause;

  String get message =>
      'A previous payment for this student may still be pending. Retry the '
      'same payment details or reconcile it before submitting a different '
      'amount.';

  @override
  String toString() => message;
}

class PendingFeeCleanupVerificationException implements Exception {
  const PendingFeeCleanupVerificationException();
}

class ConfirmedFeePaymentCleanupException implements Exception {
  const ConfirmedFeePaymentCleanupException({
    required this.paymentId,
    required this.cause,
  });

  final String paymentId;
  final Object cause;

  String get message =>
      'Payment $paymentId is confirmed, but local recovery cleanup is still '
      'pending. Retry with the same payment details.';

  @override
  String toString() => message;
}
