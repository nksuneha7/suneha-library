import 'package:flutter/material.dart';

import '../models/admin_payment_model.dart';

class RevenueSummaryCard extends StatelessWidget {
  final List<AdminPaymentModel> payments;
  final AdminPaymentSummary? summary;

  const RevenueSummaryCard({
    super.key,
    required this.payments,
    this.summary,
  });

  @override
  Widget build(BuildContext context) {
    final paid = payments.where((p) => p.status == 'paid');
    final total =
        summary?.visibleRevenue ?? paid.fold<double>(0, (sum, p) => sum + p.finalAmount);
    final paymentCount = summary?.payments ?? payments.length;
    final pending = summary?.pending ?? payments.where((p) => p.status == 'pending').length;
    final failed = summary?.failed ?? payments.where((p) => p.status == 'failed').length;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: const Color(0xffbae6fd)),
        boxShadow: [
          BoxShadow(
            blurRadius: 18,
            offset: const Offset(0, 8),
            color: Colors.black.withValues(alpha: 0.05),
          ),
        ],
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final itemWidth = constraints.maxWidth < 390
              ? (constraints.maxWidth - 10) / 2
              : (constraints.maxWidth - 30) / 4;

          return Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              _Item(
                width: itemWidth,
                icon: Icons.currency_rupee_rounded,
                label: 'Visible Revenue',
                value: 'Rs. ${total.toStringAsFixed(0)}',
                color: const Color(0xff0284c7),
              ),
              _Item(
                width: itemWidth,
                icon: Icons.receipt_long_rounded,
                label: 'Payments',
                value: '$paymentCount',
                color: const Color(0xff2563eb),
              ),
              _Item(
                width: itemWidth,
                icon: Icons.pending_actions_rounded,
                label: 'Pending',
                value: '$pending',
                color: const Color(0xfff97316),
              ),
              _Item(
                width: itemWidth,
                icon: Icons.error_outline_rounded,
                label: 'Failed',
                value: '$failed',
                color: const Color(0xffef4444),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _Item extends StatelessWidget {
  final double width;
  final IconData icon;
  final String label;
  final String value;
  final Color color;

  const _Item({
    required this.width,
    required this.icon,
    required this.label,
    required this.value,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(icon, color: color, size: 20),
          ),
          const SizedBox(height: 10),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Color(0xff64748b),
              fontSize: 12,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              style: const TextStyle(
                color: Color(0xff0f172a),
                fontSize: 20,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
