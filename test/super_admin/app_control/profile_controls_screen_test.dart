import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my123/super_admin/modules/app_control/models/app_settings_model.dart';
import 'package:my123/super_admin/modules/app_control/screens/profile_controls_screen.dart';

void main() {
  testWidgets('Super Admin control screen saves changed central config',
      (tester) async {
    AppSettingsModel? saved;
    await tester.pumpWidget(
      MaterialApp(
        home: ProfileControlsScreen(
          settingsStream: Stream.value(AppSettingsModel.empty()),
          onUpdate: (settings) async => saved = settings,
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Owner Profile Controls'), findsOneWidget);
    final connectedTile = find.widgetWithText(
      SwitchListTile,
      'Connected devices',
    );
    await tester.ensureVisible(connectedTile);
    await tester.pumpAndSettle();
    await tester.tap(connectedTile);
    await tester.ensureVisible(
      find.byKey(const Key('save-profile-controls')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('save-profile-controls')));
    await tester.pumpAndSettle();

    expect(saved, isNotNull);
    expect(saved!.ownerProfile.connectedDevices, isTrue);
  });

  testWidgets('control screen does not overflow on a narrow phone',
      (tester) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: ProfileControlsScreen(
          settingsStream: Stream.value(AppSettingsModel.empty()),
          onUpdate: (_) async {},
        ),
      ),
    );
    await tester.pump();
    await tester.drag(find.byType(ListView), const Offset(0, -1200));
    await tester.pump();

    expect(tester.takeException(), isNull);
  });
}
