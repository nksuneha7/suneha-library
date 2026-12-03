import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my123/screens/owner_authorization_gate.dart';
import 'package:my123/services/owner_authorization_session.dart';

import '../services/owner_authorization_session_test.dart' show Transport;

void main() {
  testWidgets(
      'restart waits for live authorization before mounting any protected listener',
      (tester) async {
    final transport = Transport()
      ..authorization = Completer<Map<String, dynamic>>();
    final session =
        OwnerAuthorizationSession(transport, now: () => transport.now);
    var protectedBuilds = 0;
    await tester.pumpWidget(MaterialApp(
        home: OwnerAuthorizationGate(
            session: session,
            protectedBuilder: (_) {
              protectedBuilds++;
              return const Text('protected');
            },
            renewalBuilder: (_) => const Text('renewal'))));
    await tester.pump();
    expect(protectedBuilds, 0);
    expect(transport.calls, ['authorize']);
    transport.authorization!.complete(transport.session());
    await tester.pumpAndSettle();
    expect(protectedBuilds, greaterThan(0));
    await tester.pumpWidget(const SizedBox.shrink());
    session.dispose();
  });
  for (final scope in [
    'renewal-only',
    'protected-read-only',
    'protected-write'
  ]) {
    testWidgets('$scope mounts only its authorized child', (tester) async {
      final transport = Transport()..scope = scope;
      final session =
          OwnerAuthorizationSession(transport, now: () => transport.now);
      var protectedBuilds = 0;
      await tester.pumpWidget(MaterialApp(
          home: OwnerAuthorizationGate(
              session: session,
              protectedBuilder: (_) {
                protectedBuilds++;
                return const Text('protected');
              },
              renewalBuilder: (_) => const Text('renewal-only'))));
      await tester.pumpAndSettle();
      expect(protectedBuilds, scope == 'renewal-only' ? 0 : greaterThan(0));
      expect(find.text(scope == 'renewal-only' ? 'renewal-only' : 'protected'),
          findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      session.dispose();
    });
  }
  testWidgets('failed live check never constructs protected listeners',
      (tester) async {
    final transport = Transport()..failAt = 'authorize';
    final session =
        OwnerAuthorizationSession(transport, now: () => transport.now);
    var protectedBuilds = 0;
    await tester.pumpWidget(MaterialApp(
        home: OwnerAuthorizationGate(
            session: session,
            protectedBuilder: (_) {
              protectedBuilds++;
              return const Text('protected');
            },
            renewalBuilder: (_) => const Text('renewal'))));
    await tester.pumpAndSettle();
    expect(protectedBuilds, 0);
    expect(find.text('Retry'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    session.dispose();
  });
  testWidgets('recovery action failure remains visible and retryable',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
        home: OwnerRenewalRecoveryScreen(
            openPlans: () async => throw StateError('synthetic'),
            reauthorize: () async {},
            signOut: () async {})));
    await tester.tap(find.text('View renewal plans'));
    await tester.pumpAndSettle();
    expect(
        find.text(
            'Unable to complete recovery. Please retry or sign in again.'),
        findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
