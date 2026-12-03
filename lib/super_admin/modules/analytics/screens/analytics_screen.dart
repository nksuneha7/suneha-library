import 'package:flutter/material.dart';

import '../controllers/analytics_controller.dart';
import '../models/analytics_model.dart';
import '../widgets/analytics_chart_card.dart';
import '../widgets/analytics_filter_bar.dart';

class AnalyticsScreen extends StatefulWidget {
  const AnalyticsScreen({super.key});

  @override
  State<AnalyticsScreen> createState() => _AnalyticsScreenState();
}

class _AnalyticsScreenState extends State<AnalyticsScreen> {
  final AnalyticsController _controller = AnalyticsController();
  String _range = 'Month';

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<AnalyticsModel>(
      stream: _controller.watchAnalytics(),
      builder: (context, snapshot) {
        final analytics = snapshot.data ?? AnalyticsModel.empty();

        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const Text(
              'Analytics',
              style: TextStyle(fontSize: 24, fontWeight: FontWeight.w900),
            ),
            const SizedBox(height: 4),
            Text(
              'Aggregated business, revenue and system usage insights.',
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 12),
            AnalyticsFilterBar(
              selectedRange: _range,
              onChanged: (value) => setState(() => _range = value),
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                AnalyticsChartCard(
                  title: 'Monthly Revenue',
                  value: 'Rs. ${analytics.monthlyRevenue.toStringAsFixed(0)}',
                  subtitle: 'Aggregated from system_stats/global',
                  icon: Icons.payments_rounded,
                  color: Colors.teal,
                ),
                AnalyticsChartCard(
                  title: 'Yearly Revenue',
                  value: 'Rs. ${analytics.yearlyRevenue.toStringAsFixed(0)}',
                  subtitle: 'Current year platform revenue',
                  icon: Icons.bar_chart_rounded,
                  color: Colors.indigo,
                ),
                AnalyticsChartCard(
                  title: 'Active Users',
                  value: '${analytics.activeUsers}',
                  subtitle: '${analytics.totalUsers} total users',
                  icon: Icons.people_rounded,
                  color: Colors.green,
                ),
                AnalyticsChartCard(
                  title: 'Trial Conversion Base',
                  value: '${analytics.trialConversionBase.toStringAsFixed(1)}%',
                  subtitle: 'Active subscriptions vs trial+active',
                  icon: Icons.trending_up_rounded,
                  color: Colors.purple,
                ),
                AnalyticsChartCard(
                  title: 'Churn Indicator',
                  value: '${analytics.churnRate.toStringAsFixed(1)}%',
                  subtitle: 'Expired subscriptions vs total users',
                  icon: Icons.trending_down_rounded,
                  color: Colors.deepOrange,
                ),
                AnalyticsChartCard(
                  title: 'Firestore Usage',
                  value:
                      '${analytics.firestoreReads}/${analytics.firestoreWrites}',
                  subtitle:
                      'Reads/Writes, est. Rs. ${analytics.firebaseCostEstimate.toStringAsFixed(0)}',
                  icon: Icons.cloud_queue_rounded,
                  color: Colors.blueGrey,
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}
