import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../../../core/constants/admin_firestore_paths.dart';
import '../models/owner_subscription_model.dart';
import '../../../../services/subscription_entitlement_snapshot.dart';
import '../../../../services/trusted_time_service.dart';

class SubscriptionsRepository {
  SubscriptionsRepository({
    FirebaseFirestore? firestore,
    FirebaseAuth? auth,
  })  : _firestore = firestore ?? FirebaseFirestore.instance,
        _auth = auth ?? FirebaseAuth.instance;

  final FirebaseFirestore _firestore;
  final FirebaseAuth _auth;

  Stream<List<OwnerSubscriptionModel>> watchSubscriptions({
    String? status,
    int limit = 50,
  }) {
    Query<Map<String, dynamic>> query =
        _firestore.collection(AdminFirestorePaths.subscriptions);

    if (status != null && status.trim().isNotEmpty) {
      query = query.where('status', isEqualTo: status);
    }

    return query
        .orderBy('updatedAt', descending: true)
        .limit(limit)
        .snapshots()
        .map(
          (snapshot) => snapshot.docs
              .map((doc) => OwnerSubscriptionModel.fromMap(doc.id, doc.data()))
              .toList(growable: false),
        );
  }

  Future<SubscriptionPage> getSubscriptionsPage({
    String? status,
    int limit = 25,
    DocumentSnapshot<Map<String, dynamic>>? startAfter,
  }) async {
    Query<Map<String, dynamic>> query =
        _firestore.collection(AdminFirestorePaths.subscriptions);

    if (status != null && status.trim().isNotEmpty) {
      query = query.where('status', isEqualTo: status);
    }

    query = query.orderBy('updatedAt', descending: true).limit(limit);

    if (startAfter != null) {
      query = query.startAfterDocument(startAfter);
    }

    final snapshot = await query.get();
    final subscriptions = snapshot.docs
        .map((doc) => OwnerSubscriptionModel.fromMap(doc.id, doc.data()))
        .toList(growable: false);

    return SubscriptionPage(
      subscriptions: subscriptions,
      lastDocument: snapshot.docs.isEmpty ? startAfter : snapshot.docs.last,
      hasMore: snapshot.docs.length == limit,
    );
  }

  Future<SubscriptionSummary> getSubscriptionSummary() async {
    final collection = _firestore.collection(AdminFirestorePaths.subscriptions);
    final totalSnapshot = await collection.count().get();
    final trialSnapshot =
        await collection.where('status', isEqualTo: 'trial').count().get();
    final activeSnapshot =
        await collection.where('status', isEqualTo: 'active').count().get();
    final expiredSnapshot =
        await collection.where('status', isEqualTo: 'expired').count().get();
    final blockedSnapshot =
        await collection.where('status', isEqualTo: 'blocked').count().get();

    return SubscriptionSummary(
      total: totalSnapshot.count ?? 0,
      trial: trialSnapshot.count ?? 0,
      active: activeSnapshot.count ?? 0,
      expired: expiredSnapshot.count ?? 0,
      blocked: blockedSnapshot.count ?? 0,
    );
  }

