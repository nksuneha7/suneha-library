import 'package:flutter/material.dart';

class PaymentStatusBadge extends StatelessWidget {
  final String status;

  const PaymentStatusBadge({
    super.key,
    required this.status,
  });

  @override
  Widget build(BuildContext context) {
    final clean = status.trim().toLowerCase();
    final color = switch (clean) {
      'paid' => Colors.green,
      'pending' => Colors.orange,
      'failed' => Colors.red,
      'refunded' => Colors.blueGrey,
      _ => Colors.grey,
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Text(
        clean.isEmpty ? 'unknown' : clean,
        style: TextStyle(color: color, fontWeight: FontWeight.w900),
      ),
    );
  }
}
