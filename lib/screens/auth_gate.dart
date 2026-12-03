import 'dart:async';

import '../widgets/startup_dashboard_skeleton.dart';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../super_admin/app/super_admin_bootstrap.dart';
import '../super_admin/data/firebase/super_admin_auth_service.dart';
import '../services/auth_service.dart';
import '../services/device_login_diagnostics.dart';
import '../services/device_registration_service.dart';
import '../services/friendly_error_message.dart';
import '../services/owner_setup_confirmation_service.dart';
import '../services/owner_session_debug_log.dart';
import '../services/owner_session_lifecycle_service.dart';
import 'app_control_gate.dart';
import 'device_access_gate.dart';
import 'device_revocation_gate.dart';
import 'login_screen.dart';
import 'main_navigation_screen.dart';
import 'manage_login_devices_screen.dart';
import 'subscription_access_gate.dart';
import 'owner_setup_resume_screen.dart';
import 'owner_authorization_gate.dart';
import '../services/owner_authorization_session.dart';
import 'subscription/subscription_plan_screen.dart';

class AuthGate extends StatefulWidget {
  const AuthGate({super.key});

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  static const Duration _roleCheckTimeout = Duration(seconds: 10);
  late final Stream<User?> _authStream;
  Future<SuperAdminAccessCheck>? _roleFuture;
  String? _roleUid;

  @override
  void initState() {
    super.initState();
    _authStream = FirebaseAuth.instance.authStateChanges();
  }

  Future<SuperAdminAccessCheck> _checkSuperAdmin(
    String uid,
    int generation,
  ) async {
    ownerSessionDebugLog(
      operation: 'super_admin_check',
      state: 'start',
      uid: uid,
      generation: generation,
    );
    try {
      final result = await SuperAdminAuthService.instance
          .checkCurrentUserSuperAdminAccess()
          .timeout(
            _roleCheckTimeout,
            // This never grants admin access. Owner setup must still verify
            // the same UID, including the existing offline cache guards.
            onTimeout: () => SuperAdminAccessCheck(
              uid: uid,
              email: FirebaseAuth.instance.currentUser?.email ?? '',
              documentExists: false,
              isActive: false,
              role: '',
              error: 'Super Admin access check timed out.',
            ),
          );
      ownerSessionDebugLog(
        operation: 'super_admin_check',
        state: 'end',
        uid: uid,
        generation: generation,
      );
      return result;
    } catch (error) {
      ownerSessionDebugLog(
        operation: 'super_admin_check',
        state: 'error',
        uid: uid,
        generation: generation,
        error: error,
      );
      rethrow;
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<User?>(
      stream: _authStream,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const StartupDashboardSkeleton();
        }

        final user = snapshot.data;

        if (user == null) {
          DeviceLoginDiagnostics.instance.record('auth_route', 'login_screen');
          _roleUid = null;
          _roleFuture = null;
          ownerSessionDebugLog(
            operation: 'auth_route',
            state: 'end',
            uid: null,
            generation: OwnerSessionDebugContext.generation,
          );
          return LoginScreen(
            initialMessage: AuthService.instance.takePostSignOutMessage(),
          );
        }

        final session = OwnerSessionLifecycleService.instance.captureCurrent();
        DeviceLoginDiagnostics.instance.observeOwner(user.uid);
        DeviceLoginDiagnostics.instance.record(
            'auth_route', 'authenticated_pending_gate',
            generation: session.generation,
            pending:
                AuthService.instance.requiresExplicitLoginDeviceVerification);
        ownerSessionDebugLog(
          operation: 'auth_route',
          state: 'start',
          uid: user.uid,
          generation: session.generation,
        );

        if (_roleUid != user.uid) {
          _roleUid = user.uid;
          _roleFuture = _checkSuperAdmin(user.uid, session.generation);
        }
        return _PendingExplicitLoginRecoveryGate(
          key: ValueKey('explicit-login-${user.uid}'),
          uid: user.uid,
          child: FutureBuilder<SuperAdminAccessCheck>(
            future: _roleFuture,
            key: ValueKey(user.uid),
            builder: (context, roleSnapshot) {
              if (roleSnapshot.connectionState == ConnectionState.waiting) {
                return const StartupDashboardSkeleton();
              }

              if (roleSnapshot.hasError) {
                return Scaffold(
                  body: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(
                        friendlyErrorMessage(
                          roleSnapshot.error,
                          fallback: 'Super Admin check failed.',
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ),
                );
              }

              final access = roleSnapshot.data;
              if (access?.allowed == true) {
                return const SuperAdminBootstrap();
              }

              // Agar user Firestore ke super_admins collection me registered nahi
              // hai, toh wo normal Library Owner hai. Email ke naam ya prefix
              // (jaise support.* ya admin.*) ki wajah se kisi bhi owner ko block
              // nahi kiya jana chahiye. Sabhi owners directly ownerFlow me jayenge.
              final ownerFlow = OwnerSetupCompletionGate(
                key: ValueKey(user.uid),
                uid: user.uid,
                child: AppControlGate(
                  sessionUid: user.uid,
                  sessionGeneration: session.generation,
                  child: const SubscriptionAccessGate(
                    child: DeviceRevocationGate(
                      child: DeviceAccessGate(
                        child: MainNavigationScreen(),
                      ),
                    ),
                  ),
                ),
              );
              if (!ownerAuthorizationRuntimeEnabled) return ownerFlow;
              return OwnerAuthorizationGate(
                session: AuthService.instance.authorizationSession,
                protectedBuilder: (_) => ownerFlow,
                renewalBuilder: (_) => OwnerRenewalRecoveryScreen(
                  openPlans: () async {
                    await Navigator.of(context).push(MaterialPageRoute<void>(
                      builder: (_) => const SubscriptionPlanScreen(),
                    ));
                  },
                  reauthorize: AuthService.instance.reauthorizeOwnerAfterRenewal,
                  signOut: () => AuthService.instance.cancelPendingExplicitLogin(),
                ),
              );
            },
          ),
        );
      },
    );
  }
}

