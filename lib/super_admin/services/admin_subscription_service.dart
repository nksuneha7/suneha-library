import 'package:cloud_firestore/cloud_firestore.dart';

import '../../services/subscription_entitlement_snapshot.dart';
import '../models/subscription_model.dart';
import 'admin_log_service.dart';

class AdminSubscriptionService {
  AdminSubscriptionService._();

  static final AdminSubscriptionService instance = AdminSubscriptionService._();

  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  Stream<List<SubscriptionModel>> subscriptionsStream({String? status}) {
    Query<Map<String, dynamic>> query = _firestore.collection('subscriptions');
    if (status != null) query = query.where('status', isEqualTo: status);
    return query
        .orderBy('updatedAt', descending: true)
        .limit(50)
        .snapshots()
        .map(
          (snapshot) => snapshot.docs
              .map((doc) => SubscriptionModel.fromMap(doc.id, doc.data()))
              .toList(),
        );
  }

  Future<void> upsertSubscription({
    required String subscriptionId,
    required Map<String, dynamic> data,
  }) async {
    final ownerUid = data['ownerUid']?.toString() ?? '';
    final planId = data['planId']?.toString() ?? '';
    final startDate = _toDate(data['startDate']);
    final endDate = _toDate(data['endDate']);
    Map<String, dynamic>? entitlementSnapshot;
    if (planId.isNotEmpty && startDate != null && endDate != null) {
      final planDoc = await _firestore.collection('plans').doc(planId).get();
      final planData = planDoc.data() ??
          {
            'name': data['planName'],
            'studentLimit': data['studentLimit'],
            'deviceLimit': data['deviceLimit'],
            'features': data['features'],
          };
      entitlementSnapshot = SubscriptionEntitlementSnapshotMapper.forWrite(
        planId: planId,
        planData: planData,
        status: data['status']?.toString() ?? 'active',
        billingCycle: data['billingCycle']?.toString() ??
            data['duration']?.toString() ??
            '',
        startDate: startDate,
        endDate: endDate,
      );
    }
    final batch = _firestore.batch();
    final subscriptionRef =
        _firestore.collection('subscriptions').doc(subscriptionId);

    batch.set(
      subscriptionRef,
      {
        ...data,
        if (entitlementSnapshot != null)
          'entitlementSnapshot': entitlementSnapshot,
        'updatedAt': FieldValue.serverTimestamp(),
      },
      SetOptions(merge: true),
    );

    if (ownerUid.isNotEmpty) {
      if (entitlementSnapshot != null) {
        batch.set(
          _firestore
              .collection('users')
              .doc(ownerUid)
              .collection('subscription')
              .doc('current'),
          {
            'subscriptionId': subscriptionId,
            'planId': data['planId'],
            'planName': data['planName'],
            'status': data['status'],
            'billingCycle': data['billingCycle'] ?? data['duration'],
            'studentLimit': data['studentLimit'],
            'deviceLimit': data['deviceLimit'],
            'startDate': data['startDate'],
            'endDate': data['endDate'],
            'assignedBy': 'super_admin',
            'entitlementSnapshot': entitlementSnapshot,
            'updatedAt': FieldValue.serverTimestamp(),
          },
          SetOptions(merge: true),
        );
      }
      batch.set(
        _firestore
            .collection('users')
            .doc(ownerUid)
            .collection('subscription_summary')
            .doc('current'),
        {
          'currentSubscriptionId': subscriptionId,
          'currentPlanId': data['planId'],
          'planName': data['planName'],
          'studentLimit': data['studentLimit'],
          'deviceLimit': data['deviceLimit'],
          'status': data['status'],
          'startDate': data['startDate'],
          'endDate': data['endDate'],
          'graceEndDate': data['graceEndDate'],
          'updatedAt': FieldValue.serverTimestamp(),
        },
        SetOptions(merge: true),
      );
    }

    await batch.commit();
    await AdminLogService.instance.log(
      action: 'upsert_subscription',
      targetType: 'subscription',
      targetId: subscriptionId,
      newValue: data,
    );
  }
}

DateTime? _toDate(dynamic value) {
  if (value is Timestamp) return value.toDate();
  if (value is DateTime) return value;
  return DateTime.tryParse(value?.toString() ?? '');
}
