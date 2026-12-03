import 'package:cloud_firestore/cloud_firestore.dart';

import '../../../../services/subscription_entitlement_snapshot.dart';

class OwnerSubscriptionModel {
  final String id;
  final String ownerUid;
  final String planId;
  final String planName;
  final String previousPlanId;
  final int studentLimit;
  final int deviceLimit;
  final String duration;
  final String renewalType;
  final double amount;
  final double discount;
  final double finalAmount;
  final DateTime? startDate;
  final DateTime? endDate;
  final DateTime? graceEndDate;
  final bool autoRenew;
  final String status;
  final String paymentStatus;
  final String createdBy;
  final DateTime? updatedAt;
  final SubscriptionEntitlementSnapshot? entitlementSnapshot;

  const OwnerSubscriptionModel({
    required this.id,
    required this.ownerUid,
    required this.planId,
    required this.planName,
    required this.previousPlanId,
    required this.studentLimit,
    required this.deviceLimit,
    required this.duration,
    required this.renewalType,
    required this.amount,
    required this.discount,
    required this.finalAmount,
    required this.startDate,
    required this.endDate,
    required this.graceEndDate,
    required this.autoRenew,
    required this.status,
    required this.paymentStatus,
    required this.createdBy,
    required this.updatedAt,
    this.entitlementSnapshot,
  });

  factory OwnerSubscriptionModel.fromMap(String id, Map<String, dynamic> map) {
    return OwnerSubscriptionModel(
      id: id,
      ownerUid: _text(map['ownerUid']),
      planId: _text(map['planId']),
      planName: _text(map['planName']),
      previousPlanId: _text(map['previousPlanId']),
      studentLimit: _toInt(map['studentLimit']),
      deviceLimit: _toInt(map['deviceLimit']),
      duration: _text(map['duration'], fallback: 'monthly'),
      renewalType: _text(map['renewalType'], fallback: 'new'),
      amount: _toDouble(map['amount']),
      discount: _toDouble(map['discount']),
      finalAmount: _toDouble(map['finalAmount']),
      startDate: _toDate(map['startDate']),
      endDate: _toDate(map['endDate']),
      graceEndDate: _toDate(map['graceEndDate']),
      autoRenew: map['autoRenew'] == true,
      status: _text(map['status'], fallback: 'trial'),
      paymentStatus: _text(map['paymentStatus'], fallback: 'pending'),
      createdBy: _text(map['createdBy'], fallback: 'super_admin'),
      updatedAt: _toDate(map['updatedAt']),
      entitlementSnapshot: _snapshotFromMap(map),
    );
  }
}

class SubscriptionWriteRequest {
  final String subscriptionId;
  final String ownerUid;
  final String planId;
  final String planName;
  final int studentLimit;
  final int deviceLimit;
  final String duration;
  final String renewalType;
  final double amount;
  final double discount;
  final DateTime startDate;
  final DateTime endDate;
  final DateTime? graceEndDate;
  final String status;
  final String paymentStatus;

  const SubscriptionWriteRequest({
    required this.subscriptionId,
    required this.ownerUid,
    required this.planId,
    required this.planName,
    required this.studentLimit,
    required this.deviceLimit,
    required this.duration,
    required this.renewalType,
    required this.amount,
    required this.discount,
    required this.startDate,
    required this.endDate,
    required this.graceEndDate,
    required this.status,
    required this.paymentStatus,
  });

  double get finalAmount => (amount - discount).clamp(0, double.infinity);
}

class SubscriptionPage {
  final List<OwnerSubscriptionModel> subscriptions;
  final DocumentSnapshot<Map<String, dynamic>>? lastDocument;
  final bool hasMore;

  const SubscriptionPage({
    required this.subscriptions,
    required this.lastDocument,
    required this.hasMore,
  });
}

class SubscriptionSummary {
  final int total;
  final int trial;
  final int active;
  final int expired;
  final int blocked;

  const SubscriptionSummary({
    required this.total,
    required this.trial,
    required this.active,
    required this.expired,
    required this.blocked,
  });
}

String _text(dynamic value, {String fallback = ''}) {
  final text = value?.toString().trim() ?? '';
  return text.isEmpty ? fallback : text;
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

SubscriptionEntitlementSnapshot? _snapshotFromMap(Map<String, dynamic> map) {
  if (map.isEmpty) return null;
  return SubscriptionEntitlementSnapshot.fromSubscriptionMap(map);
}
