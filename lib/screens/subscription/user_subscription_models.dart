import 'package:cloud_firestore/cloud_firestore.dart';

import '../../services/subscription_entitlement_snapshot.dart';
import '../../services/canonical_entitlement.dart';

class UserPlanModel {
  final String id;
  final String name;
  final String description;
  final String planType;
  final int studentLimit;
  final int deviceLimit;
  final int maxRooms;
  final int maxTotalSeats;
  final int maxActiveStudents;
  final int maxShifts;
  final int maxDevices;
  final int maxExpenseEntriesPerMonth;
  final int maxFeePaymentsPerMonth;
  final int maxSeatsPerRoom;
  final int maxSeatCreatePerOperation;
  final int schemaVersion;
  final int planVersion;
  final double monthlyPrice;
  final double sixMonthPrice;
  final double yearlyPrice;
  final bool playBillingEnabled;
  final String playProductId;

  final bool playMonthlyEnabled;
  final String playMonthlyBasePlanId;

  final bool playSixMonthEnabled;
  final String playSixMonthBasePlanId;

  final bool playYearlyEnabled;
  final String playYearlyBasePlanId;
  final int trialDays;
  final bool isPopular;
  final bool isActive;
  final bool isFirstFreePlan;
  final int sortOrder;
  final Map<String, bool> features;

  const UserPlanModel({
    required this.id,
    required this.name,
    required this.description,
    required this.planType,
    required this.studentLimit,
    required this.deviceLimit,
    required this.maxRooms,
    required this.maxTotalSeats,
    required this.maxActiveStudents,
    required this.maxShifts,
    required this.maxDevices,
    required this.maxExpenseEntriesPerMonth,
    required this.maxFeePaymentsPerMonth,
    required this.maxSeatsPerRoom,
    required this.maxSeatCreatePerOperation,
    required this.schemaVersion,
    required this.planVersion,
    required this.monthlyPrice,
    required this.sixMonthPrice,
    required this.yearlyPrice,
    required this.playBillingEnabled,
    required this.playProductId,
    required this.playMonthlyEnabled,
    required this.playMonthlyBasePlanId,
    required this.playSixMonthEnabled,
    required this.playSixMonthBasePlanId,
    required this.playYearlyEnabled,
    required this.playYearlyBasePlanId,
    required this.trialDays,
    required this.isPopular,
    required this.isActive,
    required this.isFirstFreePlan,
    required this.sortOrder,
    required this.features,
  });

  factory UserPlanModel.fromMap(String id, Map<String, dynamic> map) {
    final prices = Map<String, dynamic>.from(map['prices'] ?? {});
    final playBilling = Map<String, dynamic>.from(map['playBilling'] ?? {});
    final rawFeatures = Map<String, dynamic>.from(map['features'] ?? {});
    final limits = EntitlementLimits.fromPlanMap(map).limits;
    final maxActiveStudents = limits.activeStudents.legacyValue;
    final maxDevices = limits.devices.legacyValue;

    return UserPlanModel(
      id: id,
      name: _text(map['name'], fallback: id),
      description: _text(map['description'], fallback: 'Library plan'),
      planType: _text(map['planType'], fallback: 'paid'),
      studentLimit: _toInt(map['studentLimit'] ?? maxActiveStudents),
      deviceLimit: _toInt(map['deviceLimit'] ?? maxDevices),
      maxRooms: limits.rooms.legacyValue,
      maxTotalSeats: limits.totalSeats.legacyValue,
      maxActiveStudents: maxActiveStudents,
      maxShifts: limits.shifts.legacyValue,
      maxDevices: maxDevices,
      maxExpenseEntriesPerMonth: limits.expenseEntriesPerMonth.legacyValue,
      maxFeePaymentsPerMonth: limits.feePaymentsPerMonth.legacyValue,
      maxSeatsPerRoom: limits.maxSeatsPerRoom.legacyValue,
      maxSeatCreatePerOperation: limits.maxSeatCreatePerOperation.legacyValue,
      schemaVersion: _toPositiveInt(map['schemaVersion'], fallback: 1),
      planVersion: _toPositiveInt(map['planVersion'], fallback: 1),
      monthlyPrice: _toDouble(prices['monthly'] ?? map['monthlyPrice']),
      sixMonthPrice: _toDouble(prices['sixMonth'] ?? map['sixMonthPrice']),
      yearlyPrice: _toDouble(prices['yearly'] ?? map['yearlyPrice']),
      playBillingEnabled: playBilling['enabled'] == true,
      playProductId: _text(playBilling['productId']),
      playMonthlyEnabled: playBilling['monthlyEnabled'] == true,
      playMonthlyBasePlanId: _text(
        playBilling['monthlyBasePlanId'],
        fallback: 'monthly',
      ),
      playSixMonthEnabled: playBilling['sixMonthEnabled'] == true,
      playSixMonthBasePlanId: _text(
        playBilling['sixMonthBasePlanId'],
        fallback: 'six-month',
      ),
      playYearlyEnabled: playBilling['yearlyEnabled'] == true,
      playYearlyBasePlanId: _text(
        playBilling['yearlyBasePlanId'],
        fallback: 'yearly',
      ),
      trialDays: _toInt(map['trialDays']),
      isPopular: map['isPopular'] == true,
      isActive: map['isActive'] != false,
      isFirstFreePlan: map['isFirstFreePlan'] == true,
      sortOrder: _toInt(map['sortOrder']),
      features: rawFeatures.map((key, value) => MapEntry(key, value == true)),
    );
  }

