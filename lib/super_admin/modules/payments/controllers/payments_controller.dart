import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import '../models/admin_payment_model.dart';
import '../services/payments_service.dart';

enum PaymentLoadFailureKind {
  permissionDenied,
  missingIndex,
  invalidArgument,
  unavailable,
  unknown,
}

class PaymentLoadFailure {
  final PaymentLoadFailureKind kind;
  final String message;

  const PaymentLoadFailure({
    required this.kind,
    required this.message,
  });

  factory PaymentLoadFailure.from(Object error) {
    if (error is FirebaseException) {
      final firebaseMessage = error.message?.trim() ?? '';
      switch (error.code) {
        case 'permission-denied':
          return const PaymentLoadFailure(
            kind: PaymentLoadFailureKind.permissionDenied,
            message:
                'Permission denied: this account cannot list global payments.',
          );
        case 'failed-precondition':
          return PaymentLoadFailure(
            kind: PaymentLoadFailureKind.missingIndex,
            message: firebaseMessage.isEmpty
                ? 'A Firestore index is required for this payment query.'
                : 'A Firestore index is required: $firebaseMessage',
          );
        case 'invalid-argument':
          return PaymentLoadFailure(
            kind: PaymentLoadFailureKind.invalidArgument,
            message: firebaseMessage.isEmpty
                ? 'The payment query is invalid.'
                : 'Invalid payment query: $firebaseMessage',
          );
        case 'unavailable':
        case 'deadline-exceeded':
          return const PaymentLoadFailure(
            kind: PaymentLoadFailureKind.unavailable,
            message:
                'Payments are temporarily unavailable. Please try again.',
          );
      }
    }

    return const PaymentLoadFailure(
      kind: PaymentLoadFailureKind.unknown,
      message: 'Payments could not be loaded.',
    );
  }
}

class PaymentsController extends ChangeNotifier {
  PaymentsController({
    PaymentsDataSource? service,
  }) : _service = service ?? PaymentsService();

  final PaymentsDataSource _service;
  final List<AdminPaymentModel> _payments = [];
  DocumentSnapshot<Map<String, dynamic>>? _lastDocument;
  AdminPaymentSummary? _summary;
  PaymentLoadFailure? _loadFailure;
  String? _statusFilter;
  bool _isLoading = false;
  bool _isLoadingMore = false;
  bool _hasMore = true;
  int _malformedDocumentCount = 0;
  int _requestVersion = 0;

  List<AdminPaymentModel> get payments => List.unmodifiable(_payments);
  AdminPaymentSummary? get summary => _summary;
  PaymentLoadFailure? get loadFailure => _loadFailure;
  String? get statusFilter => _statusFilter;
  bool get isLoading => _isLoading;
  bool get isLoadingMore => _isLoadingMore;
  bool get hasMore => _hasMore;
  int get malformedDocumentCount => _malformedDocumentCount;

  Stream<List<AdminPaymentModel>> watchPayments({String? status}) {
    return _service.watchPayments(status: status);
  }

  Future<AdminPaymentPage> getPaymentsPage({
    String? status,
    int limit = 25,
    DocumentSnapshot<Map<String, dynamic>>? startAfter,
  }) {
    return _service.getPaymentsPage(
      status: status,
      limit: limit,
      startAfter: startAfter,
    );
  }

  Future<AdminPaymentSummary> getPaymentSummary({String? status}) {
    return _service.getPaymentSummary(status: status);
  }

  Future<void> selectStatus(String? status) {
    final cleanStatus = status?.trim();
    _statusFilter =
        cleanStatus == null || cleanStatus.isEmpty ? null : cleanStatus;
    return loadPayments(refresh: true);
  }

  Future<void> loadPayments({bool refresh = false}) async {
    if (!refresh && (_isLoadingMore || !_hasMore)) return;

    final requestVersion = ++_requestVersion;
    if (refresh) {
      _isLoading = true;
    } else {
      _isLoadingMore = true;
    }
    _loadFailure = null;
    notifyListeners();

    AdminPaymentPage? page;
    AdminPaymentSummary? nextSummary;
    PaymentLoadFailure? failure;

    try {
      page = await _service.getPaymentsPage(
        status: _statusFilter,
        limit: 25,
        startAfter: refresh ? null : _lastDocument,
      );
      if (requestVersion != _requestVersion) return;

      if (refresh) {
        try {
          nextSummary =
              await _service.getPaymentSummary(status: _statusFilter);
        } catch (error) {
          failure = PaymentLoadFailure.from(error);
        }
      }
    } catch (error) {
      failure = PaymentLoadFailure.from(error);
    }

    if (requestVersion != _requestVersion) return;

    if (page != null) {
      if (refresh) {
        _payments
          ..clear()
          ..addAll(page.payments);
        _malformedDocumentCount = page.malformedDocumentCount;
        _summary = failure == null ? nextSummary : null;
      } else {
        final existingIds = _payments.map((payment) => payment.id).toSet();
        _payments.addAll(
          page.payments.where((payment) => existingIds.add(payment.id)),
        );
        _malformedDocumentCount += page.malformedDocumentCount;
      }
      _lastDocument = page.lastDocument;
      _hasMore = page.hasMore;
    }

    _loadFailure = failure;
    _isLoading = false;
    _isLoadingMore = false;
    notifyListeners();
  }

  Future<void> addManualPayment(PaymentWriteRequest request) {
    return _service.addManualPayment(request);
  }
}
