import 'package:flutter/material.dart';

import '../../services/super_admin_service.dart';
import 'super_admin_models.dart';
import 'super_admin_widgets.dart';

class SuperAdminDashboardScreen extends StatelessWidget {
  const SuperAdminDashboardScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<SuperAdminStats>(
      stream: SuperAdminService.instance.statsStream(),
      builder: (context, snapshot) {
        final stats = snapshot.data ?? SuperAdminStats.empty();

        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                SuperAdminMetricCard(
                  title: 'Total Libraries',
                  value: '${stats.totalLibraries}',
                  icon: Icons.business_rounded,
                ),
                SuperAdminMetricCard(
                  title: 'Active',
                  value: '${stats.activeLibraries}',
                  icon: Icons.verified_rounded,
                ),
                SuperAdminMetricCard(
                  title: 'Expired',
                  value: '${stats.expiredLibraries}',
                  icon: Icons.warning_rounded,
                ),
                SuperAdminMetricCard(
                  title: 'Trial',
                  value: '${stats.trialLibraries}',
                  icon: Icons.hourglass_top_rounded,
                ),
                SuperAdminMetricCard(
                  title: 'Total Users',
                  value: '${stats.totalUsers}',
                  icon: Icons.people_rounded,
                ),
                SuperAdminMetricCard(
                  title: 'Lifetime Revenue',
                  value: 'Rs. ${stats.lifetimeRevenue.toStringAsFixed(0)}',
                  icon: Icons.payments_rounded,
                ),
              ],
            ),
            const SizedBox(height: 20),
            const SuperAdminSectionTitle(
              title: 'Platform Overview',
              subtitle:
                  'Use aggregated platform_stats/current for dashboard numbers.',
            ),
          ],
        );
      },
    );
  }
}