  bool get isTrialPlan => planType == 'trial' || isFirstFreePlan;

  bool isPlayBillingEnabledFor(BillingCycle cycle) {
    if (!playBillingEnabled || playProductId.trim().isEmpty) {
      return false;
    }

    switch (cycle) {
      case BillingCycle.monthly:
        return playMonthlyEnabled && playMonthlyBasePlanId.trim().isNotEmpty;

      case BillingCycle.sixMonths:
        return playSixMonthEnabled && playSixMonthBasePlanId.trim().isNotEmpty;

      case BillingCycle.yearly:
        return playYearlyEnabled && playYearlyBasePlanId.trim().isNotEmpty;
    }
  }

  String playBasePlanIdFor(BillingCycle cycle) {
    switch (cycle) {
      case BillingCycle.monthly:
        return playMonthlyBasePlanId.trim();

      case BillingCycle.sixMonths:
        return playSixMonthBasePlanId.trim();

      case BillingCycle.yearly:
        return playYearlyBasePlanId.trim();
    }
  }

  double priceFor(BillingCycle cycle) {
    switch (cycle) {
      case BillingCycle.monthly:
        return monthlyPrice;
      case BillingCycle.sixMonths:
        return sixMonthPrice > 0 ? sixMonthPrice : monthlyPrice * 6;
      case BillingCycle.yearly:
        return yearlyPrice > 0 ? yearlyPrice : monthlyPrice * 12;
    }
  }

  double originalPriceFor(BillingCycle cycle) {
    switch (cycle) {
      case BillingCycle.monthly:
        return monthlyPrice;
      case BillingCycle.sixMonths:
        return monthlyPrice * 6;
      case BillingCycle.yearly:
        return monthlyPrice * 12;
    }
  }

  String get studentLimitText {
    if (maxActiveStudents <= 0) return 'Unlimited Students';
    return '$maxActiveStudents Students';
  }

  String get deviceLimitText {
    if (maxDevices <= 0) return 'Unlimited Devices';
    return '$maxDevices Devices';
  }
}

class UserSubscriptionModel {
  final String planId;
  final String planName;
  final String status;
  final String billingCycle;
  final DateTime? startDate;
  final DateTime? endDate;
  final SubscriptionEntitlementSnapshot? entitlementSnapshot;

  const UserSubscriptionModel({
    required this.planId,
    required this.planName,
    required this.status,
    required this.billingCycle,
    required this.startDate,
    required this.endDate,
    this.entitlementSnapshot,
  });

  factory UserSubscriptionModel.empty() {
    return const UserSubscriptionModel(
      planId: '',
      planName: '',
      status: 'none',
      billingCycle: '',
      startDate: null,
      endDate: null,
      entitlementSnapshot: null,
    );
  }

  factory UserSubscriptionModel.fromMap(Map<String, dynamic> map) {
    return UserSubscriptionModel(
      planId: _text(map['planId']),
      planName: _text(map['planName']),
      status: _text(map['status'], fallback: 'none'),
      billingCycle: _text(map['billingCycle']),
      startDate: _toDate(map['startDate']),
      endDate: _toDate(map['endDate']),
      entitlementSnapshot: _snapshotFromMap(map),
    );
  }

  bool get hasPlan => planId.trim().isNotEmpty || planName.trim().isNotEmpty;
}

class AppliedCouponModel {
  final String id;
  final String code;
  final String discountType;
  final double discountValue;
  final double originalAmount;
  final double discountAmount;
  final double finalAmount;
  final String planId;

  const AppliedCouponModel({
    required this.id,
    required this.code,
    required this.discountType,
    required this.discountValue,
    required this.originalAmount,
    required this.discountAmount,
    required this.finalAmount,
    required this.planId,
  });

  Map<String, dynamic> toRequestMap() {
    return {
      'couponId': id,
      'couponCode': code,
      'clientDiscountType': discountType,
      'clientDiscountValue': discountValue,
      'clientOriginalAmount': originalAmount,
      'clientDiscountAmount': discountAmount,
      'clientFinalAmount': finalAmount,
      'couponPlanId': planId,
    };
  }
}

enum BillingCycle {
  monthly('Monthly', 1),
  sixMonths('6 Months', 6),
  yearly('Yearly', 12);

  final String label;
  final int months;

  const BillingCycle(this.label, this.months);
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

int _toPositiveInt(dynamic value, {required int fallback}) {
  final parsed = _toInt(value);
  return parsed > 0 ? parsed : fallback;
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
