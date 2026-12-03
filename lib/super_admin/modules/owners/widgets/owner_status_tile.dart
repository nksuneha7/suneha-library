import 'package:flutter/material.dart';

class OwnerStatusTile extends StatelessWidget {
  final String status;

  const OwnerStatusTile({
    super.key,
    required this.status,
  });

  @override
  Widget build(BuildContext context) {
    final clean = status.trim().toLowerCase();
    final color = clean == 'blocked' ? Colors.red : Colors.green;
    final label = clean.isEmpty ? 'active' : clean;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontWeight: FontWeight.w900,
        ),
      ),
    );
  }
}
