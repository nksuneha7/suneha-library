import 'package:cloud_firestore/cloud_firestore.dart';

class AdminPaymentModel {
  final String id;
  final String invoiceNo;
  final String ownerUid;
  final String subscriptionId;
  final String planId;
  final double amount;
  final double discount;
  final double finalAmount;
  final String method;
  final String transactionId;
  final String receiptUrl;
  final String status;
  final DateTime? paidAt;
  final String addedBy;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  const AdminPaymentModel({
    required this.id,
    required this.invoiceNo,
    required this.ownerUid,
    required this.subscriptionId,
    required this.planId,
    required this.amount,
    required this.discount,
    required this.finalAmount,
    required this.method,
    required this.transactionId,
    required this.receiptUrl,
    required this.status,
    required this.paidAt,
    required this.addedBy,
    required this.createdAt,
    required this.updatedAt,
  });

  factory AdminPaymentModel.fromMap(String id, Map<String, dynamic> map) {
    final status = _requiredText(map['status'], field: 'status');
    final createdAt = _requiredDate(map['createdAt'], field: 'createdAt');
    final amount = _requiredAmount(
      map['amount'],
      fallback: map['paidAmount'],
      field: 'amount',
    );
    final finalAmount = _requiredAmount(
      map['finalAmount'],
      fallback: map['paidAmount'] ?? map['amount'],
      field: 'finalAmount',
    );

    return AdminPaymentModel(
      id: id,
      invoiceNo: _text(map['invoiceNo'], fallback: id),
      ownerUid: _text(map['ownerUid']),
      subscriptionId: _text(map['subscriptionId']),
      planId: _text(map['planId']),
      amount: amount,
      discount: _toDouble(map['discount']),
      finalAmount: finalAmount,
      method: _text(map['method'], fallback: 'cash'),
      transactionId: _text(map['transactionId']),
      receiptUrl: _text(map['receiptUrl']),
      status: status,
      paidAt: _toDate(map['paidAt']),
      addedBy: _text(map['addedBy']),
      createdAt: createdAt,
      updatedAt: _toDate(map['updatedAt']),
    );
  }
}

class PaymentDocumentData {
  final String id;
  final Map<String, dynamic> data;

  const PaymentDocumentData(this.id, this.data);
}

class PaymentParseBatch {
  final List<AdminPaymentModel> payments;
  final int malformedDocumentCount;

  const PaymentParseBatch({
    required this.payments,
    required this.malformedDocumentCount,
  });
}

PaymentParseBatch parsePaymentDocuments(
  Iterable<PaymentDocumentData> documents,
) {
  final payments = <AdminPaymentModel>[];
  var malformedDocumentCount = 0;

  for (final document in documents) {
    try {
      payments.add(AdminPaymentModel.fromMap(document.id, document.data));
    } on FormatException {
      malformedDocumentCount++;
    }
  }

  return PaymentParseBatch(
    payments: List.unmodifiable(payments),
    malformedDocumentCount: malformedDocumentCount,
  );
}

class AdminPaymentPage {
  final List<AdminPaymentModel> payments;
  final DocumentSnapshot<Map<String, dynamic>>? lastDocument;
  final bool hasMore;
  final int malformedDocumentCount;

  const AdminPaymentPage({
    required this.payments,
    required this.lastDocument,
    required this.hasMore,
    this.malformedDocumentCount = 0,
  });
}

class AdminPaymentSummary {
  final double visibleRevenue;
  final int payments;
  final int pending;
  final int failed;

  const AdminPaymentSummary({
    required this.visibleRevenue,
    required this.payments,
    required this.pending,
    required this.failed,
  });
}

class PaymentWriteRequest {
  final String ownerUid;
  final String subscriptionId;
  final String planId;
  final double amount;
  final double discount;
  final String method;
  final String transactionId;
  final String status;
  final DateTime paidAt;

  const PaymentWriteRequest({
    required this.ownerUid,
    required this.subscriptionId,
    required this.planId,
    required this.amount,
    required this.discount,
    required this.method,
    required this.transactionId,
    required this.status,
    required this.paidAt,
  });

  double get finalAmount => (amount - discount).clamp(0, double.infinity);
}

String _text(dynamic value, {String fallback = ''}) {
  final text = value?.toString().trim() ?? '';
  return text.isEmpty ? fallback : text;
}

double _toDouble(dynamic value) {
  if (value is double) return value;
  if (value is num) return value.toDouble();
  return double.tryParse(value?.toString() ?? '') ?? 0;
}

String _requiredText(dynamic value, {required String field}) {
  final text = value?.toString().trim() ?? '';
  if (text.isEmpty) {
    throw FormatException('Payment field "$field" is missing.');
  }
  return text;
}

double _requiredAmount(
  dynamic value, {
  required dynamic fallback,
  required String field,
}) {
  final parsed = _tryDouble(value) ?? _tryDouble(fallback);
  if (parsed == null || !parsed.isFinite || parsed < 0) {
    throw FormatException('Payment field "$field" is invalid.');
  }
  return parsed;
}

double? _tryDouble(dynamic value) {
  if (value is num) return value.toDouble();
  return double.tryParse(value?.toString() ?? '');
}

DateTime? _toDate(dynamic value) {
  if (value is Timestamp) return value.toDate();
  if (value is DateTime) return value;
  return DateTime.tryParse(value?.toString() ?? '');
}

DateTime _requiredDate(dynamic value, {required String field}) {
  final parsed = _toDate(value);
  if (parsed == null) {
    throw FormatException('Payment field "$field" is invalid.');
  }
  return parsed;
}
