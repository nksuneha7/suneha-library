import 'package:firebase_auth/firebase_auth.dart';

import '../widgets/startup_dashboard_skeleton.dart';
import 'package:flutter/material.dart';

import '../services/auth_service.dart';
import '../services/device_registration_service.dart';
import 'subscription_access_gate.dart';

class DeviceAccessGate extends StatefulWidget {
  const DeviceAccessGate({
    super.key,
    required this.child,
  });

  final Widget child;

  @override
  State<DeviceAccessGate> createState() => _DeviceAccessGateState();
}

class _DeviceAccessGateState extends State<DeviceAccessGate> {
  Future<Map<String, dynamic>>? _registrationFuture;
  String _registrationUid = '';

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncRegistration();
  }

  void _syncRegistration() {
    final access = SubscriptionAccessScope.of(context);
    final uid = FirebaseAuth.instance.currentUser?.uid.trim() ?? '';

    /*
     * Expired/read-only subscription ko Device Limit gate se
     * block nahi karna.
     *
     * Existing subscription/read-only behaviour preserve rahega.
     */
    if (!AuthService.instance.requiresExplicitLoginDeviceVerification ||
        !access.isLoaded ||
        !access.hasActiveAccess ||
        uid.isEmpty) {
      _registrationFuture = null;
      _registrationUid = '';
      return;
    }

    if (_registrationUid == uid && _registrationFuture != null) {
      return;
    }

    _registrationUid = uid;
    _registrationFuture = AuthService.instance.verifyExplicitLoginDevice();
  }

  void _retry() {
    final uid = FirebaseAuth.instance.currentUser?.uid.trim() ?? '';

    if (uid.isEmpty) {
      return;
    }

    setState(() {
      _registrationUid = uid;
      _registrationFuture =
          AuthService.instance.verifyExplicitLoginDevice(retry: true);
    });
  }

  @override
  Widget build(BuildContext context) {
    final access = SubscriptionAccessScope.of(context);

    if (!access.isLoaded) {
      return const StartupDashboardSkeleton();
    }

    /*
     * Subscription active nahi hai to existing app/read-only
     * flow ko unchanged rehne do.
     */
    if (!access.hasActiveAccess ||
        !AuthService.instance.requiresExplicitLoginDeviceVerification) {
      return widget.child;
    }

    final future = _registrationFuture;

    if (future == null) {
      return const StartupDashboardSkeleton();
    }

    return FutureBuilder<Map<String, dynamic>>(
      future: future,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const StartupDashboardSkeleton();
        }

        if (!snapshot.hasError) {
          return widget.child;
        }

        final error = snapshot.error;

        final deviceError = error is DeviceRegistrationException
            ? error
            : const DeviceRegistrationException(
                'Device could not be verified. Please try again.',
              );

        final limitReached = deviceError.isLimitReached;

        return Scaffold(
          body: SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxWidth: 460,
                  ),
                  child: Card(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            limitReached
                                ? Icons.devices_other_rounded
                                : Icons.sync_problem_rounded,
                            size: 52,
                            color: limitReached
                                ? const Color(0xffdc2626)
                                : const Color(0xfff59e0b),
                          ),
                          const SizedBox(height: 16),
                          Text(
                            limitReached
                                ? 'Device limit reached'
                                : 'Device verification failed',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            deviceError.message,
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 20),
                          if (!limitReached)
                            FilledButton.icon(
                              onPressed: _retry,
                              icon: const Icon(
                                Icons.refresh_rounded,
                              ),
                              label: const Text('Try again'),
                            ),
                          const SizedBox(height: 8),
                          TextButton.icon(
                            onPressed: () {
                              AuthService.instance.signOut();
                            },
                            icon: const Icon(
                              Icons.logout_rounded,
                            ),
                            label: const Text('Sign out'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
