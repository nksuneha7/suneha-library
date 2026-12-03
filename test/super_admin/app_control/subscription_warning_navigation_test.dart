import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my123/super_admin/app/super_admin_nav_shell.dart';

void main() {
  List<Widget> screens() => List.generate(
        14,
        (index) => Center(
          key: Key('navigation-screen-$index'),
          child: Text('Screen $index'),
        ),
      );

  testWidgets('mobile drawer opens the expiry warning destination',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 800);
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      MaterialApp(home: SuperAdminNavShell(screens: screens())),
    );
    final scaffold = tester.state<ScaffoldState>(find.byType(Scaffold));
    scaffold.openDrawer();
    await tester.pumpAndSettle();
    final destination =
        find.byKey(const Key('super-admin-drawer-destination-9'));
    final drawerScroll = find.descendant(
      of: find.byType(Drawer),
      matching: find.byType(Scrollable),
    );
    await tester.scrollUntilVisible(
      destination,
      180,
      scrollable: drawerScroll,
    );
    await tester.drag(drawerScroll, const Offset(0, -180));
    await tester.pumpAndSettle();
    await tester.tap(destination);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('navigation-screen-9')), findsOneWidget);
  });

  testWidgets('desktop rail opens the expiry warning destination',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1200, 900);
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      MaterialApp(home: SuperAdminNavShell(screens: screens())),
    );
    final destination = find.byKey(const Key('super-admin-rail-destination-9'));
    await tester.scrollUntilVisible(
      destination,
      160,
      scrollable: find.byType(Scrollable),
    );
    await tester.tap(destination);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('navigation-screen-9')), findsOneWidget);
  });
}
