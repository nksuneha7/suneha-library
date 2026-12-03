import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my123/screens/library_step_three_screen.dart';
import 'package:my123/screens/profile/owner_profile_model.dart';
import 'package:my123/screens/profile/subscription_plan_details_screen.dart';
import 'package:my123/screens/subscription_access_gate.dart';
import 'package:my123/services/subscription_access_service.dart';
import 'package:my123/widgets/library_setup_guide_card.dart';

void main() {
  testWidgets(
      'LibraryStepThreeScreen pre-warms trusted time and routes through verified subscription scope',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    var prewarmCalls = 0;
    final accessController = StreamController<SubscriptionAccessState>();
    addTearDown(accessController.close);

    final verifiedNowUtc = DateTime.utc(2026, 12, 1, 10, 0);
    final expiryUtc = DateTime.utc(2026, 12, 15, 10, 0);

    final sampleProfile = OwnerProfileModel(
      uid: 'owner-1',
      ownerName: 'Bola Baba',
      libraryName: 'Bola Baba',
      phone: '9999999999',
      email: 'bola@example.com',
      publicUserId: 'SUN00001',
      address: '',
      country: 'India',
      state: 'UP',
      district: '',
      town: '',
      photoBase64: '',
      emailVerified: false,
      phoneVerified: false,
      planId: 'free_trial',
      planName: 'Trial Plan',
      planType: 'trial',
      billingCycle: 'trial',
      subscriptionStatus: 'trial',
      subscriptionStartDate: verifiedNowUtc,
      subscriptionEndDate: expiryUtc,
      activeStudents: 0,
      totalSeats: 0,
      availableSeats: 0,
      maxActiveStudents: 250,
      maxTotalSeats: 100,
      notificationsEnabled: true,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: LibraryStepThreeScreen(
          libraryName: 'Bola Baba',
          ownerName: 'Bola Baba',
          onPrewarmTrustedTime: () => prewarmCalls++,
          dashboardBuilder: (_) => SubscriptionAccessGate(
            accessStream: accessController.stream,
            child: Builder(
              builder: (context) {
                final access = SubscriptionAccessScope.of(context);
                return Scaffold(
                  body: Column(
                    children: [
                      LibrarySetupGuideCard(
                        progress: const LibrarySetupProgress(
                          hasRoomSeats: false,
                          hasActiveShift: false,
                          hasStudents: false,
                        ),
                        onAddRoom: () {},
                        onAddShift: () {},
                        onAddStudent: () {},
                        isReadOnly: access.isReadOnly,
                      ),
                      Expanded(
                        child: SubscriptionPlanDetailsScreen(
                          initialProfile: sampleProfile,
                          showUpgradeAction: false,
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );

    expect(prewarmCalls, 1);

    final goToDashboard = find.text('Go to Dashboard');
    expect(goToDashboard, findsOneWidget);
    await tester.ensureVisible(goToDashboard);
    await tester.tap(goToDashboard);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    accessController.add(
      SubscriptionAccessState.fromMap(
        {
          'status': 'trial',
          'planName': 'Trial Plan',
          'endDate': expiryUtc,
        },
        trustedNowUtc: verifiedNowUtc,
      ),
    );
    await tester.pumpAndSettle();

    // Setup card unlocks Step 1 instead of falsely showing "Subscription required".
    expect(find.text('Step 1: Add Room & Seats'), findsOneWidget);
    expect(find.text('Subscription required'), findsNothing);

    // Subscription scope provides verified UTC time instead of "Verification pending".
    expect(find.text('Verification pending'), findsNothing);
    expect(find.textContaining('day'), findsWidgets);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
      'LibraryStepThreeScreen awaits trusted time before opening dashboard and prevents double taps',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final syncCompleter = Completer<void>();
    var syncCalls = 0;
    var dashboardMounts = 0;

    await tester.pumpWidget(
      MaterialApp(
        home: LibraryStepThreeScreen(
          libraryName: 'Bola Baba',
          ownerName: 'Bola Baba',
          onPrewarmTrustedTime: () {},
          ensureTrustedTime: () {
            syncCalls++;
            return syncCompleter.future;
          },
          dashboardBuilder: (_) {
            dashboardMounts++;
            return const Scaffold(body: Text('Verified Dashboard'));
          },
        ),
      ),
    );

    final goToDashboard = find.text('Go to Dashboard');
    await tester.ensureVisible(goToDashboard);
    await tester.tap(goToDashboard);
    await tester.pump();

    expect(find.text('Preparing Dashboard...'), findsOneWidget);
    expect(dashboardMounts, 0);

    // Tapping again while syncing should be ignored.
    await tester.tap(find.text('Preparing Dashboard...'));
    await tester.pump();
    expect(syncCalls, 1);

    syncCompleter.complete();
    await tester.pumpAndSettle();

    expect(dashboardMounts, 1);
    expect(find.text('Verified Dashboard'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
