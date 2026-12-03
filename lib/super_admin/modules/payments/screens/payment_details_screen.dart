import 'package:flutter/material.dart';

import '../models/admin_payment_model.dart';
import '../widgets/payment_status_badge.dart';

class PaymentDetailsScreen extends StatelessWidget {
  final AdminPaymentModel payment;

  const PaymentDetailsScreen({
    super.key,
    required this.payment,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Payment Details')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            elevation: 0,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          payment.invoiceNo,
                          style: const TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                      PaymentStatusBadge(status: payment.status),
                    ],
                  ),
                  const SizedBox(height: 12),
                  _Info(label: 'Owner UID', value: payment.ownerUid),
                  _Info(label: 'Subscription', value: payment.subscriptionId),
                  _Info(label: 'Plan ID', value: payment.planId),
                  _Info(label: 'Method', value: payment.method),
                  _Info(label: 'Transaction', value: payment.transactionId),
                  _Info(
                    label: 'Amount',
                    value: 'Rs. ${payment.amount.toStringAsFixed(0)}',
                  ),
                  _Info(
                    label: 'Discount',
                    value: 'Rs. ${payment.discount.toStringAsFixed(0)}',
                  ),
                  _Info(
                    label: 'Final',
                    value: 'Rs. ${payment.finalAmount.toStringAsFixed(0)}',
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Info extends StatelessWidget {
  final String label;
  final String value;

  const _Info({
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 104,
            child: Text(
              label,
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value.isEmpty ? '-' : value,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}
