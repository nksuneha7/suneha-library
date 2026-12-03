import 'package:flutter/material.dart';

import '../screens/subscription/subscription_plan_screen.dart';
import '../services/subscription_access_service.dart';
import '../services/subscription_expiry_warning_policy.dart';

class SubscriptionExpiryWarningBanner extends StatelessWidget {
  const SubscriptionExpiryWarningBanner({
    super.key,
    required this.access,
    required this.warningDays,
    this.trustedNowUtc,
    this.onRenew,
  });

  final SubscriptionAccessState access;
  final int warningDays;
  final DateTime? trustedNowUtc;
  final VoidCallback? onRenew;

  @override
  Widget build(BuildContext context) {
    final warning = subscriptionExpiryWarningFor(
      subscriptionLoaded: access.isLoaded,
      subscriptionStatus: access.status,
      expiryUtc: access.endDate,
      trustedNowUtc: trustedNowUtc ?? access.trustedNowUtc,
      warningDays: warningDays,
    );
    if (warning == null || !access.isTimeVerified) {
      return const SizedBox.shrink();
    }

    final color =
        warning.isExpired ? const Color(0xffdc2626) : const Color(0xffd97706);
    final background =
        warning.isExpired ? const Color(0xfffff1f2) : const Color(0xfffffbeb);
    final border =
        warning.isExpired ? const Color(0xfffecdd3) : const Color(0xfffde68a);

    return Semantics(
      liveRegion: true,
      label: warning.message,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: Container(
            key: const Key('subscription-expiry-warning'),
            width: double.infinity,
            margin: const EdgeInsets.fromLTRB(18, 0, 18, 14),
            padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
            decoration: BoxDecoration(
              color: background,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: border),
            ),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(
                    warning.isExpired
                        ? Icons.event_busy_rounded
                        : Icons.schedule_rounded,
                    color: color,
                    size: 22,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    warning.message,
                    style: TextStyle(
                      color: color,
                      fontSize: 14,
                      fontWeight: FontWeight.w900,
                      height: 1.3,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: onRenew ??
                      () {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => const SubscriptionPlanScreen(),
                          ),
                        );
                      },
                  child: const Text('Renew'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
