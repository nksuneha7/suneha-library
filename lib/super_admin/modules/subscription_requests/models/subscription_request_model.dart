import 'package:cloud_firestore/cloud_firestore.dart';

class SubscriptionRequestModel {
  final String id;
  final String ownerUid;
  final String libraryId;
  final String libraryName;
  final String libraryLogoUrl;
  final String ownerName;
  final String ownerEmail;
  final String ownerPhone;
  final String ownerAddress;
  final String planId;
  final String planName;
  final String billingCycle;
  final int durationMonths;
  final double originalAmount;
  final double discountAmount;
  final double finalAmount;
  final String couponId;
  final String couponCode;
  final String paymentMethod;
  final String transactionId;
  final String paymentScreenshotUrl;
  final double paidAmount;
  final String paymentNotes;
  final String status;
  final String priority;
  final String requestType;
  final bool hasPreviousPlan;
  final String currentPlanName;
  final DateTime? currentPlanExpiry;
  final int students;
  final int rooms;
  final int seats;
  final int occupiedSeats;
  final int shifts;
  final DateTime? ownerCreatedAt;
  final DateTime? lastLoginAt;
  final DateTime? paymentDate;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final String adminNote;
  final List<Map<String, dynamic>> timeline;

  const SubscriptionRequestModel({
    required this.id,
    required this.ownerUid,
    required this.libraryId,
    required this.libraryName,
    required this.libraryLogoUrl,
    required this.ownerName,
    required this.ownerEmail,
    required this.ownerPhone,
    required this.ownerAddress,
    required this.planId,
    required this.planName,
    required this.billingCycle,
    required this.durationMonths,
    required this.originalAmount,
    required this.discountAmount,
    required this.finalAmount,
    required this.couponId,
    required this.couponCode,
    required this.paymentMethod,
    required this.transactionId,
    required this.paymentScreenshotUrl,
    required this.paidAmount,
    required this.paymentNotes,
    required this.status,
    required this.priority,
    required this.requestType,
    required this.hasPreviousPlan,
    required this.currentPlanName,
    required this.currentPlanExpiry,
    required this.students,
    required this.rooms,
    required this.seats,
    required this.occupiedSeats,
    required this.shifts,
    required this.ownerCreatedAt,
    required this.lastLoginAt,
    required this.paymentDate,
    required this.createdAt,
    required this.updatedAt,
    required this.adminNote,
    required this.timeline,
  });

  factory SubscriptionRequestModel.fromMap(
    String id,
    Map<String, dynamic> map,
  ) {
    final timelineRaw = map['timeline'];
    final timeline = timelineRaw is List
        ? timelineRaw
            .whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item))
            .toList(growable: false)
        : <Map<String, dynamic>>[];

    return SubscriptionRequestModel(
      id: id,
      ownerUid: _text(map['ownerUid'] ?? map['userId']),
      libraryId: _text(map['libraryId'], fallback: 'default_library'),
      libraryName: _text(map['libraryName'], fallback: 'Library'),
      libraryLogoUrl: _text(map['libraryLogoUrl']),
      ownerName: _text(map['ownerName'] ?? map['libraryOwnerName'],
          fallback: 'Owner'),
      ownerEmail: _text(map['ownerEmail'] ?? map['email']),
      ownerPhone: _text(map['ownerPhone'] ?? map['phone']),
      ownerAddress: _text(map['ownerAddress'] ?? map['address']),
      planId: _text(map['planId']),
      planName: _text(map['planName'], fallback: 'Plan'),
      billingCycle: _text(map['billingCycle'], fallback: 'monthly'),
      durationMonths: _toInt(map['durationMonths'], fallback: 1),
      originalAmount: _toDouble(
        map['originalAmount'] ?? map['clientOriginalAmount'] ?? map['amount'],
      ),
      discountAmount: _toDouble(
        map['discountAmount'] ?? map['clientDiscountAmount'],
      ),
      finalAmount: _toDouble(
        map['finalAmount'] ?? map['clientFinalAmount'] ?? map['amount'],
      ),
      couponId: _text(map['couponId']),
      couponCode: _text(map['couponCode']),
      paymentMethod: _text(map['paymentMethod'], fallback: 'not_selected'),
      transactionId: _text(map['transactionId']),
      paymentScreenshotUrl: _text(map['paymentScreenshotUrl']),
      paidAmount: _toDouble(
        map['paidAmount'] ?? map['clientPaidAmount'] ?? map['finalAmount'],
      ),
      paymentNotes: _text(map['paymentNotes']),
      status: _text(map['status'], fallback: 'pending'),
      priority: _text(map['priority'], fallback: 'normal'),
      requestType: _text(map['requestType'], fallback: 'new'),
      hasPreviousPlan: map['hasPreviousPlan'] == true,
      currentPlanName: _text(map['currentPlanName']),
      currentPlanExpiry: _toDate(map['currentPlanExpiry']),
      students: _toInt(map['students']),
      rooms: _toInt(map['rooms']),
      seats: _toInt(map['seats']),
      occupiedSeats: _toInt(map['occupiedSeats']),
      shifts: _toInt(map['shifts']),
      ownerCreatedAt: _toDate(map['ownerCreatedAt']),
      lastLoginAt: _toDate(map['lastLoginAt']),
      paymentDate: _toDate(map['paymentDate']),
      createdAt: _toDate(map['createdAt']),
      updatedAt: _toDate(map['updatedAt']),
      adminNote: _text(map['adminNote']),
      timeline: timeline,
    );
  }

  bool get isPending => status == 'pending' || status == 'needs_review';
  bool get hasCoupon => couponCode.trim().isNotEmpty || couponId.trim().isNotEmpty;
  bool get isNewOwner => !hasPreviousPlan;

  bool get hasAmountMismatch {
    if (paidAmount <= 0) return false;
    return (paidAmount - finalAmount).abs() > 0.5;
  }

  List<String> get warnings {
    final items = <String>[];
    if (transactionId.trim().isEmpty && finalAmount > 0) {
      items.add('Transaction missing');
    }
    if (paymentScreenshotUrl.trim().isEmpty && finalAmount > 0) {
      items.add('Screenshot missing');
    }
    if (hasAmountMismatch) {
      items.add('Amount mismatch');
    }
    if (status == 'approved') {
      items.add('Already approved');
    }
    return items;
  }

  bool matches(String query) {
    final clean = query.trim().toLowerCase();
    if (clean.isEmpty) return true;
    return [
      id,
      ownerUid,
      libraryId,
      libraryName,
      ownerName,
      ownerEmail,
      ownerPhone,
      planName,
      transactionId,
      couponCode,
    ].join(' ').toLowerCase().contains(clean);
  }
}

