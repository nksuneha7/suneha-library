import 'package:cloud_firestore/cloud_firestore.dart';

import '../../../../services/canonical_entitlement.dart';

class SubscriptionPlanModel {
  static const String paidType = 'paid';
  static const String trialType = 'trial';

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
  final String playCatalogSyncStatus;
  final String playCatalogSyncError;
  final DateTime? playCatalogLastSuccessAt;
  final int trialDays;
  final bool isPopular;
  final bool isActive;
  final bool isFirstFreePlan;
  final int sortOrder;
  final Map<String, bool> features;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  const SubscriptionPlanModel({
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
    required this.trialDays,
    required this.playBillingEnabled,
    required this.playProductId,
    required this.playMonthlyEnabled,
    required this.playMonthlyBasePlanId,
    required this.playSixMonthEnabled,
    required this.playSixMonthBasePlanId,
    required this.playYearlyEnabled,
    required this.playYearlyBasePlanId,
    required this.playCatalogSyncStatus,
    required this.playCatalogSyncError,
    required this.playCatalogLastSuccessAt,
    required this.isPopular,
    required this.isActive,
    required this.isFirstFreePlan,
    required this.sortOrder,
    required this.features,
    required this.createdAt,
    required this.updatedAt,
  });

  factory SubscriptionPlanModel.empty({String planType = paidType}) {
    return SubscriptionPlanModel(
      id: '',
      name: '',
      description: '',
      planType: planType,
      studentLimit: 0,
      deviceLimit: 0,
      maxRooms: 0,
      maxTotalSeats: 0,
      maxActiveStudents: 0,
      maxShifts: 0,
      maxDevices: 0,
      maxExpenseEntriesPerMonth: 0,
      maxFeePaymentsPerMonth: 0,
      maxSeatsPerRoom: 200,
      maxSeatCreatePerOperation: 200,
      schemaVersion: CanonicalEntitlementSchema.currentVersion,
      planVersion: 1,
      monthlyPrice: 0,
      sixMonthPrice: 0,
      yearlyPrice: 0,
      trialDays: 0,
      playBillingEnabled: false,
      playProductId: '',
      playMonthlyEnabled: false,
      playMonthlyBasePlanId: 'monthly',
      playSixMonthEnabled: false,
      playSixMonthBasePlanId: 'six-month',
      playYearlyEnabled: false,
      playYearlyBasePlanId: 'yearly',
      playCatalogSyncStatus:
          planType == trialType ? 'not_applicable' : 'not_synced',
      playCatalogSyncError: '',
      playCatalogLastSuccessAt: null,
      isPopular: false,
      isActive: true,
      isFirstFreePlan: planType == trialType,
      sortOrder: 0,
      features: {
        'students': true,
        'fees': true,
        'seats': true,
        'expenses': true,
        'reports': false,
        'pdfExport': false,
        'excelExport': false,
        'whatsappReminder': false,
        'analytics': false,
        'attendance': false,
        'webAccess': false,
        'backup': false,
        'customBranding': false,
        'studentApp': false,
      },
      createdAt: null,
      updatedAt: null,
    );
  }

