import 'package:flutter/material.dart';

class PlanFeatureChip extends StatelessWidget {
  final String label;
  final bool enabled;
  final ValueChanged<bool> onChanged;

  const PlanFeatureChip({
    super.key,
    required this.label,
    required this.enabled,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return FilterChip(
      label: Text(label),
      selected: enabled,
      onSelected: onChanged,
      showCheckmark: true,
    );
  }
}