  Future<void> saveSubscription(SubscriptionWriteRequest request) async {
    final trustedNow = await TrustedTimeService.instance.requireFreshUtc();
    final requestedDuration = request.endDate.difference(request.startDate);
    if (requestedDuration <= Duration.zero) {
      throw Exception('Subscription duration must be greater than zero.');
    }
    final startDate = trustedNow;
    final endDate = trustedNow.add(requestedDuration);
    final graceDuration = request.graceEndDate?.difference(request.endDate);
    final graceEndDate =
        graceDuration == null ? null : endDate.add(graceDuration);
    final subscriptionId = request.subscriptionId.trim().isEmpty
        ? _firestore.collection(AdminFirestorePaths.subscriptions).doc().id
        : request.subscriptionId.trim();
    final adminUid = _auth.currentUser?.uid ?? '';
    final planSnapshot = await _firestore
        .collection(AdminFirestorePaths.plans)
        .doc(request.planId)
        .get();
    final planData = planSnapshot.data() ??
        {
          'name': request.planName,
          'studentLimit': request.studentLimit,
          'deviceLimit': request.deviceLimit,
        };
    final entitlementSnapshot = SubscriptionEntitlementSnapshotMapper.forWrite(
      planId: request.planId,
      planData: planData,
      status: request.status,
      billingCycle: request.duration,
      startDate: startDate,
      endDate: endDate,
    );
    final batch = _firestore.batch();

    final subscriptionRef = _firestore
        .collection(AdminFirestorePaths.subscriptions)
        .doc(subscriptionId);
    final ownerRef =
        _firestore.collection(AdminFirestorePaths.users).doc(request.ownerUid);
    final ownerCurrentSubscriptionRef =
        ownerRef.collection('subscription').doc('current');
    final summaryRef =
        ownerRef.collection('subscription_summary').doc('current');
    final limitsRef = ownerRef.collection('limits').doc('current');
    final logRef = _firestore.collection(AdminFirestorePaths.adminLogs).doc();

    final subscriptionData = {
      'ownerUid': request.ownerUid,
      'planId': request.planId,
      'planName': request.planName,
      'studentLimit': request.studentLimit,
      'deviceLimit': request.deviceLimit,
      'duration': request.duration,
      'renewalType': request.renewalType,
      'amount': request.amount,
      'discount': request.discount,
      'finalAmount': request.finalAmount,
      'startDate': Timestamp.fromDate(startDate),
      'endDate': Timestamp.fromDate(endDate),
      'graceEndDate': graceEndDate == null
          ? null
          : Timestamp.fromDate(graceEndDate),
      'autoRenew': false,
      'status': request.status,
      'paymentStatus': request.paymentStatus,
      'createdBy': 'super_admin',
      'entitlementSnapshot': entitlementSnapshot,
      'updatedAt': FieldValue.serverTimestamp(),
      if (request.subscriptionId.trim().isEmpty)
        'createdAt': FieldValue.serverTimestamp(),
    };

    batch.set(subscriptionRef, subscriptionData, SetOptions(merge: true));

    batch.set(
      ownerCurrentSubscriptionRef,
      {
        'subscriptionId': subscriptionId,
        'planId': request.planId,
        'planName': request.planName,
        'status': request.status,
        'billingCycle': request.duration,
        'studentLimit': request.studentLimit,
        'deviceLimit': request.deviceLimit,
        'startDate': Timestamp.fromDate(startDate),
        'endDate': Timestamp.fromDate(endDate),
        'assignedBy': 'super_admin',
        'entitlementSnapshot': entitlementSnapshot,
        'updatedAt': FieldValue.serverTimestamp(),
      },
      SetOptions(merge: true),
    );

    batch.set(
      summaryRef,
      {
        'currentSubscriptionId': subscriptionId,
        'currentPlanId': request.planId,
        'planName': request.planName,
        'studentLimit': request.studentLimit,
        'deviceLimit': request.deviceLimit,
        'status': request.status,
        'startDate': Timestamp.fromDate(startDate),
        'endDate': Timestamp.fromDate(endDate),
        'graceEndDate': graceEndDate == null
            ? null
            : Timestamp.fromDate(graceEndDate),
        'updatedAt': FieldValue.serverTimestamp(),
      },
      SetOptions(merge: true),
    );

    batch.set(
      limitsRef,
      {
        'maxStudents': request.studentLimit,
        'maxDevices': request.deviceLimit,
        'canUseWeb': true,
        'canExportPdf': true,
        'canUseWhatsappReminder': true,
        'canUseReports': true,
        'updatedAt': FieldValue.serverTimestamp(),
      },
      SetOptions(merge: true),
    );

    batch.set(logRef, {
      'adminUid': adminUid,
      'action': request.subscriptionId.trim().isEmpty
          ? 'assign_subscription'
          : 'update_subscription',
      'targetType': 'subscription',
      'targetId': subscriptionId,
      'oldValue': {},
      'newValue': subscriptionData,
      'createdAt': FieldValue.serverTimestamp(),
    });

    await batch.commit();
  }
}