class SubscriptionRequestSummary {
  final int pending;
  final int approvedToday;
  final int rejectedToday;
  final int needsReview;
  final double totalPendingAmount;
  final int totalThisMonth;

  const SubscriptionRequestSummary({
    required this.pending,
    required this.approvedToday,
    required this.rejectedToday,
    required this.needsReview,
    required this.totalPendingAmount,
    required this.totalThisMonth,
  });

  factory SubscriptionRequestSummary.fromRequests(
    List<SubscriptionRequestModel> requests,
  ) {
    final now = DateTime.now();
    var pending = 0;
    var approvedToday = 0;
    var rejectedToday = 0;
    var needsReview = 0;
    var totalPendingAmount = 0.0;
    var totalThisMonth = 0;

    for (final request in requests) {
      final created = request.createdAt;
      if (request.status == 'pending') {
        pending++;
        totalPendingAmount += request.finalAmount;
      }
      if (request.status == 'needs_review') {
        needsReview++;
      }
      if (_isSameDay(request.updatedAt, now) && request.status == 'approved') {
        approvedToday++;
      }
      if (_isSameDay(request.updatedAt, now) && request.status == 'rejected') {
        rejectedToday++;
      }
      if (created != null && created.year == now.year && created.month == now.month) {
        totalThisMonth++;
      }
    }

    return SubscriptionRequestSummary(
      pending: pending,
      approvedToday: approvedToday,
      rejectedToday: rejectedToday,
      needsReview: needsReview,
      totalPendingAmount: totalPendingAmount,
      totalThisMonth: totalThisMonth,
    );
  }
}

class SubscriptionApprovalInput {
  final DateTime startDate;
  final DateTime endDate;
  final int bonusDays;
  final double discount;
  final String note;
  final bool notifyUser;
  final bool sendPush;
  final bool sendEmail;
  final bool sendWhatsapp;

  const SubscriptionApprovalInput({
    required this.startDate,
    required this.endDate,
    required this.bonusDays,
    required this.discount,
    required this.note,
    required this.notifyUser,
    required this.sendPush,
    required this.sendEmail,
    required this.sendWhatsapp,
  });
}

class SubscriptionRejectInput {
  final String reason;
  final String message;
  final bool notifyUser;
  final bool sendEmail;
  final bool sendWhatsapp;

  const SubscriptionRejectInput({
    required this.reason,
    required this.message,
    required this.notifyUser,
    required this.sendEmail,
    required this.sendWhatsapp,
  });
}

bool _isSameDay(DateTime? a, DateTime b) {
  return a != null && a.year == b.year && a.month == b.month && a.day == b.day;
}

String _text(dynamic value, {String fallback = ''}) {
  final text = value?.toString().trim() ?? '';
  return text.isEmpty ? fallback : text;
}

int _toInt(dynamic value, {int fallback = 0}) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '') ?? fallback;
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
