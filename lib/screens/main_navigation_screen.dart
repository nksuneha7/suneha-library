import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

import '../services/trusted_time_service.dart';
import '../widgets/startup_dashboard_skeleton.dart';

import 'add_expenses_screen.dart';
import 'add_student_screen.dart';
import 'dashboard_screen.dart';
import 'pending_fee_screen.dart';
import 'profile_screen.dart';
import 'subscription_access_gate.dart';
import 'student_list_screen.dart';

class MainNavigationScreen extends StatefulWidget {
  const MainNavigationScreen({super.key});

  @override
  State<MainNavigationScreen> createState() => _MainNavigationScreenState();
}

class _MainNavigationScreenState extends State<MainNavigationScreen> {
  int currentIndex = 0;

  bool? _dashboardStartupState;
  final ValueNotifier<int> _payFeeRefreshSignal = ValueNotifier<int>(0);

  late final List<Widget> screens = [
    DashboardScreen(onStartupStateChanged: _onDashboardStartupStateChanged),
    PendingFeeScreen(refreshSignal: _payFeeRefreshSignal),
    const AddExpensesScreen(),
    const StudentListScreen(),
    const ProfileScreen(),
  ];

  @override
  void dispose() {
    _payFeeRefreshSignal.dispose();
    super.dispose();
  }

  void _onDashboardStartupStateChanged(bool? ready) {
    if (!mounted || _dashboardStartupState == ready) return;
    setState(() => _dashboardStartupState = ready);
  }

  Future<void> openAddStudent() async {
    await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => const AddStudentScreen(),
      ),
    );
  }

  void openTab(int index) {
    final switchingToPayFee = index == 1 && currentIndex != 1;
    final switchingToProfile = index == 4 && currentIndex != 4;
    setState(() {
      currentIndex = index;
    });
    if (switchingToPayFee) {
      _payFeeRefreshSignal.value++;
    }
    if (switchingToProfile &&
        Firebase.apps.isNotEmpty &&
        !TrustedTimeService.instance.isVerified) {
      unawaited(
        TrustedTimeService.instance
            .refresh()
            .catchError((_) => DateTime.utc(1970)),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomSafe = MediaQuery.of(context).padding.bottom;
    final isSmallWidth = MediaQuery.of(context).size.width < 380;
    final isReadOnly = SubscriptionAccessScope.of(context).isReadOnly;

    return Scaffold(
      backgroundColor: const Color(0xffeef4ff),
      resizeToAvoidBottomInset: false,
      body: Stack(
        fit: StackFit.expand,
        children: [
          Offstage(
            offstage: _dashboardStartupState == null,
            child: IndexedStack(
              index: currentIndex,
              children: screens,
            ),
          ),
          if (_dashboardStartupState == null) const StartupDashboardSkeleton(),
        ],
      ),
      floatingActionButton:
          _dashboardStartupState == true && currentIndex == 0 && !isReadOnly
              ? Padding(
                  padding: EdgeInsets.only(
                    bottom: bottomSafe > 0 ? 22 : 18,
                  ),
                  child: FloatingActionButton.extended(
                    heroTag: 'add_student',
                    onPressed: openAddStudent,
                    backgroundColor: const Color(0xff7c3aed),
                    foregroundColor: Colors.white,
                    elevation: 10,
                    icon: const Icon(Icons.person_add_rounded),
                    label: const Text(
                      'Add Student',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                )
              : null,
      floatingActionButtonLocation: FloatingActionButtonLocation.endFloat,
      bottomNavigationBar: _dashboardStartupState != true ||
              MediaQuery.of(context).viewInsets.bottom > 0
          ? null
          : SafeArea(
              top: false,
              child: Container(
                height: isSmallWidth ? 78 : 84,
                padding: const EdgeInsets.only(bottom: 6),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(28),
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.14),
                      blurRadius: 20,
                      offset: const Offset(0, -6),
                    ),
                  ],
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    _navItem(0, Icons.home_rounded, 'Home', isSmallWidth),
                    _navItem(1, Icons.currency_rupee_rounded, 'Pay Fee',
                        isSmallWidth),
                    _navItem(2, Icons.account_balance_wallet_rounded, 'Expense',
                        isSmallWidth),
                    _navItem(3, Icons.groups_rounded, 'Students', isSmallWidth),
                    _navItem(4, Icons.person_rounded, 'Profile', isSmallWidth),
                  ],
                ),
              ),
            ),
    );
  }

  Widget _navItem(int index, IconData icon, String label, bool isSmallWidth) {
    final isSelected = currentIndex == index;

    return Expanded(
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: () => openTab(index),
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: isSmallWidth ? 2 : 4,
              vertical: 4,
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOut,
                  padding: EdgeInsets.all(isSmallWidth ? 7 : 9),
                  decoration: BoxDecoration(
                    color: isSelected
                        ? const Color(0xffede9fe)
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Icon(
                    icon,
                    size: isSmallWidth ? 23 : 26,
                    color: isSelected
                        ? const Color(0xff5b21b6)
                        : const Color(0xff334155),
                  ),
                ),
                const SizedBox(height: 3),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: isSmallWidth ? 10.5 : 12,
                      fontWeight:
                          isSelected ? FontWeight.w900 : FontWeight.w700,
                      color: isSelected
                          ? const Color(0xff5b21b6)
                          : const Color(0xff475569),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
