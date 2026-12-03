import 'dart:async';
import 'package:flutter/material.dart';

import '../services/owner_authorization_session.dart';

/// Protected children are constructed only AFTER live server validation. This
/// gate is wired after Super Admin routing and remains disabled in AuthGate.
class OwnerAuthorizationGate extends StatefulWidget {
  const OwnerAuthorizationGate(
      {super.key,
      required this.session,
      required this.protectedBuilder,
      required this.renewalBuilder});
  final OwnerAuthorizationSession session;
  final WidgetBuilder protectedBuilder;
  final WidgetBuilder renewalBuilder;

  @override
  State<OwnerAuthorizationGate> createState() => _OwnerAuthorizationGateState();
}

class _OwnerAuthorizationGateState extends State<OwnerAuthorizationGate>
    with WidgetsBindingObserver {
  late Future<void> _validation;
  Timer? _expiryCheck;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.session.addListener(_changed);
    _validation = _validate();
    _expiryCheck = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted &&
          !widget.session.usable &&
          widget.session.phase != OwnerAuthorizationPhase.pending) {
        setState(() {});
      }
    });
  }

  Future<void> _validate() => widget.session.usable
      ? widget.session.validate()
      : widget.session.restore();

  void _changed() {
    if (mounted) setState(() {});
  }

  void _retry() => setState(() => _validation = _validate());

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _retry();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.session.removeListener(_changed);
    _expiryCheck?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<void>(
        future: _validation,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Scaffold(
                body: Center(child: CircularProgressIndicator()));
          }
          if (snapshot.hasError || !widget.session.usable) {
            return Scaffold(
                body: Center(
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Text(
                  'Device authorization required. Please retry or sign in again.'),
              TextButton(onPressed: _retry, child: const Text('Retry'))
            ])));
          }
          return widget.session.protectedAccess
              ? widget.protectedBuilder(context)
              : widget.renewalBuilder(context);
        },
      );
}

/// No OwnerProfileRepository, Dashboard, device listing, or library subscription
/// is mounted. Purchase success cannot change this route's authorization state.
class OwnerRenewalRecoveryScreen extends StatefulWidget {
  const OwnerRenewalRecoveryScreen(
      {super.key,
      required this.openPlans,
      required this.reauthorize,
      required this.signOut});
  final Future<void> Function() openPlans;
  final Future<void> Function() reauthorize;
  final Future<void> Function() signOut;

  @override
  State<OwnerRenewalRecoveryScreen> createState() =>
      _OwnerRenewalRecoveryScreenState();
}

class _OwnerRenewalRecoveryScreenState
    extends State<OwnerRenewalRecoveryScreen> {
  bool _busy = false;
  String? _message;

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      await action();
      if (mounted) {
        setState(() =>
            _message = 'Authorization checked. Please retry to continue.');
      }
    } catch (_) {
      if (mounted) {
        setState(() => _message =
            'Unable to complete recovery. Please retry or sign in again.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Subscription renewal')),
        body: Center(
            child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const Text(
                      'Renew your subscription, then verify this device to continue.'),
                  if (_message != null) Text(_message!),
                  TextButton(
                      onPressed: _busy ? null : () => _run(widget.openPlans),
                      child: const Text('View renewal plans')),
                  TextButton(
                      onPressed: _busy ? null : () => _run(widget.reauthorize),
                      child: const Text('Check renewal and verify device')),
                  TextButton(
                      onPressed: _busy ? null : () => _run(widget.signOut),
                      child: const Text('Sign out')),
                ]))),
      );
}
