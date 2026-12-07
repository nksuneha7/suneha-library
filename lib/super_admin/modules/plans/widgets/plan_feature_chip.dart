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

  static String _displayLabel(String key) {
    if (key == 'studentApp' ||
        key == 'sunehaStudentApp' ||
        key == 'studentAppListing') {
      return 'Suneha Student App';
    }
    final spaced = key
        .replaceAllMapped(
          RegExp(r'([a-z])([A-Z])'),
          (match) => '${match.group(1)} ${match.group(2)}',
        )
        .replaceAll('_', ' ')
        .trim();
    if (spaced.isEmpty) return key;
    return spaced
        .split(' ')
        .map((w) => w.isEmpty ? w : '${w[0].toUpperCase()}${w.substring(1)}')
        .join(' ');
  }

  @override
  Widget build(BuildContext context) {
    return FilterChip(
      label: Text(_displayLabel(label)),
      selected: enabled,
      onSelected: onChanged,
      selectedColor: const Color(0xffe0f2fe),
      checkmarkColor: const Color(0xff0284c7),
      showCheckmark: true,
    );
  }
}
