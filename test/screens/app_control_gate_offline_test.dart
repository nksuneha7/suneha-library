import 'dart:async';

import 'package:flutter/material.dart';
import 'package:my123/widgets/startup_dashboard_skeleton.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my123/screens/app_control_gate.dart';
import 'package:my123/services/user_app_control_service.dart';

void main() {
  testWidgets('cached App Control config remains visible after stream error',
      (tester) async {
    final stream = StreamController<UserAppControlConfig>();
    addTearDown(stream.close);

    await tester.pumpWidget(
      MaterialApp(
        home: AppControlGate(
          configStream: stream.stream,
          shouldForceUpdate: (_) => false,
          child: const Scaffold(
            key: Key('owner-dashboard'),
            body: Text('Cached dashboard'),
          ),
        ),
      ),
    );
    expect(find.byType(StartupDashboardSkeleton), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);

    stream.add(UserAppControlConfig.empty());
    await tester.pump();
    expect(find.byKey(const Key('owner-dashboard')), findsOneWidget);

    stream.addError(StateError('offline'));
    await tester.pump();
    expect(find.byKey(const Key('owner-dashboard')), findsOneWidget);
    expect(find.text('App control could not be loaded'), findsNothing);
  });

  testWidgets('initial App Control failure still shows retry screen',
      (tester) async {
    final stream = StreamController<UserAppControlConfig>();
    addTearDown(stream.close);

    await tester.pumpWidget(
      MaterialApp(
        home: AppControlGate(
          configStream: stream.stream,
          shouldForceUpdate: (_) => false,
          child: const SizedBox(),
        ),
      ),
    );
    stream.addError(StateError('offline'));
    await tester.pump();

    expect(find.text('App control could not be loaded'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
  });
}
