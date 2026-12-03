import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../../../core/constants/admin_firestore_paths.dart';
import '../models/subscription_request_model.dart';
import '../../../../services/subscription_entitlement_snapshot.dart';
import '../../../../services/trusted_time_service.dart';

class SubscriptionRequestsRepository {
  SubscriptionRequestsRepository({
    FirebaseFirestore? firestore,
    FirebaseAuth? auth,
  })  : _firestore = firestore ?? FirebaseFirestore.instance,
        _auth = auth ?? FirebaseAuth.instance;

  final FirebaseFirestore _firestore;
  final FirebaseAuth _auth;

  Stream<List<SubscriptionRequestModel>> watchRequests({
    String? status,
    int limit = 50,
  }) {
    Query<Map<String, dynamic>> query =
        _firestore.collection(AdminFirestorePaths.subscriptionRequests);

    if (status != null && status.trim().isNotEmpty) {
      query = query.where('status', isEqualTo: status);
    }

    return query
        .orderBy('createdAt', descending: true)
        .limit(limit)
        .snapshots()
        .map(
          (snapshot) => snapshot.docs
              .map(
                  (doc) => SubscriptionRequestModel.fromMap(doc.id, doc.data()))
              .toList(growable: false),
        );
  }

  Future<void> approveRequest({
    required SubscriptionRequestModel request,
    required SubscriptionApprovalInput input,
  }) async {
    if (!request.isPending) {
      throw Exception('This request is no longer pending.');
    }

    if (request.transactionId.trim().isNotEmpty) {
      final duplicate = await _firestore
          .collection(AdminFirestorePaths.subscriptionRequests)
          .where('transactionId', isEqualTo: request.transactionId.trim())
          .where('status', isEqualTo: 'approved')
          .limit(1)
          .get();
      if (duplicate.docs.any((doc) => doc.id != request.id)) {
        throw Exception('This transaction ID has already been approved.');
      }
    }

    final adminUid = _auth.currentUser?.uid ?? '';
    final requestRef = _firestore
        .collection(AdminFirestorePaths.subscriptionRequests)
        .doc(request.id);
    final planRef =
        _firestore.collection(AdminFirestorePaths.plans).doc(request.planId);
    final subscriptionRef =
        _firestore.collection(AdminFirestorePaths.subscriptions).doc();
    final userRef =
        _firestore.collection(AdminFirestorePaths.users).doc(request.ownerUid);
    final userSubscriptionRef =
        userRef.collection('subscription').doc('current');
    final historyRef = _firestore.collection('subscription_history').doc();
    final paymentRef =
        _firestore.collection(AdminFirestorePaths.payments).doc();
    final notificationRef =
        _firestore.collection(AdminFirestorePaths.notifications).doc();
    final logRef = _firestore.collection(AdminFirestorePaths.adminLogs).doc();
    final couponRef = request.couponId.trim().isEmpty
        ? null
        : _firestore.collection('coupons').doc(request.couponId.trim());

    final trustedNow = await TrustedTimeService.instance.requireFreshUtc();
    final durationDays =
        (request.durationMonths <= 0 ? 1 : request.durationMonths) * 30;
    final approvedStartDate = trustedNow;
    final approvedEndDate =
        trustedNow.add(Duration(days: durationDays + input.bonusDays));

    await _firestore.runTransaction((transaction) async {
      final latestRequest = await transaction.get(requestRef);
      final latestStatus =
          (latestRequest.data()?['status'] ?? 'pending').toString();
      if (latestStatus == 'approved') {
        throw Exception('This request has already been approved.');
      }
      if (latestStatus == 'rejected') {
        throw Exception('A rejected request cannot be approved.');
      }

      final planSnapshot = await transaction.get(planRef);
      if (!planSnapshot.exists) {
        throw Exception('Selected plan no longer exists.');
      }
      final planData = planSnapshot.data() ?? {};
      if (planData['isActive'] == false) {
        throw Exception('Selected plan is not active.');
      }
      final studentLimit = _toInt(planData['studentLimit']);
      final deviceLimit = _toInt(planData['deviceLimit']);
      final features = Map<String, dynamic>.from(planData['features'] ?? {});
      final entitlementSnapshot =
          SubscriptionEntitlementSnapshotMapper.forWrite(
        planId: request.planId,
        planData: planData,
        status: 'active',
        billingCycle: request.billingCycle,
        startDate: approvedStartDate,
        endDate: approvedEndDate,
      );
      final originalAmount = _priceForCycle(planData, request.billingCycle);
      if (originalAmount < 0) {
        throw Exception('Plan price is invalid.');
      }
      if (input.discount < 0 || input.discount > originalAmount) {
        throw Exception('Approval discount is invalid.');
      }
      final finalAmount = (originalAmount - input.discount)
          .clamp(0, double.infinity)
          .toDouble();
      if (finalAmount > 0 &&
          (request.transactionId.trim().isEmpty ||
              request.paymentMethod.trim().isEmpty)) {
        throw Exception(
          'Payment method and transaction ID are required before approval.',
        );
      }

      if (couponRef != null) {
        final couponSnapshot = await transaction.get(couponRef);
        if (!couponSnapshot.exists) {
          throw Exception('Coupon used in this request was not found.');
        }

        final couponData = couponSnapshot.data() ?? {};
        final targetOwnerUid =
            (couponData['targetOwnerUid'] ?? '').toString().trim();
        final scope = (couponData['scope'] ?? '').toString().trim();
        final isGlobal = couponData['isGlobal'] == true || scope == 'global';
        final couponPlanId = (couponData['planId'] ?? '').toString().trim();
        final expiresAt = _toDate(couponData['expiresAt']);
        final maxRedemptions = _toInt(couponData['maxRedemptions']);
        final usedCount = _toInt(couponData['usedCount']);

        if (couponData['isActive'] != true) {
          throw Exception('Coupon is not active.');
        }
        if (!isGlobal && targetOwnerUid != request.ownerUid) {
          throw Exception('Coupon is not valid for this owner.');
        }
        if (couponPlanId.isNotEmpty && couponPlanId != request.planId) {
          throw Exception('Coupon is not valid for this plan.');
        }
        if (expiresAt != null && !trustedNow.isBefore(expiresAt.toUtc())) {
          throw Exception('Coupon has expired.');
        }
        if (maxRedemptions > 0 && usedCount >= maxRedemptions) {
          throw Exception('Coupon redemption limit has been reached.');
        }
      }

      final subscriptionData = {
        'ownerUid': request.ownerUid,
        'libraryId': request.libraryId,
        'libraryName': request.libraryName,
        'planId': request.planId,
        'planName': request.planName,
        'studentLimit': studentLimit,
        'deviceLimit': deviceLimit,
        'features': features,
        'duration': request.billingCycle,
        'durationMonths': request.durationMonths,
        'renewalType': request.requestType,
        'amount': originalAmount,
        'discount': input.discount,
        'couponId': request.couponId,
        'couponCode': request.couponCode,
        'finalAmount': finalAmount,
        'paymentMethod': request.paymentMethod,
        'transactionId': request.transactionId,
        'startDate': Timestamp.fromDate(approvedStartDate),
        'endDate': Timestamp.fromDate(approvedEndDate),
        'bonusDays': input.bonusDays,
        'autoRenew': false,
        'status': 'active',
        'paymentStatus': finalAmount <= 0 ? 'free' : 'paid',
        'requestId': request.id,
        'createdBy': 'super_admin',
        'approvedBy': adminUid,
        'entitlementSnapshot': entitlementSnapshot,
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      };

      transaction.set(subscriptionRef, subscriptionData);

      transaction.set(
        userSubscriptionRef,
        {
          'subscriptionId': subscriptionRef.id,
          'planId': request.planId,
          'planName': request.planName,
          'status': 'active',
          'planType': 'paid',
          'billingCycle': request.billingCycle,
          'studentLimit': studentLimit,
          'deviceLimit': deviceLimit,
          'features': features,
          'entitlementSnapshot': entitlementSnapshot,
          'startDate': Timestamp.fromDate(approvedStartDate),
          'endDate': Timestamp.fromDate(approvedEndDate),
          'approvedRequestId': request.id,
          'assignedBy': 'super_admin',
          'updatedAt': FieldValue.serverTimestamp(),
        },
        SetOptions(merge: true),
      );

      transaction.set(
        historyRef,
        {
          ...subscriptionData,
          'subscriptionId': subscriptionRef.id,
          'historyType': 'approved_request',
        },
      );

      if (finalAmount > 0 || request.transactionId.trim().isNotEmpty) {
        transaction.set(paymentRef, {
          'invoiceNo': 'REQ-${request.id}',
          'ownerUid': request.ownerUid,
          'subscriptionId': subscriptionRef.id,
          'requestId': request.id,
          'planId': request.planId,
          'amount': originalAmount,
          'discount': input.discount,
          'finalAmount': finalAmount,
          'method': request.paymentMethod,
          'transactionId': request.transactionId,
          'receiptUrl': request.paymentScreenshotUrl,
          'status': 'paid',
          'paidAt': request.paymentDate == null
              ? FieldValue.serverTimestamp()
              : Timestamp.fromDate(request.paymentDate!),
          'addedBy': adminUid,
          'createdAt': FieldValue.serverTimestamp(),
          'updatedAt': FieldValue.serverTimestamp(),
        });
      }

      transaction.update(requestRef, {
        'status': 'approved',
        'approvedAt': FieldValue.serverTimestamp(),
        'approvedBy': adminUid,
        'subscriptionId': subscriptionRef.id,
        'adminNote': input.note,
        'finalApprovedAmount': finalAmount,
        'timeline': FieldValue.arrayUnion([
          {
            'type': 'approved',
            'title': 'Approved by Admin',
            'message': input.note,
            'adminUid': adminUid,
            'createdAt': Timestamp.fromDate(trustedNow),
          }
        ]),
        'updatedAt': FieldValue.serverTimestamp(),
      });

      if (couponRef != null) {
        transaction.set(
          couponRef,
          {
            'usedCount': FieldValue.increment(1),
            'lastUsedAt': FieldValue.serverTimestamp(),
            'lastUsedBy': request.ownerUid,
          },
          SetOptions(merge: true),
        );
      }

      if (input.notifyUser) {
        transaction.set(notificationRef, {
          'ownerUid': request.ownerUid,
          'type': 'subscription_approved',
          'title': 'Subscription approved',
          'message': '${request.planName} plan has been activated.',
          'read': false,
          'channels': {
            'push': input.sendPush,
            'email': input.sendEmail,
            'whatsapp': input.sendWhatsapp,
          },
          'createdAt': FieldValue.serverTimestamp(),
        });
      }

      transaction.set(logRef, {
        'adminUid': adminUid,
        'action': 'approve_subscription_request',
        'targetType': 'subscription_request',
        'targetId': request.id,
        'ownerUid': request.ownerUid,
        'newValue': {
          'subscriptionId': subscriptionRef.id,
          'planId': request.planId,
          'finalAmount': finalAmount,
        },
        'createdAt': FieldValue.serverTimestamp(),
      });
    });
  }

