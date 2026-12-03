import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:my123/models/student_model.dart';
import 'package:my123/services/fee_payment_idempotency.dart';
import 'package:my123/services/fee_payment_submission_coordinator.dart';
import 'package:my123/services/firestore_service.dart';
import 'package:my123/services/pending_fee_submission.dart';
import 'package:my123/services/pending_fee_submission_store.dart';

void main() {
  const ownerUid = 'owner-1';
  const libraryId = 'default_library';
  const studentId = 'student-1';

  PendingFeeSubmissionService pendingService(_MemoryValue memory) =>
      PendingFeeSubmissionService(store: _MemoryStore(memory));

  FeePaymentSubmissionCoordinator coordinator(_MemoryValue memory) =>
      FeePaymentSubmissionCoordinator(
        pendingSubmissions: pendingService(memory),
      );

  Future<FeePaymentCreateResult> submit(
    FeePaymentSubmissionCoordinator target, {
    dynamic cash = 500,
    dynamic wallet = 25,
    bool allowAdvance = false,
    String student = studentId,
    required FeePaymentSubmitter submitPayment,
    FeePaymentConfirmedResultHandler? beforePendingCleanup,
    FeePaymentCommittedLookup? lookupCommittedPayment,
  }) {
    return target.submit(
      ownerUid: ownerUid,
      libraryId: libraryId,
      studentId: student,
      requestedCashAmount: cash,
      requestedWalletAmount: wallet,
      allowAdvance: allowAdvance,
      submitPayment: submitPayment,
      beforePendingCleanup: beforePendingCleanup,
      lookupCommittedPayment: lookupCommittedPayment,
    );
  }

  test('first submission persists paymentId before service call', () async {
    final memory = _MemoryValue();
    final pending = pendingService(memory);
    final target = FeePaymentSubmissionCoordinator(
      pendingSubmissions: pending,
    );
    late String submittedId;

    await submit(
      target,
      submitPayment: (paymentId) async {
        submittedId = paymentId;
        final stored = await pending.read(
          ownerUid: ownerUid,
          libraryId: libraryId,
          studentId: studentId,
        );
        expect(stored?.paymentId, paymentId);
        return _result(paymentId, FeePaymentCreateOutcome.created);
      },
    );

    expect(submittedId, matches(RegExp(r'^[A-Za-z0-9]{20}$')));
  });

  for (final outcome in FeePaymentCreateOutcome.values) {
    test('$outcome removes matching pending state after confirmation',
        () async {
      final memory = _MemoryValue();
      final pending = pendingService(memory);
      final target = FeePaymentSubmissionCoordinator(
        pendingSubmissions: pending,
      );

      await submit(
        target,
        submitPayment: (paymentId) async => _result(paymentId, outcome),
      );

      expect(
        await pending.read(
          ownerUid: ownerUid,
          libraryId: libraryId,
          studentId: studentId,
        ),
        isNull,
      );
    });
  }

  test('timeout retains pending identity', () async {
    final memory = _MemoryValue();
    final pending = pendingService(memory);

    await expectLater(
      submit(
        FeePaymentSubmissionCoordinator(pendingSubmissions: pending),
        submitPayment: (_) async => throw TimeoutException('uncertain'),
      ),
      throwsA(isA<TimeoutException>()),
    );
    expect(
      await pending.read(
        ownerUid: ownerUid,
        libraryId: libraryId,
        studentId: studentId,
      ),
      isNotNull,
    );
  });

  test('network failure retains pending identity', () async {
    final memory = _MemoryValue();
    final pending = pendingService(memory);

    await expectLater(
      submit(
        FeePaymentSubmissionCoordinator(pendingSubmissions: pending),
        submitPayment: (_) async => throw const _NetworkFailure(),
      ),
      throwsA(isA<_NetworkFailure>()),
    );
    expect(
      await pending.read(
        ownerUid: ownerUid,
        libraryId: libraryId,
        studentId: studentId,
      ),
      isNotNull,
    );
  });

  test('same input retry after reconstruction reuses paymentId', () async {
    final memory = _MemoryValue();
    late String firstId;
    await expectLater(
      submit(
        coordinator(memory),
        submitPayment: (paymentId) async {
          firstId = paymentId;
          throw TimeoutException('uncertain');
        },
      ),
      throwsA(isA<TimeoutException>()),
    );

    late String retryId;
    final result = await submit(
      coordinator(memory),
      submitPayment: (paymentId) async {
        retryId = paymentId;
        return _result(paymentId, FeePaymentCreateOutcome.alreadyCommitted);
      },
    );

    expect(retryId, firstId);
    expect(result.feeTransactionId, firstId);
  });

  test('changed cash, wallet, and allowAdvance require reconciliation',
      () async {
    Future<void> expectConflict({
      dynamic cash = 500,
      dynamic wallet = 25,
      bool allowAdvance = false,
    }) async {
      final memory = _MemoryValue();
      await expectLater(
        submit(
          coordinator(memory),
          submitPayment: (_) async => throw TimeoutException('uncertain'),
        ),
        throwsA(isA<TimeoutException>()),
      );
      await expectLater(
        submit(
          coordinator(memory),
          cash: cash,
          wallet: wallet,
          allowAdvance: allowAdvance,
          submitPayment: (_) async => fail('Firestore must not be called'),
        ),
        throwsA(isA<PendingFeePaymentReconciliationException>()),
      );
    }

    await expectConflict(cash: 501);
    await expectConflict(wallet: 26);
    await expectConflict(allowAdvance: true);
  });

  test('late old completion cannot remove a newer pending payment', () async {
    final memory = _MemoryValue();
    final pending = pendingService(memory);
    final completion = Completer<FeePaymentCreateResult>();
    late String oldId;
    final oldSubmit = submit(
      FeePaymentSubmissionCoordinator(pendingSubmissions: pending),
      submitPayment: (paymentId) {
        oldId = paymentId;
        return completion.future;
      },
    );
    await Future<void>.delayed(Duration.zero);

    await pending.remove(
      ownerUid: ownerUid,
      libraryId: libraryId,
      studentId: studentId,
      paymentId: oldId,
    );
    final newer = await pending.prepare(
      ownerUid: ownerUid,
      libraryId: libraryId,
      studentId: studentId,
      requestedCashAmount: 501,
      requestedWalletAmount: 25,
      allowAdvance: false,
    );

    completion.complete(_result(oldId, FeePaymentCreateOutcome.created));
    await oldSubmit;
    expect(
      (await pending.read(
        ownerUid: ownerUid,
        libraryId: libraryId,
        studentId: studentId,
      ))
          ?.paymentId,
      newer.paymentId,
    );
  });

  test('receipt references use only authoritative fee transaction ID', () {
    final references = feePaymentReceiptTransactionReferences(
      _result('AUTHORITATIVE-ID', FeePaymentCreateOutcome.alreadyCommitted),
    );
    expect(references, {
      'id': 'AUTHORITATIVE-ID',
      'receiptNo': 'AUTHORITATIVE-ID',
      'feeTransactionId': 'AUTHORITATIVE-ID',
    });
  });

  test('receipt load failure retains identity and retry clears it safely',
      () async {
    final memory = _MemoryValue();
    final pending = pendingService(memory);
    late String committedId;

    await expectLater(
      submit(
        FeePaymentSubmissionCoordinator(pendingSubmissions: pending),
        submitPayment: (id) async {
          committedId = id;
          return _result(id, FeePaymentCreateOutcome.created);
        },
        beforePendingCleanup: (_) async {
          throw const _ReceiptLoadFailure();
        },
      ),
      throwsA(isA<_ReceiptLoadFailure>()),
    );
    expect(
      (await pending.read(
        ownerUid: ownerUid,
        libraryId: libraryId,
        studentId: studentId,
      ))
          ?.paymentId,
      committedId,
    );

    late String retryId;
    final replay = await submit(
      FeePaymentSubmissionCoordinator(pendingSubmissions: pending),
      submitPayment: (id) async {
        retryId = id;
        return _result(id, FeePaymentCreateOutcome.alreadyCommitted);
      },
      beforePendingCleanup: (_) async {},
    );
    expect(retryId, committedId);
    expect(replay.outcome, FeePaymentCreateOutcome.alreadyCommitted);
    expect(
      await pending.read(
        ownerUid: ownerUid,
        libraryId: libraryId,
        studentId: studentId,
      ),
      isNull,
    );
  });

  test('app restart reconciles committed stale record before new ID', () async {
    final memory = _MemoryValue();
    final pending = pendingService(memory);
    final stale = await pending.prepare(
      ownerUid: ownerUid,
      libraryId: libraryId,
      studentId: studentId,
      requestedCashAmount: 200,
      requestedWalletAmount: 0,
      allowAdvance: false,
    );
    final reconstructed = pendingService(memory);
    late String newPaymentId;

    final result = await submit(
      FeePaymentSubmissionCoordinator(pendingSubmissions: reconstructed),
      cash: 300,
      wallet: 0,
      submitPayment: (id) async {
        newPaymentId = id;
        return _result(id, FeePaymentCreateOutcome.created);
      },
      lookupCommittedPayment: (id) async => _storedTransaction(
        paymentId: stale.paymentId,
        cash: 200,
      ),
    );

    expect(newPaymentId, isNot(stale.paymentId));
    expect(result.feeTransactionId, newPaymentId);
    expect(
      await reconstructed.read(
        ownerUid: ownerUid,
        libraryId: libraryId,
        studentId: studentId,
      ),
      isNull,
    );
  });

  test('offline changed input remains blocked and retains stale record',
      () async {
    final memory = _MemoryValue();
    final pending = pendingService(memory);
    final stale = await pending.prepare(
      ownerUid: ownerUid,
      libraryId: libraryId,
      studentId: studentId,
      requestedCashAmount: 200,
      requestedWalletAmount: 0,
      allowAdvance: false,
    );

    await expectLater(
      submit(
        FeePaymentSubmissionCoordinator(pendingSubmissions: pending),
        cash: 300,
        wallet: 0,
        submitPayment: (_) async => fail('must not submit'),
        lookupCommittedPayment: (_) async => throw const _NetworkFailure(),
      ),
      throwsA(isA<PendingFeePaymentReconciliationException>()),
    );
    expect(
      (await pending.read(
        ownerUid: ownerUid,
        libraryId: libraryId,
        studentId: studentId,
      ))
          ?.paymentId,
      stale.paymentId,
    );
  });

  test('uncommitted changed input remains blocked without deletion', () async {
    final memory = _MemoryValue();
    final pending = pendingService(memory);
    final stale = await pending.prepare(
      ownerUid: ownerUid,
      libraryId: libraryId,
      studentId: studentId,
      requestedCashAmount: 200,
      requestedWalletAmount: 0,
      allowAdvance: false,
    );

    await expectLater(
      submit(
        FeePaymentSubmissionCoordinator(pendingSubmissions: pending),
        cash: 300,
        wallet: 0,
        submitPayment: (_) async => fail('must not submit'),
        lookupCommittedPayment: (_) async => null,
      ),
      throwsA(isA<PendingFeePaymentReconciliationException>()),
    );
    expect(
      (await pending.read(
        ownerUid: ownerUid,
        libraryId: libraryId,
        studentId: studentId,
      ))
          ?.paymentId,
      stale.paymentId,
    );
  });

  test('cleanup storage exception reconciles confirmed payment', () async {
    final memory = _MemoryValue();
    final store = _FailOnceCleanupStore(memory);
    final pending = PendingFeeSubmissionService(store: store);
    late String paymentId;

    final result = await submit(
      FeePaymentSubmissionCoordinator(pendingSubmissions: pending),
      cash: 200,
      wallet: 0,
      submitPayment: (id) async {
        paymentId = id;
        return _result(id, FeePaymentCreateOutcome.created);
      },
      lookupCommittedPayment: (id) async => _storedTransaction(
        paymentId: id,
        cash: 200,
      ),
    );

    expect(result.feeTransactionId, paymentId);
    expect(
      await pending.read(
        ownerUid: ownerUid,
        libraryId: libraryId,
        studentId: studentId,
      ),
      isNull,
    );
  });

  test('Pending Fee-style retry uses stable cash and wallet identity',
      () async {
    final memory = _MemoryValue();
    late String firstId;
    await expectLater(
      submit(
        coordinator(memory),
        cash: 300,
        wallet: 100,
        submitPayment: (id) async {
          firstId = id;
          throw TimeoutException('uncertain');
        },
      ),
      throwsA(isA<TimeoutException>()),
    );
    await submit(
      coordinator(memory),
      cash: 300,
      wallet: 100,
      submitPayment: (id) async {
        expect(id, firstId);
        return _result(id, FeePaymentCreateOutcome.alreadyCommitted);
      },
    );
  });

  test('Student View-style submission persists allowAdvance true', () async {
    final memory = _MemoryValue();
    final pending = pendingService(memory);
    await submit(
      FeePaymentSubmissionCoordinator(pendingSubmissions: pending),
      cash: 500,
      wallet: 0,
      allowAdvance: true,
      submitPayment: (id) async {
        final stored = await pending.read(
          ownerUid: ownerUid,
          libraryId: libraryId,
          studentId: studentId,
        );
        expect(stored?.allowAdvance, isTrue);
        expect(stored?.paymentId, id);
        return _result(id, FeePaymentCreateOutcome.created);
      },
    );
  });

  test('uncertain error message instructs same-details retry', () {
    expect(
      feePaymentSubmissionErrorMessage(TimeoutException('timeout')),
      contains('Retry with the same payment details'),
    );
    expect(
      feePaymentSubmissionErrorMessage(
        const PendingFeePaymentReconciliationException(),
      ),
      contains('previous payment'),
    );
    expect(
      feePaymentSubmissionErrorMessage(
        const PendingFeeSubmissionStorageException('invalid data'),
      ),
      contains('Do not submit another payment'),
    );
  });
}

