import 'package:flutter/material.dart';

import '../models/plan_model.dart';

class PlanCard extends StatelessWidget {
  final PlanModel plan;
  final VoidCallback? onToggle;
  final VoidCallback? onEdit;

  const PlanCard({
    super.key,
    required this.plan,
    this.onToggle,
    this.onEdit,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    plan.name,
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
                  ),
                ),
                Switch(value: plan.isActive, onChanged: (_) => onToggle?.call()),
              ],
            ),
            Text(plan.description),
            const SizedBox(height: 12),
            Wrap(
              spacing: 12,
              runSpacing: 8,
              children: [
                Text('Students: ${plan.studentLimit}'),
                Text('Devices: ${plan.deviceLimit}'),
                Text('Monthly: Rs. ${plan.monthlyPrice.toStringAsFixed(0)}'),
                Text('6 Month: Rs. ${plan.sixMonthPrice.toStringAsFixed(0)}'),
                Text('Yearly: Rs. ${plan.yearlyPrice.toStringAsFixed(0)}'),
              ],
            ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: onEdit,
                icon: const Icon(Icons.edit_rounded),
                label: const Text('Edit'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
