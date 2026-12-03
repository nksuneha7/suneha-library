import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../widgets/admin_stat_card.dart';

class AdminDashboardScreen extends StatelessWidget {
  const AdminDashboardScreen({super.key});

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

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance.collection('system_stats').doc('global').snapshots(),
      builder: (context, snapshot) {
        final data = snapshot.data?.data() ?? {};
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const Text('Super Admin Dashboard',
                style: TextStyle(fontSize: 24, fontWeight: FontWeight.w900)),
            const SizedBox(height: 14),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                AdminStatCard(title: 'Total Users', value: '${_toInt(data['totalUsers'])}', icon: Icons.people_rounded, color: Colors.indigo),
                AdminStatCard(title: 'Active Users', value: '${_toInt(data['activeUsers'])}', icon: Icons.verified_rounded, color: Colors.green),
                AdminStatCard(title: 'Trial Users', value: '${_toInt(data['trialUsers'])}', icon: Icons.hourglass_top_rounded, color: Colors.orange),
                AdminStatCard(title: 'Blocked Users', value: '${_toInt(data['blockedUsers'])}', icon: Icons.block_rounded, color: Colors.red),
                AdminStatCard(title: 'Active Subs', value: '${_toInt(data['activeSubscriptions'])}', icon: Icons.workspace_premium_rounded, color: Colors.purple),
                AdminStatCard(title: 'Expired Subs', value: '${_toInt(data['expiredSubscriptions'])}', icon: Icons.warning_rounded, color: Colors.deepOrange),
                AdminStatCard(title: 'Monthly Revenue', value: 'Rs. ${_toDouble(data['monthlyRevenue']).toStringAsFixed(0)}', icon: Icons.payments_rounded, color: Colors.teal),
                AdminStatCard(title: 'Yearly Revenue', value: 'Rs. ${_toDouble(data['yearlyRevenue']).toStringAsFixed(0)}', icon: Icons.bar_chart_rounded, color: Colors.blue),
              ],
            ),
          ],
        );
      },
    );
  }
}