  factory SubscriptionPlanModel.fromMap(String id, Map<String, dynamic> map) {
    final prices = Map<String, dynamic>.from(map['prices'] ?? {});
    final playBilling = Map<String, dynamic>.from(map['playBilling'] ?? {});
    final playCatalogSync =
        Map<String, dynamic>.from(map['playCatalogSync'] ?? {});
    final rawFeatures = Map<String, dynamic>.from(map['features'] ?? {});
    final adaptedLimits = EntitlementLimits.fromPlanMap(map).limits;
    final maxActiveStudents = adaptedLimits.activeStudents.legacyValue;
    final maxDevices = adaptedLimits.devices.legacyValue;

    return SubscriptionPlanModel(
      id: id,
      name: _text(map['name'], fallback: id),
      description: _text(map['description']),
      planType: _text(map['planType'], fallback: paidType),
      studentLimit: _toInt(map['studentLimit'] ?? maxActiveStudents),
      deviceLimit: _toInt(map['deviceLimit'] ?? maxDevices),
      maxRooms: adaptedLimits.rooms.legacyValue,
      maxTotalSeats: adaptedLimits.totalSeats.legacyValue,
      maxActiveStudents: maxActiveStudents,
      maxShifts: adaptedLimits.shifts.legacyValue,
      maxDevices: maxDevices,
      maxExpenseEntriesPerMonth:
          adaptedLimits.expenseEntriesPerMonth.legacyValue,
      maxFeePaymentsPerMonth: adaptedLimits.feePaymentsPerMonth.legacyValue,
      maxSeatsPerRoom: adaptedLimits.maxSeatsPerRoom.legacyValue,
      maxSeatCreatePerOperation:
          adaptedLimits.maxSeatCreatePerOperation.legacyValue,
      schemaVersion: _toPositiveInt(map['schemaVersion'], fallback: 1),
      planVersion: _toPositiveInt(map['planVersion'], fallback: 1),
      monthlyPrice: _toDouble(prices['monthly'] ?? map['monthlyPrice']),
      sixMonthPrice: _toDouble(prices['sixMonth']),
      yearlyPrice: _toDouble(prices['yearly'] ?? map['yearlyPrice']),
      playBillingEnabled: playBilling['enabled'] == true,
      playProductId: _text(
        playBilling['productId'],
      ),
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
      playCatalogSyncStatus: _text(
        playCatalogSync['status'],
        fallback:
            map['isFirstFreePlan'] == true ? 'not_applicable' : 'not_synced',
      ),
      playCatalogSyncError: _text(
        playCatalogSync['lastError'],
      ),
      playCatalogLastSuccessAt: _toDate(
        playCatalogSync['lastSuccessAt'],
      ),
      trialDays: _toInt(map['trialDays']),
      isPopular: map['isPopular'] == true,
      isActive: map['isActive'] != false,
      isFirstFreePlan: map['isFirstFreePlan'] == true,
      sortOrder: _toInt(map['sortOrder']),
      features: rawFeatures.map((key, value) => MapEntry(key, value == true)),
      createdAt: _toDate(map['createdAt']),
      updatedAt: _toDate(map['updatedAt']),
    );
  }

  Map<String, dynamic> toMap() {
    final limits = EntitlementLimits.fromLegacyMap({
      'maxActiveStudents': maxActiveStudents,
      'maxRooms': maxRooms,
      'maxTotalSeats': maxTotalSeats,
      'maxShifts': maxShifts,
      'maxDevices': maxDevices,
      'maxExpenseEntriesPerMonth': maxExpenseEntriesPerMonth,
      'maxFeePaymentsPerMonth': maxFeePaymentsPerMonth,
      'maxSeatsPerRoom': maxSeatsPerRoom,
      'maxSeatCreatePerOperation': maxSeatCreatePerOperation,
    }).limits;
    return {
      'name': name.trim(),
      'description': description.trim(),
      'planType': isFirstFreePlan ? trialType : paidType,
      // Legacy aliases mirror the canonical values until old readers retire.
      'studentLimit': maxActiveStudents,
      'deviceLimit': maxDevices,
      'maxRooms': maxRooms,
      'maxTotalSeats': maxTotalSeats,
      'maxActiveStudents': maxActiveStudents,
      'maxShifts': maxShifts,
      'maxDevices': maxDevices,
      'maxExpenseEntriesPerMonth': maxExpenseEntriesPerMonth,
      'maxFeePaymentsPerMonth': maxFeePaymentsPerMonth,
      'maxSeatsPerRoom': maxSeatsPerRoom,
      'maxSeatCreatePerOperation': maxSeatCreatePerOperation,
      'limits': limits.toMap(),
      'schemaVersion': schemaVersion,
      'planVersion': planVersion,
      'prices': {
        'monthly': monthlyPrice,
        'sixMonth': sixMonthPrice,
        'yearly': yearlyPrice,
      },

      'playBilling': {
        'enabled': playBillingEnabled,
        'productId': playProductId.trim(),
        'monthlyEnabled': playMonthlyEnabled,
        'monthlyBasePlanId': playMonthlyBasePlanId.trim(),
        'sixMonthEnabled': playSixMonthEnabled,
        'sixMonthBasePlanId': playSixMonthBasePlanId.trim(),
        'yearlyEnabled': playYearlyEnabled,
        'yearlyBasePlanId': playYearlyBasePlanId.trim(),
      },
      // Flat aliases remain while the existing plan form is migrated. The
      // entitlement snapshot mapper writes only canonical feature keys.
      'features': features,
      'trialDays': trialDays,
      'isPopular': isPopular,
      'isActive': isActive,
      'isFirstFreePlan': isFirstFreePlan,
      'sortOrder': sortOrder,
    };
  }

