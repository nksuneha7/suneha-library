import 'package:flutter/material.dart';

class SubscriptionStatusBadge extends StatelessWidget {
  final String status;

  const SubscriptionStatusBadge({
    super.key,
    required this.status,
  });

  @override
  Widget build(BuildContext context) {
    final clean = status.trim().toLowerCase();
    final color = switch (clean) {
      'active' => Colors.green,
      'trial' => Colors.orange,
      'expired' => Colors.deepOrange,
      'cancelled' => Colors.grey,
      'blocked' => Colors.red,
      _ => Colors.blueGrey,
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
