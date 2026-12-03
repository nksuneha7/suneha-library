import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/owner_subscription_model.dart';
import '../repositories/subscriptions_repository.dart';

class SubscriptionsService {
  SubscriptionsService({
    SubscriptionsRepository? repository,
  }) : _repository = repository ?? SubscriptionsRepository();

  final SubscriptionsRepository _repository;

  Stream<List<OwnerSubscriptionModel>> watchSubscriptions({String? status}) {
    return _repository.watchSubscriptions(status: status, limit: 50);
  }

  Future<SubscriptionPage> getSubscriptionsPage({
    String? status,
    int limit = 25,
    DocumentSnapshot<Map<String, dynamic>>? startAfter,
  }) {
    return _repository.getSubscriptionsPage(
      status: status,
      limit: limit,
      startAfter: startAfter,
    );
  }

  Future<SubscriptionSummary> getSubscriptionSummary() {
    return _repository.getSubscriptionSummary();
  }

  Future<void> saveSubscription(SubscriptionWriteRequest request) {
    _validate(request);
    return _repository.saveSubscription(request);
  }

  void _validate(SubscriptionWriteRequest request) {
    if (request.ownerUid.trim().isEmpty) {
      throw Exception('Owner UID required.');
    }
    if (request.planId.trim().isEmpty) {
      throw Exception('Plan required.');
    }
    if (request.studentLimit <= 0) {
      throw Exception('Student limit invalid.');
    }
    if (request.deviceLimit <= 0) {
      throw Exception('Device limit invalid.');
    }
    if (request.endDate.isBefore(request.startDate)) {
      throw Exception('End date cannot be before the start date.');
    }
  }
}
