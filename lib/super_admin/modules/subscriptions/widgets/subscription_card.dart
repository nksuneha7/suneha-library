import 'package:flutter/material.dart';

import '../models/owner_subscription_model.dart';
import 'subscription_status_badge.dart';

class SubscriptionCard extends StatelessWidget {
  final OwnerSubscriptionModel subscription;
  final VoidCallback onTap;

  const SubscriptionCard({
    super.key,
    required this.subscription,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      elevation: 0,
      child: ListTile(
        onTap: onTap,
        title: Text(
          subscription.planName.isEmpty
              ? subscription.planId
              : subscription.planName,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.w900),
        ),
        subtitle: Text(
          '${subscription.ownerUid}\n${subscription.duration} • ${subscription.paymentStatus}',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        isThreeLine: true,
        trailing: SubscriptionStatusBadge(status: subscription.status),
      ),
    );
  }
}
