import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../../services/trusted_time_service.dart';
import 'user_subscription_models.dart';

class SubscriptionRequestInProgressException implements Exception {
  const SubscriptionRequestInProgressException();

  String get message =>
      'Your subscription request is already under process. Please wait for Super Admin approval.';

  @override
  String toString() => message;
}

class UserSubscriptionService {
  UserSubscriptionService._();

  static final UserSubscriptionService instance = UserSubscriptionService._();

  final FirebaseAuth _auth = FirebaseAuth.instance;
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  Stream<List<UserPlanModel>> watchPlans() {
    return _firestore
        .collection('plans')
        .where('isActive', isEqualTo: true)
        .snapshots()
        .map((snapshot) {
      final plans = snapshot.docs
          .map((doc) => UserPlanModel.fromMap(doc.id, doc.data()))
          .where((plan) => plan.planType != 'trial' && !plan.isFirstFreePlan)
          .toList();
      plans.sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
      return plans;
    });
  }

  Stream<UserSubscriptionModel> watchCurrentSubscription() {
    final uid = _auth.currentUser?.uid;
    if (uid == null || uid.isEmpty) {
      return Stream.value(UserSubscriptionModel.empty());
    }

    return _firestore
        .collection('users')
        .doc(uid)
        .collection('subscription')
        .doc('current')
        .snapshots()
        .map((doc) {
      final data = doc.data();
      if (data == null || data.isEmpty) {
        return UserSubscriptionModel.empty();
      }
      return UserSubscriptionModel.fromMap(data);
    });
  }

