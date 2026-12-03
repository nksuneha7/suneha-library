import 'package:flutter/material.dart';

import '../../services/canonical_entitlement.dart';
import '../subscription/subscription_plan_screen.dart';
import '../subscription_access_gate.dart';
import 'owner_profile_model.dart';

class SubscriptionPlanDetailsScreen extends StatelessWidget {
  const SubscriptionPlanDetailsScreen({
    super.key,
    required this.initialProfile,
    this.profileStream,
    this.showUpgradeAction = true,
    this.trustedNowUtc,
    this.timeVerified,
  });

  final OwnerProfileModel initialProfile;
  final Stream<OwnerProfileModel>? profileStream;
  final bool showUpgradeAction;
  final DateTime? trustedNowUtc;
  final bool? timeVerified;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<OwnerProfileModel>(
      stream: profileStream,
      initialData: initialProfile,
      builder: (context, snapshot) {
        if (snapshot.hasError && !snapshot.hasData) {
          return const _DetailsState(
            icon: Icons.cloud_off_rounded,
            title: 'Plan details could not be loaded',
            message: 'Check your connection and try again.',
          );
        }
        final profile = snapshot.data;
        if (profile == null) {
          return const Scaffold(
            backgroundColor: Color(0xfff7f5fb),
            body: Center(child: CircularProgressIndicator()),
          );
        }
        if (profile.planId.isEmpty &&
            profile.planName.isEmpty &&
            profile.subscriptionStatus == 'none') {
          return const _DetailsState(
            icon: Icons.workspace_premium_outlined,
            title: 'No subscription assigned',
            message: 'Current plan information is not available.',
          );
        }
        final access = SubscriptionAccessScope.of(context);
        final verified = timeVerified ?? access.isTimeVerified;
        final trustedNow = trustedNowUtc ?? access.trustedNowUtc;
        return _PlanDetailsContent(
          profile: profile,
          trustedNowUtc: verified ? trustedNow : null,
          showUpgradeAction: showUpgradeAction,
        );
      },
    );
  }
}

class _PlanDetailsContent extends StatelessWidget {
  const _PlanDetailsContent({
    required this.profile,
    required this.trustedNowUtc,
    required this.showUpgradeAction,
  });

  final OwnerProfileModel profile;
  final DateTime? trustedNowUtc;
  final bool showUpgradeAction;

