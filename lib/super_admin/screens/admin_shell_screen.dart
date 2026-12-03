import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../screens/login_screen.dart';
import 'admin_app_config_screen.dart';
import 'admin_dashboard_screen.dart';
import 'admin_logs_screen.dart';
import 'admin_payments_screen.dart';
import 'admin_plans_screen.dart';
import 'admin_subscriptions_screen.dart';
import 'admin_support_screen.dart';
import 'admin_users_screen.dart';

class AdminShellScreen extends StatefulWidget {
  const AdminShellScreen({super.key});

  @override
  State<AdminShellScreen> createState() => _AdminShellScreenState();
}

class _AdminShellScreenState extends State<AdminShellScreen> {
  int _index = 0;

  final _screens = const [
    AdminDashboardScreen(),
    AdminUsersScreen(),
    AdminPlansScreen(),
    AdminSubscriptionsScreen(),
    AdminPaymentsScreen(),
    AdminAppConfigScreen(),
    AdminSupportScreen(),
    AdminLogsScreen(),
  ];

  final _destinations = const [
    NavigationRailDestination(icon: Icon(Icons.dashboard_rounded), label: Text('Dashboard')),
    NavigationRailDestination(icon: Icon(Icons.people_rounded), label: Text('Users')),
    NavigationRailDestination(icon: Icon(Icons.workspace_premium_rounded), label: Text('Plans')),
    NavigationRailDestination(icon: Icon(Icons.card_membership_rounded), label: Text('Subscriptions')),
    NavigationRailDestination(icon: Icon(Icons.payments_rounded), label: Text('Payments')),
    NavigationRailDestination(icon: Icon(Icons.tune_rounded), label: Text('App Control')),
    NavigationRailDestination(icon: Icon(Icons.support_agent_rounded), label: Text('Support')),
    NavigationRailDestination(icon: Icon(Icons.history_rounded), label: Text('Logs')),
  ];

  Future<void> _logout() async {
    await FirebaseAuth.instance.signOut();
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
      (_) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final isWide = MediaQuery.sizeOf(context).width >= 900;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Suneha Super Admin'),
        actions: [
          IconButton(onPressed: _logout, icon: const Icon(Icons.logout_rounded)),
        ],
      ),
      body: Row(
        children: [
          if (isWide)
            NavigationRail(
              selectedIndex: _index,
              onDestinationSelected: (value) => setState(() => _index = value),
              labelType: NavigationRailLabelType.all,
              destinations: _destinations,
            ),
          Expanded(child: _screens[_index]),
        ],
      ),
      bottomNavigationBar: isWide
          ? null
          : NavigationBar(
              selectedIndex: _index > 4 ? 0 : _index,
              onDestinationSelected: (value) => setState(() => _index = value),
              destinations: const [
                NavigationDestination(icon: Icon(Icons.dashboard_rounded), label: 'Home'),
                NavigationDestination(icon: Icon(Icons.people_rounded), label: 'Users'),
                NavigationDestination(icon: Icon(Icons.workspace_premium_rounded), label: 'Plans'),
                NavigationDestination(icon: Icon(Icons.payments_rounded), label: 'Pay'),
                NavigationDestination(icon: Icon(Icons.tune_rounded), label: 'More'),
              ],
            ),
    );
  }
}
