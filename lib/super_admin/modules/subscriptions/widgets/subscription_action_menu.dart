import 'package:flutter/material.dart';

class SubscriptionActionMenu extends StatelessWidget {
  final VoidCallback onRenew;
  final VoidCallback onUpgrade;
  final VoidCallback onDowngrade;

  const SubscriptionActionMenu({
    super.key,
    required this.onRenew,
    required this.onUpgrade,
    required this.onDowngrade,
  });

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<String>(
      onSelected: (value) {
        if (value == 'renew') onRenew();
        if (value == 'upgrade') onUpgrade();
        if (value == 'downgrade') onDowngrade();
      },
      itemBuilder: (context) => const [
        PopupMenuItem(value: 'renew', child: Text('Renew')),
        PopupMenuItem(value: 'upgrade', child: Text('Upgrade')),
        PopupMenuItem(value: 'downgrade', child: Text('Downgrade')),
      ],
    );
  }
}
