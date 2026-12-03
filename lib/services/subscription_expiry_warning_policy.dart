class SubscriptionExpiryWarning {
  const SubscriptionExpiryWarning({
    required this.message,
    required this.isExpired,
    this.remainingDays,
  });

  final String message;
  final bool isExpired;
  final int? remainingDays;
}

SubscriptionExpiryWarning? subscriptionExpiryWarningFor({
  required bool subscriptionLoaded,
  required String subscriptionStatus,
  required DateTime? expiryUtc,
  required DateTime? trustedNowUtc,
  required int warningDays,
}) {
  if (!subscriptionLoaded || expiryUtc == null || trustedNowUtc == null) {
    return null;
  }

  final normalizedStatus = subscriptionStatus.trim().toLowerCase();
  if (normalizedStatus != 'active' &&
      normalizedStatus != 'trial' &&
      normalizedStatus != 'expired') {
    return null;
  }

  final remaining = expiryUtc.toUtc().difference(trustedNowUtc.toUtc());
  if (remaining <= Duration.zero) {
    return const SubscriptionExpiryWarning(
      message: 'Your plan has expired.',
      isExpired: true,
    );
  }

  final effectiveWarningDays =
      warningDays >= 1 && warningDays <= 30 ? warningDays : 3;
  final remainingDays =
      (remaining.inMicroseconds + Duration.microsecondsPerDay - 1) ~/
          Duration.microsecondsPerDay;
  if (remainingDays > effectiveWarningDays) return null;

  return SubscriptionExpiryWarning(
    message: remainingDays == 1
        ? 'Your plan expires in 1 day.'
        : 'Your plan expires in $remainingDays days.',
    isExpired: false,
    remainingDays: remainingDays,
  );
}
