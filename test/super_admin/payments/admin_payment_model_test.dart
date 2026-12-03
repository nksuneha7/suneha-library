import 'package:flutter_test/flutter_test.dart';
import 'package:my123/super_admin/modules/payments/models/admin_payment_model.dart';

void main() {
  test('malformed payment is isolated without hiding valid documents', () {
    final parsed = parsePaymentDocuments([
      PaymentDocumentData('valid', _paymentMap()),
      PaymentDocumentData('invalid', {
        ..._paymentMap(),
        'createdAt': 'not-a-date',
      }),
    ]);

    expect(parsed.payments.map((payment) => payment.id), ['valid']);
    expect(parsed.malformedDocumentCount, 1);
  });

  test('legacy paidAmount safely supplies missing canonical amount fields', () {
    final payment = AdminPaymentModel.fromMap('legacy', {
      ..._paymentMap(),
      'amount': null,
      'finalAmount': null,
      'paidAmount': 425,
    });

    expect(payment.amount, 425);
    expect(payment.finalAmount, 425);
  });
}

Map<String, dynamic> _paymentMap() => {
      'invoiceNo': 'INV-1',
      'ownerUid': 'owner-1',
      'subscriptionId': 'subscription-1',
      'planId': 'plan-1',
      'amount': 500,
      'discount': 50,
      'finalAmount': 450,
      'method': 'cash',
      'transactionId': 'transaction-1',
      'receiptUrl': '',
      'status': 'paid',
      'paidAt': DateTime.utc(2026, 1, 1),
      'addedBy': 'admin-1',
      'createdAt': DateTime.utc(2026, 1, 1),
      'updatedAt': DateTime.utc(2026, 1, 1),
    };