class _PendingExplicitLoginRecoveryGate extends StatefulWidget {
  const _PendingExplicitLoginRecoveryGate({
    super.key,
    required this.uid,
    required this.child,
  });

  final String uid;
  final Widget child;

  @override
  State<_PendingExplicitLoginRecoveryGate> createState() =>
      _PendingExplicitLoginRecoveryGateState();
}

class _PendingExplicitLoginRecoveryGateState
    extends State<_PendingExplicitLoginRecoveryGate> {
  late Future<void> _future;

  @override
  void initState() {
    super.initState();
    _future = AuthService.instance.recoverPendingExplicitLogin();
  }

  @override
  void didUpdateWidget(covariant _PendingExplicitLoginRecoveryGate oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.uid != widget.uid) {
      _future = AuthService.instance.recoverPendingExplicitLogin();
    }
  }

  void _verificationCompleted() {
  if (!mounted) return;
  setState(() {
    _future = Future<void>.value();
    });
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<void>(
      future: _future,
      builder: (context, snapshot) {
        DeviceLoginDiagnostics.instance.record('pending_login_gate',
            snapshot.connectionState == ConnectionState.waiting
                ? 'waiting'
                : (snapshot.hasError ? 'failed' : 'child_allowed'),
            error: snapshot.error, mounted: mounted);
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const StartupDashboardSkeleton();
        }
        if (snapshot.hasError) {
          final error = snapshot.error;
          if (error is DeviceRegistrationException && error.isLimitReached) {
            return ManageLoginDevicesScreen(
              loadDevices:
                  DeviceRegistrationService.instance.listRegisteredDevices,
              removeDevice:
                  DeviceRegistrationService.instance.removeRegisteredDevice,
              retryRegistration: () =>
                  AuthService.instance.verifyExplicitLoginDevice(
                retry: true,
                keepAuthenticatedOnFailure: true,
              ),
              cancelLogin: AuthService.instance.cancelPendingExplicitLogin,
              onVerified: _verificationCompleted,
            );
          }
          return Scaffold(
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  friendlyErrorMessage(
                    snapshot.error,
                    fallback: 'Device verification failed.',
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
            ),
          );
        }
        return widget.child;
      },
    );
  }
}

