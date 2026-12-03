import 'package:flutter/material.dart';

class UserStatusBadge extends StatelessWidget {
  final String status;

  const UserStatusBadge({super.key, required this.status});

  @override
  Widget build(BuildContext context) {
    final clean = status.trim().toLowerCase();
    final color = clean == 'blocked'
        ? Colors.red
        : clean == 'trial'
            ? Colors.orange
            : clean == 'expired'
                ? Colors.deepOrange
                : Colors.green;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Text(
        status.isEmpty ? 'active' : status,
        style: TextStyle(color: color, fontWeight: FontWeight.w800),
      ),
    );
  }
}
