import 'dart:async';

import 'package:flutter/material.dart';

import '../widgets/startup_dashboard_skeleton.dart';

import '../services/subscription_access_service.dart';

class SubscriptionAccessScope extends InheritedWidget {
  final SubscriptionAccessState access;

  const SubscriptionAccessScope({
    super.key,
    required this.access,
    required super.child,
  });

  static SubscriptionAccessState of(BuildContext context) {
    return context
            .dependOnInheritedWidgetOfExactType<SubscriptionAccessScope>()
            ?.access ??
        SubscriptionAccessState.loading();
  }

  @override
  bool updateShouldNotify(covariant SubscriptionAccessScope oldWidget) {
    return oldWidget.access.isLoaded != access.isLoaded ||
        oldWidget.access.isReadOnly != access.isReadOnly ||
        oldWidget.access.hasActiveAccess != access.hasActiveAccess ||
        oldWidget.access.status != access.status ||
        oldWidget.access.planName != access.planName ||
        oldWidget.access.endDate != access.endDate ||
        oldWidget.access.isTimeVerified != access.isTimeVerified ||
        oldWidget.access.trustedNowUtc != access.trustedNowUtc;
  }
}

class SubscriptionAccessGate extends StatefulWidget {
  final Widget child;

  const SubscriptionAccessGate({
    super.key,
    required this.child,
    this.accessStream,
    this.initialLoadTimeout = const Duration(seconds: 5),
  });

  final Stream<SubscriptionAccessState>? accessStream;
  final Duration initialLoadTimeout;

  @override
  State<SubscriptionAccessGate> createState() => _SubscriptionAccessGateState();
}

class _SubscriptionAccessGateState extends State<SubscriptionAccessGate> {
  late Stream<SubscriptionAccessState> _stream;
  SubscriptionAccessState? _resolvedAccess;
  int _retryVersion = 0;

  @override
  void initState() {
    super.initState();
    _bind();
  }

  void _bind() {
    _stream = (widget.accessStream ??
            SubscriptionAccessService.instance.watchAccess())
        .timeout(widget.initialLoadTimeout, onTimeout: (sink) {
      if (_resolvedAccess != null) return;
      sink.addError(
          TimeoutException('Subscription access could not be loaded.'));
      sink.close();
    });
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<SubscriptionAccessState>(
      key: ValueKey(_retryVersion),
      stream: _stream,
      builder: (context, snapshot) {
        if (snapshot.data?.isLoaded == true) {
          _resolvedAccess = snapshot.data;
        }
        if (_resolvedAccess == null) {
          if (snapshot.hasError ||
              snapshot.connectionState == ConnectionState.done) {
            return Scaffold(
              body: SafeArea(
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.cloud_off_rounded, size: 44),
                        const SizedBox(height: 14),
                        const Text(
                            'Access could not be verified. Please check your internet connection and try again.',
                            textAlign: TextAlign.center),
                        const SizedBox(height: 16),
                        FilledButton.icon(
                          onPressed: () => setState(() {
                            _bind();
                            _retryVersion++;
                          }),
                          icon: const Icon(Icons.refresh_rounded),
                          label: const Text('Retry'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          }
          return const StartupDashboardSkeleton();
        }
        final access = _resolvedAccess!;

        return SubscriptionAccessScope(
          access: access,
          child: widget.child,
        );
      },
    );
  }
}