class OwnerSetupCompletionGate extends StatefulWidget {
  const OwnerSetupCompletionGate({
    super.key,
    required this.uid,
    required this.child,
    this.resolver,
    this.backgroundRetryInterval = const Duration(minutes: 1),
    this.resolveTimeout = const Duration(seconds: 20),
  });

  final String uid;
  final Widget child;
  final OwnerSetupResolver? resolver;
  final Duration backgroundRetryInterval;
  final Duration resolveTimeout;

  @override
  State<OwnerSetupCompletionGate> createState() =>
      _OwnerSetupCompletionGateState();
}

class _OwnerSetupCompletionGateState extends State<OwnerSetupCompletionGate> {
  late OwnerSetupResolver _resolver;
  late Future<OwnerSetupDecision> _future;
  Timer? _backgroundRetry;
  bool _backgroundRefreshInFlight = false;
  int _requestVersion = 0;

  @override
  void initState() {
    super.initState();
    _resolver = widget.resolver ?? OwnerSetupConfirmationService.instance;
    _future = _resolve();
  }

  @override
  void didUpdateWidget(covariant OwnerSetupCompletionGate oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.uid != widget.uid || oldWidget.resolver != widget.resolver) {
      _backgroundRetry?.cancel();
      _backgroundRetry = null;
      _resolver = widget.resolver ?? OwnerSetupConfirmationService.instance;
      _future = _resolve();
    }
  }

  @override
  void dispose() {
    _backgroundRetry?.cancel();
    super.dispose();
  }

  Future<OwnerSetupDecision> _resolve() async {
    final requestVersion = ++_requestVersion;
    final uid = widget.uid;
    final generation = OwnerSessionDebugContext.generation;
    ownerSessionDebugLog(
      operation: 'setup_verification',
      state: 'start',
      uid: uid,
      generation: generation,
      mounted: mounted,
    );
    try {
      final decision =
          await _resolver.resolve(uid).timeout(widget.resolveTimeout);
      if (!mounted || requestVersion != _requestVersion) {
        ownerSessionDebugLog(
          operation: 'setup_verification',
          state: 'cancelled',
          uid: uid,
          generation: generation,
          mounted: mounted,
        );
        return decision;
      }
      _configureBackgroundRetry(decision);
      ownerSessionDebugLog(
        operation: 'setup_verification',
        state: 'end',
        uid: uid,
        generation: generation,
        mounted: mounted,
        details: <String, Object?>{
          'status': decision.status.name,
          'connectivity': decision.connectivity.name,
          'opensDashboard': decision.opensDashboard,
          'backgroundRefresh': decision.shouldRefreshInBackground,
          'accountStatus': decision.accountStatus,
        },
      );
      return decision;
    } catch (error) {
      ownerSessionDebugLog(
        operation: 'setup_verification',
        state: 'error',
        uid: uid,
        generation: generation,
        mounted: mounted,
        error: error,
      );
      rethrow;
    }
  }

  void _configureBackgroundRetry(OwnerSetupDecision decision) {
    if (!decision.shouldRefreshInBackground) {
      _backgroundRetry?.cancel();
      _backgroundRetry = null;
      return;
    }
    _backgroundRetry ??= Timer.periodic(
      widget.backgroundRetryInterval,
      (_) => _refreshInBackground(),
    );
  }

  Future<void> _refreshInBackground() async {
    if (_backgroundRefreshInFlight || !mounted) return;
    _backgroundRefreshInFlight = true;
    final requestVersion = ++_requestVersion;
    try {
      final decision =
          await _resolver.resolve(widget.uid).timeout(widget.resolveTimeout);
      if (!mounted || requestVersion != _requestVersion) return;
      _configureBackgroundRetry(decision);
      if (decision.status == OwnerSetupStatus.pending ||
          decision.status == OwnerSetupStatus.blocked ||
          decision.status == OwnerSetupStatus.noVerifiedCache) {
        setState(() {
          _future = Future.value(decision);
        });
      }
    } catch (error) {
      // Keep the resolved UI during a failed background refresh.
      ownerSessionDebugLog(
        operation: 'setup_background_refresh',
        state: 'error',
        uid: widget.uid,
        generation: OwnerSessionDebugContext.generation,
        mounted: mounted,
        error: error,
      );
    } finally {
      _backgroundRefreshInFlight = false;
    }
  }

  void _retry() {
    ownerSessionDebugLog(
      operation: 'setup_verification_retry',
      state: 'start',
      uid: widget.uid,
      generation: OwnerSessionDebugContext.generation,
      mounted: mounted,
    );
    setState(() {
      _future = _resolve();
    });
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<OwnerSetupDecision>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const StartupDashboardSkeleton();
        }

        final decision = snapshot.data ??
            const OwnerSetupDecision(
              status: OwnerSetupStatus.noVerifiedCache,
              connectivity: OwnerSetupConnectivity.serverUnavailable,
            );
        if (decision.opensDashboard) {
          return widget.child;
        }