  @override
  Widget build(BuildContext context) {
    final remaining = trustedRemainingLabel(
      profile.subscriptionEndDate,
      trustedNowUtc,
    );
    final enabledFeatures = profile.planFeatures.entries
        .where((entry) => entry.value)
        .toList(growable: false);
    final limits = <_LimitItem>[
      _LimitItem(
        'Active Students',
        profile.resolvedStudentLimit,
        Icons.groups_rounded,
        usage: profile.activeStudents,
      ),
      _LimitItem(
        'Total Seats',
        profile.resolvedSeatLimit,
        Icons.chair_alt_rounded,
        usage: profile.seatsUsed,
      ),
      _LimitItem('Rooms', profile.roomLimit, Icons.meeting_room_rounded),
      _LimitItem('Shifts', profile.shiftLimit, Icons.schedule_rounded),
      _LimitItem('Devices', profile.deviceLimit, Icons.devices_rounded),
      _LimitItem(
        'Expense Entries / Month',
        profile.expenseEntryLimit,
        Icons.receipt_long_rounded,
      ),
      _LimitItem(
        'Fee Payments / Month',
        profile.feePaymentLimit,
        Icons.payments_rounded,
      ),
    ];

    return Scaffold(
      backgroundColor: const Color(0xfff7f5fb),
      body: SafeArea(
        bottom: false,
        child: CustomScrollView(
          key: const Key('plan-details-scroll'),
          slivers: [
            SliverToBoxAdapter(
              child: _DetailsHero(
                profile: profile,
                remaining: remaining,
              ),
            ),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(
                16,
                0,
                16,
                MediaQuery.paddingOf(context).bottom + 32,
              ),
              sliver: SliverToBoxAdapter(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 860),
                    child: Transform.translate(
                      offset: const Offset(0, -18),
                      child: Column(
                        children: [
                          _PremiumDetailsCard(
                            title: 'Subscription Information',
                            icon: Icons.event_available_rounded,
                            child: _ResponsiveInfoGrid(
                              items: [
                                _InfoItem(
                                  'Plan Type',
                                  _planTypeLabel(profile),
                                ),
                                _InfoItem(
                                  'Status',
                                  _titleWords(profile.subscriptionStatus),
                                ),
                                _InfoItem(
                                  'Started',
                                  formatProfileDate(
                                    profile.subscriptionStartDate,
                                  ),
                                ),
                                _InfoItem(
                                  'Valid Until',
                                  formatProfileDate(
                                    profile.subscriptionEndDate,
                                  ),
                                ),
                                _InfoItem(
                                  'Remaining',
                                  remaining ?? 'Verification pending',
                                ),
                                if (profile.billingCycle.isNotEmpty)
                                  _InfoItem(
                                    'Billing Cycle',
                                    _titleWords(profile.billingCycle),
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 14),
                          _PremiumDetailsCard(
                            title: 'Limits & Current Usage',
                            icon: Icons.speed_rounded,
                            child: LayoutBuilder(
                              builder: (context, constraints) {
                                final columns = constraints.maxWidth >= 620
                                    ? 3
                                    : constraints.maxWidth >= 360
                                        ? 2
                                        : 1;
                                final gap = 10.0;
                                final width = (constraints.maxWidth -
                                        gap * (columns - 1)) /
                                    columns;
                                return Wrap(
                                  spacing: gap,
                                  runSpacing: gap,
                                  children: [
                                    for (final item in limits)
                                      SizedBox(
                                        width: width,
                                        child: _LimitTile(item: item),
                                      ),
                                  ],
                                );
                              },
                            ),
                          ),
                          const SizedBox(height: 14),
                          _PremiumDetailsCard(
                            title: 'Included Features',
                            icon: Icons.auto_awesome_rounded,
                            child: enabledFeatures.isEmpty
                                ? const _NotConfigured(
                                    message:
                                        'No enabled feature entitlements are '
                                        'recorded for this subscription.',
                                  )
                                : Wrap(
                                    spacing: 9,
                                    runSpacing: 9,
                                    children: [
                                      for (final feature in enabledFeatures)
                                        _FeatureChip(name: feature.key),
                                    ],
                                  ),
                          ),
                          if (showUpgradeAction) ...[
                            const SizedBox(height: 16),
                            SizedBox(
                              width: double.infinity,
                              height: 54,
                              child: FilledButton.icon(
                                key: const Key('plan-details-upgrade'),
                                onPressed: () {
                                  Navigator.of(context).push(
                                    MaterialPageRoute(
                                      builder: (_) =>
                                          const SubscriptionPlanScreen(),
                                    ),
                                  );
                                },
                                style: FilledButton.styleFrom(
                                  backgroundColor: const Color(0xff6d28d9),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(18),
                                  ),
                                ),
                                icon: Icon(
                                  profile.hasActivePlan
                                      ? Icons.autorenew_rounded
                                      : Icons.rocket_launch_rounded,
                                ),
                                label: Text(
                                  profile.hasActivePlan
                                      ? 'Renew or Change Plan'
                                      : 'View Available Plans',
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DetailsHero extends StatelessWidget {
  const _DetailsHero({required this.profile, required this.remaining});

  final OwnerProfileModel profile;
  final String? remaining;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 42),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xff4f35d5), Color(0xff7c2fe0)],
        ),
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(30)),
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 860),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              IconButton(
                key: const Key('plan-details-back'),
                onPressed: () => Navigator.maybePop(context),
                icon: const Icon(
                  Icons.arrow_back_rounded,
                  color: Colors.white,
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                'Plan Details',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 25,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 5),
              const Text(
                'Your authoritative subscription and entitlement summary',
                style: TextStyle(color: Color(0xffe9ddff), fontSize: 12),
              ),
              const SizedBox(height: 15),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _HeroBadge(
                    icon: Icons.workspace_premium_rounded,
                    text: formatPlanDisplayName(profile.displayPlanName),
                  ),
                  if (remaining != null)
                    _HeroBadge(
                      icon: Icons.schedule_rounded,
                      text: remaining!,
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PremiumDetailsCard extends StatelessWidget {
  const _PremiumDetailsCard({
    required this.title,
    required this.icon,
    required this.child,
  });

  final String title;
  final IconData icon;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(23),
        border: Border.all(color: const Color(0xffeee9f8)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: const Color(0xff6d28d9), size: 21),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          child,
        ],
      ),
    );
  }
}

class _ResponsiveInfoGrid extends StatelessWidget {
  const _ResponsiveInfoGrid({required this.items});

  final List<_InfoItem> items;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth >= 520 ? 3 : 2;
        final gap = 10.0;
        final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final item in items)
              SizedBox(
                width: width,
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xfffaf8ff),
                    borderRadius: BorderRadius.circular(15),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.label,
                        style: const TextStyle(
                          color: Color(0xff64748b),
                          fontSize: 10.5,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        item.value,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.w900,
                          height: 1.2,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _LimitTile extends StatelessWidget {
  const _LimitTile({required this.item});

  final _LimitItem item;

  @override
  Widget build(BuildContext context) {
    final limit = item.limit;
    final value = limit == null
        ? 'Not configured'
        : limit.unlimited
            ? item.usage == null
                ? 'Unlimited'
                : '${item.usage} / Unlimited'
            : item.usage == null
                ? '${limit.value}'
                : '${item.usage} / ${limit.value}';
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xfffaf8ff),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Icon(item.icon, color: const Color(0xff6d28d9), size: 21),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xff64748b),
                    fontSize: 10.5,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w900),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _FeatureChip extends StatelessWidget {
  const _FeatureChip({required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
      decoration: BoxDecoration(
        color: const Color(0xfff0fdf4),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xffbbf7d0)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.check_circle_rounded,
            color: Color(0xff16a34a),
            size: 17,
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              _featureLabel(name),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style:
                  const TextStyle(fontWeight: FontWeight.w800, fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }
}

class _NotConfigured extends StatelessWidget {
  const _NotConfigured({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xfffaf8ff),
        borderRadius: BorderRadius.circular(15),
      ),
      child: Text(
        message,
        textAlign: TextAlign.center,
        style: const TextStyle(color: Color(0xff64748b), height: 1.35),
      ),
    );
  }
}

class _HeroBadge extends StatelessWidget {
  const _HeroBadge({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: Colors.white, size: 17),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              text,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DetailsState extends StatelessWidget {
  const _DetailsState({
    required this.icon,
    required this.title,
    required this.message,
  });

  final IconData icon;
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xfff7f5fb),
      appBar: AppBar(title: const Text('Plan Details')),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 52, color: const Color(0xff6d28d9)),
              const SizedBox(height: 14),
              Text(
                title,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 7),
              Text(
                message,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Color(0xff64748b)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _InfoItem {
  const _InfoItem(this.label, this.value);
  final String label;
  final String value;
}

class _LimitItem {
  const _LimitItem(this.label, this.limit, this.icon, {this.usage});
  final String label;
  final PlanLimit? limit;
  final IconData icon;
  final int? usage;
}

String formatPlanDisplayName(String value) {
  final clean = value.trim();
  if (clean.isEmpty) return 'Not configured';
  final normalized =
      clean.toLowerCase().replaceAll('_', ' ').replaceAll('-', ' ');
  if (normalized == 'trial' ||
      normalized == 'trail' ||
      normalized == 'free trial' ||
      normalized == 'trial plan') {
    return 'Trial Plan';
  }
  if (clean == clean.toLowerCase()) return _titleWords(clean);
  return clean;
}

int? trustedRemainingDays(DateTime? expiryUtc, DateTime? trustedNowUtc) {
  if (expiryUtc == null || trustedNowUtc == null) return null;
  final difference = expiryUtc.toUtc().difference(trustedNowUtc.toUtc());
  if (difference <= Duration.zero) return 0;
  return (difference.inMicroseconds / Duration.microsecondsPerDay).ceil();
}

String? trustedRemainingLabel(
  DateTime? expiryUtc,
  DateTime? trustedNowUtc,
) {
  final days = trustedRemainingDays(expiryUtc, trustedNowUtc);
  if (days == null) return null;
  if (days == 0) return 'Expired';
  return '$days ${days == 1 ? 'day' : 'days'}';
}

String formatProfileDate(DateTime? value) {
  if (value == null) return 'Not configured';
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  final utc = value.toUtc();
  return '${utc.day} ${months[utc.month - 1]} ${utc.year}';
}

String _planTypeLabel(OwnerProfileModel profile) {
  if (profile.isTrial) return 'Trial';
  if (profile.planType.isNotEmpty) return _titleWords(profile.planType);
  if (profile.hasActivePlan) return 'Paid';
  return 'Not configured';
}

String _featureLabel(String key) {
  final spaced = key.replaceAllMapped(
    RegExp(r'([a-z])([A-Z])'),
    (match) => '${match.group(1)} ${match.group(2)}',
  );
  return _titleWords(spaced.replaceAll('_', ' '));
}

String _titleWords(String value) {
  return value
      .trim()
      .replaceAll('_', ' ')
      .split(RegExp(r'\s+'))
      .where((part) => part.isNotEmpty)
      .map(
        (part) =>
            '${part.substring(0, 1).toUpperCase()}${part.substring(1).toLowerCase()}',
      )
      .join(' ');
}
