import 'package:flutter/material.dart';

import '../../../shared/cards/admin_stat_card.dart';
import '../models/dashboard_stats_model.dart';

class DashboardKpiGrid extends StatelessWidget {
  final DashboardStatsModel stats;

  const DashboardKpiGrid({
    super.key,
    required this.stats,
  });

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 12,
      runSpacing: 12,
      children: [
        AdminStatCard(
          title: 'Total Users',
          value: '${stats.totalUsers}',
          icon: Icons.people_rounded,
          color: Colors.indigo,
        ),
        AdminStatCard(
          title: 'Active Users',
          value: '${stats.activeUsers}',
          icon: Icons.verified_rounded,
          color: Colors.green,
        ),
        AdminStatCard(
          title: 'Trial Users',
          value: '${stats.trialUsers}',
          icon: Icons.hourglass_top_rounded,
          color: Colors.orange,
        ),
        AdminStatCard(
          title: 'Blocked Users',
          value: '${stats.blockedUsers}',
          icon: Icons.block_rounded,
          color: Colors.red,
        ),
        AdminStatCard(
          title: 'Active Subs',
          value: '${stats.activeSubscriptions}',
          icon: Icons.workspace_premium_rounded,
          color: Colors.purple,
        ),
        AdminStatCard(
          title: 'Expired Subs',
          value: '${stats.expiredSubscriptions}',
          icon: Icons.warning_rounded,
          color: Colors.deepOrange,
        ),
        AdminStatCard(
          title: 'Monthly Revenue',
          value: 'Rs. ${stats.monthlyRevenue.toStringAsFixed(0)}',
          icon: Icons.payments_rounded,
          color: Colors.teal,
        ),
        AdminStatCard(
          title: 'Yearly Revenue',
          value: 'Rs. ${stats.yearlyRevenue.toStringAsFixed(0)}',
          icon: Icons.bar_chart_rounded,
          color: Colors.blue,
        ),
      ],
    );
  }
}