FeePaymentCreateResult _result(
  String paymentId,
  FeePaymentCreateOutcome outcome,
) {
  return FeePaymentCreateResult(
    studentId: 'student-1',
    updatedStudent: StudentModel.empty(),
    feeTransactionId: paymentId,
    cashAmount: 500,
    walletUsed: 25,
    remainingPending: 0,
    outcome: outcome,
  );
}

Map<String, dynamic> _storedTransaction({
  required String paymentId,
  required double cash,
}) =>
    {
      'idempotencySchemaVersion': feePaymentIdempotencySchemaVersion,
      'paymentId': paymentId,
      'ownerUid': 'owner-1',
      'libraryId': 'default_library',
      'studentId': 'student-1',
      'requestedCashAmount': cash,
      'requestedWalletAmount': 0,
      'allowAdvance': false,
      'cashAmount': cash,
      'walletUsed': 0,
      'remainingPending': 300,
      'resultStudentData': <String, dynamic>{
        'studentName': 'Test Student',
        'pendingFee': 300,
      },
    };

class _MemoryValue {
  String? value;
}

class _MemoryStore extends PendingFeeSubmissionStore {
  _MemoryStore(this.memory);

  final _MemoryValue memory;

  @override
  Future<String?> read() async => memory.value;

  @override
  Future<void> write(String value) async {
    memory.value = value;
  }

  @override
  Future<void> clear() async {
    memory.value = null;
  }
}

class _FailOnceCleanupStore extends _MemoryStore {
  _FailOnceCleanupStore(super.memory);

  var _writeCount = 0;

  @override
  Future<void> write(String value) async {
    _writeCount++;
    if (_writeCount == 2) {
      throw const _StorageWriteFailure();
    }
    await super.write(value);
  }
}

class _NetworkFailure implements Exception {
  const _NetworkFailure();
}

class _ReceiptLoadFailure implements Exception {
  const _ReceiptLoadFailure();
}

class _StorageWriteFailure implements Exception {
  const _StorageWriteFailure();
}
