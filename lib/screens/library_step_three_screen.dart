import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

import '../services/owner_session_lifecycle_service.dart';
import '../services/trusted_time_service.dart';
import 'app_control_gate.dart';
import 'main_navigation_screen.dart';
import 'subscription_access_gate.dart';

class LibraryStepThreeScreen extends StatefulWidget {
  final String libraryName;
  final String ownerName;
  final VoidCallback? onPrewarmTrustedTime;
  final Future<void> Function()? ensureTrustedTime;
  final WidgetBuilder? dashboardBuilder;

  const LibraryStepThreeScreen({
    super.key,
    required this.libraryName,
    required this.ownerName,
    this.onPrewarmTrustedTime,
    this.ensureTrustedTime,
    this.dashboardBuilder,
  });

  @override
  State<LibraryStepThreeScreen> createState() => _LibraryStepThreeScreenState();
}

class _LibraryStepThreeScreenState extends State<LibraryStepThreeScreen> {
  static const Duration _preNavigationSyncTimeout = Duration(seconds: 6);
  bool _openingDashboard = false;

  @override
  void initState() {
    super.initState();
    (widget.onPrewarmTrustedTime ?? _defaultPrewarmTrustedTime)();
  }

  void _defaultPrewarmTrustedTime() {
    if (Firebase.apps.isEmpty || TrustedTimeService.instance.isVerified) {
      return;
    }
    unawaited(
      TrustedTimeService.instance
          .refresh()
          .catchError((_) => DateTime.utc(1970)),
    );
  }

  Future<void> _defaultEnsureTrustedTime() async {
    if (Firebase.apps.isEmpty || TrustedTimeService.instance.isVerified) {
      return;
    }
    try {
      await TrustedTimeService.instance
          .ensureFreshUtc()
          .timeout(_preNavigationSyncTimeout);
    } catch (_) {
      // Fall back cleanly to Dashboard/SubscriptionAccessGate recovery.
    }
  }

  Future<void> _goToDashboard() async {
    if (_openingDashboard) return;
    final needsSync = widget.ensureTrustedTime != null ||
        (Firebase.apps.isNotEmpty && !TrustedTimeService.instance.isVerified);
    if (needsSync) {
      setState(() => _openingDashboard = true);
      try {
        await (widget.ensureTrustedTime ?? _defaultEnsureTrustedTime)();
      } finally {
        if (mounted) {
          setState(() => _openingDashboard = false);
        }
      }
    }
    if (!mounted) return;
    Navigator.pushAndRemoveUntil(
      context,
      MaterialPageRoute(
        builder: widget.dashboardBuilder ?? _buildPostSetupDashboard,
      ),
      (route) => false,
    );
  }

  Widget _buildPostSetupDashboard(BuildContext context) {
    final session = OwnerSessionLifecycleService.instance.captureCurrent();
    final sessionUid =
        session.uid ?? FirebaseAuth.instance.currentUser?.uid.trim();
    return AppControlGate(
      sessionUid: sessionUid,
      sessionGeneration: session.generation,
      child: const SubscriptionAccessGate(
        child: MainNavigationScreen(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.of(context).size.width;
    final cardWidth = width > 520 ? 460.0 : double.infinity;

    return Scaffold(
      body: Container(
        width: double.infinity,
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [
              Color(0xff312e81),
              Color(0xff6d28d9),
              Color(0xff9333ea),
              Color(0xffec4899),
            ],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
        ),
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(18),
              child: Container(
                width: cardWidth,
                padding: const EdgeInsets.all(26),
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.16),
                  borderRadius: BorderRadius.circular(32),
                  border: Border.all(
                    color: Colors.white.withOpacity(0.24),
                  ),
                  boxShadow: const [
                    BoxShadow(
                      color: Colors.black26,
                      blurRadius: 24,
                      offset: Offset(0, 12),
                    ),
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      height: 112,
                      width: 112,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Colors.white.withOpacity(0.18),
                        border: Border.all(
                          color: Colors.white.withOpacity(0.28),
                          width: 1.4,
                        ),
                      ),
                      child: const Icon(
                        Icons.check_circle_rounded,
                        size: 70,
                        color: Colors.white,
                      ),
                    ),

                    const SizedBox(height: 24),

                    const Text(
                      'Congratulations!',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 31,
                        fontWeight: FontWeight.w900,
                        color: Colors.white,
                      ),
                    ),

                    const SizedBox(height: 10),

                    Text(
                      'Your Grow Lib workspace is ready.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Colors.white.withOpacity(0.90),
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                      ),
                    ),

                    const SizedBox(height: 14),

                    Text(
                      '${widget.ownerName}, your library account has been created successfully. You can now manage students, seats, fees, expenses, alerts and reports from your dashboard.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Colors.white.withOpacity(0.74),
                        fontSize: 15,
                        height: 1.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),

                    const SizedBox(height: 20),

                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.14),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: Colors.white.withOpacity(0.20),
                        ),
                      ),
                      child: Row(
                        children: [
                          const CircleAvatar(
                            backgroundColor: Colors.white,
                            child: Icon(
                              Icons.local_library_rounded,
                              color: Color(0xff6d28d9),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Library Name',
                                  style: TextStyle(
                                    color: Colors.white70,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  widget.libraryName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w900,
                                    fontSize: 16,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 26),

                    SizedBox(
                      width: double.infinity,
                      height: 58,
                      child: ElevatedButton.icon(
                        onPressed: _openingDashboard ? null : _goToDashboard,
                        icon: _openingDashboard
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2.2,
                                  color: Color(0xff6d28d9),
                                ),
                              )
                            : const Icon(Icons.dashboard_rounded),
                        label: Text(
                          _openingDashboard
                              ? 'Preparing Dashboard...'
                              : 'Go to Dashboard',
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.white,
                          foregroundColor: const Color(0xff6d28d9),
                          elevation: 10,
                          shadowColor: Colors.black26,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(19),
                          ),
                        ),
                      ),
                    ),

                    const SizedBox(height: 12),

                    Text(
                      'Start managing your library smarter and faster.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Colors.white.withOpacity(0.68),
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}