import 'package:flutter_test/flutter_test.dart';
import 'package:my123/services/pending_fee_submission.dart';
import 'package:my123/services/pending_fee_submission_store.dart';

void main() {
  const ownerUid = 'owner-1';
  const libraryId = 'default_library';
  const studentId = 'student-1';

  PendingFeeSubmissionService service(_MemoryValue value) =>
      PendingFeeSubmissionService(store: _MemoryStore(value));

  Future<PendingFeeSubmission> prepare(
    PendingFeeSubmissionService target, {
    String student = studentId,
    dynamic cash = 500,
    dynamic wallet = 25,
    bool allowAdvance = false,
  }) =>
      target.prepare(
        ownerUid: ownerUid,
        libraryId: libraryId,
        studentId: student,
        requestedCashAmount: cash,
        requestedWalletAmount: wallet,
        allowAdvance: allowAdvance,
      );

  test('stable paymentId survives store and service reconstruction', () async {
    final value = _MemoryValue();
    final first = await prepare(service(value));

    final reconstructed = service(value);
    final restored = await reconstructed.read(
      ownerUid: ownerUid,
      libraryId: libraryId,
      studentId: studentId,
    );

    expect(restored?.paymentId, first.paymentId);
    expect((await prepare(reconstructed)).paymentId, first.paymentId);
  });

  test('same immutable input matches and reuses pending identity', () async {
    final target = service(_MemoryValue());
    final original = await prepare(target, cash: '500.004', wallet: '25.126');

    expect(
      original.matches(
        ownerUid: ownerUid,
        libraryId: libraryId,
        studentId: studentId,
        requestedCashAmount: 500,
        requestedWalletAmount: 25.13,
        allowAdvance: false,
      ),
      isTrue,
    );
    expect(
      (await prepare(target, cash: 500, wallet: 25.13)).paymentId,
      original.paymentId,
    );
  });

  test('changed cash amount does not match or replace pending state', () async {
    final target = service(_MemoryValue());
    final original = await prepare(target);

    await expectLater(
      prepare(target, cash: 501),
      throwsA(isA<PendingFeeSubmissionConflictException>()),
    );
    expect((await prepare(target)).paymentId, original.paymentId);
  });

  test('changed wallet amount does not match or replace pending state',
      () async {
    final target = service(_MemoryValue());
    final original = await prepare(target);

    await expectLater(
      prepare(target, wallet: 26),
      throwsA(isA<PendingFeeSubmissionConflictException>()),
    );
    expect((await prepare(target)).paymentId, original.paymentId);
  });

  test('changed allowAdvance does not match or replace pending state',
      () async {
    final target = service(_MemoryValue());
    final original = await prepare(target);

    await expectLater(
      prepare(target, allowAdvance: true),
      throwsA(isA<PendingFeeSubmissionConflictException>()),
    );
    expect((await prepare(target)).paymentId, original.paymentId);
  });

  test('changed student is a separate scope and does not match', () async {
    final target = service(_MemoryValue());
    final original = await prepare(target);

    expect(
      original.matches(
        ownerUid: ownerUid,
        libraryId: libraryId,
        studentId: 'student-2',
        requestedCashAmount: 500,
        requestedWalletAmount: 25,
        allowAdvance: false,
      ),
      isFalse,
    );
    final second = await prepare(target, student: 'student-2');
    expect(second.paymentId, isNot(original.paymentId));
    expect(
      (await target.read(
        ownerUid: ownerUid,
        libraryId: libraryId,
        studentId: studentId,
      ))
          ?.paymentId,
      original.paymentId,
    );
  });

  test('confirmed completion removes only the matching pending state',
      () async {
    final target = service(_MemoryValue());
    final pending = await prepare(target);

    await target.remove(
      ownerUid: ownerUid,
      libraryId: libraryId,
      studentId: studentId,
      paymentId: 'aDifferentPaymentId',
    );
    expect((await prepare(target)).paymentId, pending.paymentId);

    await target.remove(
      ownerUid: ownerUid,
      libraryId: libraryId,
      studentId: studentId,
      paymentId: pending.paymentId,
    );
    expect(
      await target.read(
        ownerUid: ownerUid,
        libraryId: libraryId,
        studentId: studentId,
      ),
      isNull,
    );
  });

  test('uncertain failure retains pending state', () async {
    final value = _MemoryValue();
    final pending = await prepare(service(value));

    // An uncertain Firestore outcome intentionally performs no removal.
    final afterRestart = await service(value).read(
      ownerUid: ownerUid,
      libraryId: libraryId,
      studentId: studentId,
    );
    expect(afterRestart?.paymentId, pending.paymentId);
  });

  test('money normalization is consistently two-decimal and non-negative', () {
    expect(normalizeFeePaymentMoney('10.126'), 10.13);
    expect(normalizeFeePaymentMoney(10.124), 10.12);
    expect(normalizeFeePaymentMoney(-5), 0);
    expect(normalizeFeePaymentMoney(double.nan), 0);
    expect(normalizeFeePaymentMoney(double.infinity), 0);
    expect(normalizeFeePaymentMoney('not-money'), 0);
  });

  test('generated payment IDs are high-entropy and Firestore-compatible', () {
    final ids =
        List.generate(250, (_) => FeePaymentIdentity.generatePaymentId());

    expect(ids.toSet(), hasLength(ids.length));
    for (final id in ids) {
      expect(id, matches(RegExp(r'^[A-Za-z0-9]{20}$')));
      expect(id, isNot(contains('/')));
    }
  });

  test('payment ID is generated only after basic validation', () {
    var calls = 0;

    expect(
      () => FeePaymentIdentity.createPendingSubmission(
        ownerUid: ownerUid,
        libraryId: libraryId,
        studentId: studentId,
        requestedCashAmount: 0,
        requestedWalletAmount: 0,
        allowAdvance: false,
        paymentIdGenerator: () {
          calls++;
          return 'ABCDEFGHIJKLMNOPQRST';
        },
      ),
      throwsA(isA<FeePaymentValidationException>()),
    );
    expect(calls, 0);
  });
}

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
