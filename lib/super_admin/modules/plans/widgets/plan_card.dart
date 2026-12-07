import 'package:flutter/material.dart';

import '../models/subscription_plan_model.dart';

class PlanCard extends StatelessWidget {
  final SubscriptionPlanModel plan;
  final VoidCallback onEdit;
  final ValueChanged<bool> onActiveChanged;
  final VoidCallback onRetryGooglePlaySync;
  final bool isGooglePlaySyncing;

  const PlanCard({
    super.key,
    required this.plan,
    required this.onEdit,
    required this.onActiveChanged,
    required this.onRetryGooglePlaySync,
    required this.isGooglePlaySyncing,
  });

  @override
  Widget build(BuildContext context) {
    final enabledFeatureCount =
        plan.features.values.where((enabled) => enabled).length;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color:
              plan.isActive ? const Color(0xffbae6fd) : const Color(0xffe5e7eb),
        ),
        boxShadow: [
          BoxShadow(
            blurRadius: 18,
            offset: const Offset(0, 8),
            color: Colors.black.withValues(alpha: 0.05),
          ),
        ],
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxWidth < 360;

          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [Color(0xffe0f2fe), Color(0xffbfdbfe)],
                      ),
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: const Icon(
                      Icons.workspace_premium_rounded,
                      color: Color(0xff0284c7),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                plan.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Color(0xff0f172a),
                                  fontSize: 19,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ),
                            if (plan.isPopular) ...[
                              const SizedBox(width: 8),
                              const _SmallBadge(
                                label: 'Popular',
                                color: Color(0xff0284c7),
                                background: Color(0xffe0f2fe),
                              ),
                            ],
                            if (plan.isFirstFreePlan) ...[
                              const SizedBox(width: 8),
                              const _SmallBadge(
                                label: 'Trial',
                                color: Color(0xff15803d),
                                background: Color(0xffdcfce7),
                              ),
                            ],
                          ],
                        ),
                        if (plan.description.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Text(
                            plan.description,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Color(0xff64748b),
                              fontSize: 13,
                              height: 1.3,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Switch(
                    value: plan.isActive,
                    activeThumbColor: Colors.white,
                    activeTrackColor: const Color(0xff0284c7),
                    inactiveThumbColor: Colors.white,
                    inactiveTrackColor: const Color(0xffcbd5e1),
                    onChanged: onActiveChanged,
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _InfoChip(
                    icon: Icons.groups_rounded,
                    label: _studentsLabel(plan.maxActiveStudents),
                  ),
                  _InfoChip(
                    icon: Icons.devices_rounded,
                    label: _devicesLabel(plan.maxDevices),
                  ),
                  _InfoChip(
                    icon: Icons.timer_rounded,
                    label: plan.isFirstFreePlan
                        ? '${plan.trialDays} days first trial'
                        : '${plan.trialDays} days trial',
                  ),
                  _InfoChip(
                    icon: Icons.tune_rounded,
                    label: 'Sort ${plan.sortOrder}',
                  ),
                  _InfoChip(
                    icon: Icons.check_circle_rounded,
                    label: '$enabledFeatureCount features',
                  ),
                  _InfoChip(
                    icon: Icons.phonelink_setup_rounded,
                    label: plan.includesStudentApp
                        ? 'Student App: On'
                        : 'Student App: Off',
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  _PricePill(label: 'Monthly', amount: plan.monthlyPrice),
                  _PricePill(label: '6 Months', amount: plan.sixMonthPrice),
                  _PricePill(label: 'Yearly', amount: plan.yearlyPrice),
                ],
              ),
              const SizedBox(height: 16),
              _GooglePlayStatusLine(
                plan: plan,
                isSyncing: isGooglePlaySyncing,
                onRetry: onRetryGooglePlaySync,
              ),
              const SizedBox(height: 16),
              Divider(color: Colors.blueGrey.shade50, height: 1),
              const SizedBox(height: 12),
              Flex(
                direction: compact ? Axis.vertical : Axis.horizontal,
                crossAxisAlignment: compact
                    ? CrossAxisAlignment.stretch
                    : CrossAxisAlignment.center,
                children: [
                  _StatusLine(isActive: plan.isActive),
                  SizedBox(width: compact ? 0 : 12, height: compact ? 10 : 0),
                  if (compact)
                    _EditButton(onEdit: onEdit)
                  else
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: _EditButton(onEdit: onEdit),
                      ),
                    ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

class _InfoChip extends StatelessWidget {
  final IconData icon;
  final String label;

  const _InfoChip({
    required this.icon,
    required this.label,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xfff0f9ff),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: const Color(0xffdbeafe)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: const Color(0xff0284c7)),
          const SizedBox(width: 6),
          Text(
            label,
            style: const TextStyle(
              color: Color(0xff0f172a),
              fontSize: 12,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}

class _PricePill extends StatelessWidget {
  final String label;
  final double amount;

  const _PricePill({
    required this.label,
    required this.amount,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minWidth: 136),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      decoration: BoxDecoration(
        color: const Color(0xfff8fafc),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xffe2e8f0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              color: Color(0xff64748b),
              fontSize: 11,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              _formatRupees(amount),
              style: const TextStyle(
                color: Color(0xff0f172a),
                fontSize: 16,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _GooglePlayStatusLine extends StatelessWidget {
  final SubscriptionPlanModel plan;
  final bool isSyncing;
  final VoidCallback onRetry;

  const _GooglePlayStatusLine({
    required this.plan,
    required this.isSyncing,
    required this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    final status = plan.playCatalogSyncStatus.trim().toLowerCase();

    late final String label;
    late final IconData icon;
    late final Color color;

    if (plan.isFirstFreePlan || status == 'not_applicable') {
      label = 'Google Play not required';
      icon = Icons.remove_circle_outline_rounded;
      color = const Color(0xff64748b);
    } else if (isSyncing) {
      label = 'Syncing with Google Play...';
      icon = Icons.sync_rounded;
      color = const Color(0xff0284c7);
    } else {
      switch (status) {
        case 'synced':
          label = 'Google Play synced';
          icon = Icons.verified_rounded;
          color = const Color(0xff16a34a);
          break;

        case 'failed':
          label = 'Google Play sync failed';
          icon = Icons.error_rounded;
          color = const Color(0xffdc2626);
          break;

        case 'pending':
          label = 'Google Play sync pending';
          icon = Icons.schedule_rounded;
          color = const Color(0xffd97706);
          break;

        case 'disabled':
          label = 'Google Play billing disabled';
          icon = Icons.pause_circle_rounded;
          color = const Color(0xff64748b);
          break;

        default:
          label = 'Google Play not synced';
          icon = Icons.cloud_off_rounded;
          color = const Color(0xffd97706);
      }
    }

    final canRetry = !isSyncing &&
        !plan.isFirstFreePlan &&
        plan.playBillingEnabled &&
        (status == 'failed' ||
            status == 'pending' ||
            status == 'not_synced' ||
            status.isEmpty);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xfff8fafc),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: const Color(0xffe2e8f0),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                icon,
                size: 18,
                color: color,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    color: color,
                    fontSize: 13,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              if (canRetry)
                TextButton.icon(
                  onPressed: onRetry,
                  icon: const Icon(
                    Icons.sync_rounded,
                    size: 17,
                  ),
                  label: const Text('Retry'),
                ),
            ],
          ),
          if (plan.playProductId.trim().isNotEmpty) ...[
            const SizedBox(height: 5),
            Text(
              'Product: ${plan.playProductId}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Color(0xff64748b),
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
          if (status == 'failed' &&
              plan.playCatalogSyncError.trim().isNotEmpty) ...[
            const SizedBox(height: 5),
            Text(
              plan.playCatalogSyncError,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Color(0xffb91c1c),
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _StatusLine extends StatelessWidget {
  final bool isActive;

  const _StatusLine({required this.isActive});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          isActive ? Icons.check_circle_rounded : Icons.pause_circle_rounded,
          color: isActive ? const Color(0xff16a34a) : const Color(0xfff97316),
          size: 18,
        ),
        const SizedBox(width: 7),
        Text(
          isActive ? 'Active plan' : 'Inactive plan',
          style: TextStyle(
            color: isActive ? const Color(0xff15803d) : const Color(0xffc2410c),
            fontSize: 13,
            fontWeight: FontWeight.w900,
          ),
        ),
      ],
    );
  }
}

class _EditButton extends StatelessWidget {
  final VoidCallback onEdit;

  const _EditButton({required this.onEdit});

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      onPressed: onEdit,
      icon: const Icon(Icons.edit_rounded, size: 18),
      label: const Text('Edit Plan'),
      style: OutlinedButton.styleFrom(
        foregroundColor: const Color(0xff0369a1),
        side: const BorderSide(color: Color(0xffbae6fd)),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        textStyle: const TextStyle(fontWeight: FontWeight.w900),
      ),
    );
  }
}

class _SmallBadge extends StatelessWidget {
  final String label;
  final Color color;
  final Color background;

  const _SmallBadge({
    required this.label,
    required this.color,
    required this.background,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 11,
          fontWeight: FontWeight.w900,
        ),
      ),
    );
  }
}

String _studentsLabel(int value) {
  if (value <= 0) return 'Unlimited students';
  return '$value students';
}

String _devicesLabel(int value) {
  if (value <= 0) return 'Unlimited devices';
  return '$value devices';
}

String _formatRupees(num value) {
  final rounded = value.round();
  final text = rounded.toString();
  final buffer = StringBuffer();
  for (var i = 0; i < text.length; i++) {
    final fromEnd = text.length - i;
    buffer.write(text[i]);
    if (fromEnd > 1 && fromEnd % 3 == 1) {
      buffer.write(',');
    }
  }
  return 'Rs. $buffer';
}
