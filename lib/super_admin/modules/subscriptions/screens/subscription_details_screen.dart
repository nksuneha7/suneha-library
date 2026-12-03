import 'package:flutter/material.dart';

import '../models/owner_subscription_model.dart';
import '../widgets/subscription_status_badge.dart';
import 'assign_plan_screen.dart';

class SubscriptionDetailsScreen extends StatelessWidget {
  final OwnerSubscriptionModel subscription;

  const SubscriptionDetailsScreen({
    super.key,
    required this.subscription,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Subscription Details')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            elevation: 0,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          subscription.planName,
                          style: const TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                      SubscriptionStatusBadge(status: subscription.status),
                    ],
                  ),
                  const SizedBox(height: 12),
                  _Info(label: 'Owner UID', value: subscription.ownerUid),
                  _Info(label: 'Plan ID', value: subscription.planId),
                  _Info(label: 'Duration', value: subscription.duration),
                  _Info(label: 'Renewal', value: subscription.renewalType),
                  _Info(label: 'Students', value: '${subscription.studentLimit}'),
                  _Info(label: 'Devices', value: '${subscription.deviceLimit}'),
                  _Info(
                    label: 'Amount',
                    value: 'Rs. ${subscription.finalAmount.toStringAsFixed(0)}',
                  ),
                  _Info(label: 'Payment', value: subscription.paymentStatus),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => AssignPlanScreen(subscription: subscription),
                ),
              );
            },
            icon: const Icon(Icons.edit_rounded),
            label: const Text('Renew / Update'),
          ),
        ],
      ),
    );
  }
}

class _Info extends StatelessWidget {
  final String label;
  final String value;

  const _Info({
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 94,
            child: Text(
              label,
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value.isEmpty ? '-' : value,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}
