import 'dart:async';

import 'package:flutter/material.dart';

import '../../services/friendly_error_message.dart';
import 'user_subscription_models.dart';
import 'user_subscription_service.dart';

class UserSubscriptionScreen extends StatefulWidget {
  const UserSubscriptionScreen({super.key});

  @override
  State<UserSubscriptionScreen> createState() => _UserSubscriptionScreenState();
}

class _UserSubscriptionScreenState extends State<UserSubscriptionScreen> {
  BillingCycle _cycle = BillingCycle.yearly;
  UserPlanModel? _selectedPlan;
  bool _isRequesting = false;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xfff8f5ff),
      body: StreamBuilder<List<UserPlanModel>>(
        stream: UserSubscriptionService.instance.watchPlans(),
        builder: (context, plansSnapshot) {
          final plans = plansSnapshot.data ?? const [];
          _selectedPlan ??= _firstPreferredPlan(plans);

          return StreamBuilder<UserSubscriptionModel>(
            stream: UserSubscriptionService.instance.watchCurrentSubscription(),
            builder: (context, subscriptionSnapshot) {
              final subscription =
                  subscriptionSnapshot.data ?? UserSubscriptionModel.empty();

              return CustomScrollView(
                slivers: [
                  SliverToBoxAdapter(
                    child: _Header(currentSubscription: subscription),
                  ),
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                    sliver: SliverList(
                      delegate: SliverChildListDelegate(
                        [
                          Transform.translate(
                            offset: const Offset(0, -34),
                            child: Column(
                              children: [
                                const _OfferCard(),
                                const SizedBox(height: 18),
                                _BillingSelector(
                                  selected: _cycle,
                                  onChanged: (cycle) {
                                    setState(() => _cycle = cycle);
                                  },
                                ),
                                const SizedBox(height: 18),
                                if (plansSnapshot.connectionState ==
                                    ConnectionState.waiting)
                                  const _LoadingCard()
                                else if (plans.isEmpty)
                                  const _EmptyPlansCard()
                                else
                                  _PlansGrid(
                                    plans: plans,
                                    cycle: _cycle,
                                    selectedPlan: _selectedPlan,
                                    onSelected: (plan) {
                                      setState(() => _selectedPlan = plan);
                                    },
                                  ),
                                const SizedBox(height: 18),
                                const _TrustStrip(),
                                const SizedBox(height: 18),
                                _ComparePlansCard(
                                  plans: plans,
                                  selectedPlan: _selectedPlan,
                                ),
                                const SizedBox(height: 18),
                                _CheckoutSummary(
                                  plan: _selectedPlan,
                                  cycle: _cycle,
                                  isRequesting: _isRequesting,
                                  onRequest: _requestSelectedPlan,
                                ),
                              ],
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
        },
      ),
    );
  }

  UserPlanModel? _firstPreferredPlan(List<UserPlanModel> plans) {
    if (plans.isEmpty) return null;
    for (final plan in plans) {
      if (plan.isPopular) return plan;
    }
    return plans.first;
  }

  Future<void> _requestSelectedPlan() async {
    final plan = _selectedPlan;
    if (plan == null || _isRequesting) return;

    setState(() => _isRequesting = true);
    try {
      await UserSubscriptionService.instance.requestSubscription(
        plan: plan,
        billingCycle: _cycle,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Subscription request sent to Super Admin.'),
          backgroundColor: Color(0xff16a34a),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      final message = e is SubscriptionRequestInProgressException
          ? e.message
          : 'Request failed: ${_cleanError(e)}';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor: Colors.red,
        ),
      );
    } finally {
      if (mounted) setState(() => _isRequesting = false);
    }
  }

  String _cleanError(Object error) {
    return friendlyErrorMessage(error);
  }
}

class _Header extends StatelessWidget {
  final UserSubscriptionModel currentSubscription;

  const _Header({required this.currentSubscription});

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    return Container(
      padding: EdgeInsets.fromLTRB(20, top + 18, 20, 56),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xff8b3dff),
            Color(0xff4f2bd9),
            Color(0xff1e1b78),
          ],
        ),
        borderRadius: BorderRadius.only(
          bottomLeft: Radius.circular(28),
          bottomRight: Radius.circular(28),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _CircleButton(
                icon: Icons.arrow_back_rounded,
                onTap: () => Navigator.pop(context),
              ),
              const SizedBox(width: 14),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Choose Your Plan',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 25,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    SizedBox(height: 4),
                    Text(
                      'Pick the perfect plan for your library',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Color(0xffddd6fe),
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Align(
            alignment: Alignment.centerRight,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: Colors.white.withValues(alpha: 0.18)),
              ),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.verified_user_rounded,
                      color: Colors.white, size: 18),
                  SizedBox(width: 8),
                  Text(
                    '100% Secure\nSuper Admin Controlled',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      height: 1.15,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (currentSubscription.hasPlan) ...[
            const SizedBox(height: 14),
            Text(
              'Current: ${currentSubscription.planName} (${currentSubscription.status})',
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _OfferCard extends StatelessWidget {
  const _OfferCard();

  @override
  Widget build(BuildContext context) {
    return _GlassCard(
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xffffedd5), Color(0xffede9fe)],
              ),
              borderRadius: BorderRadius.circular(18),
            ),
            child: const Icon(
              Icons.card_giftcard_rounded,
              color: Color(0xff7c3aed),
              size: 36,
            ),
          ),
          const SizedBox(width: 14),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Limited Time Offer',
                  style: TextStyle(
                    color: Color(0xff4c1d95),
                    fontSize: 17,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                SizedBox(height: 4),
                Text(
                  'Save more on long billing cycles',
                  style: TextStyle(
                    color: Color(0xff10194f),
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _BillingSelector extends StatelessWidget {
  final BillingCycle selected;
  final ValueChanged<BillingCycle> onChanged;

  const _BillingSelector({
    required this.selected,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Choose Billing Cycle',
          style: TextStyle(
            color: Color(0xff10194f),
            fontSize: 15,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.all(5),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xffe6e0ff)),
          ),
          child: Row(
            children: [
              for (final cycle in BillingCycle.values)
                Expanded(
                  child: _CycleButton(
                    cycle: cycle,
                    selected: selected == cycle,
                    onTap: () => onChanged(cycle),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _PlansGrid extends StatelessWidget {
  final List<UserPlanModel> plans;
  final BillingCycle cycle;
  final UserPlanModel? selectedPlan;
  final ValueChanged<UserPlanModel> onSelected;

  const _PlansGrid({
    required this.plans,
    required this.cycle,
    required this.selectedPlan,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth >= 900
            ? 3
            : constraints.maxWidth >= 560
                ? 2
                : 1;
        final itemWidth =
            (constraints.maxWidth - (16 * (columns - 1))) / columns;

        return Wrap(
          spacing: 16,
          runSpacing: 16,
          children: [
            for (final plan in plans)
              SizedBox(
                width: itemWidth,
                child: _PlanCard(
                  plan: plan,
                  cycle: cycle,
                  selected: selectedPlan?.id == plan.id,
                  onTap: () => onSelected(plan),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _PlanCard extends StatelessWidget {
  final UserPlanModel plan;
  final BillingCycle cycle;
  final bool selected;
  final VoidCallback onTap;

  const _PlanCard({
    required this.plan,
    required this.cycle,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final price = plan.priceFor(cycle);
    final original = plan.originalPriceFor(cycle);
    final showOriginal = original > price && original > 0;
    final color =
        plan.isPopular ? const Color(0xff6d28d9) : const Color(0xff16a34a);

    return InkWell(
      borderRadius: BorderRadius.circular(24),
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(
            color: selected ? const Color(0xff7c3aed) : const Color(0xffe6e0ff),
            width: selected ? 2 : 1,
          ),
          boxShadow: [
            BoxShadow(
              color: const Color(0xff312e81)
                  .withValues(alpha: selected ? 0.14 : 0.06),
              blurRadius: 22,
              offset: const Offset(0, 12),
            ),
          ],
        ),
        child: Column(
          children: [
            if (plan.isPopular)
              Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xff7c3aed), Color(0xff4f2bd9)],
                  ),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Text(
                  '★ Most Popular',
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            CircleAvatar(
              radius: 34,
              backgroundColor: color.withValues(alpha: 0.12),
              child: Icon(
                plan.isPopular
                    ? Icons.workspace_premium_rounded
                    : Icons.auto_awesome_rounded,
                color: color,
                size: 34,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              plan.name,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Color(0xff10194f),
                fontSize: 21,
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              plan.description,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Color(0xff5f6b89),
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 18),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    _money(price),
                    style: const TextStyle(
                      color: Color(0xff10194f),
                      fontSize: 28,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  Text(
                    ' /${cycle.months == 1 ? 'month' : '${cycle.months} months'}',
                    style: const TextStyle(
                      color: Color(0xff10194f),
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (showOriginal) ...[
                    const SizedBox(width: 10),
                    Text(
                      _money(original),
                      style: const TextStyle(
                        color: Color(0xff7d86a3),
                        decoration: TextDecoration.lineThrough,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const Divider(height: 30),
            _FeatureLine(
                icon: Icons.groups_rounded,
                text: plan.studentLimitText,
                color: color),
            _FeatureLine(
                icon: Icons.devices_rounded,
                text: plan.deviceLimitText,
                color: color),
            _FeatureLine(
              icon: Icons.verified_rounded,
              text: plan.isPopular ? 'Premium Features' : 'Essential Features',
              color: color,
            ),
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton(
                onPressed: onTap,
                style: OutlinedButton.styleFrom(
                  backgroundColor:
                      selected ? const Color(0xff6d28d9) : Colors.white,
                  foregroundColor: selected ? Colors.white : color,
                  side: BorderSide(
                      color: selected ? const Color(0xff6d28d9) : color),
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14)),
                ),
                child: Text(
                  selected ? 'Selected Plan' : 'Choose Plan',
                  style: const TextStyle(fontWeight: FontWeight.w900),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TrustStrip extends StatelessWidget {
  const _TrustStrip();

  @override
  Widget build(BuildContext context) {
    final items = [
      (Icons.verified_user_rounded, 'No Hidden Charges', 'Transparent pricing'),
      (Icons.cancel_rounded, 'Cancel Anytime', 'No lock-in period'),
      (Icons.support_agent_rounded, 'Priority Support', 'Quick assistance'),
      (Icons.cloud_upload_rounded, 'Automatic Backup', 'Keep data safe'),
    ];

    return _GlassCard(
      padding: const EdgeInsets.all(12),
      child: Wrap(
        spacing: 12,
        runSpacing: 12,
        children: [
          for (final item in items)
            ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 150, maxWidth: 220),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 19,
                    backgroundColor: const Color(0xffede9fe),
                    child:
                        Icon(item.$1, color: const Color(0xff6d28d9), size: 20),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.$2,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Color(0xff10194f),
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        Text(
                          item.$3,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Color(0xff65708e),
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _ComparePlansCard extends StatelessWidget {
  final List<UserPlanModel> plans;
  final UserPlanModel? selectedPlan;

  const _ComparePlansCard({
    required this.plans,
    required this.selectedPlan,
  });

  @override
  Widget build(BuildContext context) {
    final visiblePlans = plans.take(3).toList(growable: false);
    if (visiblePlans.isEmpty) return const SizedBox.shrink();

    final featureKeys = _featureKeys(visiblePlans);

    return _GlassCard(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                const Icon(Icons.balance_rounded, color: Color(0xff7c3aed)),
                const SizedBox(width: 10),
                const Expanded(
                  child: Text(
                    'Compare All Plans',
                    style: TextStyle(
                      color: Color(0xff10194f),
                      fontSize: 19,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
                Text(
                  selectedPlan?.name ?? '',
                  style: const TextStyle(
                    color: Color(0xff6d28d9),
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: DataTable(
              columns: [
                const DataColumn(label: Text('Feature')),
                for (final plan in visiblePlans)
                  DataColumn(label: Text(plan.name)),
              ],
              rows: [
                DataRow(
                  cells: [
                    const DataCell(Text('Students')),
                    for (final plan in visiblePlans)
                      DataCell(Text(plan.studentLimitText)),
                  ],
                ),
                DataRow(
                  cells: [
                    const DataCell(Text('Devices')),
                    for (final plan in visiblePlans)
                      DataCell(Text(plan.deviceLimitText)),
                  ],
                ),
                for (final key in featureKeys)
                  DataRow(
                    cells: [
                      DataCell(Text(_featureLabel(key))),
                      for (final plan in visiblePlans)
                        DataCell(
                          Icon(
                            plan.features[key] == true
                                ? Icons.check_rounded
                                : Icons.remove_rounded,
                            color: plan.features[key] == true
                                ? const Color(0xff16a34a)
                                : const Color(0xff94a3b8),
                          ),
                        ),
                    ],
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  List<String> _featureKeys(List<UserPlanModel> plans) {
    final keys = <String>{};
    for (final plan in plans) {
      keys.addAll(plan.features.keys);
    }
    return keys.toList()..sort();
  }
}

class _CheckoutSummary extends StatelessWidget {
  final UserPlanModel? plan;
  final BillingCycle cycle;
  final bool isRequesting;
  final VoidCallback onRequest;

  const _CheckoutSummary({
    required this.plan,
    required this.cycle,
    required this.isRequesting,
    required this.onRequest,
  });

  @override
  Widget build(BuildContext context) {
    final selectedPlan = plan;
    if (selectedPlan == null) return const SizedBox.shrink();

    final total = selectedPlan.priceFor(cycle);
    final original = selectedPlan.originalPriceFor(cycle);
    final save = (original - total).clamp(0, double.infinity).toDouble();

    return _GlassCard(
      child: Column(
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final useColumn = constraints.maxWidth < 520;
              final children = [
                _SummaryBlock(
                  label: 'Selected Plan',
                  value: '${selectedPlan.name} (${cycle.label})',
                  subtitle: selectedPlan.studentLimitText,
                ),
                _SummaryBlock(
                  label: 'You Save',
                  value: _money(save),
                  subtitle: save > 0 ? 'Long cycle discount' : 'No discount',
                ),
                _SummaryBlock(
                  label: 'Total Amount',
                  value: _money(total),
                  subtitle: 'Inclusive of all taxes',
                ),
              ];

              if (useColumn) {
                return Column(
                  children: [
                    for (final child in children) ...[
                      child,
                      const SizedBox(height: 12),
                    ],
                  ],
                );
              }

              return Row(
                children: [
                  for (var i = 0; i < children.length; i++) ...[
                    Expanded(child: children[i]),
                    if (i < children.length - 1)
                      Container(
                          width: 1, height: 54, color: const Color(0xffe7e0ff)),
                  ],
                ],
              );
            },
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: isRequesting ? null : onRequest,
              icon: isRequesting
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.arrow_forward_rounded),
              label: Text(
                  isRequesting ? 'Sending Request...' : 'Request Subscription'),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xff6d28d9),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 16),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16)),
                textStyle: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _GlassCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;

  const _GlassCard({
    required this.child,
    this.padding = const EdgeInsets.all(16),
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: const Color(0xffe7e0ff)),
        boxShadow: [
          BoxShadow(
            color: const Color(0xff312e81).withValues(alpha: 0.08),
            blurRadius: 24,
            offset: const Offset(0, 14),
          ),
        ],
      ),
      child: child,
    );
  }
}

class _CircleButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;

  const _CircleButton({
    required this.icon,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(24),
      onTap: onTap,
      child: Container(
        width: 48,
        height: 48,
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.14),
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white.withValues(alpha: 0.22)),
        ),
        child: Icon(icon, color: Colors.white),
      ),
    );
  }
}

class _CycleButton extends StatelessWidget {
  final BillingCycle cycle;
  final bool selected;
  final VoidCallback onTap;

  const _CycleButton({
    required this.cycle,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 6),
        decoration: BoxDecoration(
          color: selected ? const Color(0xff6d28d9) : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            cycle.label,
            maxLines: 1,
            style: TextStyle(
              color: selected ? Colors.white : const Color(0xff10194f),
              fontWeight: FontWeight.w900,
            ),
          ),
        ),
      ),
    );
  }
}

class _FeatureLine extends StatelessWidget {
  final IconData icon;
  final String text;
  final Color color;

  const _FeatureLine({
    required this.icon,
    required this.text,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 11),
      child: Row(
        children: [
          Icon(icon, color: color, size: 19),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Color(0xff10194f),
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SummaryBlock extends StatelessWidget {
  final String label;
  final String value;
  final String subtitle;

  const _SummaryBlock({
    required this.label,
    required this.value,
    required this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              color: Color(0xff65708e),
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            value,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Color(0xff10194f),
              fontSize: 18,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Color(0xff6d28d9),
              fontSize: 12,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}

class _LoadingCard extends StatelessWidget {
  const _LoadingCard();

  @override
  Widget build(BuildContext context) {
    return const _GlassCard(
      child: Center(child: CircularProgressIndicator()),
    );
  }
}

class _EmptyPlansCard extends StatelessWidget {
  const _EmptyPlansCard();

  @override
  Widget build(BuildContext context) {
    return const _GlassCard(
      child: Text(
        'No active plans found. Please ask Super Admin to create plans.',
        textAlign: TextAlign.center,
        style: TextStyle(
          color: Color(0xff65708e),
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

String _featureLabel(String key) {
  final spaced = key
      .replaceAllMapped(RegExp(r'([A-Z])'), (match) => ' ${match.group(1)}')
      .replaceAll('_', ' ')
      .trim();
  if (spaced.isEmpty) return key;
  return spaced[0].toUpperCase() + spaced.substring(1);
}

String _money(double value) {
  return '₹${_formatInt(value.round())}';
}

String _formatInt(int value) {
  final text = value.toString();
  final buffer = StringBuffer();
  for (var i = 0; i < text.length; i++) {
    final reverseIndex = text.length - i;
    buffer.write(text[i]);
    if (reverseIndex > 1 && reverseIndex % 3 == 1) {
      buffer.write(',');
    }
  }
  return buffer.toString();
}
