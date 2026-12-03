import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my123/services/user_app_control_service.dart';
import 'package:my123/super_admin/modules/app_control/controllers/subscription_warning_settings_controller.dart';
import 'package:my123/super_admin/modules/app_control/repositories/subscription_warning_settings_repository.dart';
import 'package:my123/super_admin/modules/app_control/screens/subscription_warning_settings_screen.dart';

void main() {
  testWidgets('settings layout has no overflow on narrow and wide screens',
      (tester) async {
    final source = _ImmediateSettingsSource();
    final controller =
        SubscriptionWarningSettingsController(repository: source);

    await _setSize(tester, const Size(320, 720));
    await tester.pumpWidget(
      MaterialApp(
        home: SubscriptionWarningSettingsScreen(controller: controller),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Expiry Warning Settings'), findsOneWidget);

    await _setSize(tester, const Size(1280, 900));
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('invalid input disables save and preset enables it',
      (tester) async {
    final source = _ImmediateSettingsSource();
    final controller =
        SubscriptionWarningSettingsController(repository: source);
    await _setSize(tester, const Size(420, 850));
    await tester.pumpWidget(
      MaterialApp(
        home: SubscriptionWarningSettingsScreen(controller: controller),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('warning-days-input')),
      '31',
    );
    await tester.pump();
    final invalidSave = tester.widget<FilledButton>(
      find.byKey(const Key('save-warning-days')),
    );
    expect(invalidSave.onPressed, isNull);
    expect(find.textContaining('between 1 and 30'), findsOneWidget);

    final preset = find.byKey(const Key('warning-preset-5'));
    await tester.ensureVisible(preset);
    await tester.tap(preset);
    await tester.pump();
    final validSave = tester.widget<FilledButton>(
      find.byKey(const Key('save-warning-days')),
    );
    expect(validSave.onPressed, isNotNull);
    expect(find.byKey(const Key('warning-unsaved')), findsOneWidget);
  });
}

Future<void> _setSize(WidgetTester tester, Size size) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

class _ImmediateSettingsSource
    implements SubscriptionWarningSettingsDataSource {
  @override
  Stream<UserAppControlConfig> watchSettings() {
    return Stream.value(UserAppControlConfig.fromMap(const {
      'subscriptionExpiryWarningDays': 3,
    }));
  }

  @override
  Future<void> updateWarningDays(int days) async {}
}
