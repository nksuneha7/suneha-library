import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my123/screens/device_revocation_gate.dart';
import 'package:my123/screens/subscription_access_gate.dart';
import 'package:my123/services/device_registration_service.dart';
import 'package:my123/services/subscription_access_service.dart';

SubscriptionAccessState activeAccess() {
  final now = DateTime.utc(2026, 10, 7);
  return SubscriptionAccessState.fromMap(
    {
      'status': 'active',
      'endDate': now.add(const Duration(days: 30)),
    },
    trustedNowUtc: now,
  );
}

Widget app({
  required Future<bool> Function() validate,
  required Future<void> Function() signOut,
  Future<void> Function()? signOutInvalidSession,
  SubscriptionAccessState? access,
}) {
  return MaterialApp(
    home: SubscriptionAccessScope(
      access: access ?? activeAccess(),
      child: DeviceRevocationGate(
        validateDevice: validate,
        signOutRevokedDevice: signOut,
        signOutInvalidSession: signOutInvalidSession,
        currentUid: () => 'owner-a',
        child: const Scaffold(
          body: Text('Owner app', key: Key('owner-app')),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('registered persisted device validates and continues',
      (tester) async {
    var validations = 0;
    var registrations = 0;
    await tester.pumpWidget(
      app(
        validate: () async {
          validations++;
          return true;
        },
        signOut: () async {},
      ),
    );
    await tester.pumpAndSettle();

    expect(validations, 1);
    expect(registrations, 0);
    expect(find.byKey(const Key('owner-app')), findsOneWidget);
  });

  testWidgets('inactive device blocks owner app and forces local sign-out',
      (tester) async {
    var signOuts = 0;
    final signOutCompleter = Completer<void>();
    await tester.pumpWidget(
      app(
        validate: () async => false,
        signOut: () {
          signOuts++;
          return signOutCompleter.future;
        },
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(signOuts, 1);
    expect(find.text('Device Removed'), findsOneWidget);
    expect(find.byKey(const Key('owner-app')), findsNothing);
    signOutCompleter.complete();
    await tester.pump();
  });

  testWidgets('temporary validation failure does not revoke or sign out',
      (tester) async {
    var signOuts = 0;
    await tester.pumpWidget(
      app(
        validate: () async => throw const DeviceRegistrationException(
          'Service unavailable.',
          code: 'unavailable',
        ),
        signOut: () async => signOuts++,
      ),
    );
    await tester.pumpAndSettle();

    expect(signOuts, 0);
    expect(find.byKey(const Key('owner-app')), findsOneWidget);
  });

  testWidgets('unauthenticated validation follows local auth sign-out',
      (tester) async {
    var revokedSignOuts = 0;
    var invalidSessionSignOuts = 0;
    await tester.pumpWidget(
      app(
        validate: () async => throw const DeviceRegistrationException(
          'Please log in to continue.',
          code: 'unauthenticated',
        ),
        signOut: () async => revokedSignOuts++,
        signOutInvalidSession: () async => invalidSessionSignOuts++,
      ),
    );
    await tester.pumpAndSettle();

    expect(revokedSignOuts, 0);
    expect(invalidSessionSignOuts, 1);
    expect(find.byKey(const Key('owner-app')), findsNothing);
  });

  testWidgets('resume validates and simultaneous resumes are deduplicated',
      (tester) async {
    final resumeValidation = Completer<bool>();
    var validations = 0;
    await tester.pumpWidget(
      app(
        validate: () {
          validations++;
          if (validations == 1) return Future<bool>.value(true);
          return resumeValidation.future;
        },
        signOut: () async {},
      ),
    );
    await tester.pumpAndSettle();
    expect(validations, 1);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(validations, 2);

    resumeValidation.complete(true);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('owner-app')), findsOneWidget);
  });

  final now = DateTime.utc(2026, 10, 7);
  final restrictedAccess = {
    'read-only': SubscriptionAccessState.readOnly(),
    'expired': SubscriptionAccessState.fromMap(
      {
        'status': 'active',
        'endDate': now.subtract(const Duration(days: 1)),
      },
      trustedNowUtc: now,
    ),
  };

  for (final entry in restrictedAccess.entries) {
    testWidgets('${entry.key} initial validation failure blocks data until retry',
        (tester) async {
      var validations = 0;
      var signOuts = 0;
      final retry = Completer<bool>();
      await tester.pumpWidget(app(
        access: entry.value,
        validate: () {
          validations++;
          if (validations == 1) {
            throw const DeviceRegistrationException(
              'Service unavailable.',
              code: 'unavailable',
            );
          }
          return retry.future;
        },
        signOut: () async => signOuts++,
      ));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('owner-app')), findsNothing);
      expect(find.text('Retry'), findsOneWidget);
      expect(validations, 1);
      expect(signOuts, 0);

      await tester.tap(find.text('Retry'));
      await tester.pump();
      expect(validations, 2);
      expect(find.byKey(const Key('owner-app')), findsNothing);
      retry.complete(true);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('owner-app')), findsOneWidget);
      expect(signOuts, 0);
    });

    testWidgets('${entry.key} retry never treats a missing device as authorized',
        (tester) async {
      var validations = 0;
      var signOuts = 0;
      await tester.pumpWidget(app(
        access: entry.value,
        validate: () async {
          if (++validations == 1) throw StateError('Validation unavailable');
          return false;
        },
        signOut: () async => signOuts++,
      ));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('owner-app')), findsNothing);
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(validations, 2);
      expect(signOuts, 1);
      expect(find.text('Device Removed'), findsOneWidget);
      expect(find.byKey(const Key('owner-app')), findsNothing);
    });

    testWidgets('${entry.key} verified device survives a transient resume error',
        (tester) async {
      var validations = 0;
      var signOuts = 0;
      await tester.pumpWidget(app(
        access: entry.value,
        validate: () async {
          if (++validations == 1) return true;
          throw const DeviceRegistrationException(
            'Service unavailable.',
            code: 'unavailable',
          );
        },
        signOut: () async => signOuts++,
      ));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('owner-app')), findsOneWidget);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(validations, 2);
      expect(signOuts, 0);
      expect(find.byKey(const Key('owner-app')), findsOneWidget);
    });

    testWidgets('revoked ${entry.key} owner device signs out on startup',
        (tester) async {
      var validations = 0;
      var signOuts = 0;
      await tester.pumpWidget(
        app(
          access: entry.value,
          validate: () async {
            validations++;
            return false;
          },
          signOut: () async => signOuts++,
        ),
      );
      await tester.pumpAndSettle();

      expect(entry.value.hasActiveAccess, isFalse);
      expect(validations, 1);
      expect(signOuts, 1);
      expect(find.text('Device Removed'), findsOneWidget);
      expect(find.byKey(const Key('owner-app')), findsNothing);
    });

    testWidgets(
        '${entry.key} owner continues then signs out if revoked on resume',
        (tester) async {
      var validations = 0;
      var signOuts = 0;
      await tester.pumpWidget(
        app(
          access: entry.value,
          validate: () async => ++validations == 1,
          signOut: () async => signOuts++,
        ),
      );
      await tester.pumpAndSettle();

      expect(validations, 1);
      expect(signOuts, 0);
      expect(find.byKey(const Key('owner-app')), findsOneWidget);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();

      expect(validations, 2);
      expect(signOuts, 1);
      expect(find.text('Device Removed'), findsOneWidget);
      expect(find.byKey(const Key('owner-app')), findsNothing);
    });
  }

  testWidgets(
      'transient inactive status retries and succeeds if second check passes',
      (tester) async {
    var validations = 0;
    var signOuts = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: SubscriptionAccessScope(
          access: activeAccess(),
          child: DeviceRevocationGate(
            retryDelay: const Duration(milliseconds: 50),
            validateDevice: () async {
              validations++;
              return validations > 1;
            },
            signOutRevokedDevice: () async => signOuts++,
            currentUid: () => 'owner-a',
            child: const Scaffold(
              body: Text('Owner app', key: Key('owner-app')),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpAndSettle();

    expect(validations, 2);
    expect(signOuts, 0);
    expect(find.byKey(const Key('owner-app')), findsOneWidget);
  });
}
