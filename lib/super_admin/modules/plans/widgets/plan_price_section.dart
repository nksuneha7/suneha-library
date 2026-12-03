import 'package:flutter/material.dart';

class PlanPriceSection extends StatelessWidget {
  final double monthly;
  final double sixMonth;
  final double yearly;

  const PlanPriceSection({
    super.key,
    required this.monthly,
    required this.sixMonth,
    required this.yearly,
  });

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 10,
      runSpacing: 8,
      children: [
        _PriceBadge(label: 'Monthly', value: monthly),
        _PriceBadge(label: '6 Month', value: sixMonth),
        _PriceBadge(label: 'Yearly', value: yearly),
      ],
    );
  }
}

class _PriceBadge extends StatelessWidget {
  final String label;
  final double value;

  const _PriceBadge({
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        '$label: Rs. ${value.toStringAsFixed(0)}',
        style: const TextStyle(fontWeight: FontWeight.w800),
      ),
    );
  }
}
