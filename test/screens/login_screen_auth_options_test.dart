import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my123/screens/forgot_password_screen.dart';
import 'package:my123/screens/library_step_one_screen.dart';
import 'package:my123/screens/login_screen.dart';
import 'package:my123/super_admin/data/firebase/super_admin_auth_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    // Ahem's square glyphs overflow the existing account row. Use the SDK's
    // bundled font for these authentication controls, not a production UI fix.
    final configFile = File('.dart_tool/package_config.json').absolute;
    final config = jsonDecode(await configFile.readAsString()) as Map;
    final flutterPackage = (config['packages'] as List)
        .cast<Map>()
        .singleWhere((package) => package['name'] == 'flutter');
    final root = flutterPackage['rootUri'] as String;
    final packageRoot =
        configFile.uri.resolve(root.endsWith('/') ? root : '$root/');
    final font = File.fromUri(packageRoot.resolve(
        '../../bin/cache/artifacts/material_fonts/roboto-regular.ttf'));
    final loader = FontLoader('Roboto')
      ..addFont(Future.value(ByteData.sublistView(await font.readAsBytes())));
    await loader.load();
  });

  Future<void> openLogin(WidgetTester tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData(fontFamily: 'Roboto'),
      home: const LoginScreen(),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('login retains password form without Google entry points',
      (tester) async {
    await openLogin(tester);

    expect(find.byType(TextFormField), findsNWidgets(2));
    expect(find.text('Sign In'), findsOneWidget);
    expect(find.text('Forgot Password?'), findsOneWidget);
    expect(find.text('Create Library'), findsOneWidget);
    expect(find.textContaining('Google'), findsNothing);
    expect(find.byIcon(Icons.g_mobiledata_rounded), findsNothing);
  });

  testWidgets('login displays the same Suneha logo asset as splash screen',
      (tester) async {
    await openLogin(tester);

    final imageFinder = find.descendant(
      of: find.byType(ClipOval),
      matching: find.byType(Image),
    );
    expect(imageFinder, findsOneWidget);
    final imageWidget = tester.widget<Image>(imageFinder);
    expect(imageWidget.image, isA<AssetImage>());
    expect(
      (imageWidget.image as AssetImage).assetName,
      'assets/sunehalibicon.png',
    );
    expect(find.byIcon(Icons.local_library_rounded), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final loginId in ['owner@example.test', '9999999999']) {
    testWidgets('$loginId retains password validation before authentication',
        (tester) async {
      await openLogin(tester);
      await tester.enterText(find.byType(TextFormField).first, loginId);
      await tester.enterText(find.byType(TextFormField).last, '123');
      await tester.ensureVisible(find.text('Sign In'));
      await tester.tap(find.text('Sign In'));
      await tester.pumpAndSettle();

      expect(
          find.text('Password must be at least 6 characters'), findsOneWidget);
      expect(find.text('Please enter email, phone, or username'), findsNothing);
      expect(find.byType(LoginScreen), findsOneWidget);
    });
  }

  testWidgets('password visibility control remains usable', (tester) async {
    await openLogin(tester);
    final passwordField = find.descendant(
      of: find.byType(TextFormField).last,
      matching: find.byType(EditableText),
    );
    expect(tester.widget<EditableText>(passwordField).obscureText, isTrue);
    await tester.ensureVisible(find.byIcon(Icons.visibility_rounded));
    await tester.tap(find.byIcon(Icons.visibility_rounded));
    await tester.pump();
    expect(tester.widget<EditableText>(passwordField).obscureText, isFalse);
    expect(find.byIcon(Icons.visibility_off_rounded), findsOneWidget);
  });

  testWidgets('password recovery remains reachable without Google login',
      (tester) async {
    await openLogin(tester);
    await tester.ensureVisible(find.text('Forgot Password?'));
    await tester.tap(find.text('Forgot Password?'));
    await tester.pumpAndSettle();

    expect(find.byType(ForgotPasswordScreen), findsOneWidget);
    expect(find.text('Send Reset Link'), findsOneWidget);
    expect(find.textContaining('Google'), findsNothing);
    await tester.ensureVisible(find.text('Send Reset Link'));
    await tester.tap(find.text('Send Reset Link'));
    await tester.pump();
    expect(find.text('Please enter your Email / Phone / User Name'),
        findsOneWidget);
  });

  testWidgets('signup remains reachable without Google login', (tester) async {
    await openLogin(tester);
    await tester.ensureVisible(find.text('Create Library'));
    await tester.tap(find.text('Create Library'));
    await tester.pumpAndSettle();

    expect(find.byType(LibraryStepOneScreen), findsOneWidget);
    expect(find.text('Step 1 of 3'), findsOneWidget);
    expect(find.textContaining('Google'), findsNothing);
  });

  test('Super Admin access remains based on UID, active status and role', () {
    const allowed = SuperAdminAccessCheck(
      uid: 'synthetic-admin',
      email: 'admin@example.test',
      documentExists: true,
      isActive: true,
      role: 'super_admin',
    );
    const wrongRole = SuperAdminAccessCheck(
      uid: 'synthetic-owner',
      email: 'admin@example.test',
      documentExists: true,
      isActive: true,
      role: 'owner',
    );
    const inactive = SuperAdminAccessCheck(
      uid: 'synthetic-admin',
      email: 'admin@example.test',
      documentExists: true,
      isActive: false,
      role: 'super_admin',
    );

    expect(allowed.allowed, isTrue);
    expect(wrongRole.allowed, isFalse);
    expect(inactive.allowed, isFalse);
  });
}
