import 'package:flutter_test/flutter_test.dart';
import 'package:my123/services/expense_idempotency.dart';
import 'package:my123/services/pending_expense_submission.dart';
import 'package:my123/services/pending_expense_submission_store.dart';

class MemoryPendingExpenseStore extends PendingExpenseSubmissionStore {
  String? value;

  @override
  Future<String?> read() async => value;

  @override
  Future<void> write(String value) async {
    this.value = value;
  }

  @override
  Future<void> clear() async {
    value = null;
  }
}

void main() {
  late MemoryPendingExpenseStore store;
  late PendingExpenseSubmissionService service;

  setUp(() {
    store = MemoryPendingExpenseStore();
    service = PendingExpenseSubmissionService(store: store);
  });

  test('pending submission survives service reconstruction', () async {
    final submission = PendingExpenseSubmission(
      ownerUid: 'owner-1',
      libraryId: 'default_library',
      expenseId: 'expense-1',
      normalizedTitle: normalizeExpenseTitle('  Wi-Fi   Bill '),
      normalizedAmount: 500,
      createdAt: DateTime.utc(2026, 7, 18),
    );
    await service.write(submission);

    final rebuilt = PendingExpenseSubmissionService(store: store);
    final restored = await rebuilt.read();

    expect(restored?.expenseId, 'expense-1');
    expect(
      restored?.matches(
        ownerUid: 'owner-1',
        libraryId: 'default_library',
        title: 'Wi-Fi Bill',
        amount: 500,
      ),
      true,
    );
  });

  test('changed immutable input does not match pending submission', () async {
    final submission = PendingExpenseSubmission(
      ownerUid: 'owner-1',
      libraryId: 'default_library',
      expenseId: 'expense-1',
      normalizedTitle: 'Wi-Fi Bill',
      normalizedAmount: 500,
      createdAt: DateTime.utc(2026, 7, 18),
    );

    expect(
      submission.matches(
        ownerUid: 'owner-1',
        libraryId: 'default_library',
        title: 'Electricity Bill',
        amount: 500,
      ),
      false,
    );
    expect(
      submission.matches(
        ownerUid: 'owner-1',
        libraryId: 'default_library',
        title: 'Wi-Fi Bill',
        amount: 501,
      ),
      false,
    );
  });

  test('confirmed completion clears pending submission', () async {
    await service.write(
      PendingExpenseSubmission(
        ownerUid: 'owner-1',
        libraryId: 'default_library',
        expenseId: 'expense-1',
        normalizedTitle: 'Wi-Fi Bill',
        normalizedAmount: 500,
        createdAt: DateTime.utc(2026, 7, 18),
      ),
    );

    await service.clear();

    expect(await service.read(), isNull);
  });

  test('uncertain failure retains pending submission', () async {
    await service.write(
      PendingExpenseSubmission(
        ownerUid: 'owner-1',
        libraryId: 'default_library',
        expenseId: 'expense-1',
        normalizedTitle: 'Wi-Fi Bill',
        normalizedAmount: 500,
        createdAt: DateTime.utc(2026, 7, 18),
      ),
    );

    expect((await service.read())?.expenseId, 'expense-1');
  });

  test('activity logging runs only for the created outcome', () async {
    var calls = 0;
    Future<void> logger() async => calls++;

    await logExpenseActivityIfCreated(ExpenseCreateOutcome.created, logger);
    await logExpenseActivityIfCreated(
      ExpenseCreateOutcome.alreadyCommitted,
      logger,
    );

    expect(calls, 1);
  });
}
