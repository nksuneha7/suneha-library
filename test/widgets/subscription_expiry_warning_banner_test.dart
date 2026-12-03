import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my123/services/subscription_access_service.dart';
import 'package:my123/widgets/subscription_expiry_warning_banner.dart';

void main() {
  final now = DateTime.utc(2026, 7, 28, 12);

  SubscriptionAccessState access({
    required DateTime expiry,
    bool loaded = true,
    bool verified = true,
    DateTime? trustedTime,
  }) {
    return SubscriptionAccessState(
      isLoaded: loaded,
      isReadOnly: false,
      hasActiveAccess: true,
      status: 'active',
      planName: 'Basic',
      endDate: expiry,
      isTimeVerified: verified,
      trustedNowUtc: verified ? trustedTime ?? now : null,
    );
  }

  Widget app({
    required SubscriptionAccessState state,
    int warningDays = 3,
  }) {
    return MaterialApp(
      home: Scaffold(
        body: SubscriptionExpiryWarningBanner(
          access: state,
          warningDays: warningDays,
          onRenew: () {},
        ),
      ),
    );
  }

  testWidgets('loading and unverified states never flash a warning',
      (tester) async {
    await tester.pumpWidget(app(
      state: access(
        expiry: now.subtract(const Duration(days: 1)),
        loaded: false,
      ),
    ));
    expect(find.byKey(const Key('subscription-expiry-warning')), findsNothing);

    await tester.pumpWidget(app(
      state: access(
        expiry: now.subtract(const Duration(days: 1)),
        verified: false,
      ),
    ));
    expect(find.byKey(const Key('subscription-expiry-warning')), findsNothing);
  });

  testWidgets('renewal removes the previous warning immediately',
      (tester) async {
    await tester.pumpWidget(app(
      state: access(expiry: now.subtract(const Duration(seconds: 1))),
    ));
    expect(find.text('Your plan has expired.'), findsOneWidget);

    await tester.pumpWidget(app(
      state: access(expiry: now.add(const Duration(days: 20))),
    ));
    await tester.pump();
    expect(find.byKey(const Key('subscription-expiry-warning')), findsNothing);
  });

  testWidgets('config change updates warning without app restart',
      (tester) async {
    final state = access(expiry: now.add(const Duration(days: 5)));
    await tester.pumpWidget(app(state: state, warningDays: 3));
    expect(find.byKey(const Key('subscription-expiry-warning')), findsNothing);

    await tester.pumpWidget(app(state: state, warningDays: 5));
    await tester.pump();
    expect(find.text('Your plan expires in 5 days.'), findsOneWidget);
  });

  testWidgets('trusted-time tick updates the countdown', (tester) async {
    final expiry = now.add(const Duration(days: 3));
    await tester.pumpWidget(app(
      state: access(expiry: expiry, trustedTime: now),
    ));
    expect(find.text('Your plan expires in 3 days.'), findsOneWidget);

    await tester.pumpWidget(app(
      state: access(
        expiry: expiry,
        trustedTime: now.add(const Duration(days: 1)),
      ),
    ));
    await tester.pump();
    expect(find.text('Your plan expires in 2 days.'), findsOneWidget);
  });

  testWidgets('affected warning contains none of the prohibited wording',
      (tester) async {
    await tester.pumpWidget(app(
      state: access(expiry: now.add(const Duration(days: 1))),
    ));
    final text = tester
        .widgetList<Text>(find.byType(Text))
        .map((widget) => widget.data ?? '')
        .join(' ')
        .toLowerCase();
    for (final phrase in [
      'read-only',
      'read only',
      'readonly',
      'view-only',
      'view only',
      'writes blocked',
      'writing blocked',
    ]) {
      expect(text, isNot(contains(phrase)));
    }
  });
}
