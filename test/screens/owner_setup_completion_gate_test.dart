import 'dart:async';

import 'package:flutter/material.dart';
import 'package:my123/widgets/startup_dashboard_skeleton.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my123/screens/auth_gate.dart';
import 'package:my123/services/owner_setup_confirmation_service.dart';

void main() {
  const uid = 'owner-123';
  const dashboardKey = Key('cached-dashboard');

  Widget app(
    OwnerSetupResolver resolver, {
    Duration retryInterval = const Duration(hours: 1),
  }) {
    return MaterialApp(
      home: OwnerSetupCompletionGate(
        uid: uid,
        resolver: resolver,
        backgroundRetryInterval: retryInterval,
        child: const Scaffold(
          key: dashboardKey,
          body: Text('Dashboard cache remains visible'),
        ),
      ),
    );
  }

  testWidgets('confirmed user opens dashboard', (tester) async {
    await tester.pumpWidget(
      app(_SequenceResolver([_confirmed()])),
    );
    await tester.pump();

    expect(find.byKey(dashboardKey), findsOneWidget);
    expect(find.text('Setup confirmation is pending.'), findsNothing);
  });

  testWidgets('offline verified user opens cached dashboard', (tester) async {
    await tester.pumpWidget(
      app(_SequenceResolver([_offlineConfirmed()])),
    );
    await tester.pump();

    expect(find.byKey(dashboardKey), findsOneWidget);
    expect(find.text('Internet connection required'), findsNothing);
  });

  testWidgets('first login without cache shows accurate internet message',
      (tester) async {
    await tester.pumpWidget(
      app(_SequenceResolver([_noCache()])),
    );
    await tester.pump();

    expect(find.text('Internet connection required'), findsOneWidget);
    expect(
      find.text('Connect to the internet to finish account setup.'),
      findsOneWidget,
    );
    expect(find.text('Setup confirmation is pending.'), findsNothing);
    expect(find.byKey(dashboardKey), findsNothing);
  });

  testWidgets('authoritative pending state alone shows pending screen',
      (tester) async {
    await tester.pumpWidget(
      app(
        _SequenceResolver([
          const OwnerSetupDecision(
            status: OwnerSetupStatus.pending,
            connectivity: OwnerSetupConnectivity.online,
          ),
        ]),
      ),
    );
    await tester.pump();

    expect(find.text('Setup confirmation is pending.'), findsOneWidget);
    expect(find.byKey(dashboardKey), findsNothing);
  });

  testWidgets('server-confirmed blocked account cannot open dashboard',
      (tester) async {
    await tester.pumpWidget(
      app(
        _SequenceResolver([
          const OwnerSetupDecision(
            status: OwnerSetupStatus.blocked,
            connectivity: OwnerSetupConnectivity.online,
          ),
        ]),
      ),
    );
    await tester.pump();

    expect(find.text('Account access is unavailable.'), findsOneWidget);
    expect(find.byKey(dashboardKey), findsNothing);
  });

  testWidgets('loading does not flash pending or blocked content',
      (tester) async {
    final completer = Completer<OwnerSetupDecision>();
    await tester.pumpWidget(app(_CompleterResolver(completer)));

    expect(find.byType(StartupDashboardSkeleton), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('Setup confirmation is pending.'), findsNothing);
    expect(find.text('Account access is unavailable.'), findsNothing);

    completer.complete(_confirmed());
    await tester.pump();
    expect(find.byKey(dashboardKey), findsOneWidget);
  });

  testWidgets('background refresh preserves dashboard without app restart',
      (tester) async {
    final resolver = _SequenceResolver([
      _offlineConfirmed(),
      _confirmed(),
    ]);
    await tester.pumpWidget(
      app(resolver, retryInterval: const Duration(milliseconds: 20)),
    );
    await tester.pump();
    final dashboardElement = tester.element(find.byKey(dashboardKey));

    await tester.pump(const Duration(milliseconds: 25));
    await tester.pump();

    expect(find.byKey(dashboardKey), findsOneWidget);
    expect(
        identical(tester.element(find.byKey(dashboardKey)), dashboardElement),
        isTrue);
    expect(resolver.callCount, 2);
  });

  testWidgets('authoritative blocked refresh routes away from cached dashboard',
      (tester) async {
    final resolver = _SequenceResolver([
      _offlineConfirmed(),
      const OwnerSetupDecision(
        status: OwnerSetupStatus.blocked,
        connectivity: OwnerSetupConnectivity.online,
      ),
    ]);
    await tester.pumpWidget(
      app(resolver, retryInterval: const Duration(milliseconds: 20)),
    );
    await tester.pump();
    expect(find.byKey(dashboardKey), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 25));
    await tester.pump();

    expect(find.byKey(dashboardKey), findsNothing);
    expect(find.text('Account access is unavailable.'), findsOneWidget);
  });

  testWidgets('duplicate retry ticks cannot create concurrent refreshes',
      (tester) async {
    final resolver = _BlockingBackgroundResolver();
    await tester.pumpWidget(
      app(resolver, retryInterval: const Duration(milliseconds: 10)),
    );
    await tester.pump();
    expect(find.byKey(dashboardKey), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 50));
    expect(resolver.callCount, 2);

    resolver.background.complete(_offlineConfirmed());
    await tester.pump();
  });
}

OwnerSetupDecision _confirmed() {
  return const OwnerSetupDecision(
    status: OwnerSetupStatus.confirmed,
    connectivity: OwnerSetupConnectivity.online,
  );
}

OwnerSetupDecision _offlineConfirmed() {
  return const OwnerSetupDecision(
    status: OwnerSetupStatus.authenticatedOfflineWithVerifiedCache,
    connectivity: OwnerSetupConnectivity.networkUnavailable,
  );
}

OwnerSetupDecision _noCache() {
  return const OwnerSetupDecision(
    status: OwnerSetupStatus.noVerifiedCache,
    connectivity: OwnerSetupConnectivity.networkUnavailable,
  );
}

class _SequenceResolver implements OwnerSetupResolver {
  _SequenceResolver(this.decisions);

  final List<OwnerSetupDecision> decisions;
  int callCount = 0;

  @override
  Future<OwnerSetupDecision> resolve(String uid) async {
    final index =
        callCount < decisions.length ? callCount : decisions.length - 1;
    callCount++;
    return decisions[index];
  }
}

class _CompleterResolver implements OwnerSetupResolver {
  _CompleterResolver(this.completer);

  final Completer<OwnerSetupDecision> completer;

  @override
  Future<OwnerSetupDecision> resolve(String uid) => completer.future;
}

class _BlockingBackgroundResolver implements OwnerSetupResolver {
  final Completer<OwnerSetupDecision> background =
      Completer<OwnerSetupDecision>();
  int callCount = 0;

  @override
  Future<OwnerSetupDecision> resolve(String uid) {
    callCount++;
    if (callCount == 1) return Future.value(_offlineConfirmed());
    return background.future;
  }
}
