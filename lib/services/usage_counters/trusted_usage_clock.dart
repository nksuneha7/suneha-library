abstract class TrustedUsageClock {
  const TrustedUsageClock();

  DateTime trustedNow();

  String currentPeriodKey() => UsagePeriodKey.fromTrustedTime(trustedNow());
}

class FixedTrustedUsageClock extends TrustedUsageClock {
  final DateTime fixedTrustedTime;

  const FixedTrustedUsageClock(this.fixedTrustedTime);

  @override
  DateTime trustedNow() => fixedTrustedTime;
}

class ProvidedTrustedUsageClock extends TrustedUsageClock {
  final DateTime Function() trustedTimeProvider;

  const ProvidedTrustedUsageClock(this.trustedTimeProvider);

  @override
  DateTime trustedNow() => trustedTimeProvider();
}

class UsagePeriodKey {
  const UsagePeriodKey._();

  // The caller must provide trusted time. This helper only normalizes it to UTC.
  static String fromTrustedTime(DateTime trustedTime) {
    final utc = trustedTime.toUtc();
    final month = utc.month.toString().padLeft(2, '0');
    return '${utc.year}$month';
  }

  static bool isValid(String value) {
    if (!RegExp(r'^\d{6}$').hasMatch(value)) return false;
    final month = int.parse(value.substring(4, 6));
    return month >= DateTime.january && month <= DateTime.december;
  }
}
