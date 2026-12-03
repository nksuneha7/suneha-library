import 'package:flutter/material.dart';

class SubscriptionUsageBar extends StatelessWidget {
  final int used;
  final int limit;
  final String label;

  const SubscriptionUsageBar({
    super.key,
    required this.used,
    required this.limit,
    required this.label,
  });

  @override
  Widget build(BuildContext context) {
    final progress = limit <= 0 ? 0.0 : (used / limit).clamp(0.0, 1.0);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '$label: $used / $limit',
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 6),
        LinearProgressIndicator(value: progress),
      ],
    );
  }
}
