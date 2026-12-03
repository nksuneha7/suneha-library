import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my123/super_admin/modules/payments/controllers/payments_controller.dart';
import 'package:my123/super_admin/modules/payments/models/admin_payment_model.dart';
import 'package:my123/super_admin/modules/payments/screens/payments_screen.dart';
import 'package:my123/super_admin/modules/payments/services/payments_service.dart';

void main() {
  testWidgets('successful zero-document query shows the empty state',
      (tester) async {
    final controller = PaymentsController(
      service: _WidgetDataSource(
        page: _page(),
        summary: _summary(),
      ),
    );

    await tester.pumpWidget(
      MaterialApp(home: PaymentsScreen(controller: controller)),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('payments-empty')), findsOneWidget);
    expect(find.byKey(const Key('payments-load-error')), findsNothing);
  });

  testWidgets('permission failure is shown explicitly', (tester) async {
    final controller = PaymentsController(
      service: _WidgetDataSource(
        pageError: FirebaseException(
          plugin: 'cloud_firestore',
          code: 'permission-denied',
          message: 'Missing or insufficient permissions.',
        ),
      ),
    );

    await tester.pumpWidget(
      MaterialApp(home: PaymentsScreen(controller: controller)),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('payments-load-error')), findsOneWidget);
    expect(find.textContaining('Permission denied'), findsOneWidget);
    expect(find.byKey(const Key('payments-empty')), findsNothing);
  });

  testWidgets('valid records and aggregate values survive malformed records',
      (tester) async {
    final controller = PaymentsController(
      service: _WidgetDataSource(
        page: _page(
          payments: [_payment()],
          malformedDocumentCount: 1,
        ),
        summary: const AdminPaymentSummary(
          visibleRevenue: 450,
          payments: 3,
          pending: 1,
          failed: 1,
        ),
      ),
    );

    await tester.pumpWidget(
      MaterialApp(home: PaymentsScreen(controller: controller)),
    );
    await tester.pumpAndSettle();

    expect(find.text('INV-VALID'), findsOneWidget);
    expect(find.byKey(const Key('payments-malformed-warning')), findsOneWidget);
    expect(find.text('Rs. 450'), findsWidgets);
    expect(find.text('3'), findsWidgets);
  });
}

class _WidgetDataSource implements PaymentsDataSource {
  _WidgetDataSource({
    this.page,
    this.summary,
    this.pageError,
  });

  final AdminPaymentPage? page;
  final AdminPaymentSummary? summary;
  final Object? pageError;

  @override
  Future<AdminPaymentPage> getPaymentsPage({
    String? status,
    int limit = 25,
    DocumentSnapshot<Map<String, dynamic>>? startAfter,
  }) async {
    if (pageError != null) throw pageError!;
    return page ?? _page();
  }

  @override
  Future<AdminPaymentSummary> getPaymentSummary({String? status}) async {
    return summary ?? _summary();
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

AdminPaymentModel _payment() => AdminPaymentModel(
      id: 'valid',
      invoiceNo: 'INV-VALID',
      ownerUid: 'owner',
      subscriptionId: 'subscription',
      planId: 'plan',
      amount: 500,
      discount: 50,
      finalAmount: 450,
      method: 'cash',
      transactionId: 'transaction',
      receiptUrl: '',
      status: 'paid',
      paidAt: DateTime.utc(2026),
      addedBy: 'admin',
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
    );
