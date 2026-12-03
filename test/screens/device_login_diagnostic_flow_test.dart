import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my123/screens/device_revocation_gate.dart';
import 'package:my123/screens/subscription_access_gate.dart';
import 'package:my123/services/device_login_diagnostics.dart';
import 'package:my123/services/device_registration_service.dart';
import 'package:my123/services/owner_session_debug_log.dart';
import 'package:my123/services/subscription_access_service.dart';

void main() {
  late List<Map<String, dynamic>> events;
  late DebugPrintCallback originalPrint;

  void capture() {
    events = [];
    originalPrint = debugPrint;
    debugPrint = (message, {wrapWidth}) {
      if (message?.startsWith('[device-login-diag] ') == true) {
        events.add(jsonDecode(message!.substring(message.indexOf('{')))
            as Map<String, dynamic>);
      }
    };
    DeviceLoginDiagnostics.instance.begin('phone');
    DeviceLoginDiagnostics.instance.observeOwner('private-owner');
  }

  for (final outcome in ['missing', 'network', 'unauthenticated']) {
    testWidgets('$outcome validation is identifiable without changing handling',
        (tester) async {
      capture();
      try {
        var revoked = 0;
        var invalid = 0;
        var validations = 0;
        final access = SubscriptionAccessState.fromMap({
          'status': 'expired',
          'endDate': DateTime.utc(2020),
        }, trustedNowUtc: DateTime.utc(2026));
        await tester.pumpWidget(MaterialApp(
          home: SubscriptionAccessScope(
            access: access,
            child: DeviceRevocationGate(
              currentUid: () => 'private-owner',
              validateDevice: () async {
                validations++;
                if (outcome == 'network' && validations > 1) return true;
                if (outcome == 'missing') return false;
                throw DeviceRegistrationException('private error message',
                    code: outcome == 'network'
                        ? 'unavailable'
                        : 'unauthenticated');
              },
              signOutRevokedDevice: () async => revoked++,
              signOutInvalidSession: () async => invalid++,
              child: const Text('Owner app'),
            ),
          ),
        ));
        await tester.pump();

        final gate = events
            .where((event) => event['operation'] == 'revocation_gate')
            .toList();
        expect(gate.first['classification'], 'expired');
        expect(gate.first['active'], isFalse);
        expect(gate.map((event) => event['attempt']).toSet(), hasLength(1));
        expect(gate.last['ownerMatches'], isTrue);
        if (outcome == 'missing') {
          expect(gate.last['state'], 'validation_returned');
          expect(gate.last['active'], isFalse);
          expect(revoked, 1);
          expect(invalid, 0);
        } else {
          expect(gate.last['state'], 'validation_failed');
          expect(gate.last['code'],
              outcome == 'network' ? 'unavailable' : 'unauthenticated');
          expect(revoked, 0);
          expect(invalid, outcome == 'unauthenticated' ? 1 : 0);
          if (outcome == 'network') {
            // Initial expired-owner validation has not succeeded: no protected
            // child may mount merely because the failure was a network error.
            expect(find.text('Owner app'), findsNothing);
            expect(find.text('Retry'), findsOneWidget);
            expect(validations, 1);
            await tester.tap(find.text('Retry'));
            await tester.pumpAndSettle();
            expect(validations, 2);
            expect(find.text('Owner app'), findsOneWidget);
            expect(find.text('Retry'), findsNothing);
            expect(revoked, 0);
            expect(invalid, 0);
            expect(
                events
                    .where((event) => event['operation'] == 'revocation_gate')
                    .last['active'],
                isTrue);
          }
        }
        expect(jsonEncode(events), isNot(contains('private')));
      } finally {
        debugPrint = originalPrint;
      }
    });
  }

  test(
      'existing session logger does not leak UID, target, details or error text',
      () {
    capture();
    try {
      ownerSessionDebugLog(
        operation: 'auth_sign_out',
        state: 'error',
        uid: 'private-owner',
        generation: 7,
        target: 'private-device',
        error: StateError('private token/password/phone'),
        stackTrace: StackTrace.fromString('private stack'),
        details: {'token': 'private-token', 'phone': 'private-phone'},
      );
      expect(events.last['generation'], 7);
      expect(events.last['errorType'], 'StateError');
      expect(jsonEncode(events), isNot(contains('private')));
    } finally {
      debugPrint = originalPrint;
    }
  });
}
