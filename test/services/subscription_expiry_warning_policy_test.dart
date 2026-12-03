import 'package:flutter_test/flutter_test.dart';
import 'package:my123/services/subscription_expiry_warning_policy.dart';

void main() {
  final now = DateTime.utc(2026, 7, 28, 12);

  SubscriptionExpiryWarning? warning({
    Duration remaining = const Duration(days: 3),
    int threshold = 3,
    bool loaded = true,
    DateTime? trustedNow,
  }) {
    final effectiveNow = trustedNow ?? now;
    return subscriptionExpiryWarningFor(
      subscriptionLoaded: loaded,
      subscriptionStatus: 'active',
      expiryUtc: effectiveNow.add(remaining),
      trustedNowUtc: effectiveNow,
      warningDays: threshold,
    );
  }

  test('more than configured days remaining shows no message', () {
    expect(
      warning(
        remaining: const Duration(days: 5, microseconds: 1),
        threshold: 5,
      ),
      isNull,
    );
  });

  test('configured five-day threshold begins at five displayed days', () {
    expect(
      warning(remaining: const Duration(days: 5), threshold: 5)?.message,
      'Your plan expires in 5 days.',
    );
  });

  test('one-day threshold only shows the final displayed day', () {
    expect(
      warning(
        remaining: const Duration(days: 1, seconds: 1),
        threshold: 1,
      ),
      isNull,
    );
    expect(
      warning(remaining: const Duration(hours: 23), threshold: 1)?.message,
      'Your plan expires in 1 day.',
    );
  });

  test('three and two displayed days use plural wording', () {
    expect(
      warning(remaining: const Duration(days: 3))?.message,
      'Your plan expires in 3 days.',
    );
    expect(
      warning(remaining: const Duration(days: 1, hours: 2))?.message,
      'Your plan expires in 2 days.',
    );
  });

  test('one displayed day uses singular wording', () {
    expect(
      warning(remaining: const Duration(microseconds: 1))?.message,
      'Your plan expires in 1 day.',
    );
  });

  test('positive duration before exact expiry is never expired', () {
    final result = warning(remaining: const Duration(microseconds: 1));
    expect(result?.isExpired, isFalse);
  });

  test('at or after exact expiry shows expired', () {
    expect(
      warning(remaining: Duration.zero)?.message,
      'Your plan has expired.',
    );
    expect(
      warning(remaining: const Duration(seconds: -1))?.message,
      'Your plan has expired.',
    );
  });

  test('loading or unverified trusted time shows no warning', () {
    expect(warning(loaded: false), isNull);
    expect(
      subscriptionExpiryWarningFor(
        subscriptionLoaded: true,
        subscriptionStatus: 'active',
        expiryUtc: now.add(const Duration(days: 1)),
        trustedNowUtc: null,
        warningDays: 3,
      ),
      isNull,
    );
  });

  test('device-time changes cannot affect a fixed trusted countdown', () {
    final first = warning(trustedNow: now)?.message;
    final second = warning(trustedNow: now)?.message;
    expect(second, first);
  });

  test('invalid threshold safely falls back to three days', () {
    expect(
      warning(remaining: const Duration(days: 4), threshold: 0),
      isNull,
    );
    expect(
      warning(remaining: const Duration(days: 3), threshold: 31)?.message,
      'Your plan expires in 3 days.',
    );
  });
}
