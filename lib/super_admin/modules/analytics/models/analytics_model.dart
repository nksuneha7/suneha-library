import 'package:cloud_firestore/cloud_firestore.dart';

class AnalyticsModel {
  final int totalUsers;
  final int activeUsers;
  final int blockedUsers;
  final int trialUsers;
  final int activeSubscriptions;
  final int expiredSubscriptions;
  final double monthlyRevenue;
  final double yearlyRevenue;
  final double totalRevenue;
  final int firestoreReads;
  final int firestoreWrites;
  final double firebaseCostEstimate;
  final DateTime? updatedAt;

  const AnalyticsModel({
    required this.totalUsers,
    required this.activeUsers,
    required this.blockedUsers,
    required this.trialUsers,
    required this.activeSubscriptions,
    required this.expiredSubscriptions,
    required this.monthlyRevenue,
    required this.yearlyRevenue,
    required this.totalRevenue,
    required this.firestoreReads,
    required this.firestoreWrites,
    required this.firebaseCostEstimate,
    required this.updatedAt,
  });

  factory AnalyticsModel.empty() {
    return const AnalyticsModel(
      totalUsers: 0,
      activeUsers: 0,
      blockedUsers: 0,
      trialUsers: 0,
      activeSubscriptions: 0,
      expiredSubscriptions: 0,
      monthlyRevenue: 0,
      yearlyRevenue: 0,
      totalRevenue: 0,
      firestoreReads: 0,
      firestoreWrites: 0,
      firebaseCostEstimate: 0,
      updatedAt: null,
    );
  }

  factory AnalyticsModel.fromMap(Map<String, dynamic> map) {
    return AnalyticsModel(
      totalUsers: _toInt(map['totalUsers']),
      activeUsers: _toInt(map['activeUsers']),
      blockedUsers: _toInt(map['blockedUsers']),
      trialUsers: _toInt(map['trialUsers']),
      activeSubscriptions: _toInt(map['activeSubscriptions']),
      expiredSubscriptions: _toInt(map['expiredSubscriptions']),
      monthlyRevenue: _toDouble(map['monthlyRevenue']),
      yearlyRevenue: _toDouble(map['yearlyRevenue']),
      totalRevenue: _toDouble(map['totalRevenue']),
      firestoreReads: _toInt(map['firestoreReads']),
      firestoreWrites: _toInt(map['firestoreWrites']),
      firebaseCostEstimate: _toDouble(map['firebaseCostEstimate']),
      updatedAt: _toDate(map['updatedAt']),
    );
  }

  double get churnRate {
    if (totalUsers <= 0) return 0;
    return (expiredSubscriptions / totalUsers) * 100;
  }

  double get trialConversionBase {
    if (trialUsers + activeSubscriptions <= 0) return 0;
    return (activeSubscriptions / (trialUsers + activeSubscriptions)) * 100;
  }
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