  SubscriptionPlanModel copyWith({
    String? id,
    String? name,
    String? description,
    String? planType,
    int? studentLimit,
    int? deviceLimit,
    int? maxRooms,
    int? maxTotalSeats,
    int? maxActiveStudents,
    int? maxShifts,
    int? maxDevices,
    int? maxExpenseEntriesPerMonth,
    int? maxFeePaymentsPerMonth,
    int? maxSeatsPerRoom,
    int? maxSeatCreatePerOperation,
    int? schemaVersion,
    int? planVersion,
    double? monthlyPrice,
    double? sixMonthPrice,
    double? yearlyPrice,
    bool? playBillingEnabled,
    String? playProductId,
    bool? playMonthlyEnabled,
    String? playMonthlyBasePlanId,
    bool? playSixMonthEnabled,
    String? playSixMonthBasePlanId,
    bool? playYearlyEnabled,
    String? playYearlyBasePlanId,
    String? playCatalogSyncStatus,
    String? playCatalogSyncError,
    DateTime? playCatalogLastSuccessAt,
    int? trialDays,
    bool? isPopular,
    bool? isActive,
    bool? isFirstFreePlan,
    int? sortOrder,
    Map<String, bool>? features,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return SubscriptionPlanModel(
      id: id ?? this.id,
      name: name ?? this.name,
      description: description ?? this.description,
      planType: planType ?? this.planType,
      studentLimit: studentLimit ?? this.studentLimit,
      deviceLimit: deviceLimit ?? this.deviceLimit,
      maxRooms: maxRooms ?? this.maxRooms,
      maxTotalSeats: maxTotalSeats ?? this.maxTotalSeats,
      maxActiveStudents: maxActiveStudents ?? this.maxActiveStudents,
      maxShifts: maxShifts ?? this.maxShifts,
      maxDevices: maxDevices ?? this.maxDevices,
      maxExpenseEntriesPerMonth:
          maxExpenseEntriesPerMonth ?? this.maxExpenseEntriesPerMonth,
      maxFeePaymentsPerMonth:
          maxFeePaymentsPerMonth ?? this.maxFeePaymentsPerMonth,
      maxSeatsPerRoom: maxSeatsPerRoom ?? this.maxSeatsPerRoom,
      maxSeatCreatePerOperation:
          maxSeatCreatePerOperation ?? this.maxSeatCreatePerOperation,
      schemaVersion: schemaVersion ?? this.schemaVersion,
      planVersion: planVersion ?? this.planVersion,
      playCatalogSyncStatus:
          playCatalogSyncStatus ?? this.playCatalogSyncStatus,
      playCatalogSyncError: playCatalogSyncError ?? this.playCatalogSyncError,
      playCatalogLastSuccessAt:
          playCatalogLastSuccessAt ?? this.playCatalogLastSuccessAt,
      monthlyPrice: monthlyPrice ?? this.monthlyPrice,
      sixMonthPrice: sixMonthPrice ?? this.sixMonthPrice,
      yearlyPrice: yearlyPrice ?? this.yearlyPrice,
      playBillingEnabled: playBillingEnabled ?? this.playBillingEnabled,
      playProductId: playProductId ?? this.playProductId,
      playMonthlyEnabled: playMonthlyEnabled ?? this.playMonthlyEnabled,
      playMonthlyBasePlanId:
          playMonthlyBasePlanId ?? this.playMonthlyBasePlanId,
      playSixMonthEnabled: playSixMonthEnabled ?? this.playSixMonthEnabled,
      playSixMonthBasePlanId:
          playSixMonthBasePlanId ?? this.playSixMonthBasePlanId,
      playYearlyEnabled: playYearlyEnabled ?? this.playYearlyEnabled,
      playYearlyBasePlanId: playYearlyBasePlanId ?? this.playYearlyBasePlanId,
      trialDays: trialDays ?? this.trialDays,
      isPopular: isPopular ?? this.isPopular,
      isActive: isActive ?? this.isActive,
      isFirstFreePlan: isFirstFreePlan ?? this.isFirstFreePlan,
      sortOrder: sortOrder ?? this.sortOrder,
      features: features ?? this.features,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  bool get isTrialPlan => planType == trialType || isFirstFreePlan;

  bool get includesStudentApp =>
      features['studentApp'] == true ||
      features['sunehaStudentApp'] == true ||
      features['studentAppListing'] == true;

  String limitLabel(int value) => value <= 0 ? 'Unlimited' : value.toString();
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