// Setup incomplete hai to error screen dikhane ke bajay
// user ko uske incomplete setup par wapas bhejo.
        if (decision.status == OwnerSetupStatus.pending) {
          return OwnerSetupResumeScreen(
            uid: widget.uid,
          );
        }

        final content = _contentFor(decision);
        return Scaffold(
          body: SafeArea(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.sync_problem_rounded,
                      color: Color(0xffef4444),
                      size: 42,
                    ),
                    const SizedBox(height: 14),
                    Text(
                      content.title,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      snapshot.hasError
                          ? friendlyErrorMessage(
                              snapshot.error,
                              fallback: 'Account setup could not be verified.',
                            )
                          : content.message,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 18),
                    FilledButton.icon(
                      onPressed: _retry,
                      icon: const Icon(Icons.refresh_rounded),
                      label: Text(content.retryLabel),
                    ),
                    TextButton(
                      onPressed: () => AuthService.instance.signOut(),
                      child: const Text('Sign out'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _OwnerSetupGateContent {
  const _OwnerSetupGateContent({
    required this.title,
    required this.message,
    required this.retryLabel,
  });

  final String title;
  final String message;
  final String retryLabel;
}

_OwnerSetupGateContent _contentFor(OwnerSetupDecision decision) {
  switch (decision.status) {
    case OwnerSetupStatus.pending:
      return const _OwnerSetupGateContent(
        title: 'Setup confirmation is pending.',
        message: 'Please complete setup before opening the dashboard.',
        retryLabel: 'Retry setup confirmation',
      );
    case OwnerSetupStatus.blocked:
      return const _OwnerSetupGateContent(
        title: 'Account access is unavailable.',
        message:
            'This account cannot open the dashboard. Please contact support.',
        retryLabel: 'Check account status',
      );
    case OwnerSetupStatus.noVerifiedCache:
      if (decision.connectivity == OwnerSetupConnectivity.networkUnavailable) {
        return const _OwnerSetupGateContent(
          title: 'Internet connection required',
          message: 'Connect to the internet to finish account setup.',
          retryLabel: 'Retry',
        );
      }
      return const _OwnerSetupGateContent(
        title: 'Account setup could not be verified',
        message: 'The service is temporarily unavailable. Please try again.',
        retryLabel: 'Retry',
      );
    case OwnerSetupStatus.loading:
    case OwnerSetupStatus.confirmed:
    case OwnerSetupStatus.authenticatedOfflineWithVerifiedCache:
      return const _OwnerSetupGateContent(
        title: 'Checking account setup',
        message: 'Please wait while your account is verified.',
        retryLabel: 'Retry',
      );
  }
}
