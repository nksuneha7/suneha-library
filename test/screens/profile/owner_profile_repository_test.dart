import 'package:flutter_test/flutter_test.dart';
import 'package:my123/screens/profile/owner_profile_repository.dart';

void main() {
  test('immutable snapshot avoids a referenced plan read', () {
    expect(
      subscriptionNeedsPlanFallback({
        'planId': 'plan-a',
        'entitlementSnapshot': {'schemaVersion': 3},
      }),
      isFalse,
    );
  });

  test('legacy planId-only subscription requests one plan fallback', () {
    expect(
      subscriptionNeedsPlanFallback({'planId': 'legacy-plan'}),
      isTrue,
    );
  });

  test('empty subscription does not request a plan fallback', () {
    expect(subscriptionNeedsPlanFallback(const {}), isFalse);
  });
}
