import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my123/screens/profile/owner_profile_model.dart';
import 'package:my123/screens/profile/owner_profile_repository.dart';
import 'package:my123/screens/profile/profile_detail_screens.dart';
import 'package:my123/screens/profile_screen.dart';
import 'package:my123/screens/subscription_access_gate.dart';
import 'package:my123/services/subscription_access_service.dart';
import 'package:my123/services/user_app_control_service.dart';

void main() {
  testWidgets('renders real overview data without demo values', (tester) async {
    await _pumpProfile(tester);

    expect(find.text('Asha'), findsOneWidget);
    expect(find.text('Asha Reading Room'), findsOneWidget);
    expect(find.text('Starter'), findsWidgets);
    expect(find.text('18 / 25'), findsOneWidget);
    expect(find.text('30 / 30'), findsOneWidget);
    expect(find.text('₹2,450'), findsNothing);
    expect(find.text('Referrals'), findsNothing);
    expect(find.byKey(const Key('subscription-overview')), findsOneWidget);
    expect(find.byKey(const Key('profile-quick-actions')), findsOneWidget);
  });

  testWidgets('hero stays compact and horizontal on a normal phone',
      (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await _pumpProfile(tester);

    expect(find.byKey(const Key('profile-hero-horizontal')), findsOneWidget);
    expect(
      tester.getSize(find.byKey(const Key('profile-hero'))).height,
      lessThanOrEqualTo(300),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('long owner and library names do not overflow', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await _pumpProfile(
      tester,
      profile: _profile(
        ownerName:
            'A very long authoritative owner name from the profile document',
        libraryName:
            'A very long authoritative library name from Firestore records',
      ),
    );

    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('profile-photo-action')), findsOneWidget);
  });

  testWidgets('legacy trail plan is presented as Trial Plan', (tester) async {
    await _pumpProfile(
      tester,
      profile: _profile(
        planName: 'trail',
        planType: 'trial',
        subscriptionStatus: 'trial',
      ),
    );

    expect(find.text('Trial Plan'), findsWidgets);
    expect(find.text('trail'), findsNothing);
    expect(find.text('Trial ends in'), findsOneWidget);
  });

  testWidgets('one trusted remaining day uses singular grammar',
      (tester) async {
    await _pumpProfile(
      tester,
      profile: _profile(
        subscriptionEndDate: DateTime.utc(2026, 7, 30),
      ),
      trustedNowUtc: DateTime.utc(2026, 7, 29, 1),
    );

    expect(find.text('1 day'), findsOneWidget);
    expect(find.text('1 days'), findsNothing);
  });

  testWidgets('View Details opens authoritative Plan Details', (tester) async {
    await _pumpProfile(tester);

    await tester.tap(find.byKey(const Key('subscription-view-details')));
    await tester.pumpAndSettle();

    expect(find.text('Plan Details'), findsOneWidget);
    expect(find.text('Subscription Information'), findsOneWidget);
    expect(find.text('Limits & Current Usage'), findsOneWidget);
  });

  testWidgets('missing profile data renders graceful fallbacks',
      (tester) async {
    await _pumpProfile(tester, profile: _missingProfile());

    expect(find.text('Name not added yet'), findsOneWidget);
    expect(find.text('Library name not added yet'), findsOneWidget);
    expect(find.text('No plan assigned'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('hidden actions follow central config updates without restart',
      (tester) async {
    final controller = StreamController<UserAppControlConfig>.broadcast();
    addTearDown(controller.close);
    await _pumpProfile(
      tester,
      configStream: controller.stream,
      initialConfig: UserAppControlConfig.fromMap({
        'ownerProfile': {'quickActions': true, 'connectedDevices': false},
      }),
    );

    expect(find.byKey(const Key('profile-quick-actions')), findsOneWidget);
    expect(find.byKey(const Key('profile-connected-devices')), findsNothing);

    controller.add(
      UserAppControlConfig.fromMap({
        'ownerProfile': {'quickActions': false, 'connectedDevices': true},
      }),
    );
    await tester.pump();

    expect(find.byKey(const Key('profile-quick-actions')), findsNothing);
    expect(
      find.byKey(const Key('profile-connected-devices')),
      findsOneWidget,
    );
  });

  testWidgets('settings action opens grouped production settings screen',
      (tester) async {
    await _pumpProfile(tester);

    await tester.tap(find.byKey(const Key('profile-settings')));
    await tester.pumpAndSettle();

    expect(find.text('Profile Settings'), findsOneWidget);
    expect(find.text('LIBRARY INFORMATION'), findsOneWidget);
    expect(find.text('ACCOUNT & CONTACT'), findsOneWidget);
    expect(find.text('SUBSCRIPTION & BILLING'), findsOneWidget);
    expect(find.text('APP CONTROL'), findsOneWidget);
    expect(find.text('SECURITY & PRIVACY'), findsOneWidget);
    expect(find.text('PREFERENCES'), findsOneWidget);
    expect(find.text('SUPPORT & LEGAL'), findsOneWidget);
  });

  testWidgets('App Control wallet toggle updates only the profile action',
      (tester) async {
    final actions = _FakeActions();
    await _pumpProfile(tester, actions: actions);

    await tester.tap(find.byKey(const Key('profile-settings')));
    await tester.pumpAndSettle();
    final appControl = find.byKey(const Key('profile-setting-app-control'));
    await tester.scrollUntilVisible(
      appControl,
      300,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
    await tester.tap(appControl);
    await tester.pumpAndSettle();

    final toggle = find.byKey(const Key('app-control-wallet-auto-pay'));
    await tester.tap(toggle);
    await tester.pumpAndSettle();

    expect(actions.walletAutoPayUpdates, [true]);
    expect(
      tester
          .widget<Switch>(
            find.descendant(of: toggle, matching: find.byType(Switch)),
          )
          .value,
      isTrue,
    );
  });

  testWidgets('App Control receipt toggle updates only receipt preference',
      (tester) async {
    final actions = _FakeActions();
    await _pumpProfile(tester, actions: actions);

    await tester.tap(find.byKey(const Key('profile-settings')));
    await tester.pumpAndSettle();
    final appControl = find.byKey(const Key('profile-setting-app-control'));
    await tester.scrollUntilVisible(
      appControl,
      300,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(appControl);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('app-control-show-fee-receipt')));
    await tester.pumpAndSettle();

    expect(actions.showFeeReceiptUpdates, [false]);
    expect(actions.walletAutoPayUpdates, isEmpty);
  });

  testWidgets('narrow phone layout has no overflow', (tester) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await _pumpProfile(tester);
    await tester.drag(
      find.byKey(const Key('owner-profile-scroll')),
      const Offset(0, -900),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
  });

  testWidgets('tablet and large text layouts have no overflow', (tester) async {
    tester.view.physicalSize = const Size(800, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await _pumpProfile(tester, textScale: 1.5);
    await tester.drag(
      find.byKey(const Key('owner-profile-scroll')),
      const Offset(0, -900),
    );
    await tester.pump();

    expect(find.byKey(const Key('profile-hero-horizontal')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('last card scrolls above bottom navigation clearance',
      (tester) async {
    tester.view.physicalSize = const Size(360, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await _pumpProfile(tester);

    for (var index = 0; index < 5; index++) {
      await tester.drag(
        find.byKey(const Key('owner-profile-scroll')),
        const Offset(0, -700),
      );
      await tester.pump();
    }

    final logoutBottom =
        tester.getBottomRight(find.byKey(const Key('profile-logout'))).dy;
    expect(logoutBottom, lessThanOrEqualTo(610));
    expect(tester.takeException(), isNull);
  });

  testWidgets('logout requires confirmation and invokes existing flow once',
      (tester) async {
    var logoutCalls = 0;
    await _pumpProfile(
      tester,
      onLogout: () async => logoutCalls++,
    );
    final logoutFinder = find.byKey(const Key('profile-logout'));

    await tester.ensureVisible(logoutFinder);
    await tester.pumpAndSettle();

    await tester.tap(logoutFinder);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Logout'));
    await tester.pumpAndSettle();

    expect(logoutCalls, 1);
  });

  testWidgets(
      'EditOwnerProfileScreen validates and saves custom Library ID and details cleanly',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final actions = _FakeActions();
    await tester.pumpWidget(
      MaterialApp(
        home: EditOwnerProfileScreen(
          profile: _profile(),
          repository: actions,
        ),
      ),
    );
    await tester.pumpAndSettle();

    final codeField = find.byKey(const Key('edit-library-code-field'));
    expect(codeField, findsOneWidget);

    final scrollable = find.byType(Scrollable).first;
    await tester.enterText(codeField, 'x');
    final saveBtn = find.byKey(const Key('save-owner-profile'));
    await tester.scrollUntilVisible(saveBtn, 200, scrollable: scrollable);
    await tester.pumpAndSettle();
    await tester.tap(saveBtn);
    await tester.pumpAndSettle();
    expect(actions.lastProfileUpdate, isNull);
    expect(
      find.text(
        'Library ID must be 3–24 characters using letters, numbers, - or _.',
      ),
      findsOneWidget,
    );

    ScaffoldMessenger.of(tester.element(saveBtn)).hideCurrentSnackBar();
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(codeField, -200, scrollable: scrollable);
    await tester.pumpAndSettle();
    await tester.enterText(codeField, 'ASHA-HUB-01');
    await tester.scrollUntilVisible(saveBtn, 200, scrollable: scrollable);
    await tester.pumpAndSettle();
    await tester.tap(saveBtn);
    await tester.pumpAndSettle();

    expect(actions.lastProfileUpdate?['libraryCode'], 'ASHA-HUB-01');
    expect(actions.lastProfileUpdate?['publicUserId'], 'ASHA01');
    expect(actions.lastProfileUpdate?['libraryName'], 'Asha Reading Room');
  });
}

Future<void> _pumpProfile(
  WidgetTester tester, {
  OwnerProfileModel? profile,
  Stream<UserAppControlConfig>? configStream,
  UserAppControlConfig? initialConfig,
  Future<void> Function()? onLogout,
  DateTime? trustedNowUtc,
  double textScale = 1,
  OwnerProfileActions? actions,
}) async {
  final config = initialConfig ??
      UserAppControlConfig.fromMap({
        'ownerProfile': {
          'quickActions': true,
          'notifications': true,
          'helpSupport': true,
          'faq': true,
          'changelog': true,
          'about': true,
        },
      });
  await tester.pumpWidget(
    MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(textScale),
        ),
        child: child!,
      ),
      home: SubscriptionAccessScope(
        access: SubscriptionAccessState(
          isLoaded: true,
          isReadOnly: false,
          hasActiveAccess: true,
          status: 'active',
          planName: 'Starter',
          endDate: DateTime.utc(2026, 8, 20),
          isTimeVerified: true,
          trustedNowUtc: trustedNowUtc ?? DateTime.utc(2026, 7, 29),
        ),
        child: ProfileScreen(
          actions: actions ?? _FakeActions(),
          profileStream: Stream<OwnerProfileModel>.multi(
            (controller) => controller.add(profile ?? _profile()),
            isBroadcast: true,
          ),
          configStream: configStream ?? Stream.value(config),
          onLogout: onLogout,
        ),
      ),
    ),
  );
  await tester.pump();
}

OwnerProfileModel _profile({
  String ownerName = 'Asha',
  String libraryName = 'Asha Reading Room',
  String planName = 'Starter',
  String planType = 'paid',
  String subscriptionStatus = 'active',
  DateTime? subscriptionEndDate,
}) {
  return OwnerProfileModel(
    uid: 'owner-123',
    ownerName: ownerName,
    libraryName: libraryName,
    phone: '9000000000',
    email: 'asha@example.com',
    publicUserId: 'ASHA01',
    address: 'Hisar, Haryana',
    country: 'India',
    state: 'Haryana',
    district: 'Hisar',
    town: 'Hisar',
    photoBase64: '',
    emailVerified: true,
    phoneVerified: false,
    planId: 'starter',
    planName: planName,
    planType: planType,
    billingCycle: 'monthly',
    subscriptionStatus: subscriptionStatus,
    subscriptionStartDate: DateTime.utc(2026, 7, 20),
    subscriptionEndDate: subscriptionEndDate ?? DateTime.utc(2026, 8, 20),
    activeStudents: 18,
    totalStudents: 18,
    totalSeats: 30,
    availableSeats: 7,
    maxActiveStudents: 25,
    maxTotalSeats: 30,
    notificationsEnabled: true,
  );
}

OwnerProfileModel _missingProfile() {
  return OwnerProfileModel(
    uid: 'owner-123',
    ownerName: '',
    libraryName: '',
    phone: '',
    email: '',
    publicUserId: '',
    address: '',
    country: '',
    state: '',
    district: '',
    town: '',
    photoBase64: '',
    emailVerified: false,
    phoneVerified: false,
    planName: '',
    subscriptionStatus: 'none',
    subscriptionEndDate: null,
    activeStudents: 0,
    totalSeats: 0,
    availableSeats: 0,
    maxActiveStudents: 0,
    maxTotalSeats: 0,
    notificationsEnabled: true,
  );
}

class _FakeActions implements OwnerProfileActions {
  final List<bool> walletAutoPayUpdates = [];
  final List<bool> showFeeReceiptUpdates = [];
  Map<String, String?>? lastProfileUpdate;

  @override
  Future<void> removeLibraryLogo() async {}

  @override
  Future<String> updateLibraryLogo(String filePath) async => 'logo-url';

  @override
  Future<void> updateNotifications(bool enabled) async {}

  @override
  Future<void> updateWalletAutoPay(bool enabled) async {
    walletAutoPayUpdates.add(enabled);
  }

  @override
  Future<void> updateShowFeeReceiptAfterPayment(bool enabled) async {
    showFeeReceiptUpdates.add(enabled);
  }

  @override
  Future<void> updatePhoto(String photoBase64) async {}

  @override
  Future<void> updateProfile({
    required String ownerName,
    required String libraryName,
    required String phone,
    required String publicUserId,
    String? libraryCode,
    required String country,
    required String state,
    required String district,
    required String town,
  }) async {
    lastProfileUpdate = {
      'ownerName': ownerName,
      'libraryName': libraryName,
      'phone': phone,
      'publicUserId': publicUserId,
      'libraryCode': libraryCode,
      'country': country,
      'state': state,
      'district': district,
      'town': town,
    };
  }
}
