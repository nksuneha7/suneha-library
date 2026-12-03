import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my123/screens/subscription_access_gate.dart';
import 'package:my123/services/subscription_access_service.dart';
import 'package:my123/widgets/startup_dashboard_skeleton.dart';

void main() {
  testWidgets(
      'startup skeleton has no data, spinner or navigation at narrow widths',
      (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester
        .pumpWidget(const MaterialApp(home: StartupDashboardSkeleton()));
    expect(find.byType(StartupDashboardSkeleton), findsOneWidget);
    expect(find.byType(Text), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(tester.widget<Scaffold>(find.byType(Scaffold)).bottomNavigationBar,
        isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'subscription startup hides shell and reuses listener across rebuilds',
      (tester) async {
    var listens = 0;
    var mounts = 0;
    final stream = StreamController<SubscriptionAccessState>(
      onListen: () => listens++,
    );
    addTearDown(stream.close);
    Widget app() => MaterialApp(
          home: SubscriptionAccessGate(
            accessStream: stream.stream,
            child: _MainShell(onMount: () => mounts++),
          ),
        );
    await tester.pumpWidget(app());
    expect(find.byType(StartupDashboardSkeleton), findsOneWidget);
    expect(find.text('Home'), findsNothing);
    expect(mounts, 0);
    await tester.pumpWidget(app());
    expect(listens, 1);
    stream.add(SubscriptionAccessState.readOnly());
    await tester.pumpAndSettle();
    expect(find.byType(StartupDashboardSkeleton), findsNothing);
    expect(find.text('Dashboard'), findsOneWidget);
    expect(find.text('Home'), findsOneWidget);
    expect(mounts, 1);
    stream.add(SubscriptionAccessState.readOnly());
    await tester.pump();
    expect(mounts, 1);
    expect(listens, 1);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
      'missing subscription event exits skeleton with retry and no shell',
      (tester) async {
    final stream = StreamController<SubscriptionAccessState>();
    addTearDown(stream.close);
    await tester.pumpWidget(MaterialApp(
      home: SubscriptionAccessGate(
        initialLoadTimeout: const Duration(milliseconds: 20),
        accessStream: stream.stream,
        child: const Text('Dashboard'),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 25));
    expect(find.byType(StartupDashboardSkeleton), findsNothing);
    expect(find.text('Retry'), findsOneWidget);
    expect(find.text('Dashboard'), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('resolved active access survives a later stream error',
      (tester) async {
    final stream = StreamController<SubscriptionAccessState>();
    addTearDown(stream.close);
    await tester.pumpWidget(MaterialApp(
      home: SubscriptionAccessGate(
        accessStream: stream.stream,
        child: const _AccessProbe(),
      ),
    ));

    stream.add(_access(status: 'active'));
    await tester.pump();
    expect(find.text('Dashboard active'), findsOneWidget);

    stream.addError(Exception('temporary network error'));
    await tester.pump();
    expect(find.text('Dashboard active'), findsOneWidget);
    expect(find.text('Dashboard read-only'), findsNothing);
    expect(find.byType(StartupDashboardSkeleton), findsNothing);
    expect(find.text('Retry'), findsNothing);
  });

  testWidgets('initial subscription error shows retry without dashboard',
      (tester) async {
    final stream = StreamController<SubscriptionAccessState>();
    addTearDown(stream.close);
    await tester.pumpWidget(MaterialApp(
      home: SubscriptionAccessGate(
        accessStream: stream.stream,
        child: const _AccessProbe(),
      ),
    ));

    stream.addError(Exception('offline'));
    await tester.pump();
    expect(find.text('Retry'), findsOneWidget);
    expect(find.textContaining('Dashboard'), findsNothing);
  });

  testWidgets('resolved read-only access stays read-only after stream error',
      (tester) async {
    final stream = StreamController<SubscriptionAccessState>();
    addTearDown(stream.close);
    await tester.pumpWidget(MaterialApp(
      home: SubscriptionAccessGate(
        accessStream: stream.stream,
        child: const _AccessProbe(),
      ),
    ));

    stream.add(SubscriptionAccessState.readOnly());
    await tester.pump();
    stream.addError(Exception('temporary network error'));
    await tester.pump();
    expect(find.text('Dashboard read-only'), findsOneWidget);
  });

  testWidgets('expired access remains read-only', (tester) async {
    final stream = StreamController<SubscriptionAccessState>();
    addTearDown(stream.close);
    await tester.pumpWidget(MaterialApp(
      home: SubscriptionAccessGate(
        accessStream: stream.stream,
        child: const _AccessProbe(),
      ),
    ));

    stream.add(_access(status: 'active', expired: true));
    await tester.pump();
    expect(find.text('Dashboard read-only'), findsOneWidget);
  });

  testWidgets(
      'late verified emission after initial timeout unlocks active access',
      (tester) async {
    final stream = StreamController<SubscriptionAccessState>();
    addTearDown(stream.close);
    await tester.pumpWidget(MaterialApp(
      home: SubscriptionAccessGate(
        initialLoadTimeout: const Duration(milliseconds: 20),
        accessStream: stream.stream,
        child: const _AccessProbe(),
      ),
    ));

    // Initial emission arrives before 20ms timeout without verified time.
    stream.add(
      SubscriptionAccessState.fromMap(
        {
          'status': 'trial',
          'planName': 'Trial Plan',
          'endDate': DateTime.utc(2026, 1, 15),
        },
        trustedNowUtc: null,
      ),
    );
    await tester.pump();
    expect(find.text('Dashboard read-only'), findsOneWidget);

    // Timeout window elapses cleanly once resolved.
    await tester.pump(const Duration(milliseconds: 35));
    expect(find.text('Dashboard read-only'), findsOneWidget);

    // Later server time verification updates scope to active immediately.
    stream.add(_access(status: 'trial'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Dashboard active'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}

SubscriptionAccessState _access({
  required String status,
  bool expired = false,
}) {
  final now = DateTime.utc(2026, 1, 1);
  return SubscriptionAccessState.fromMap(
    {
      'status': status,
      'planName': 'Test plan',
      'endDate': expired
          ? now.subtract(const Duration(days: 1))
          : now.add(const Duration(days: 1)),
    },
    trustedNowUtc: now,
  );
}

class _AccessProbe extends StatelessWidget {
  const _AccessProbe();

  @override
  Widget build(BuildContext context) {
    final access = SubscriptionAccessScope.of(context);
    return Text(
      access.hasActiveAccess ? 'Dashboard active' : 'Dashboard read-only',
    );
  }
}

class _MainShell extends StatefulWidget {
  const _MainShell({required this.onMount});
  final VoidCallback onMount;

  @override
  State<_MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<_MainShell> {
  @override
  void initState() {
    super.initState();
    widget.onMount();
  }

  @override
  Widget build(BuildContext context) => const Scaffold(
        body: Text('Dashboard'),
        bottomNavigationBar: Text('Home'),
      );
}
