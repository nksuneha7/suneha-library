import 'package:cloud_firestore/cloud_firestore.dart';

class DashboardStatsModel {
  final int totalLibraries;
  final int activeLibraries;
  final int trialLibraries;
  final int blockedLibraries;
  final int totalOwners;
  final int expiringSoon;
  final int totalUsers;
  final int activeUsers;
  final int blockedUsers;
  final int trialUsers;
  final int activeSubscriptions;
  final int expiredSubscriptions;
  final int trialSubscriptions;
  final int cancelledSubscriptions;
  final int renewalsDueToday;
  final int expiringIn7Days;
  final int totalUsersDelta;
  final int activeUsersDelta;
  final int trialUsersDelta;
  final int blockedUsersDelta;
  final int activeSubscriptionsDelta;
  final int expiredSubscriptionsDelta;
  final double monthlyRevenue;
  final double todayRevenue;
  final double lastMonthRevenue;
  final double yearlyRevenue;
  final double totalRevenue;
  final double pendingPayments;
  final double failedPayments;
  final double refunds;
  final double monthlyGrowthPercent;
  final double yearlyGrowthPercent;
  final List<double> revenueChartValues;
  final List<TopSellingPlanModel> topSellingPlans;
  final DateTime? updatedAt;

  const DashboardStatsModel({
    required this.totalLibraries,
    required this.activeLibraries,
    required this.trialLibraries,
    required this.blockedLibraries,
    required this.totalOwners,
    required this.expiringSoon,
    required this.totalUsers,
    required this.activeUsers,
    required this.blockedUsers,
    required this.trialUsers,
    required this.activeSubscriptions,
    required this.expiredSubscriptions,
    required this.trialSubscriptions,
    required this.cancelledSubscriptions,
    required this.renewalsDueToday,
    required this.expiringIn7Days,
    required this.totalUsersDelta,
    required this.activeUsersDelta,
    required this.trialUsersDelta,
    required this.blockedUsersDelta,
    required this.activeSubscriptionsDelta,
    required this.expiredSubscriptionsDelta,
    required this.monthlyRevenue,
    required this.todayRevenue,
    required this.lastMonthRevenue,
    required this.yearlyRevenue,
    required this.totalRevenue,
    required this.pendingPayments,
    required this.failedPayments,
    required this.refunds,
    required this.monthlyGrowthPercent,
    required this.yearlyGrowthPercent,
    required this.revenueChartValues,
    required this.topSellingPlans,
    required this.updatedAt,
  });

  factory DashboardStatsModel.empty() {
    return const DashboardStatsModel(
      totalLibraries: 0,
      activeLibraries: 0,
      trialLibraries: 0,
      blockedLibraries: 0,
      totalOwners: 0,
      expiringSoon: 0,
      totalUsers: 0,
      activeUsers: 0,
      blockedUsers: 0,
      trialUsers: 0,
      activeSubscriptions: 0,
      expiredSubscriptions: 0,
      trialSubscriptions: 0,
      cancelledSubscriptions: 0,
      renewalsDueToday: 0,
      expiringIn7Days: 0,
      totalUsersDelta: 0,
      activeUsersDelta: 0,
      trialUsersDelta: 0,
      blockedUsersDelta: 0,
      activeSubscriptionsDelta: 0,
      expiredSubscriptionsDelta: 0,
      monthlyRevenue: 0,
      todayRevenue: 0,
      lastMonthRevenue: 0,
      yearlyRevenue: 0,
      totalRevenue: 0,
      pendingPayments: 0,
      failedPayments: 0,
      refunds: 0,
      monthlyGrowthPercent: 0,
      yearlyGrowthPercent: 0,
      revenueChartValues: [],
      topSellingPlans: [],
      updatedAt: null,
    );
  }

