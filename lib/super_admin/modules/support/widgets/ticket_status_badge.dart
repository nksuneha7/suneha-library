import 'package:flutter/material.dart';

class TicketStatusBadge extends StatelessWidget {
  final String status;

  const TicketStatusBadge({
    super.key,
    required this.status,
  });

  @override
  Widget build(BuildContext context) {
    final clean = status.trim().toLowerCase();
    final color = switch (clean) {
      'open' => Colors.green,
      'pending' => Colors.orange,
      'closed' => Colors.blueGrey,
      _ => Colors.grey,
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Text(
        clean.isEmpty ? 'open' : clean,
        style: TextStyle(color: color, fontWeight: FontWeight.w900),
      ),
    );
  }
}
