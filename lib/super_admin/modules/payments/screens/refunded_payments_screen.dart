import 'package:flutter/material.dart';

import '../controllers/payments_controller.dart';
import '../widgets/payment_card.dart';
import 'payment_details_screen.dart';

class RefundedPaymentsScreen extends StatelessWidget {
  const RefundedPaymentsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = PaymentsController();
    return Scaffold(
      appBar: AppBar(title: const Text('Refunded Payments')),
      body: StreamBuilder(
        stream: controller.watchPayments(status: 'refunded'),
        builder: (context, snapshot) {
          final payments = snapshot.data ?? const [];
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              for (final payment in payments)
                PaymentCard(
                  payment: payment,
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => PaymentDetailsScreen(payment: payment),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