  Future<void> rejectRequest({
    required SubscriptionRequestModel request,
    required SubscriptionRejectInput input,
  }) async {
    await _setReviewStatus(
      request: request,
      status: 'rejected',
      action: 'reject_subscription_request',
      note: input.reason,
      message: input.message,
      notifyUser: input.notifyUser,
      channels: {
        'email': input.sendEmail,
        'whatsapp': input.sendWhatsapp,
      },
    );
  }

  Future<void> markNeedsReview({
    required SubscriptionRequestModel request,
    required String note,
  }) async {
    await _setReviewStatus(
      request: request,
      status: 'needs_review',
      action: 'mark_subscription_request_needs_review',
      note: note,
      message: note,
      notifyUser: false,
      channels: const {},
    );
  }

  Future<void> _setReviewStatus({
    required SubscriptionRequestModel request,
    required String status,
    required String action,
    required String note,
    required String message,
    required bool notifyUser,
    required Map<String, bool> channels,
  }) async {
    final adminUid = _auth.currentUser?.uid ?? '';
    final trustedNow = await TrustedTimeService.instance.requireFreshUtc();
    final requestRef = _firestore
        .collection(AdminFirestorePaths.subscriptionRequests)
        .doc(request.id);
    final logRef = _firestore.collection(AdminFirestorePaths.adminLogs).doc();

    await _firestore.runTransaction((transaction) async {
      final latestRequest = await transaction.get(requestRef);
      final latestStatus =
          (latestRequest.data()?['status'] ?? 'pending').toString();

      if (latestStatus == 'approved') {
        throw Exception('An approved request cannot be changed.');
      }
      if (latestStatus == 'rejected') {
        throw Exception('This request has already been rejected.');
      }

      transaction.update(requestRef, {
        'status': status,
        'adminNote': note,
        'reviewedBy': adminUid,
        'reviewedAt': FieldValue.serverTimestamp(),
        'timeline': FieldValue.arrayUnion([
          {
            'type': status,
            'title':
                status == 'rejected' ? 'Rejected by Admin' : 'Needs Review',
            'message': message,
            'adminUid': adminUid,
            'createdAt': Timestamp.fromDate(trustedNow),
          }
        ]),
        'updatedAt': FieldValue.serverTimestamp(),
      });

      if (notifyUser) {
        final notificationRef =
            _firestore.collection(AdminFirestorePaths.notifications).doc();
        transaction.set(notificationRef, {
          'ownerUid': request.ownerUid,
          'type': 'subscription_$status',
          'title': status == 'rejected'
              ? 'Subscription request rejected'
              : 'Subscription request needs review',
          'message': message,
          'read': false,
          'channels': channels,
          'createdAt': FieldValue.serverTimestamp(),
        });
      }

      transaction.set(logRef, {
        'adminUid': adminUid,
        'action': action,
        'targetType': 'subscription_request',
        'targetId': request.id,
        'ownerUid': request.ownerUid,
        'newValue': {'status': status, 'note': note},
        'createdAt': FieldValue.serverTimestamp(),
      });
    });
  }
}

int _toInt(dynamic value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '') ?? 0;
}

double _priceForCycle(Map<String, dynamic> planData, String billingCycle) {
  final prices = Map<String, dynamic>.from(planData['prices'] ?? {});
  final monthly = _toDouble(prices['monthly'] ?? planData['monthlyPrice']);
  final sixMonth = _toDouble(prices['sixMonth'] ?? planData['sixMonthPrice']);
  final yearly = _toDouble(prices['yearly'] ?? planData['yearlyPrice']);

  if (billingCycle == 'yearly') {
    return yearly > 0 ? yearly : monthly * 12;
  }
  if (billingCycle == 'sixMonths') {
    return sixMonth > 0 ? sixMonth : monthly * 6;
  }
  return monthly;
}

double _toDouble(dynamic value) {
  if (value is double) return value;
  if (value is num) return value.toDouble();
  return double.tryParse(value?.toString() ?? '') ?? 0;
}

DateTime? _toDate(dynamic value) {
  if (value is Timestamp) return value.toDate();
  if (value is DateTime) return value;
  return DateTime.tryParse(value?.toString() ?? '');
}
