import 'package:flutter/material.dart';

class AnalyticsFilterBar extends StatelessWidget {
  final String selectedRange;
  final ValueChanged<String> onChanged;

  const AnalyticsFilterBar({
    super.key,
    required this.selectedRange,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      children: [
        for (final range in ['Today', 'Month', 'Year', 'All'])
          ChoiceChip(
            label: Text(range),
            selected: selectedRange == range,
            onSelected: (_) => onChanged(range),
          ),
      ],
    );
  }
}
