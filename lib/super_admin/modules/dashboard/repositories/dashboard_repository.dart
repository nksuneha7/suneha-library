import 'package:cloud_firestore/cloud_firestore.dart';

import '../../../core/constants/admin_firestore_paths.dart';
import '../models/dashboard_stats_model.dart';

class DashboardRepository {
  DashboardRepository({
    FirebaseFirestore? firestore,
  }) : _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _firestore;

  Stream<DashboardStatsModel> watchStats() async* {
    try {
      await for (final doc in _firestore
          .collection(AdminFirestorePaths.systemStats)
          .doc('global')
          .snapshots()) {
        final data = doc.data() ?? {};
        final stats = DashboardStatsModel.fromMap(data);

        if (data.isNotEmpty && _hasUsableStats(stats)) {
          yield stats;
        } else {
          yield await _buildFallbackStats();
        }
      }
    } catch (_) {
      yield await _buildFallbackStats();
    }
  }

  Future<DashboardStatsModel> readStatsOnce() {
    return _buildFallbackStats();
  }

  Stream<List<RecentPaymentModel>> watchRecentPayments({int limit = 5}) {
    return _firestore
        .collection(AdminFirestorePaths.payments)
        .orderBy('createdAt', descending: true)
        .limit(limit)
        .snapshots()
        .map(
          (snapshot) => snapshot.docs
              .map((doc) => RecentPaymentModel.fromMap(doc.id, doc.data()))
              .toList(growable: false),
        );
  }

  Stream<List<RecentOwnerModel>> watchRecentOwners({int limit = 5}) {
    return _firestore
        .collection(AdminFirestorePaths.users)
        .orderBy('createdAt', descending: true)
        .limit(limit)
        .snapshots()
        .map(
          (snapshot) => snapshot.docs
              .map((doc) => RecentOwnerModel.fromMap(doc.id, doc.data()))
              .toList(growable: false),
        );
  }

  bool _hasUsableStats(DashboardStatsModel stats) {
    return stats.totalLibraries > 0 ||
        stats.totalOwners > 0 ||
        stats.totalRevenue > 0 ||
        stats.monthlyRevenue > 0 ||
        stats.activeSubscriptions > 0;
  }

  Future<DashboardStatsModel> _buildFallbackStats() async {
    final users = _firestore.collection(AdminFirestorePaths.users);
    final subscriptions =
        _firestore.collection(AdminFirestorePaths.subscriptions);
    final payments = _firestore.collection(AdminFirestorePaths.payments);

    final now = DateTime.now();
    final todayStart = DateTime(now.year, now.month, now.day);
    final tomorrowStart = todayStart.add(const Duration(days: 1));
    final monthStart = DateTime(now.year, now.month);
    final nextMonthStart = now.month == 12
        ? DateTime(now.year + 1)
        : DateTime(now.year, now.month + 1);
    final sevenDaysEnd = todayStart.add(const Duration(days: 7));

    final totalOwners = await _safeCount(users);
    final blockedLibraries = await _safeCount(
      users.where('status', isEqualTo: 'blocked'),
    );
    final trialLibraries = await _safeCount(
      users.where('status', isEqualTo: 'trial'),
    );
    final activeLibraries =
        (totalOwners - blockedLibraries - trialLibraries).clamp(0, totalOwners);

    final activeSubscriptions = await _safeCount(
      subscriptions.where('status', isEqualTo: 'active'),
    );
    final expiredSubscriptions = await _safeCount(
      subscriptions.where('status', isEqualTo: 'expired'),
    );
    final trialSubscriptions = await _safeCount(
      subscriptions.where('status', isEqualTo: 'trial'),
    );
    final cancelledSubscriptions = await _safeCount(
      subscriptions.where('status', whereIn: const ['cancelled', 'canceled']),
    );
    final renewalsDueToday = await _safeCount(
      subscriptions
          .where('endDate', isGreaterThanOrEqualTo: Timestamp.fromDate(todayStart))
          .where('endDate', isLessThan: Timestamp.fromDate(tomorrowStart)),
    );
    final expiringIn7Days = await _safeCount(
      subscriptions
          .where('endDate', isGreaterThanOrEqualTo: Timestamp.fromDate(todayStart))
          .where('endDate', isLessThanOrEqualTo: Timestamp.fromDate(sevenDaysEnd)),
    );
    final expiringSoon = expiringIn7Days;

    final totalRevenue = await _safePaymentSum(
      payments.where('status', isEqualTo: 'paid'),
    );
    final monthlyRevenue = await _safePaymentSum(
      payments
          .where('status', isEqualTo: 'paid')
          .where('createdAt', isGreaterThanOrEqualTo: Timestamp.fromDate(monthStart))
          .where('createdAt', isLessThan: Timestamp.fromDate(nextMonthStart)),
    );
    final todayRevenue = await _safePaymentSum(
      payments
          .where('status', isEqualTo: 'paid')
          .where('createdAt', isGreaterThanOrEqualTo: Timestamp.fromDate(todayStart))
          .where('createdAt', isLessThan: Timestamp.fromDate(tomorrowStart)),
    );
    final pendingPayments = await _safePaymentSum(
      payments.where('status', isEqualTo: 'pending'),
    );
    final failedPayments = await _safePaymentSum(
      payments.where('status', isEqualTo: 'failed'),
    );
    final refunds = await _safePaymentSum(
      payments.where('status', whereIn: const ['refund', 'refunded']),
    );

    return DashboardStatsModel(
      totalLibraries: totalOwners,
      activeLibraries: activeLibraries,
      trialLibraries: trialLibraries,
      blockedLibraries: blockedLibraries,
      totalOwners: totalOwners,
      expiringSoon: expiringSoon,
      totalUsers: totalOwners,
      activeUsers: activeLibraries,
      blockedUsers: blockedLibraries,
      trialUsers: trialLibraries,
      activeSubscriptions: activeSubscriptions,
      expiredSubscriptions: expiredSubscriptions,
      trialSubscriptions: trialSubscriptions,
      cancelledSubscriptions: cancelledSubscriptions,
      renewalsDueToday: renewalsDueToday,
      expiringIn7Days: expiringIn7Days,
      totalUsersDelta: 0,
      activeUsersDelta: 0,
      trialUsersDelta: 0,
      blockedUsersDelta: 0,
      activeSubscriptionsDelta: 0,
      expiredSubscriptionsDelta: 0,
      monthlyRevenue: monthlyRevenue,
      todayRevenue: todayRevenue,
      lastMonthRevenue: 0,
      yearlyRevenue: totalRevenue,
      totalRevenue: totalRevenue,
      pendingPayments: pendingPayments,
      failedPayments: failedPayments,
      refunds: refunds,
      monthlyGrowthPercent: 0,
      yearlyGrowthPercent: 0,
      revenueChartValues: const [],
      topSellingPlans: const [],
      updatedAt: DateTime.now(),
    );
  }

  Future<int> _safeCount(Query<Map<String, dynamic>> query) async {
    try {
      final snapshot = await query.count().get();
      return snapshot.count ?? 0;
    } catch (_) {
      return 0;
    }
  }

  Future<double> _safePaymentSum(Query<Map<String, dynamic>> query) async {
    try {
      final snapshot = await query.aggregate(
        sum('finalAmount'),
        sum('amount'),
        sum('paidAmount'),
      ).get();
      final total = snapshot.getSum('finalAmount') ??
          snapshot.getSum('amount') ??
          snapshot.getSum('paidAmount');
      return total ?? 0;
    } catch (_) {
      return 0;
    }
  }
}
