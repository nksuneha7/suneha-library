import 'dart:convert';

import 'pending_expense_submission_store.dart';

class PendingExpenseSubmission {
  final String ownerUid;
  final String libraryId;
  final String expenseId;
  final String normalizedTitle;
  final double normalizedAmount;
  final DateTime createdAt;

  const PendingExpenseSubmission({
    required this.ownerUid,
    required this.libraryId,
    required this.expenseId,
    required this.normalizedTitle,
    required this.normalizedAmount,
    required this.createdAt,
  });

  bool matches({
    required String ownerUid,
    required String libraryId,
    required String title,
    required double amount,
  }) {
    return this.ownerUid == ownerUid &&
        this.libraryId == libraryId &&
        normalizedTitle == normalizeExpenseTitle(title) &&
        normalizedAmount == amount;
  }

  Map<String, dynamic> toMap() => {
        'ownerUid': ownerUid,
        'libraryId': libraryId,
        'expenseId': expenseId,
        'normalizedTitle': normalizedTitle,
        'normalizedAmount': normalizedAmount,
        'createdAt': createdAt.toUtc().toIso8601String(),
      };

  factory PendingExpenseSubmission.fromMap(Map<String, dynamic> map) {
    return PendingExpenseSubmission(
      ownerUid: (map['ownerUid'] ?? '').toString(),
      libraryId: (map['libraryId'] ?? '').toString(),
      expenseId: (map['expenseId'] ?? '').toString(),
      normalizedTitle: (map['normalizedTitle'] ?? '').toString(),
      normalizedAmount: (map['normalizedAmount'] as num).toDouble(),
      createdAt: DateTime.parse(map['createdAt'].toString()),
    );
  }
}

String normalizeExpenseTitle(String title) =>
    title.trim().replaceAll(RegExp(r'\s+'), ' ');

class PendingExpenseSubmissionService {
  PendingExpenseSubmissionService({PendingExpenseSubmissionStore? store})
      : _store = store ?? PendingExpenseSubmissionStore();

  static final PendingExpenseSubmissionService instance =
      PendingExpenseSubmissionService();

  final PendingExpenseSubmissionStore _store;

  Future<PendingExpenseSubmission?> read() async {
    final value = await _store.read();
    if (value == null || value.trim().isEmpty) return null;
    try {
      return PendingExpenseSubmission.fromMap(
        jsonDecode(value) as Map<String, dynamic>,
      );
    } catch (_) {
      await _store.clear();
      return null;
    }
  }

  Future<void> write(PendingExpenseSubmission submission) =>
      _store.write(jsonEncode(submission.toMap()));

  Future<void> clear() => _store.clear();
}