  factory DashboardStatsModel.fromMap(Map<String, dynamic> map) {
    final totalUsers = _toInt(map['totalUsers'] ?? map['totalOwners']);
    final activeUsers = _toInt(map['activeUsers'] ?? map['activeOwners']);
    final trialUsers = _toInt(map['trialUsers'] ?? map['trialLibraries']);
    final blockedUsers = _toInt(map['blockedUsers'] ?? map['blockedLibraries']);

    return DashboardStatsModel(
      totalLibraries: _toInt(map['totalLibraries'] ?? map['totalUsers']),
      activeLibraries: _toInt(map['activeLibraries'] ?? map['activeUsers']),
      trialLibraries: _toInt(map['trialLibraries'] ?? map['trialUsers']),
      blockedLibraries: _toInt(map['blockedLibraries'] ?? map['blockedUsers']),
      totalOwners: _toInt(map['totalOwners'] ?? map['totalUsers']),
      expiringSoon: _toInt(map['expiringSoon'] ?? map['expiringIn7Days']),
      totalUsers: totalUsers,
      activeUsers: activeUsers,
      blockedUsers: blockedUsers,
      trialUsers: trialUsers,
      activeSubscriptions: _toInt(map['activeSubscriptions']),
      expiredSubscriptions: _toInt(map['expiredSubscriptions']),
      trialSubscriptions: _toInt(map['trialSubscriptions']),
      cancelledSubscriptions: _toInt(map['cancelledSubscriptions']),
      renewalsDueToday: _toInt(map['renewalsDueToday']),
      expiringIn7Days: _toInt(map['expiringIn7Days']),
      totalUsersDelta: _toInt(map['totalUsersDelta']),
      activeUsersDelta: _toInt(map['activeUsersDelta']),
      trialUsersDelta: _toInt(map['trialUsersDelta']),
      blockedUsersDelta: _toInt(map['blockedUsersDelta']),
      activeSubscriptionsDelta: _toInt(map['activeSubscriptionsDelta']),
      expiredSubscriptionsDelta: _toInt(map['expiredSubscriptionsDelta']),
      monthlyRevenue: _toDouble(map['monthlyRevenue']),
      todayRevenue: _toDouble(map['todayRevenue']),
      lastMonthRevenue: _toDouble(map['lastMonthRevenue']),
      yearlyRevenue: _toDouble(map['yearlyRevenue']),
      totalRevenue: _toDouble(map['totalRevenue']),
      pendingPayments: _toDouble(map['pendingPayments']),
      failedPayments: _toDouble(map['failedPayments']),
      refunds: _toDouble(map['refunds']),
      monthlyGrowthPercent: _toDouble(map['monthlyGrowthPercent']),
      yearlyGrowthPercent: _toDouble(map['yearlyGrowthPercent']),
      revenueChartValues: _toDoubleList(map['revenueChartValues']),
      topSellingPlans: _toPlanList(map['topSellingPlans']),
      updatedAt: _toDate(map['updatedAt']),
    );
  }
}

class RecentPaymentModel {
  final String id;
  final String invoiceNo;
  final String ownerUid;
  final String ownerName;
  final String planName;
  final double finalAmount;
  final String status;
  final DateTime? paidAt;

  const RecentPaymentModel({
    required this.id,
    required this.invoiceNo,
    required this.ownerUid,
    required this.ownerName,
    required this.planName,
    required this.finalAmount,
    required this.status,
    required this.paidAt,
  });

  factory RecentPaymentModel.fromMap(String id, Map<String, dynamic> map) {
    return RecentPaymentModel(
      id: id,
      invoiceNo: _text(map['invoiceNo'], fallback: id),
      ownerUid: _text(map['ownerUid']),
      ownerName: _text(
        map['ownerName'] ?? map['libraryName'] ?? map['libraryOwnerName'],
        fallback: 'Library',
      ),
      planName: _text(map['planName'] ?? map['planId'], fallback: 'Plan'),
      finalAmount: _toDouble(map['finalAmount'] ?? map['amount']),
      status: _text(map['status'], fallback: 'pending'),
      paidAt: _toDate(map['paidAt'] ?? map['createdAt']),
    );
  }
}

class RecentOwnerModel {
  final String uid;
  final String libraryName;
  final String ownerName;
  final String email;
  final String status;
  final DateTime? createdAt;

  const RecentOwnerModel({
    required this.uid,
    required this.libraryName,
    required this.ownerName,
    required this.email,
    required this.status,
    required this.createdAt,
  });

  factory RecentOwnerModel.fromMap(String uid, Map<String, dynamic> map) {
    return RecentOwnerModel(
      uid: uid,
      libraryName: _text(map['libraryName'], fallback: 'Library'),
      ownerName: _text(
        map['ownerName'] ?? map['libraryOwnerName'],
        fallback: 'Owner',
      ),
      email: _text(map['email']),
      status: _text(map['status'], fallback: 'active'),
      createdAt: _toDate(map['createdAt']),
    );
  }
}

class TopSellingPlanModel {
  final String name;
  final double price;
  final int sales;

  const TopSellingPlanModel({
    required this.name,
    required this.price,
    required this.sales,
  });

  factory TopSellingPlanModel.fromMap(Map<String, dynamic> map) {
    return TopSellingPlanModel(
      name: _text(map['name'], fallback: 'Plan'),
      price: _toDouble(map['price']),
      sales: _toInt(map['sales']),
    );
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

String _text(dynamic value, {String fallback = ''}) {
  final text = value?.toString().trim() ?? '';
  return text.isEmpty ? fallback : text;
}

DateTime? _toDate(dynamic value) {
  if (value is Timestamp) return value.toDate();
  if (value is DateTime) return value;
  return DateTime.tryParse(value?.toString() ?? '');
}

List<double> _toDoubleList(dynamic value) {
  if (value is! List) return const [];
  return value.map((item) => _toDouble(item)).toList(growable: false);
}

List<TopSellingPlanModel> _toPlanList(dynamic value) {
  if (value is! List) return const [];

  return value
      .whereType<Map>()
      .map(
        (item) => TopSellingPlanModel.fromMap(
          Map<String, dynamic>.from(item),
        ),
      )
      .toList(growable: false);
}
