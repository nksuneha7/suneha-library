import 'package:flutter/material.dart';

class PaymentFilterSheet extends StatelessWidget {
  final String? selectedStatus;
  final ValueChanged<String?> onSelected;

  const PaymentFilterSheet({
    super.key,
    required this.selectedStatus,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    final statuses = <String?>[null, 'paid', 'pending', 'failed', 'refunded'];
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Wrap(
          runSpacing: 8,
          children: [
            const Text(
              'Filter Payments',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
            ),
            for (final status in statuses)
              ListTile(
                title: Text(status ?? 'All'),
                trailing: selectedStatus == status
                    ? const Icon(Icons.check_rounded)
                    : null,
                onTap: () {
                  onSelected(status);
                  Navigator.pop(context);
                },
              ),
          ],
        ),
      ),
    );
  }
}
