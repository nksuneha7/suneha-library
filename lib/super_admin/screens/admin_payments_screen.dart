import 'package:flutter/material.dart';

import '../services/admin_payment_service.dart';
import '../widgets/user_status_badge.dart';

class AdminPaymentsScreen extends StatelessWidget {
  const AdminPaymentsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder(
      stream: AdminPaymentService.instance.paymentsStream(),
      builder: (context, snapshot) {
        final payments = snapshot.data ?? [];
        return ListView.builder(
          padding: const EdgeInsets.all(16),
          itemCount: payments.length + 1,
          itemBuilder: (context, index) {
            if (index == 0) {
              return const Padding(
                padding: EdgeInsets.only(bottom: 12),
                child: Text('Payments', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
              );
            }
            final payment = payments[index - 1];
            return Card(
              child: ListTile(
                title: Text(payment.invoiceNo.isEmpty ? payment.id : payment.invoiceNo),
                subtitle: Text('${payment.method} | ${payment.transactionId}'),
                trailing: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text('Rs. ${payment.finalAmount.toStringAsFixed(0)}'),
                    UserStatusBadge(status: payment.status),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}
