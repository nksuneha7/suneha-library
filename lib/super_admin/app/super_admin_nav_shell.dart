import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../widgets/hero_safe_indexed_stack.dart';
import '../modules/app_control/screens/app_control_screen.dart';
import '../modules/app_control/screens/profile_controls_screen.dart';
import '../modules/app_control/screens/subscription_warning_settings_screen.dart';
import '../modules/coupons/screens/coupons_screen.dart';
import '../modules/crash_center/screens/crash_center_screen.dart';
import '../modules/dashboard/screens/super_admin_dashboard_screen.dart';
import '../screens/admin_account_deletion_requests_screen.dart';
import '../modules/dashboard/widgets/bottom_nav_bar.dart';
import '../modules/logs/screens/audit_logs_screen.dart';
import '../modules/owners/screens/owners_screen.dart';
import '../modules/payments/screens/payments_screen.dart';
import '../modules/plans/screens/plans_screen.dart';
import '../modules/subscription_requests/screens/subscription_requests_screen.dart';
import '../modules/subscriptions/screens/subscriptions_screen.dart';
import '../modules/support/screens/support_tickets_screen.dart';


class SuperAdminNavShell extends StatefulWidget {
  const SuperAdminNavShell({
    super.key,
    this.screens,
  });

  final List<Widget>? screens;

  @override
  State<SuperAdminNavShell> createState() => _SuperAdminNavShellState();
}

class _SuperAdminNavShellState extends State<SuperAdminNavShell> {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  int _selectedIndex = 0;

  late final List<Widget> _screens;

  @override
  void initState() {
    super.initState();
    _screens = widget.screens ??
        [
          SuperAdminDashboardScreen(
            onMenuTap: () => _scaffoldKey.currentState?.openDrawer(),
          ),
          const OwnersScreen(),
          const PlansScreen(),
          const SubscriptionsScreen(),
          const SubscriptionRequestsScreen(),
          const PaymentsScreen(),
          const CouponsScreen(),
          const AppControlScreen(),
          const ProfileControlsScreen(),
          const SubscriptionWarningSettingsScreen(),
          const SupportTicketsScreen(),
          const CrashCenterScreen(),
          const AuditLogsScreen(),
          const AdminAccountDeletionRequestsScreen(),
        ];
    assert(
      _screens.length == _destinations.length ||
          _screens.length == _legacyDestinations.length,
    );
  }

  static const List<_AdminDestination> _destinations = [
    _AdminDestination('Dashboard', Icons.dashboard_rounded),
    _AdminDestination('Owners', Icons.people_rounded),
    _AdminDestination('Plans', Icons.workspace_premium_rounded),
    _AdminDestination('Subscriptions', Icons.card_membership_rounded),
    _AdminDestination('Requests', Icons.fact_check_rounded),
    _AdminDestination('Payments', Icons.payments_rounded),
    _AdminDestination('Coupons', Icons.local_offer_rounded),
    _AdminDestination('App Control', Icons.tune_rounded),
    _AdminDestination('Profile Controls', Icons.manage_accounts_rounded),
    _AdminDestination(
      'Expiry Warning',
      Icons.notifications_active_outlined,
    ),
    _AdminDestination('Support', Icons.support_agent_rounded),
    _AdminDestination('Crash Center', Icons.monitor_heart_rounded),
    _AdminDestination('Logs', Icons.history_rounded),

    // NEW
    _AdminDestination(
      'Account Deletions',
      Icons.delete_forever_rounded,
    ),
  ];

  static final List<_AdminDestination> _legacyDestinations = [
    for (var index = 0; index < _destinations.length; index++)
      if (index != 8) _destinations[index],
  ];

  List<_AdminDestination> get _activeDestinations =>
      _screens.length == _legacyDestinations.length
          ? _legacyDestinations
          : _destinations;

  static const List<int> _bottomToScreen = [0, 1, 2, 5, 6];

  int get _bottomIndex {
    final index = _bottomToScreen.indexOf(_selectedIndex);
    return index < 0 ? 4 : index;
  }

