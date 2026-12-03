import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my123/screens/app_control_gate.dart';
import 'package:my123/screens/auth_gate.dart';
import 'package:my123/services/owner_setup_confirmation_service.dart';
import 'package:my123/services/user_app_control_service.dart';

void main() {
  testWidgets(
    'setup retry followed by A to B to A opens each fresh Dashboard',
    (tester) async {
      final configs = _FreshConfigSource();
      final ownerASetup = _SequenceResolver([
        const OwnerSetupDecision(
          status: OwnerSetupStatus.noVerifiedCache,
          connectivity: OwnerSetupConnectivity.serverUnavailable,
        ),
        _confirmed(),
      ]);

      await tester.pumpWidget(
        _app(
          uid: 'owner-a',
          setup: ownerASetup,
          configs: configs,
        ),
      );
      await tester.pump();
      expect(find.text('Account setup could not be verified'), findsOneWidget);

      await tester.tap(find.text('Retry'));
      await tester.pump();
      await tester.pump();
      await tester.pump();
      expect(find.byKey(const Key('dashboard-owner-a')), findsOneWidget);

      await tester.pumpWidget(const MaterialApp(
        key: ValueKey('app'),
        home: Scaffold(body: Text('Signed out')),
      ));
      await tester.pump();
      expect(find.byKey(const Key('dashboard-owner-a')), findsNothing);

      await tester.pumpWidget(
        _app(
          uid: 'owner-b',
          setup: _SequenceResolver([_confirmed()]),
          configs: configs,
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(find.byKey(const Key('dashboard-owner-b')), findsOneWidget);
      expect(find.byKey(const Key('dashboard-owner-a')), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsNothing);

      await tester.pumpWidget(
        _app(
          uid: 'owner-a',
          setup: _SequenceResolver([_confirmed()]),
          configs: configs,
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(find.byKey(const Key('dashboard-owner-a')), findsOneWidget);
      expect(find.byKey(const Key('dashboard-owner-b')), findsNothing);
      expect(configs.listenCount, 3);
      expect(configs.cancelCount, 2);
    },
  );

  testWidgets('missing initial App Control event terminates with Retry',
      (tester) async {
    final never = StreamController<UserAppControlConfig>();
    addTearDown(never.close);

    await tester.pumpWidget(
      MaterialApp(
        home: AppControlGate(
          sessionUid: 'owner-b',
          initialLoadTimeout: const Duration(milliseconds: 20),
          configStream: never.stream,
          shouldForceUpdate: (_) => false,
          child: const Scaffold(body: Text('Owner B Dashboard')),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 25));

    expect(find.text('App control could not be loaded'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('same gate state rebinds when authenticated UID changes',
      (tester) async {
    final configs = _FreshConfigSource();

    Widget app(String uid) {
      return MaterialApp(
        key: const ValueKey('same-app'),
        home: AppControlGate(
          sessionUid: uid,
          configStreamFactory: configs.watch,
          shouldForceUpdate: (_) => false,
          child: Scaffold(
            key: Key('same-state-$uid'),
            body: Text('Dashboard $uid'),
          ),
        ),
      );
    }

    await tester.pumpWidget(app('owner-a'));
    await tester.pump();
    expect(find.byKey(const Key('same-state-owner-a')), findsOneWidget);

    await tester.pumpWidget(app('owner-b'));
    await tester.pump();
    expect(find.byKey(const Key('same-state-owner-b')), findsOneWidget);
    expect(find.byKey(const Key('same-state-owner-a')), findsNothing);
    expect(configs.listenCount, 2);
    expect(configs.cancelCount, 1);
  });
}

Widget _app({
  required String uid,
  required OwnerSetupResolver setup,
  required _FreshConfigSource configs,
}) {
  return MaterialApp(
    key: const ValueKey('app'),
    home: OwnerSetupCompletionGate(
      key: ValueKey('setup-$uid'),
      uid: uid,
      resolver: setup,
      child: AppControlGate(
        key: ValueKey('control-$uid'),
        sessionUid: uid,
        configStreamFactory: configs.watch,
        shouldForceUpdate: (_) => false,
        child: Scaffold(
          key: Key('dashboard-$uid'),
          body: Text('Dashboard $uid'),
        ),
      ),
    ),
  );
}

OwnerSetupDecision _confirmed() {
  return const OwnerSetupDecision(
    status: OwnerSetupStatus.confirmed,
    connectivity: OwnerSetupConnectivity.online,
  );
}

class _SequenceResolver implements OwnerSetupResolver {
  _SequenceResolver(this.decisions);

  final List<OwnerSetupDecision> decisions;
  int callCount = 0;

  @override
  Future<OwnerSetupDecision> resolve(String uid) async {
    final index = callCount < decisions.length
        ? callCount
        : decisions.length - 1;
    callCount++;
    return decisions[index];
  }
}

class _FreshConfigSource {
  int listenCount = 0;
  int cancelCount = 0;

  Stream<UserAppControlConfig> watch() {
    late final StreamController<UserAppControlConfig> controller;
    controller = StreamController<UserAppControlConfig>(
      onListen: () {
        listenCount++;
        scheduleMicrotask(() {
          if (!controller.isClosed) {
            controller.add(UserAppControlConfig.empty());
          }
        });
      },
      onCancel: () {
        cancelCount++;
        return controller.close();
      },
    );
    return controller.stream;
  }
}
