import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';

import '../services/auth_service.dart';
import '../services/device_registration_service.dart';
import '../services/device_login_diagnostics.dart';
import '../widgets/startup_dashboard_skeleton.dart';
import 'subscription_access_gate.dart';

class DeviceRevocationGate extends StatefulWidget {
  const DeviceRevocationGate({
    super.key,
    required this.child,
    this.validateDevice,
    this.signOutRevokedDevice,
    this.signOutInvalidSession,
    this.currentUid,
    this.retryDelay,
  });

  final Widget child;
  final Future<bool> Function()? validateDevice;
  final Future<void> Function()? signOutRevokedDevice;
  final Future<void> Function()? signOutInvalidSession;
  final String? Function()? currentUid;
  final Duration? retryDelay;

  @override
  State<DeviceRevocationGate> createState() => _DeviceRevocationGateState();
}

class _DeviceRevocationGateState extends State<DeviceRevocationGate>
    with WidgetsBindingObserver {
  Future<void>? _validationInFlight;
  String? _validatedUid;
  bool _initialValidationComplete = false;
  bool _initialValidationFailed = false;
  bool _revoked = false;
  bool _invalidSession = false;

  String get _currentUid => (widget.currentUid?.call() ??
          FirebaseAuth.instance.currentUser?.uid ??
          '')
      .trim();

  Future<bool> Function() get _validate => widget.validateDevice == null
      ? DeviceRegistrationService.instance.validateCurrentDeviceAccess
      : widget.validateDevice!;

  Future<void> Function() get _signOut => widget.signOutRevokedDevice == null
      ? AuthService.instance.signOutRevokedDevice
      : widget.signOutRevokedDevice!;

  Future<void> Function() get _signOutInvalid =>
      widget.signOutInvalidSession == null
          ? AuthService.instance.signOutInvalidSession
          : widget.signOutInvalidSession!;

  Duration get _effectiveRetryDelay =>
      widget.retryDelay ??
      (widget.validateDevice != null
          ? Duration.zero
          : const Duration(milliseconds: 1500));

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncInitialValidation();
  }

  @override
  void didUpdateWidget(covariant DeviceRevocationGate oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.currentUid != widget.currentUid ||
        oldWidget.validateDevice != widget.validateDevice) {
      _validatedUid = null;
      _initialValidationComplete = false;
      _initialValidationFailed = false;
      _revoked = false;
      _invalidSession = false;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _syncInitialValidation() {
    final uid = _currentUid;

    if (uid.isEmpty) {
      _validatedUid = null;
      _initialValidationComplete = true;
      return;
    }

    // ── Subscription expired / read-only guard ──────────────────────────────
    // Jab subscription active nahi hai (expired ya trial khatam) tab device
    // revocation check karna galat hai kyunki:
    //   1. Expired subscription par backend device register karne se mana
    //      karta hai, isliye device Firestore me hoti hi nahi.
    //   2. Device nahi milne se "revoked" samajh kar logout karna user ko
    //      renewal screen tak pahunchne se rokta hai — ek deadlock ban jata
    //      hai.
    // Fix: Inactive subscription par revocation gate transparent ho jata hai;
    // SubscriptionAccessGate aur dashboard ka expiry banner renewal handle
    // karte hain.
    // NOTE: Jab subscription dobara active hoti hai (plan renew ke baad),
    // didChangeDependencies re-fire hoti hai, guard bypass hota hai, aur
    // normal device validation fir se start hoti hai.
    final access =
        context.getInheritedWidgetOfExactType<SubscriptionAccessScope>()?.access;
    if (access != null && access.isLoaded && !access.hasActiveAccess) {
      if (!_initialValidationComplete) {
        setState(() {
          _initialValidationComplete = true;
          _initialValidationFailed = false;
          _revoked = false;
        });
      }
      // _validatedUid ko uid set mat karo taaki jab subscription active ho
      // jaye, validation fir se trigger ho.
      return;
    }
    // ────────────────────────────────────────────────────────────────────────

    if (_validatedUid == uid) return;
    _validatedUid = uid;
    _initialValidationComplete = false;
    _initialValidationFailed = false;
    unawaited(_runValidation(uid));
  }

  Future<void> _runValidation(String uid) {
    final current = _validationInFlight;
    if (current != null) return current;

    late final Future<void> tracked;
    tracked = DeviceLoginDiagnostics.instance
        .trace(() => _validateDevice(uid))
        .whenComplete(() {
      if (identical(_validationInFlight, tracked)) {
        _validationInFlight = null;
      }
    });
    _validationInFlight = tracked;
    return tracked;
  }

  Future<void> _validateDevice(String uid) async {
    final diagnostic = DeviceLoginDiagnostics.instance.current;
    if (kDebugMode) {
      final access = context
          .getInheritedWidgetOfExactType<SubscriptionAccessScope>()
          ?.access;
      DeviceLoginDiagnostics.instance.record(
          'revocation_gate', 'validation_started',
          trace: diagnostic,
          classification: access?.status,
          readOnly: access?.isReadOnly,
          active: access?.hasActiveAccess);
    }
    try {
      var active = await _validate();
      DeviceLoginDiagnostics.instance.record(
          'revocation_gate', 'validation_returned',
          trace: diagnostic,
          active: active,
          mounted: mounted,
          ownerMatches: mounted && _currentUid == uid);
      if (!mounted || _currentUid != uid) return;
      if (!active && _effectiveRetryDelay > Duration.zero) {
        await Future.delayed(_effectiveRetryDelay);
        if (!mounted || _currentUid != uid) return;
        active = await _validate();
        DeviceLoginDiagnostics.instance.record(
            'revocation_gate', 'validation_retry_returned',
            trace: diagnostic,
            active: active,
            mounted: mounted,
            ownerMatches: mounted && _currentUid == uid);
        if (!mounted || _currentUid != uid) return;
      }
      if (!active) {
        setState(() {
          _revoked = true;
          _initialValidationComplete = true;
        });
        await _signOut();
        return;
      }
      _initialValidationFailed = false;
    } on DeviceRegistrationException catch (error) {
      DeviceLoginDiagnostics.instance.record(
          'revocation_gate', 'validation_failed',
          trace: diagnostic,
          error: error,
          code: error.code,
          reason: error.reason,
          mounted: mounted,
          ownerMatches: mounted && _currentUid == uid);
      if (error.code == 'unauthenticated') {
        if (mounted && _currentUid == uid) {
          setState(() => _invalidSession = true);
        }
        await _signOutInvalid();
      }
      _recordInitialValidationFailure(uid);
      // A failed network/callable check is not proof of revocation. Keep the
      // current session and retry on the next meaningful resume.
    } catch (error) {
      DeviceLoginDiagnostics.instance.record(
          'revocation_gate', 'validation_failed',
          trace: diagnostic, error: error, mounted: mounted);
      // Unknown validation failures are also not proof of revocation.
      _recordInitialValidationFailure(uid);
    } finally {
      if (mounted && _currentUid == uid && !_revoked) {
        setState(() => _initialValidationComplete = true);
      }
    }
  }

  void _recordInitialValidationFailure(String uid) {
    if (mounted && _currentUid == uid && !_initialValidationComplete) {
      _initialValidationFailed = true;
    }
  }

  void _retryValidation() {
    final uid = _currentUid;
    if (uid.isEmpty || _validationInFlight != null) return;
    setState(() {
      _initialValidationComplete = false;
      _initialValidationFailed = false;
    });
    unawaited(_runValidation(uid));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed || _revoked) return;
    final uid = _currentUid;
    if (uid.isEmpty) return;
    // App resume par bhi expired subscription users ko revocation check se
    // exempt rakho — same logic as _syncInitialValidation.
    final access =
        context.getInheritedWidgetOfExactType<SubscriptionAccessScope>()?.access;
    if (access != null && access.isLoaded && !access.hasActiveAccess) return;
    unawaited(_runValidation(uid));
  }

  @override
  Widget build(BuildContext context) {
    if (_invalidSession) return const StartupDashboardSkeleton();
    if (!_initialValidationComplete) return const StartupDashboardSkeleton();
    if (!_revoked &&
        _initialValidationFailed &&
        !SubscriptionAccessScope.of(context).hasActiveAccess) {
      return Scaffold(
        body: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'Device access could not be verified. Please check your connection and try again.',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: _retryValidation,
                    child: const Text('Retry'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }
    if (!_revoked) return widget.child;

    return const Scaffold(
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.phonelink_erase_rounded,
                  size: 52,
                  color: Color(0xffdc2626),
                ),
                SizedBox(height: 16),
                Text(
                  'Device Removed',
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                SizedBox(height: 10),
                Text(
                  'This device is no longer registered with your account. Please sign in again to continue.',
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
