import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my123/screens/profile/owner_profile_model.dart';
import 'package:my123/screens/profile/subscription_plan_details_screen.dart';
import 'package:my123/screens/subscription_access_gate.dart';
import 'package:my123/services/canonical_entitlement.dart';
import 'package:my123/services/subscription_access_service.dart';

void main() {
  testWidgets('schema v2 Growth limits display finite values, not Unlimited',
      (tester) async {
    final profile = OwnerProfileModel.fromSources(
      uid: 'owner-growth',
      authEmail: '',
      authEmailVerified: false,
      user: const {},
      profile: const {},
      library: const {},
      stats: const {'activeStudents': 18, 'totalSeats': 30},
      subscription: {
        'planId': 'growth',
        'status': 'active',
        'entitlementSnapshot': {
          'schemaVersion': 2,
          'planId': 'growth',
          'planName': 'Growth Plan',
          'planType': 'paid',
          'planVersion': 1,
          'status': 'active',
          'billingCycle': 'monthly',
          'startDate': DateTime.utc(2026, 7, 20),
          'endDate': DateTime.utc(2026, 8, 20),
          'trialDays': 0,
          'limits': {
            for (final entry in const {
              'activeStudents': 250,
              'totalSeats': 150,
              'rooms': 3,
              'devices': 3,
              'expenseEntriesPerMonth': 600,
              'shifts': 6,
              'feePaymentsPerMonth': 600,
              'maxSeatsPerRoom': 150,
              'maxSeatCreatePerOperation': 50,
            }.entries)
              entry.key: {'unlimited': false, 'value': entry.value},
          },
          'features': <String, dynamic>{},
        },
      },
    );
    await _pumpDetails(tester, profile);

    expect(find.text('Growth Plan'), findsWidgets);
    expect(find.text('18 / 250'), findsOneWidget);
    expect(find.text('30 / 150'), findsOneWidget);
    expect(find.text('3'), findsNWidgets(2));
    expect(find.textContaining('Unlimited'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  test('trusted remaining duration uses exact expiry and correct grammar', () {
    final now = DateTime.utc(2026, 7, 29, 12);

    expect(
      trustedRemainingLabel(DateTime.utc(2026, 7, 30, 11), now),
      '1 day',
    );
    expect(
      trustedRemainingLabel(DateTime.utc(2026, 8, 2, 12), now),
      '4 days',
    );
    expect(trustedRemainingLabel(now, now), 'Expired');
    expect(
      trustedRemainingLabel(now.subtract(const Duration(microseconds: 1)), now),
      'Expired',
    );
    expect(
      trustedRemainingLabel(now.add(const Duration(microseconds: 1)), now),
      '1 day',
    );
    expect(trustedRemainingLabel(null, now), isNull);
  });

  test('legacy trial names are normalized for presentation only', () {
    expect(formatPlanDisplayName('trail'), 'Trial Plan');
    expect(formatPlanDisplayName('trial'), 'Trial Plan');
    expect(formatPlanDisplayName('premium annual'), 'Premium Annual');
    expect(formatPlanDisplayName('Gold Plus'), 'Gold Plus');
  });

  testWidgets('details bind real dates, limits, usage and entitlements',
      (tester) async {
    await _pumpDetails(tester, _profile());

    expect(find.text('Starter Plan'), findsWidgets);
    expect(find.text('20 Jul 2026'), findsOneWidget);
    expect(find.text('20 Aug 2026'), findsOneWidget);
    expect(find.text('18 / 25'), findsOneWidget);
    expect(find.text('23 / 30'), findsOneWidget);
    expect(find.text('5'), findsOneWidget);
    expect(find.text('Advanced Analytics'), findsOneWidget);
    expect(find.text('Export Pdf'), findsOneWidget);
  });

  testWidgets('unlimited and missing limits never show fake denominators',
      (tester) async {
    await _pumpDetails(
      tester,
      _profile(
        activeStudentLimit: PlanLimit.unlimited(),
        totalSeatLimit: null,
        maxTotalSeats: 0,
      ),
    );

    expect(find.text('18 / Unlimited'), findsOneWidget);
    expect(find.text('18 / 0'), findsNothing);
    expect(find.text('23 / 0'), findsNothing);
    expect(find.text('Not configured'), findsWidgets);
  });

  testWidgets('narrow and large-text details layouts do not overflow',
      (tester) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await _pumpDetails(tester, _profile(), textScale: 1.5);
    await tester.drag(
      find.byKey(const Key('plan-details-scroll')),
      const Offset(0, -1000),
    );
    await tester.pump();

    expect(tester.takeException(), isNull);
  });

  testWidgets('missing subscription shows a genuine empty state',
      (tester) async {
    await _pumpDetails(
      tester,
      _profile(
        planId: '',
        planName: '',
        status: 'none',
        planType: '',
      ),
    );

    expect(find.text('No subscription assigned'), findsOneWidget);
    expect(find.text('Starter Plan'), findsNothing);
    expect(find.text('0 / 0'), findsNothing);
  });
}

Future<void> _pumpDetails(
  WidgetTester tester,
  OwnerProfileModel profile, {
  double textScale = 1,
}) async {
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
          status: profile.subscriptionStatus,
          planName: profile.planName,
          endDate: profile.subscriptionEndDate,
          isTimeVerified: true,
          trustedNowUtc: DateTime.utc(2026, 7, 29),
        ),
        child: SubscriptionPlanDetailsScreen(
          initialProfile: profile,
          showUpgradeAction: false,
        ),
      ),
    ),
  );
  await tester.pump();
}

OwnerProfileModel _profile({
  String planId = 'starter',
  String planName = 'Starter Plan',
  String planType = 'paid',
  String status = 'active',
  PlanLimit? activeStudentLimit,
  PlanLimit? totalSeatLimit,
  int maxTotalSeats = 30,
}) {
  return OwnerProfileModel(
    uid: 'owner-123',
    ownerName: 'Asha',
    libraryName: 'Asha Reading Room',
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
    planId: planId,
    planName: planName,
    planType: planType,
    billingCycle: 'monthly',
    subscriptionStatus: status,
    subscriptionStartDate: DateTime.utc(2026, 7, 20),
    subscriptionEndDate: DateTime.utc(2026, 8, 20),
    activeStudents: 18,
    totalSeats: 30,
    availableSeats: 7,
    maxActiveStudents: activeStudentLimit == null ? 25 : 0,
    maxTotalSeats: maxTotalSeats,
    activeStudentLimit: activeStudentLimit ?? PlanLimit.finite(25),
    totalSeatLimit:
        totalSeatLimit ?? (maxTotalSeats > 0 ? PlanLimit.finite(30) : null),
    roomLimit: PlanLimit.finite(5),
    shiftLimit: PlanLimit.finite(3),
    deviceLimit: PlanLimit.finite(2),
    expenseEntryLimit: PlanLimit.finite(100),
    feePaymentLimit: PlanLimit.unlimited(),
    planFeatures: const {
      'advancedAnalytics': true,
      'exportPdf': true,
      'attendance': false,
    },
    entitlementSource: 'subscription_snapshot',
    notificationsEnabled: true,
  );
}
