import 'package:flutter/material.dart';

import '../models/dashboard_stats_model.dart';
import 'dashboard_card.dart';

class RecentPaymentsCard extends StatelessWidget {
  final List<RecentPaymentModel> payments;

  const RecentPaymentsCard({
    super.key,
    required this.payments,
  });

  @override
  Widget build(BuildContext context) {
    return DashboardCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _CardHeader(title: 'Recent Payments'),
          const SizedBox(height: 12),
          if (payments.isEmpty)
            const _EmptyText(message: 'No recent payments found.')
          else
            for (var i = 0; i < payments.length; i++)
              _PaymentRow(
                payment: payments[i],
                showDivider: i < payments.length - 1,
              ),
        ],
      ),
    );
  }
}

class _PaymentRow extends StatelessWidget {
  final RecentPaymentModel payment;
  final bool showDivider;

  const _PaymentRow({
    required this.payment,
    required this.showDivider,
  });

  @override
  Widget build(BuildContext context) {
    final initial = payment.ownerName.trim().isEmpty
        ? 'L'
        : payment.ownerName.trim()[0].toUpperCase();
    final isPaid = payment.status.toLowerCase() == 'paid';

    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(
        border: showDivider
            ? const Border(bottom: BorderSide(color: Color(0xffeef0fb)))
            : null,
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 20,
            backgroundColor: const Color(0xffdcfce7),
            child: Text(
              initial,
              style: const TextStyle(
                color: Color(0xff6d28d9),
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  payment.ownerName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xff111a4e),
                    fontSize: 14,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  payment.invoiceNo,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xff65708e),
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                _money(payment.finalAmount),
                style: const TextStyle(
                  color: Color(0xff111a4e),
                  fontSize: 13,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 5),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: isPaid
                      ? const Color(0xffdcfce7)
                      : const Color(0xfffff4dc),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  payment.status.isEmpty ? 'Pending' : payment.status,
                  style: TextStyle(
                    color: isPaid
                        ? const Color(0xff15803d)
                        : const Color(0xffb45309),
                    fontSize: 11,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _CardHeader extends StatelessWidget {
  final String title;

  const _CardHeader({required this.title});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: const TextStyle(
              color: Color(0xff111a4e),
              fontSize: 18,
              fontWeight: FontWeight.w900,
            ),
          ),
        ),
        const Text(
          'View All',
          style: TextStyle(
            color: Color(0xff6d28d9),
            fontSize: 13,
            fontWeight: FontWeight.w900,
          ),
        ),
        const Icon(Icons.chevron_right_rounded, color: Color(0xff6d28d9)),
      ],
    );
  }
}

class _EmptyText extends StatelessWidget {
  final String message;

  const _EmptyText({required this.message});

  @override
  Widget build(BuildContext context) {
    return Text(
      message,
      style: const TextStyle(
        color: Color(0xff66718f),
        fontWeight: FontWeight.w700,
      ),
    );
  }
}

String _money(double value) {
  return '₹${_formatInt(value.round())}';
}

String _formatInt(int value) {
  final text = value.toString();
  final buffer = StringBuffer();
  for (var i = 0; i < text.length; i++) {
    final reverseIndex = text.length - i;
    buffer.write(text[i]);
    if (reverseIndex > 1 && reverseIndex % 3 == 1) {
      buffer.write(',');
    }
  }
  return buffer.toString();
}
