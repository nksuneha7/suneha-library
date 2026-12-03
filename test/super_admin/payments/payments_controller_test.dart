import 'dart:async';
import 'dart:collection';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my123/super_admin/modules/payments/controllers/payments_controller.dart';
import 'package:my123/super_admin/modules/payments/models/admin_payment_model.dart';
import 'package:my123/super_admin/modules/payments/services/payments_service.dart';

void main() {
  test('successful empty result remains an empty state, not an error', () async {
    final source = _FakePaymentsDataSource()
      ..pages.add(Future.value(_page()))
      ..summaries.add(Future.value(_summary()));
    final controller = PaymentsController(service: source);

    await controller.loadPayments(refresh: true);

    expect(controller.payments, isEmpty);
    expect(controller.loadFailure, isNull);
    expect(controller.isLoading, isFalse);
  });

  test('permission-denied remains an explicit permission error', () async {
    final source = _FakePaymentsDataSource()
      ..pages.add(Future.error(FirebaseException(
        plugin: 'cloud_firestore',
        code: 'permission-denied',
        message: 'Missing or insufficient permissions.',
      )));
    final controller = PaymentsController(service: source);

    await controller.loadPayments(refresh: true);

    expect(
      controller.loadFailure?.kind,
      PaymentLoadFailureKind.permissionDenied,
    );
    expect(controller.loadFailure?.message, contains('Permission denied'));
  });

  test('missing-index error remains identifiable with Firebase detail',
      () async {
    final source = _FakePaymentsDataSource()
      ..pages.add(Future.value(_page(payments: [_payment('valid')])))
      ..summaries.add(Future.error(FirebaseException(
        plugin: 'cloud_firestore',
        code: 'failed-precondition',
        message: 'The query requires an index. https://example.test/index',
      )));
    final controller = PaymentsController(service: source);

    await controller.loadPayments(refresh: true);

    expect(controller.payments.single.id, 'valid');
    expect(
      controller.loadFailure?.kind,
      PaymentLoadFailureKind.missingIndex,
    );
    expect(controller.loadFailure?.message, contains('requires an index'));
    expect(controller.loadFailure?.message, contains('https://example.test'));
  });

  test('reload preserves existing data while the new request is pending',
      () async {
    final deferred = Completer<AdminPaymentPage>();
    final source = _FakePaymentsDataSource()
      ..pages.add(Future.value(_page(payments: [_payment('existing')])))
      ..pages.add(deferred.future)
      ..summaries.add(Future.value(_summary()))
      ..summaries.add(Future.value(_summary()));
    final controller = PaymentsController(service: source);
    await controller.loadPayments(refresh: true);

    final refresh = controller.loadPayments(refresh: true);
    expect(controller.isLoading, isTrue);
    expect(controller.payments.single.id, 'existing');

    deferred.complete(_page(payments: [_payment('updated')]));
    await refresh;
    expect(controller.payments.single.id, 'updated');
  });

  test('stale request cannot overwrite a newer successful response', () async {
    final first = Completer<AdminPaymentPage>();
    final second = Completer<AdminPaymentPage>();
    final source = _FakePaymentsDataSource()
      ..pages.add(first.future)
      ..pages.add(second.future)
      ..summaries.add(Future.value(_summary()));
    final controller = PaymentsController(service: source);

    final olderLoad = controller.loadPayments(refresh: true);
    final newerLoad = controller.loadPayments(refresh: true);
    second.complete(_page(payments: [_payment('new')]));
    await newerLoad;
    first.complete(_page(payments: [_payment('old')]));
    await olderLoad;

    expect(controller.payments.single.id, 'new');
  });

  test('authoritative aggregate values are retained exactly', () async {
    const summary = AdminPaymentSummary(
      visibleRevenue: 900,
      payments: 8,
      pending: 2,
      failed: 1,
    );
    final source = _FakePaymentsDataSource()
      ..pages.add(Future.value(_page(payments: [_payment('one')])))
      ..summaries.add(Future.value(summary));
    final controller = PaymentsController(service: source);

    await controller.loadPayments(refresh: true);

    expect(controller.summary?.visibleRevenue, 900);
    expect(controller.summary?.payments, 8);
    expect(controller.summary?.pending, 2);
    expect(controller.summary?.failed, 1);
  });
}

class _FakePaymentsDataSource implements PaymentsDataSource {
  final Queue<Future<AdminPaymentPage>> pages = Queue();
  final Queue<Future<AdminPaymentSummary>> summaries = Queue();

  @override
  Future<AdminPaymentPage> getPaymentsPage({
    String? status,
    int limit = 25,
    DocumentSnapshot<Map<String, dynamic>>? startAfter,
  }) {
    return pages.removeFirst();
  }

  @override
  Future<AdminPaymentSummary> getPaymentSummary({String? status}) {
    return summaries.removeFirst();
  }

  @override
  Stream<List<AdminPaymentModel>> watchPayments({String? status}) {
    return const Stream.empty();
  }

  @override
  Future<void> addManualPayment(PaymentWriteRequest request) async {}
}

AdminPaymentPage _page({
  List<AdminPaymentModel> payments = const [],
  int malformedDocumentCount = 0,
}) {
  return AdminPaymentPage(
    payments: payments,
    lastDocument: null,
    hasMore: false,
    malformedDocumentCount: malformedDocumentCount,
  );
}

AdminPaymentSummary _summary() => const AdminPaymentSummary(
      visibleRevenue: 0,
      payments: 0,
      pending: 0,
      failed: 0,
    );

AdminPaymentModel _payment(String id) => AdminPaymentModel(
      id: id,
      invoiceNo: 'INV-$id',
      ownerUid: 'owner',
      subscriptionId: 'subscription',
      planId: 'plan',
      amount: 100,
      discount: 0,
      finalAmount: 100,
      method: 'cash',
      transactionId: 'transaction',
      receiptUrl: '',
      status: 'paid',
      paidAt: DateTime.utc(2026),
      addedBy: 'admin',
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
    );
