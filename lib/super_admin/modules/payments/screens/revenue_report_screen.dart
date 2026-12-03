import 'package:flutter/material.dart';

import '../controllers/payments_controller.dart';
import '../widgets/revenue_summary_card.dart';

class RevenueReportScreen extends StatelessWidget {
  const RevenueReportScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = PaymentsController();
    return Scaffold(
      appBar: AppBar(title: const Text('Revenue Report')),
      body: StreamBuilder(
        stream: controller.watchPayments(status: 'paid'),
        builder: (context, snapshot) {
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              RevenueSummaryCard(payments: snapshot.data ?? const []),
            ],
          );
        },
      ),
    );
  }
}
