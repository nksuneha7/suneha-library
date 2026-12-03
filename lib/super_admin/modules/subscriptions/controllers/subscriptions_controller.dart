import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/owner_subscription_model.dart';
import '../services/subscriptions_service.dart';

class SubscriptionsController {
  SubscriptionsController({
    SubscriptionsService? service,
  }) : _service = service ?? SubscriptionsService();

  final SubscriptionsService _service;

  Stream<List<OwnerSubscriptionModel>> watchSubscriptions({String? status}) {
    return _service.watchSubscriptions(status: status);
  }

  Future<SubscriptionPage> getSubscriptionsPage({
    String? status,
    int limit = 25,
    DocumentSnapshot<Map<String, dynamic>>? startAfter,
  }) {
    return _service.getSubscriptionsPage(
      status: status,
      limit: limit,
      startAfter: startAfter,
    );
  }

  Future<SubscriptionSummary> getSubscriptionSummary() {
    return _service.getSubscriptionSummary();
  }

  Future<void> saveSubscription(SubscriptionWriteRequest request) {
    return _service.saveSubscription(request);
  }
}
