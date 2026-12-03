import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my123/screens/manage_login_devices_screen.dart';
import 'package:my123/services/device_registration_service.dart';

Map<String, dynamic> device(String id, String name) => {
      'deviceId': id,
      'deviceName': name,
      'platform': 'Android',
      'appVersion': '1.0.0',
      'lastSeenAtMillis': DateTime(2026, 10, 7).millisecondsSinceEpoch,
    };

Widget app({
  required Future<List<Map<String, dynamic>>> Function() load,
  required Future<Map<String, dynamic>> Function(String) remove,
  required Future<Map<String, dynamic>> Function() retry,
  required Future<void> Function() cancel,
  required VoidCallback verified,
}) {
  return MaterialApp(
    home: ManageLoginDevicesScreen(
      key: UniqueKey(),
      loadDevices: load,
      removeDevice: remove,
      retryRegistration: retry,
      cancelLogin: cancel,
      onVerified: verified,
    ),
  );
}

Future<void> confirmRemoval(WidgetTester tester, String deviceId) async {
  await tester.tap(find.byKey(Key('remove-device-$deviceId')));
  await tester.pump();
  await tester.tap(find.widgetWithText(FilledButton, 'Remove Device'));
  await tester.pump();
}

void main() {
  testWidgets('shows registered devices without displaying raw IDs',
      (tester) async {
    await tester.pumpWidget(
      app(
        load: () async => [device('secret-device-id', 'Nokia C21 Plus')],
        remove: (_) async => {},
        retry: () async => {},
        cancel: () async {},
        verified: () {},
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Device Limit Reached'), findsOneWidget);
    expect(find.text('Nokia C21 Plus'), findsOneWidget);
    expect(find.text('secret-device-id'), findsNothing);
  });

  testWidgets(
      'selected device is removed once and registration success continues',
      (tester) async {
    final removal = Completer<Map<String, dynamic>>();
    final removedIds = <String>[];
    var verified = 0;
    var retries = 0;
    await tester.pumpWidget(
      app(
        load: () async => [device('device-a', 'Vivo V11')],
        remove: (id) {
          removedIds.add(id);
          return removal.future;
        },
        retry: () async {
          retries++;
          return {'registered': true};
        },
        cancel: () async {},
        verified: () => verified++,
      ),
    );
    await tester.pumpAndSettle();
    await confirmRemoval(tester, 'device-a');

    expect(removedIds, ['device-a']);
    expect(find.text('Removing...'), findsOneWidget);
    await tester.tap(
      find.byKey(const Key('remove-device-device-a')),
      warnIfMissed: false,
    );
    expect(removedIds, ['device-a']);

    removal.complete({'removed': true});
    await tester.pumpAndSettle();
    expect(retries, 1);
    expect(verified, 1);
  });

  testWidgets('retrying into device limit stays blocked and refreshes list',
      (tester) async {
    var loads = 0;
    var verified = 0;
    await tester.pumpWidget(
      app(
        load: () async {
          loads++;
          return [device('device-a', 'Vivo V11')];
        },
        remove: (_) async => {'removed': true},
        retry: () async => throw const DeviceRegistrationException(
          'Device limit reached.',
          code: 'resource-exhausted',
          reason: 'device-limit',
        ),
        cancel: () async {},
        verified: () => verified++,
      ),
    );
    await tester.pumpAndSettle();
    await confirmRemoval(tester, 'device-a');
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('manage-devices-error')), findsOneWidget);
    expect(loads, 2);
    expect(verified, 0);
    expect(find.text('Device Limit Reached'), findsOneWidget);
  });

  testWidgets('removal failure keeps access blocked', (tester) async {
    var verified = 0;
    await tester.pumpWidget(
      app(
        load: () async => [device('device-a', 'Vivo V11')],
        remove: (_) async => throw const DeviceRegistrationException(
          'Network unavailable.',
          code: 'unavailable',
        ),
        retry: () async => {'registered': true},
        cancel: () async {},
        verified: () => verified++,
      ),
    );
    await tester.pumpAndSettle();
    await confirmRemoval(tester, 'device-a');
    await tester.pumpAndSettle();

    expect(find.text('Network unavailable.'), findsOneWidget);
    expect(verified, 0);
    expect(find.text('Device Limit Reached'), findsOneWidget);
  });

  testWidgets('Cancel and system Back terminate temporary login',
      (tester) async {
    var cancels = 0;
    Future<void> pump() => tester.pumpWidget(
          app(
            load: () async => [device('device-a', 'Vivo V11')],
            remove: (_) async => {},
            retry: () async => {},
            cancel: () async => cancels++,
            verified: () {},
          ),
        );

    await pump();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('manage-devices-cancel')));
    await tester.pump();
    expect(cancels, 1);

    cancels = 0;
    await pump();
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(cancels, 1);
  });
}
