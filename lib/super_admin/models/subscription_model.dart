import 'package:cloud_firestore/cloud_firestore.dart';

class SubscriptionModel {
  final String id;
  final String ownerUid;
  final String planId;
  final String planName;
  final String duration;
  final String renewalType;
  final double finalAmount;
  final Timestamp? startDate;
  final Timestamp? endDate;
  final Timestamp? graceEndDate;
  final String status;
  final String paymentStatus;

  const SubscriptionModel({
    required this.id,
    required this.ownerUid,
    required this.planId,
    required this.planName,
    required this.duration,
    required this.renewalType,
    required this.finalAmount,
    required this.startDate,
    required this.endDate,
    required this.graceEndDate,
    required this.status,
    required this.paymentStatus,
  });

  factory SubscriptionModel.fromMap(String id, Map<String, dynamic> map) {
    return SubscriptionModel(
      id: id,
      ownerUid: _text(map['ownerUid']),
      planId: _text(map['planId']),
      planName: _text(map['planName']),
      duration: _text(map['duration']),
      renewalType: _text(map['renewalType']),
      finalAmount: _toDouble(map['finalAmount']),
      startDate: map['startDate'] is Timestamp ? map['startDate'] as Timestamp : null,
      endDate: map['endDate'] is Timestamp ? map['endDate'] as Timestamp : null,
      graceEndDate: map['graceEndDate'] is Timestamp ? map['graceEndDate'] as Timestamp : null,
      status: _text(map['status']),
      paymentStatus: _text(map['paymentStatus']),
    );
  }
}

String _text(dynamic value) => value?.toString().trim() ?? '';

double _toDouble(dynamic value) {
  if (value is double) return value;
  if (value is num) return value.toDouble();
  return double.tryParse(value?.toString() ?? '') ?? 0;
}
