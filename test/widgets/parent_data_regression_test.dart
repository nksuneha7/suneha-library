import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my123/screens/subscription/subscription_plan_screen.dart';
import 'package:my123/screens/subscription/user_subscription_models.dart';
import 'package:my123/super_admin/modules/dashboard/widgets/bottom_nav_bar.dart';

void main() {
  testWidgets('subscription summary columns do not compete for parent data',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 780));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SelectedPlanBottomBar(
            plan: null,
            cycle: BillingCycle.yearly,
            coupon: null,
            isRequesting: false,
            onApplyCoupon: () {},
            onRemoveCoupon: () {},
            onProceed: () {},
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Selected Plan'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Super Admin bottom navigation owns each Expanded directly',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          bottomNavigationBar: BottomNavBar(
            selectedIndex: 0,
            onSelected: (_) {},
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Dashboard'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
