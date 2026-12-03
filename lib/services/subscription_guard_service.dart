import 'package:cloud_firestore/cloud_firestore.dart';

import 'subscription_entitlement_snapshot.dart';
import 'trusted_time_service.dart';

class SubscriptionGuardService {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  Future<void> checkAndCreateTrialIfNeeded(String uid) async {
    final subRef = _firestore
        .collection('users')
        .doc(uid)
        .collection('subscription')
        .doc('current');

    final subDoc = await subRef.get();

    if (subDoc.exists) {
      return;
    }

    final trialQuery = await _firestore
        .collection('subscription_plans')
        .where('isDefaultTrial', isEqualTo: true)
        .where('isActive', isEqualTo: true)
        .where('planType', isEqualTo: 'trial')
        .limit(1)
        .get();

    if (trialQuery.docs.isEmpty) {
      throw Exception('Default trial plan not found.');
    }

    final planDoc = trialQuery.docs.first;
    final plan = planDoc.data();

    final int trialDays = plan['trialDays'] ?? 4;
    final trustedNow = await TrustedTimeService.instance.requireFreshUtc();
    final expiryDate = trustedNow.add(Duration(days: trialDays));
    final entitlementSnapshot = SubscriptionEntitlementSnapshotMapper.forWrite(
      planId: planDoc.id,
      planData: {
        ...plan,
        'name': plan['name'] ?? plan['planName'] ?? 'Free Trial',
      },
      status: 'trial',
      billingCycle: 'free',
      startDate: trustedNow,
      endDate: expiryDate,
    );

    await subRef.set({
      'planId': planDoc.id,
      'planName': plan['planName'] ?? 'Free Trial',
      'planType': 'trial',
      'status': 'trial',
      'paymentStatus': 'free',
      'trialDays': trialDays,
      'studentLimit': plan['studentLimit'] ?? 0,
      'deviceLimit': plan['deviceLimit'] ?? 1,
      'features': plan['features'] ?? {},
      'entitlementSnapshot': entitlementSnapshot,
      'startDate': FieldValue.serverTimestamp(),
      'expiryDate': Timestamp.fromDate(expiryDate),
      'isTrialUsed': true,
      'canRead': true,
      'canWrite': true,
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  Future<Map<String, dynamic>?> getCurrentSubscription(String uid) async {
    final doc = await _firestore
        .collection('users')
        .doc(uid)
        .collection('subscription')
        .doc('current')
        .get();

    return doc.data();
  }

  bool canWrite(Map<String, dynamic>? subscription) {
    if (subscription == null) return false;

    final expiry = subscription['expiryDate'];
    if (expiry is! Timestamp) return false;

    final trustedNow = TrustedTimeService.instance.nowUtc;
    if (trustedNow == null) return false;
    final isExpired = !trustedNow.isBefore(expiry.toDate().toUtc());

    if (isExpired) return false;

    return subscription['canWrite'] == true;
  }

  bool canRead(Map<String, dynamic>? subscription) {
    if (subscription == null) return true;
    return subscription['canRead'] == true;
  }
}
