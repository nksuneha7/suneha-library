import 'package:flutter/material.dart';

import '../controllers/subscriptions_controller.dart';
import '../widgets/subscription_card.dart';
import 'subscription_details_screen.dart';

class CancelledSubscriptionsScreen extends StatelessWidget {
  const CancelledSubscriptionsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = SubscriptionsController();
    return Scaffold(
      appBar: AppBar(title: const Text('Cancelled Subscriptions')),
      body: StreamBuilder(
        stream: controller.watchSubscriptions(status: 'cancelled'),
        builder: (context, snapshot) {
          final subscriptions = snapshot.data ?? const [];
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              for (final subscription in subscriptions)
                SubscriptionCard(
                  subscription: subscription,
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => SubscriptionDetailsScreen(
                        subscription: subscription,
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
