import 'package:cloud_firestore/cloud_firestore.dart';

import 'pending_expense_submission.dart';

enum ExpenseCreateOutcome { created, alreadyCommitted }

typedef ExpenseTransactionRunner = Future<ExpenseCreateOutcome> Function(
  TransactionHandler<ExpenseCreateOutcome> handler,
);

Future<void> logExpenseActivityIfCreated(
  ExpenseCreateOutcome outcome,
  Future<void> Function() logger,
) async {
  if (outcome == ExpenseCreateOutcome.created) await logger();
}

Future<ExpenseCreateOutcome> runIdempotentExpenseCreate({
  required ExpenseTransactionRunner runTransaction,
  required DocumentReference<Map<String, dynamic>> expenseRef,
  required DocumentReference<Map<String, dynamic>> dashboardStatsRef,
  required String ownerUid,
  required String libraryId,
  required String title,
  required double amount,
}) {
  final normalizedTitle = normalizeExpenseTitle(title);
  return runTransaction((transaction) async {
    final existing = await transaction.get(expenseRef);
    if (existing.exists) {
      final data = existing.data() ?? const <String, dynamic>{};
      final rawAmount = data['amount'];
      final existingAmount = rawAmount is num
          ? rawAmount.toDouble()
          : double.tryParse((rawAmount ?? '').toString()) ?? 0;
      final identityMatches = data['ownerUid'] == ownerUid &&
          data['libraryId'] == libraryId &&
          normalizeExpenseTitle((data['title'] ?? '').toString()) ==
              normalizedTitle &&
          existingAmount == amount;
      if (!identityMatches) {
        throw StateError(
          'Expense submission ID is already used for different data.',
        );
      }
      return ExpenseCreateOutcome.alreadyCommitted;
    }

    transaction.set(expenseRef, {
      'id': expenseRef.id,
      'title': title,
      'amount': amount,
      'createdAt': FieldValue.serverTimestamp(),
      'ownerUid': ownerUid,
      'libraryId': libraryId,
    });
    transaction.set(
      dashboardStatsRef,
      {
        'expenses': FieldValue.increment(amount),
        'earning': FieldValue.increment(-amount),
        'updatedAt': FieldValue.serverTimestamp(),
      },
      SetOptions(merge: true),
    );
    return ExpenseCreateOutcome.created;
  });
}
