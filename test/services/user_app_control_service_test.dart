import 'package:flutter_test/flutter_test.dart';
import 'package:my123/services/user_app_control_service.dart';

void main() {
  test('missing warning config uses default three-day fallback', () {
    final config = UserAppControlConfig.fromMap(const {});

    expect(config.subscriptionExpiryWarningDays, 3);
    expect(config.usesDefaultSubscriptionExpiryWarningDays, isTrue);
  });

  test('invalid warning config uses default three-day fallback', () {
    for (final value in [0, 31, '5', 2.5]) {
      final config = UserAppControlConfig.fromMap({
        'subscriptionExpiryWarningDays': value,
      });
      expect(config.subscriptionExpiryWarningDays, 3);
      expect(config.usesDefaultSubscriptionExpiryWarningDays, isTrue);
    }
  });

  test('valid warning config retains its saved value', () {
    final config = UserAppControlConfig.fromMap(
      const {'subscriptionExpiryWarningDays': 5},
    );

    expect(config.subscriptionExpiryWarningDays, 5);
    expect(config.usesDefaultSubscriptionExpiryWarningDays, isFalse);
  });
}
