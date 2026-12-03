import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/admin_payment_model.dart';
import '../repositories/payments_repository.dart';

abstract interface class PaymentsDataSource {
  Stream<List<AdminPaymentModel>> watchPayments({String? status});

  Future<AdminPaymentPage> getPaymentsPage({
    String? status,
    int limit = 25,
    DocumentSnapshot<Map<String, dynamic>>? startAfter,
  });

  Future<AdminPaymentSummary> getPaymentSummary({String? status});

  Future<void> addManualPayment(PaymentWriteRequest request);
}

class PaymentsService implements PaymentsDataSource {
  PaymentsService({
    PaymentsRepository? repository,
  }) : _repository = repository ?? PaymentsRepository();

  final PaymentsRepository _repository;

  @override
  Stream<List<AdminPaymentModel>> watchPayments({String? status}) {
    return _repository.watchPayments(status: status, limit: 50);
  }

  @override
  Future<AdminPaymentPage> getPaymentsPage({
    String? status,
    int limit = 25,
    DocumentSnapshot<Map<String, dynamic>>? startAfter,
  }) {
    return _repository.getPaymentsPage(
      status: status,
      limit: limit,
      startAfter: startAfter,
    );
  }

  @override
  Future<AdminPaymentSummary> getPaymentSummary({String? status}) {
    return _repository.getPaymentSummary(status: status);
  }

  @override
  Future<void> addManualPayment(PaymentWriteRequest request) {
    _validate(request);
    return _repository.addManualPayment(request);
  }

  void _validate(PaymentWriteRequest request) {
    if (request.ownerUid.trim().isEmpty) {
      throw Exception('Owner UID required.');
    }
    if (request.amount <= 0) {
      throw Exception('Amount must be greater than 0.');
    }
    if (request.discount < 0) {
      throw Exception('Discount cannot be negative.');
    }
    if (request.discount > request.amount) {
      throw Exception('Discount cannot be greater than the amount.');
    }
  }
}
