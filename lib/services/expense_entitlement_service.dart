import 'package:cloud_functions/cloud_functions.dart';

import 'expense_idempotency.dart';

class ExpenseEntitlementException implements Exception {
  const ExpenseEntitlementException(
    this.message, {
    this.code = '',
  });

  final String message;
  final String code;

  @override
  String toString() => message;
}

class ExpenseEntitlementService {
  ExpenseEntitlementService._();

  static final ExpenseEntitlementService instance =
      ExpenseEntitlementService._();

  final FirebaseFunctions _functions = FirebaseFunctions.instance;

  Future<ExpenseCreateOutcome> createExpense({
    required String expenseId,
    required String title,
    required double amount,
  }) async {
    final normalizedExpenseId = expenseId.trim();
    final normalizedTitle = title.trim();

    if (normalizedExpenseId.isEmpty || normalizedExpenseId.contains('/')) {
      throw const ExpenseEntitlementException(
        'Invalid expense submission ID.',
      );
    }

    if (normalizedTitle.isEmpty) {
      throw const ExpenseEntitlementException(
        'Expense title is required.',
      );
    }

    if (!amount.isFinite || amount <= 0) {
      throw const ExpenseEntitlementException(
        'Please enter a valid expense amount.',
      );
    }

    try {
      final callable = _functions.httpsCallable('createExpenseWithLimit');

      final result = await callable.call(<String, dynamic>{
        'expenseId': normalizedExpenseId,
        'title': normalizedTitle,
        'amount': amount,
      });

      final data = _resultMap(result.data);

      final returnedExpenseId = (data['expenseId'] ?? '').toString().trim();

      if (returnedExpenseId != normalizedExpenseId) {
        throw const ExpenseEntitlementException(
          'Expense save response was invalid.',
        );
      }

      final outcome = (data['outcome'] ?? '').toString().trim();

      if (outcome == 'created') {
        return ExpenseCreateOutcome.created;
      }

      if (outcome == 'alreadyCommitted') {
        return ExpenseCreateOutcome.alreadyCommitted;
      }

      throw const ExpenseEntitlementException(
        'Expense save response was invalid.',
      );
    } on FirebaseFunctionsException catch (error) {
      throw ExpenseEntitlementException(
        _functionsErrorMessage(error),
        code: error.code,
      );
    } on ExpenseEntitlementException {
      rethrow;
    } catch (_) {
      throw const ExpenseEntitlementException(
        'Expense could not be saved. Please try again.',
      );
    }
  }

  Map<String, dynamic> _resultMap(dynamic value) {
    if (value is Map) {
      return value.map(
        (key, value) => MapEntry(
          key.toString(),
          value,
        ),
      );
    }

    return <String, dynamic>{};
  }

  String _functionsErrorMessage(
    FirebaseFunctionsException exception,
  ) {
    final message = exception.message?.trim() ?? '';

    if (message.isNotEmpty) {
      return message;
    }

    final details = exception.details;

    if (details is Map && details['reason'] == 'expense-limit') {
      final limit = details['limit'];

      if (limit is num) {
        return 'Expense limit reached. '
            'Your current plan allows up to '
            '${limit.toInt()} expenses in this billing month.';
      }
    }

    switch (exception.code) {
      case 'unauthenticated':
        return 'Please log in to continue.';

      case 'permission-denied':
        return 'Your subscription is not active.';

      case 'resource-exhausted':
        return 'Expense limit reached for this billing month.';

      case 'failed-precondition':
        return 'Your subscription could not be verified.';

      case 'unavailable':
        return 'Service is temporarily unavailable. Please try again.';

      case 'deadline-exceeded':
        return 'Request timed out. Please try again.';

      default:
        return 'Expense could not be saved. Please try again.';
    }
  }
}
