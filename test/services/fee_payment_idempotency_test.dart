import 'package:flutter_test/flutter_test.dart';
import 'package:my123/services/fee_payment_idempotency.dart';

void main() {
  const paymentId = 'ABCDEFGHIJKLMNOPQRST';

  FeePaymentImmutableIdentity identity({
    String studentId = 'student-1',
    dynamic cash = 500,
    dynamic wallet = 25,
    bool allowAdvance = false,
  }) {
    return FeePaymentImmutableIdentity.fromRequest(
      paymentId: paymentId,
      ownerUid: 'owner-1',
      libraryId: 'default_library',
      studentId: studentId,
      requestedCashAmount: cash,
      requestedWalletAmount: wallet,
      allowAdvance: allowAdvance,
    );
  }

  test('paymentId validation accepts only the approved high-entropy format',
      () {
    expect(() => validateFeePaymentId(paymentId), returnsNormally);
    for (final invalid in [
      '',
      'short',
      '${paymentId}X',
      'ABCDEFGHIJ/LMNOPQRST'
    ]) {
      expect(
        () => validateFeePaymentId(invalid),
        throwsA(isA<InvalidFeePaymentIdException>()),
      );
    }
  });

  test('immutable identity matches normalized stored request fields', () {
    final request = identity(cash: '500.004', wallet: '25.126');
    final stored = request.toMap();
    stored['requestedCashAmount'] = 500;
    stored['requestedWalletAmount'] = 25.13;

    expect(request.matchesStored(stored), isTrue);
    expect(() => request.validateReplay(stored), returnsNormally);
  });

  test('changed cash amount conflicts', () {
    final stored = identity().toMap()..['requestedCashAmount'] = 501;
    expect(
      () => identity().validateReplay(stored),
      throwsA(isA<FeePaymentIdempotencyConflictException>()),
    );
  });

  test('changed wallet amount conflicts', () {
    final stored = identity().toMap()..['requestedWalletAmount'] = 26;
    expect(
      () => identity().validateReplay(stored),
      throwsA(isA<FeePaymentIdempotencyConflictException>()),
    );
  });

  test('changed allowAdvance conflicts', () {
    final stored = identity().toMap()..['allowAdvance'] = true;
    expect(
      () => identity().validateReplay(stored),
      throwsA(isA<FeePaymentIdempotencyConflictException>()),
    );
  });

  test('changed student conflicts', () {
    final stored = identity().toMap()..['studentId'] = 'student-2';
    expect(
      () => identity().validateReplay(stored),
      throwsA(isA<FeePaymentIdempotencyConflictException>()),
    );
  });

  test('stored transaction reconstructs authoritative result values', () {
    final stored = <String, dynamic>{
      'studentId': 'student-1',
      'cashAmount': 100.126,
      'walletUsed': 25,
      'remainingPending': 374.874,
      'resultStudentData': <String, dynamic>{
        'studentName': 'Test Student',
        'pendingFee': 374.87,
      },
    };

    final result = FeePaymentStoredResultData.fromMap(stored);
    expect(result.studentId, 'student-1');
    expect(result.cashAmount, 100.13);
    expect(result.walletUsed, 25);
    expect(result.remainingPending, 374.87);
    expect(result.resultStudentData['studentName'], 'Test Student');
  });

  test('created outcome runs activity and notifier exactly once', () async {
    var activityCalls = 0;
    var notifierCalls = 0;

    await runFeePaymentCreatedSideEffects(
      outcome: FeePaymentCreateOutcome.created,
      logActivity: () async => activityCalls++,
      notifyOwnerDataChanged: () => notifierCalls++,
    );

    expect(activityCalls, 1);
    expect(notifierCalls, 1);
  });

  test('alreadyCommitted outcome skips activity and notifier', () async {
    var activityCalls = 0;
    var notifierCalls = 0;

    await runFeePaymentCreatedSideEffects(
      outcome: FeePaymentCreateOutcome.alreadyCommitted,
      logActivity: () async => activityCalls++,
      notifyOwnerDataChanged: () => notifierCalls++,
    );

    expect(activityCalls, 0);
    expect(notifierCalls, 0);
  });
}