  Future<void> requestSubscription({
    required UserPlanModel plan,
    required BillingCycle billingCycle,
    AppliedCouponModel? coupon,
  }) async {
    final user = _auth.currentUser;
    if (user == null) {
      throw Exception('Login required.');
    }
    final trustedNow = await TrustedTimeService.instance.requireFreshUtc();

    final existingRequests = await _firestore
        .collection('subscription_requests')
        .where('ownerUid', isEqualTo: user.uid)
        .limit(50)
        .get();

    final hasSamePendingRequest = existingRequests.docs.any((doc) {
      final data = doc.data();
      final status = (data['status'] ?? '').toString();
      final isOpen = status == 'pending' || status == 'needs_review';
      return isOpen &&
          (data['planId'] ?? '').toString() == plan.id &&
          (data['billingCycle'] ?? '').toString() == billingCycle.name;
    });

    if (hasSamePendingRequest) {
      throw const SubscriptionRequestInProgressException();
    }

    final userRef = _firestore.collection('users').doc(user.uid);
    final userDoc = await userRef.get();
    final userData = userDoc.data() ?? {};
    final currentSubscriptionDoc =
        await userRef.collection('subscription').doc('current').get();
    final currentSubscription = currentSubscriptionDoc.data() ?? {};
    final libraryDoc =
        await userRef.collection('libraries').doc('default_library').get();
    final libraryData = libraryDoc.data() ?? {};
    final originalAmount = plan.priceFor(billingCycle);
    final finalAmount = coupon?.finalAmount ?? originalAmount;
    final hasPreviousPlan =
        (currentSubscription['planId'] ?? '').toString().trim().isNotEmpty;
    final requestType = hasPreviousPlan ? 'renewal' : 'new';

    await _firestore.collection('subscription_requests').add({
      'status': 'pending',
      'priority': finalAmount > 0 ? 'high' : 'normal',
      'requestType': requestType,
      'ownerUid': user.uid,
      'userId': user.uid,
      'libraryId': 'default_library',
      'ownerEmail': user.email ?? userData['email'] ?? '',
      'ownerName': userData['ownerName'] ??
          userData['libraryOwnerName'] ??
          libraryData['libraryOwnerName'] ??
          '',
      'ownerPhone': userData['phone'] ??
          userData['mobile'] ??
          libraryData['phone'] ??
          '',
      'ownerAddress': userData['address'] ?? libraryData['address'] ?? '',
      'libraryName':
          userData['libraryName'] ?? libraryData['libraryName'] ?? '',
      'libraryLogoUrl': libraryData['logoUrl'] ?? userData['logoUrl'] ?? '',
      'planId': plan.id,
      'planName': plan.name,
      'billingCycle': billingCycle.name,
      'durationMonths': billingCycle.months,
      'clientOriginalAmount': originalAmount,
      'clientDiscountAmount': coupon?.discountAmount ?? 0,
      'clientFinalAmount': finalAmount,
      if (coupon != null) ...coupon.toRequestMap(),
      'paymentMethod': '',
      'transactionId': '',
      'paymentScreenshotUrl': '',
      'clientPaidAmount': finalAmount,
      'paymentNotes': '',
      'hasPreviousPlan': hasPreviousPlan,
      'currentPlanId': currentSubscription['planId'] ?? '',
      'currentPlanName': currentSubscription['planName'] ?? '',
      'currentPlanExpiry': currentSubscription['endDate'],
      'ownerCreatedAt': userData['createdAt'],
      'lastLoginAt': userData['lastLoginAt'],
      'students': 0,
      'rooms': 0,
      'seats': 0,
      'occupiedSeats': 0,
      'shifts': 0,
      'timeline': [
        {
          'type': 'created',
          'title': 'Request submitted',
          'message': 'Owner requested ${plan.name} (${billingCycle.label}).',
          'createdAt': Timestamp.fromDate(trustedNow),
        }
      ],
      'currency': 'INR',
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  Future<AppliedCouponModel> validateCoupon({
    required String code,
    required UserPlanModel plan,
    required BillingCycle billingCycle,
  }) async {
    final user = _auth.currentUser;
    if (user == null) {
      throw Exception('Login required.');
    }

    final cleanCode = code.trim().toUpperCase();
    if (cleanCode.isEmpty) {
      throw Exception('Please enter a coupon code.');
    }

    final trustedNow = await TrustedTimeService.instance.requireFreshUtc();
    final doc = await _firestore.collection('coupons').doc(cleanCode).get();
    if (!doc.exists) {
      throw Exception('Coupon not found.');
    }

    final data = doc.data() ?? {};
    if (data['isActive'] != true) {
      throw Exception('This coupon is not active.');
    }

    final targetOwnerUid = (data['targetOwnerUid'] ?? '').toString().trim();
    final scope = (data['scope'] ?? '').toString().trim();
    final isGlobal = data['isGlobal'] == true ||
        scope == 'global' ||
        targetOwnerUid.isEmpty;

    if (!isGlobal && targetOwnerUid != user.uid) {
      throw Exception('This coupon is not valid for this account.');
    }

    final expiresAt = _toDate(data['expiresAt']);
    if (expiresAt != null && !trustedNow.isBefore(expiresAt.toUtc())) {
      throw Exception('This coupon has expired.');
    }

    final couponPlanId = (data['planId'] ?? '').toString().trim();
    if (couponPlanId.isNotEmpty && couponPlanId != plan.id) {
      throw Exception('This coupon is not valid for the selected plan.');
    }

    final maxRedemptions = _toInt(data['maxRedemptions']);
    final usedCount = _toInt(data['usedCount']);
    if (maxRedemptions > 0 && usedCount >= maxRedemptions) {
      throw Exception('This coupon has already been used.');
    }

    final originalAmount = plan.priceFor(billingCycle);
    if (originalAmount <= 0) {
      throw Exception('Coupons cannot be applied to a free plan.');
    }

    final discountType = (data['discountType'] ?? 'percent').toString();
    final discountValue = _toDouble(data['discountValue']);
    if (discountValue <= 0) {
      throw Exception('Coupon discount is invalid.');
    }

    final rawDiscount = discountType == 'flat'
        ? discountValue
        : originalAmount * (discountValue.clamp(0, 100) / 100);
    final discountAmount = rawDiscount.clamp(0, originalAmount).toDouble();
    final finalAmount = (originalAmount - discountAmount).clamp(0, double.infinity).toDouble();

    return AppliedCouponModel(
      id: doc.id,
      code: (data['code'] ?? doc.id).toString(),
      discountType: discountType,
      discountValue: discountValue,
      originalAmount: originalAmount,
      discountAmount: discountAmount,
      finalAmount: finalAmount,
      planId: couponPlanId,
    );
  }

  int _toInt(dynamic value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '') ?? 0;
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
}
