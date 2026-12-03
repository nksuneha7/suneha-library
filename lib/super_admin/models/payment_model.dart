import 'package:cloud_firestore/cloud_firestore.dart';

class PaymentModel {
  final String id;
  final String invoiceNo;
  final String ownerUid;
  final String subscriptionId;
  final String planId;
  final double finalAmount;
  final String method;
  final String transactionId;
  final String status;
  final Timestamp? paidAt;

  const PaymentModel({
    required this.id,
    required this.invoiceNo,
    required this.ownerUid,
    required this.subscriptionId,
    required this.planId,
    required this.finalAmount,
    required this.method,
    required this.transactionId,
    required this.status,
    required this.paidAt,
  });

  factory PaymentModel.fromMap(String id, Map<String, dynamic> map) {
    return PaymentModel(
      id: id,
      invoiceNo: _text(map['invoiceNo']),
      ownerUid: _text(map['ownerUid']),
      subscriptionId: _text(map['subscriptionId']),
      planId: _text(map['planId']),
      finalAmount: _toDouble(map['finalAmount']),
      method: _text(map['method']),
      transactionId: _text(map['transactionId']),
      status: _text(map['status']),
      paidAt: map['paidAt'] is Timestamp ? map['paidAt'] as Timestamp : null,
    );
  }
}

String _text(dynamic value) => value?.toString().trim() ?? '';

double _toDouble(dynamic value) {
  if (value is double) return value;
  if (value is num) return value.toDouble();
  return double.tryParse(value?.toString() ?? '') ?? 0;
}