  @override
  Widget build(BuildContext context) {
    final isWide = MediaQuery.sizeOf(context).width >= 900;

    return Scaffold(
      key: _scaffoldKey,
      drawer: _SuperAdminDrawer(
        selectedIndex: _selectedIndex,
        destinations: _activeDestinations,
        onSelected: (index) {
          Navigator.pop(context);
          setState(() => _selectedIndex = index);
        },
        onLogout: _logout,
      ),
      body: Row(
        children: [
          if (isWide)
            SizedBox(
              width: 120,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final destinationHeight = _activeDestinations.length * 76.0;
                  final railHeight = destinationHeight > constraints.maxHeight
                      ? destinationHeight
                      : constraints.maxHeight;
                  return SingleChildScrollView(
                    child: SizedBox(
                      width: 120,
                      height: railHeight,
                      child: NavigationRail(
                        selectedIndex: _selectedIndex,
                        minWidth: 72,
                        groupAlignment: -1,
                        labelType: NavigationRailLabelType.selected,
                        onDestinationSelected: (index) {
                          setState(() => _selectedIndex = index);
                        },
                        destinations: [
                          for (final destination in _activeDestinations)
                            NavigationRailDestination(
                              icon: Icon(
                                destination.icon,
                                key: Key(
                                  'super-admin-rail-destination-'
                                  '${_activeDestinations.indexOf(destination)}',
                                ),
                              ),
                              label: Text(
                                destination.label,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          Expanded(
            child: HeroSafeIndexedStack(
              index: _selectedIndex,
              children: _screens,
            ),
          ),
        ],
      ),
      bottomNavigationBar: isWide
          ? null
          : BottomNavBar(
              selectedIndex: _bottomIndex,
              onSelected: (index) {
                setState(() => _selectedIndex = _bottomToScreen[index]);
              },
            ),
    );
  }

  Future<void> _logout() async {
    Navigator.pop(context);
    await FirebaseAuth.instance.signOut();
  }
}

class _AdminDestination {
  final String label;
  final IconData icon;

  const _AdminDestination(this.label, this.icon);
}

class _SuperAdminDrawer extends StatelessWidget {
  final int selectedIndex;
  final List<_AdminDestination> destinations;
  final ValueChanged<int> onSelected;
  final VoidCallback onLogout;

  const _SuperAdminDrawer({
    required this.selectedIndex,
    required this.destinations,
    required this.onSelected,
    required this.onLogout,
  });

  @override
  Widget build(BuildContext context) {
    final topPadding = MediaQuery.paddingOf(context).top;

    return Drawer(
      backgroundColor: const Color(0xfff8f5ff),
      child: Column(
        children: [
          Container(
            width: double.infinity,
            padding: EdgeInsets.fromLTRB(20, topPadding + 20, 20, 22),
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color(0xff8b3dff),
                  Color(0xff4f2bd9),
                  Color(0xff111a6b),
                ],
              ),
            ),
            child: const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CircleAvatar(
                  radius: 28,
                  backgroundColor: Colors.white,
                  child: Icon(
                    Icons.admin_panel_settings_rounded,
                    color: Color(0xff6d28d9),
                    size: 30,
                  ),
                ),
                SizedBox(height: 12),
                Text(
                  'Suneha Library',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 22,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                SizedBox(height: 4),
                Text(
                  'Super Admin Panel',
                  style: TextStyle(
                    color: Color(0xffddd6fe),
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView.separated(
              padding: const EdgeInsets.fromLTRB(12, 14, 12, 14),
              itemCount: destinations.length,
              separatorBuilder: (_, __) => const SizedBox(height: 4),
              itemBuilder: (context, index) {
                final destination = destinations[index];
                final selected = selectedIndex == index;

                return ListTile(
                  key: Key('super-admin-drawer-destination-$index'),
                  selected: selected,
                  selectedTileColor: const Color(0xffede9fe),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                  leading: Icon(
                    destination.icon,
                    color: selected
                        ? const Color(0xff6d28d9)
                        : const Color(0xff64748b),
                  ),
                  title: Text(
                    destination.label,
                    style: TextStyle(
                      color: selected
                          ? const Color(0xff4c1d95)
                          : const Color(0xff111827),
                      fontWeight: selected ? FontWeight.w900 : FontWeight.w700,
                    ),
                  ),
                  onTap: () => onSelected(index),
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            child: ListTile(
              key: const Key('account-deletion-requests'),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              tileColor: const Color(0xffffe7e7),
              leading: const Icon(
                Icons.delete_forever_rounded,
                color: Color(0xffdc2626),
              ),
              title: const Text(
                'Account Deletion Requests',
                style: TextStyle(
                  color: Color(0xff991b1b),
                  fontWeight: FontWeight.w900,
                ),
              ),
              subtitle: const Text(
                'Review account deletion requests',
                style: TextStyle(
                  color: Color(0xffb91c1c),
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
              onTap: () {
                Navigator.of(context).pop();

                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) =>
                    const AdminAccountDeletionRequestsScreen(),
                  ),
                );
              },
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
              child: ListTile(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
                tileColor: const Color(0xffffe7e7),
                leading: const Icon(
                  Icons.logout_rounded,
                  color: Color(0xffef4444),
                ),
                title: const Text(
                  'Logout',
                  style: TextStyle(
                    color: Color(0xff991b1b),
                    fontWeight: FontWeight.w900,
                  ),
                ),
                onTap: onLogout,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
