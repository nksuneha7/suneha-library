import 'package:flutter/material.dart';

import '../services/admin_subscription_service.dart';
import '../widgets/user_status_badge.dart';

class AdminSubscriptionsScreen extends StatelessWidget {
  const AdminSubscriptionsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder(
      stream: AdminSubscriptionService.instance.subscriptionsStream(),
      builder: (context, snapshot) {
        final subscriptions = snapshot.data ?? [];
        return ListView.builder(
          padding: const EdgeInsets.all(16),
          itemCount: subscriptions.length + 1,
          itemBuilder: (context, index) {
            if (index == 0) {
              return const Padding(
                padding: EdgeInsets.only(bottom: 12),
                child: Text('Subscription Management', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
              );
            }
            final sub = subscriptions[index - 1];
            return Card(
              child: ListTile(
                title: Text(sub.planName.isEmpty ? sub.planId : sub.planName),
                subtitle: Text('${sub.ownerUid}\n${sub.duration} | ${sub.paymentStatus}'),
                isThreeLine: true,
                trailing: UserStatusBadge(status: sub.status),
              ),
            );
          },
        );
      },
    );
  }
}
