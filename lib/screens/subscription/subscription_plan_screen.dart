import 'package:flutter/material.dart';

import '../../services/friendly_error_message.dart';
import 'apply_coupon_screen.dart';
import 'user_subscription_models.dart';
import 'user_subscription_service.dart';
import '../../services/google_play_billing_service.dart';

class SubscriptionPlanScreen extends StatefulWidget {
  const SubscriptionPlanScreen({super.key});

  @override
  State<SubscriptionPlanScreen> createState() => _SubscriptionPlanScreenState();
}

class _SubscriptionPlanScreenState extends State<SubscriptionPlanScreen> {
  BillingCycle _selectedCycle = BillingCycle.yearly;
  UserPlanModel? _selectedPlan;
  AppliedCouponModel? _appliedCoupon;
  bool _isRequesting = false;

  final GooglePlayBillingService _billing = GooglePlayBillingService.instance;

  static const _background = Color(0xfff8f7ff);

  @override
  void initState() {
    super.initState();
    _initializeBilling();
  }

  Future<void> _initializeBilling() async {
    try {
      await _billing.initialize();
    } catch (error) {
      debugPrint(
        'Google Play Billing initialization failed: $error',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final textScaler = MediaQuery.textScalerOf(context).clamp(
      minScaleFactor: 1,
      maxScaleFactor: 1.15,
    );

    return MediaQuery(
      data: media.copyWith(textScaler: textScaler),
      child: Scaffold(
        backgroundColor: _background,
        body: StreamBuilder<List<UserPlanModel>>(
          stream: UserSubscriptionService.instance.watchPlans(),
          builder: (context, snapshot) {
            final plans = snapshot.data ?? const <UserPlanModel>[];
            _selectedPlan = _resolveSelectedPlan(plans);

            return Stack(
              children: [
                SafeArea(
                  bottom: false,
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.only(bottom: 285),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const _Header(),
                        BillingCycleSelector(
                          selected: _selectedCycle,
                          onChanged: (cycle) {
                            setState(() {
                              _selectedCycle = cycle;
                              _appliedCoupon = null;
                            });
                          },
                        ),
                        if (snapshot.connectionState == ConnectionState.waiting)
                          const _LoadingPlansCard()
                        else if (plans.isEmpty)
                          const _NoPlansCard()
                        else ...[
                          _PlanCardsSection(
                            plans: plans,
                            selectedPlan: _selectedPlan,
                            selectedCycle: _selectedCycle,
                            onSelected: (plan) {
                              setState(() {
                                _selectedPlan = plan;
                                _appliedCoupon = null;
                              });
                            },
                          ),
                          ComparisonTable(
                            plans: plans,
                            selectedPlan: _selectedPlan,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                Align(
                  alignment: Alignment.bottomCenter,
                  child: SelectedPlanBottomBar(
                    plan: _selectedPlan,
                    cycle: _selectedCycle,
                    coupon: _appliedCoupon,
                    isRequesting: _isRequesting,
                    onApplyCoupon: _openCouponScreen,
                    onRemoveCoupon: () => setState(() => _appliedCoupon = null),
                    onProceed: _requestSelectedPlan,
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  UserPlanModel? _resolveSelectedPlan(List<UserPlanModel> plans) {
    if (plans.isEmpty) {
      return null;
    }

    final current = _selectedPlan;
    if (current != null) {
      for (final plan in plans) {
        if (plan.id == current.id) {
          return plan;
        }
      }
    }

    for (final plan in plans) {
      if (plan.isPopular) {
        return plan;
      }
    }
    return plans.first;
  }

  Future<void> _requestSelectedPlan() async {
    final plan = _selectedPlan;

    if (plan == null || _isRequesting) {
      return;
    }

    setState(() => _isRequesting = true);

    try {
      if (!_billing.isInitialized) {
        await _billing.initialize();
      }

      if (!plan.playBillingEnabled) {
        throw const GooglePlayBillingException(
          'Google Play Billing is disabled for this plan.',
        );
      }

      if (!plan.isPlayBillingEnabledFor(_selectedCycle)) {
        throw GooglePlayBillingException(
          '${_selectedCycle.label} billing is not enabled for this plan.',
        );
      }

      final productId = plan.playProductId.trim();
      final basePlanId = plan.playBasePlanIdFor(_selectedCycle);
      await _billing.buySubscription(
        planId: productId,
        basePlanId: basePlanId,
      );
    } catch (error) {
      if (!mounted) {
        return;
      }

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Payment could not be started: ${_cleanError(error)}',
          ),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isRequesting = false);
      }
    }
  }

  String _cleanError(Object error) {
    return friendlyErrorMessage(error);
  }

  Future<void> _openCouponScreen() async {
    final plan = _selectedPlan;
    if (plan == null) return;

    final coupon = await Navigator.push<AppliedCouponModel?>(
      context,
      MaterialPageRoute(
        builder: (_) => ApplyCouponScreen(
          plan: plan,
          cycle: _selectedCycle,
          appliedCoupon: _appliedCoupon,
        ),
      ),
    );

    if (!mounted || coupon == null) return;
    setState(() => _appliedCoupon = coupon);
  }
}

class _Header extends StatelessWidget {
  const _Header();

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 160,
      padding: const EdgeInsets.symmetric(horizontal: 20),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xff7c3aed), Color(0xff4f46e5)],
        ),
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(28)),
      ),
      child: SafeArea(
        bottom: false,
        child: Row(
          children: [
            SizedBox(
              width: 48,
              height: 48,
              child: Material(
                color: Colors.white.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(24),
                child: InkWell(
                  borderRadius: BorderRadius.circular(24),
                  onTap: () => Navigator.maybePop(context),
                  child: const Icon(Icons.arrow_back, color: Colors.white),
                ),
              ),
            ),
            const SizedBox(width: 16),
            const Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Choose Your Plan',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 26,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  SizedBox(height: 6),
                  Text(
                    'Select the best plan for your library',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Colors.white70,
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            const _SecureBadge(),
          ],
        ),
      ),
    );
  }
}

class _SecureBadge extends StatelessWidget {
  const _SecureBadge();

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 160),
      child: Container(
        height: 56,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.16),
          borderRadius: BorderRadius.circular(28),
          border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
        ),
        child: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.verified_user_rounded, color: Colors.white, size: 20),
            SizedBox(width: 8),
            Flexible(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '100% Secure',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(
                    'Safe payment',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Colors.white70,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class BillingCycleSelector extends StatelessWidget {
  final BillingCycle selected;
  final ValueChanged<BillingCycle> onChanged;

  const BillingCycleSelector({
    super.key,
    required this.selected,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return _SurfaceCard(
      margin: const EdgeInsets.all(16),
      padding: const EdgeInsets.all(18),
      radius: 20,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxWidth < 360;

          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Billing Cycle',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Color(0xff111827),
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  Text(
                    'All plans include GST',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Colors.grey.shade600,
                      fontSize: compact ? 11 : 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: const Color(0xfff8f7ff),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: const Color(0xffe5e7eb)),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: Row(
                    children: BillingCycle.values
                        .map(
                          (cycle) => Expanded(
                            child: _BillingSegment(
                              cycle: cycle,
                              selected: selected == cycle,
                              onTap: () => onChanged(cycle),
                            ),
                          ),
                        )
                        .toList(),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _BillingSegment extends StatelessWidget {
  final BillingCycle cycle;
  final bool selected;
  final VoidCallback onTap;

  const _BillingSegment({
    required this.cycle,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final badge = switch (cycle) {
      BillingCycle.monthly => '',
      BillingCycle.sixMonths => 'Save 10%',
      BillingCycle.yearly => 'Save 15%',
    };

    return Stack(
      clipBehavior: Clip.none,
      alignment: Alignment.center,
      children: [
        SizedBox(
          height: 52,
          child: Material(
            color: Colors.transparent,
            borderRadius: BorderRadius.circular(14),
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: onTap,
              child: Ink(
                decoration: BoxDecoration(
                  gradient: selected
                      ? const LinearGradient(
                          colors: [Color(0xff6d28d9), Color(0xff4f46e5)],
                        )
                      : null,
                  color: selected ? null : Colors.transparent,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Center(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: Text(
                        cycle.label,
                        style: TextStyle(
                          color:
                              selected ? Colors.white : const Color(0xff111827),
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        if (badge.isNotEmpty)
          Positioned(
            top: -10,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: const Color(0xffdcfce7),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: const Color(0xffbbf7d0)),
              ),
              child: Text(
                badge,
                style: const TextStyle(
                  color: Color(0xff16a34a),
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _PlanCardsSection extends StatelessWidget {
  final List<UserPlanModel> plans;
  final UserPlanModel? selectedPlan;
  final BillingCycle selectedCycle;
  final ValueChanged<UserPlanModel> onSelected;

  const _PlanCardsSection({
    required this.plans,
    required this.selectedPlan,
    required this.selectedCycle,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.sizeOf(context).width;
    final cardWidth = screenWidth < 430
        ? (screenWidth * 0.82).clamp(270.0, 320.0)
        : ((screenWidth - 56) / 3).clamp(220.0, 300.0);
    final sectionHeight = screenWidth < 390 ? 410.0 : 390.0;

    return SizedBox(
      height: sectionHeight,
      child: ListView.separated(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        itemBuilder: (context, index) {
          final plan = plans[index];
          return PlanCard(
            width: cardWidth,
            plan: plan,
            cycle: selectedCycle,
            selected: selectedPlan?.id == plan.id,
            accent: _accentFor(index),
            icon: _iconFor(index),
            onTap: () => onSelected(plan),
          );
        },
        separatorBuilder: (_, __) => const SizedBox(width: 12),
        itemCount: plans.length,
      ),
    );
  }

  Color _accentFor(int index) {
    const colors = [
      Color(0xff16a34a),
      Color(0xff6d28d9),
      Color(0xfff97316),
      Color(0xff2563eb),
    ];
    return colors[index % colors.length];
  }

  IconData _iconFor(int index) {
    const icons = [
      Icons.bookmark_rounded,
      Icons.workspace_premium_rounded,
      Icons.diamond_rounded,
      Icons.auto_awesome_rounded,
    ];
    return icons[index % icons.length];
  }
}

class PlanCard extends StatelessWidget {
  final double width;
  final UserPlanModel plan;
  final BillingCycle cycle;
  final bool selected;
  final Color accent;
  final IconData icon;
  final VoidCallback onTap;

  const PlanCard({
    super.key,
    required this.width,
    required this.plan,
    required this.cycle,
    required this.selected,
    required this.accent,
    required this.icon,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final price = plan.priceFor(cycle);
    final originalPrice = plan.originalPriceFor(cycle);
    final showOriginal = originalPrice > price && cycle != BillingCycle.monthly;

    return SizedBox(
      width: width,
      height: double.infinity,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            top: plan.isPopular ? 10 : 0,
            child: InkWell(
              borderRadius: BorderRadius.circular(22),
              onTap: onTap,
              child: Ink(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(
                    color: selected
                        ? const Color(0xff6d28d9)
                        : const Color(0xffe5e7eb),
                    width: selected ? 2 : 1,
                  ),
                  boxShadow: [
                    BoxShadow(
                      blurRadius: 18,
                      offset: const Offset(0, 8),
                      color: Colors.black.withValues(alpha: 0.06),
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Container(
                        width: 56,
                        height: 56,
                        decoration: BoxDecoration(
                          color: accent.withValues(alpha: 0.12),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(icon, color: accent, size: 28),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      plan.name,
                      maxLines: 1,
                      textAlign: TextAlign.center,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Color(0xff111827),
                        fontSize: 18,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 5),
                    SizedBox(
                      height: 34,
                      child: Text(
                        plan.description,
                        maxLines: 2,
                        textAlign: TextAlign.center,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Color(0xff6b7280),
                          fontSize: 12,
                          height: 1.25,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            _money(price),
                            style: const TextStyle(
                              color: Color(0xff111827),
                              fontSize: 26,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          Text(
                            '/${_cycleSuffix(cycle)}',
                            style: const TextStyle(
                              color: Color(0xff111827),
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          if (showOriginal) ...[
                            const SizedBox(width: 6),
                            Text(
                              _money(originalPrice),
                              style: const TextStyle(
                                color: Color(0xff6b7280),
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                decoration: TextDecoration.lineThrough,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Divider(height: 1, color: Color(0xffe5e7eb)),
                    const SizedBox(height: 8),
                    _PlanFeature(
                      icon: Icons.groups_rounded,
                      label: plan.studentLimitText,
                      color: accent,
                    ),
                    const SizedBox(height: 7),
                    _PlanFeature(
                      icon: Icons.devices_rounded,
                      label: plan.deviceLimitText,
                      color: accent,
                    ),
                    const SizedBox(height: 7),
                    _PlanFeature(
                      icon: Icons.verified_rounded,
                      label: _featureSummary(plan),
                      color: accent,
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      height: 44,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: selected
                              ? const LinearGradient(
                                  colors: [
                                    Color(0xff6d28d9),
                                    Color(0xff4f46e5)
                                  ],
                                )
                              : null,
                          borderRadius: BorderRadius.circular(14),
                          border: selected
                              ? null
                              : Border.all(
                                  color: accent.withValues(alpha: 0.55)),
                        ),
                        child: Center(
                          child: Text(
                            'Choose Plan',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: selected ? Colors.white : accent,
                              fontSize: 13,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (plan.isPopular)
            Positioned(
              top: 0,
              left: 34,
              right: 34,
              child: Container(
                height: 34,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xff6d28d9), Color(0xff4f46e5)],
                  ),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.star_rounded, color: Colors.white, size: 16),
                      SizedBox(width: 4),
                      Text(
                        'Most Popular',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _PlanFeature extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;

  const _PlanFeature({
    required this.icon,
    required this.label,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, color: color, size: 16),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Color(0xff111827),
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );
  }
}

class ComparisonTable extends StatelessWidget {
  final List<UserPlanModel> plans;
  final UserPlanModel? selectedPlan;

  const ComparisonTable({
    super.key,
    required this.plans,
    required this.selectedPlan,
  });

  @override
  Widget build(BuildContext context) {
    final visiblePlans = plans;
    final comparisonFeatures = _comparisonFeatures(plans);
    final screenWidth = MediaQuery.sizeOf(context).width;
    final featureWidth = screenWidth < 390 ? 180.0 : 210.0;
    final planWidth = screenWidth < 390 ? 112.0 : 126.0;
    final tableWidth = featureWidth + (visiblePlans.length * planWidth);

    return _SurfaceCard(
      margin: const EdgeInsets.fromLTRB(16, 6, 16, 20),
      padding: const EdgeInsets.all(16),
      radius: 22,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Plan Comparison',
            style: TextStyle(
              color: Color(0xff111827),
              fontSize: 20,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 14),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            child: SizedBox(
              width: tableWidth,
              child: Column(
                children: [
                  FeatureRow(
                    feature: 'Feature',
                    values: visiblePlans.map((plan) => plan.name).toList(),
                    header: true,
                    selectedIndex: _selectedIndex(visiblePlans),
                    featureWidth: featureWidth,
                    planWidth: planWidth,
                  ),
                  ...comparisonFeatures.map(
                    (feature) => FeatureRow(
                      feature: feature.label,
                      values: visiblePlans
                          .map((plan) => _valueFor(plan, feature))
                          .toList(),
                      selectedIndex: _selectedIndex(visiblePlans),
                      featureWidth: featureWidth,
                      planWidth: planWidth,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  int _selectedIndex(List<UserPlanModel> visiblePlans) {
    final selectedId = selectedPlan?.id;
    return visiblePlans.indexWhere((plan) => plan.id == selectedId);
  }

  List<_FeatureDefinition> _comparisonFeatures(List<UserPlanModel> plans) {
    final known = <String, _FeatureDefinition>{
      for (final feature in _features) feature.key: feature,
    };
    final keys = <String>{'students', 'devices'};
    for (final plan in plans) {
      keys.addAll(
          plan.features.keys.where((key) => plan.features[key] == true));
    }
    keys.add('backup');
    return keys.map((key) {
      return known[key] ?? _FeatureDefinition(key, _labelFromKey(key));
    }).toList(growable: false);
  }

  String _valueFor(UserPlanModel plan, _FeatureDefinition feature) {
    if (feature.key == 'students') {
      return plan.studentLimitText.replaceAll(' Students', '');
    }
    if (feature.key == 'devices') {
      return plan.deviceLimitText.replaceAll(' Devices', '');
    }
    if (feature.key == 'backup') {
      if (plan.features['unlimitedBackup'] == true) {
        return 'Unlimited';
      }
      if (plan.features['monthlyBackup'] == true) {
        return '30 Days';
      }
      if (plan.features['weeklyBackup'] == true) {
        return '7 Days';
      }
    }
    return plan.features[feature.key] == true ? 'Yes' : '-';
  }
}

class FeatureRow extends StatelessWidget {
  final String feature;
  final List<String> values;
  final bool header;
  final int selectedIndex;
  final double featureWidth;
  final double planWidth;

  const FeatureRow({
    super.key,
    required this.feature,
    required this.values,
    this.header = false,
    this.selectedIndex = -1,
    required this.featureWidth,
    required this.planWidth,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 44,
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: Color(0xffe5e7eb))),
      ),
      child: Row(
        children: [
          SizedBox(
            width: featureWidth,
            child: Row(
              children: [
                Icon(
                  header
                      ? Icons.balance_rounded
                      : Icons.check_circle_outline_rounded,
                  size: 16,
                  color: const Color(0xff8b5cf6),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    feature,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: const Color(0xff111827),
                      fontSize: header ? 14 : 13,
                      fontWeight: header ? FontWeight.w900 : FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
          for (var index = 0; index < values.length; index++)
            SizedBox(
              width: planWidth,
              child: Container(
                height: double.infinity,
                alignment: Alignment.center,
                color: selectedIndex == index ? const Color(0xfff3e8ff) : null,
                child: Text(
                  index < values.length ? values[index] : '–',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: values.length > index && values[index] == 'Yes'
                        ? const Color(0xff16a34a)
                        : const Color(0xff111827),
                    fontSize: header ? 13 : 14,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class SelectedPlanBottomBar extends StatelessWidget {
  final UserPlanModel? plan;
  final BillingCycle cycle;
  final AppliedCouponModel? coupon;
  final bool isRequesting;
  final VoidCallback onApplyCoupon;
  final VoidCallback onRemoveCoupon;
  final VoidCallback onProceed;

  const SelectedPlanBottomBar({
    super.key,
    required this.plan,
    required this.cycle,
    required this.coupon,
    required this.isRequesting,
    required this.onApplyCoupon,
    required this.onRemoveCoupon,
    required this.onProceed,
  });

  @override
  Widget build(BuildContext context) {
    final selectedPlan = plan;
    final amount = selectedPlan?.priceFor(cycle) ?? 0;
    final original = selectedPlan?.originalPriceFor(cycle) ?? 0;
    final planSaving = (original - amount).clamp(0, double.infinity);
    final couponSaving = coupon?.discountAmount ?? 0;
    final saving = planSaving + couponSaving;
    final finalAmount = coupon?.finalAmount ?? amount;

    return SafeArea(
      top: false,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxWidth < 390;

          return Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.97),
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: const Color(0xffe5e7eb)),
                  boxShadow: [
                    BoxShadow(
                      blurRadius: 18,
                      offset: const Offset(0, -8),
                      color: Colors.black.withValues(alpha: 0.06),
                    ),
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        _SummaryColumn(
                          label: 'Selected Plan',
                          value: selectedPlan == null
                              ? 'No plan'
                              : '${selectedPlan.name} (${cycle.label})',
                        ),
                        const SizedBox(width: 8),
                        _SummaryColumn(
                          label: 'You Save',
                          value: saving > 0
                              ? '${_money(saving)}/${_cycleSuffix(cycle)}'
                              : '₹0',
                          valueColor: const Color(0xff16a34a),
                        ),
                        const SizedBox(width: 8),
                        _SummaryColumn(
                          label: 'Total Amount',
                          value:
                              '${_money(finalAmount)}/${_cycleSuffix(cycle)}',
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    _CouponStrip(
                      coupon: coupon,
                      enabled: selectedPlan != null,
                      onApplyCoupon: onApplyCoupon,
                      onRemoveCoupon: onRemoveCoupon,
                    ),
                    const SizedBox(height: 12),
                    Flex(
                      direction: compact ? Axis.vertical : Axis.horizontal,
                      children: [
                        _SecurePaymentBox(compact: compact),
                        SizedBox(
                            width: compact ? 0 : 12, height: compact ? 10 : 0),
                        if (compact)
                          _ProceedButton(
                            selectedPlan: selectedPlan,
                            isRequesting: isRequesting,
                            onProceed: onProceed,
                          )
                        else
                          Expanded(
                            child: _ProceedButton(
                              selectedPlan: selectedPlan,
                              isRequesting: isRequesting,
                              onProceed: onProceed,
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _CouponStrip extends StatelessWidget {
  final AppliedCouponModel? coupon;
  final bool enabled;
  final VoidCallback onApplyCoupon;
  final VoidCallback onRemoveCoupon;

  const _CouponStrip({
    required this.coupon,
    required this.enabled,
    required this.onApplyCoupon,
    required this.onRemoveCoupon,
  });

  @override
  Widget build(BuildContext context) {
    final applied = coupon;

    return Material(
      color:
          applied == null ? const Color(0xffeff6ff) : const Color(0xffecfdf5),
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: enabled ? onApplyCoupon : null,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: applied == null
                  ? const Color(0xffbfdbfe)
                  : const Color(0xffbbf7d0),
            ),
          ),
          child: Row(
            children: [
              Icon(
                applied == null
                    ? Icons.local_offer_rounded
                    : Icons.check_circle_rounded,
                color: applied == null
                    ? const Color(0xff2563eb)
                    : const Color(0xff16a34a),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  applied == null
                      ? 'Apply coupon for this plan'
                      : '${applied.code} applied • Saved ${_money(applied.discountAmount)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: applied == null
                        ? const Color(0xff1d4ed8)
                        : const Color(0xff15803d),
                    fontWeight: FontWeight.w900,
                    fontSize: 12.5,
                  ),
                ),
              ),
              if (applied == null)
                const Icon(
                  Icons.arrow_forward_ios_rounded,
                  size: 14,
                  color: Color(0xff2563eb),
                )
              else
                IconButton(
                  onPressed: onRemoveCoupon,
                  constraints: const BoxConstraints.tightFor(
                    width: 32,
                    height: 32,
                  ),
                  padding: EdgeInsets.zero,
                  icon: const Icon(
                    Icons.close_rounded,
                    size: 18,
                    color: Color(0xff15803d),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ProceedButton extends StatelessWidget {
  final UserPlanModel? selectedPlan;
  final bool isRequesting;
  final VoidCallback onProceed;

  const _ProceedButton({
    required this.selectedPlan,
    required this.isRequesting,
    required this.onProceed,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      height: 58,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [Color(0xff6d28d9), Color(0xff4f46e5)],
          ),
          borderRadius: BorderRadius.circular(16),
        ),
        child: ElevatedButton(
          onPressed: selectedPlan == null || isRequesting ? null : onProceed,
          style: ElevatedButton.styleFrom(
            elevation: 0,
            shadowColor: Colors.transparent,
            backgroundColor: Colors.transparent,
            disabledBackgroundColor: Colors.transparent,
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
          ),
          child: isRequesting
              ? const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.4,
                    color: Colors.white,
                  ),
                )
              : const FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        'Proceed to Payment',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      SizedBox(width: 10),
                      Icon(Icons.arrow_forward_rounded),
                    ],
                  ),
                ),
        ),
      ),
    );
  }
}

class _SecurePaymentBox extends StatelessWidget {
  final bool compact;

  const _SecurePaymentBox({required this.compact});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: compact ? double.infinity : 142,
      height: 58,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: const Color(0xfff8f7ff),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xffe5e7eb)),
        ),
        child: const Padding(
          padding: EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            children: [
              Icon(Icons.verified_user_rounded, color: Color(0xff6d28d9)),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Secure Payment',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Color(0xff111827),
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SummaryColumn extends StatelessWidget {
  final String label;
  final String value;
  final Color? valueColor;

  const _SummaryColumn({
    required this.label,
    required this.value,
    this.valueColor,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Color(0xff6b7280),
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: valueColor ?? const Color(0xff111827),
              fontSize: 13,
              fontWeight: FontWeight.w900,
            ),
          ),
        ],
      ),
    );
  }
}

class _LoadingPlansCard extends StatelessWidget {
  const _LoadingPlansCard();

  @override
  Widget build(BuildContext context) {
    return const _SurfaceCard(
      margin: EdgeInsets.fromLTRB(16, 0, 16, 20),
      padding: EdgeInsets.all(24),
      radius: 22,
      child: Center(child: CircularProgressIndicator()),
    );
  }
}

class _NoPlansCard extends StatelessWidget {
  const _NoPlansCard();

  @override
  Widget build(BuildContext context) {
    return const _SurfaceCard(
      margin: EdgeInsets.fromLTRB(16, 0, 16, 20),
      padding: EdgeInsets.all(24),
      radius: 22,
      child: Text(
        'No active plans are available. Please ask Super Admin to create an active plan.',
        textAlign: TextAlign.center,
        style: TextStyle(
          color: Color(0xff6b7280),
          fontSize: 14,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _SurfaceCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry margin;
  final EdgeInsetsGeometry padding;
  final double radius;

  const _SurfaceCard({
    required this.child,
    required this.margin,
    required this.padding,
    required this.radius,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: margin,
      padding: padding,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: const Color(0xffe5e7eb)),
        boxShadow: [
          BoxShadow(
            blurRadius: 18,
            offset: const Offset(0, 8),
            color: Colors.black.withValues(alpha: 0.06),
          ),
        ],
      ),
      child: child,
    );
  }
}

class _FeatureDefinition {
  final String key;
  final String label;

  const _FeatureDefinition(this.key, this.label);
}

const _features = [
  _FeatureDefinition('students', 'Students'),
  _FeatureDefinition('devices', 'Devices'),
  _FeatureDefinition('roomsManagement', 'Rooms Management'),
  _FeatureDefinition('seatManagement', 'Seat Management'),
  _FeatureDefinition('feeManagement', 'Fee Management'),
  _FeatureDefinition('whatsappReminders', 'WhatsApp Reminders'),
  _FeatureDefinition('reportsAnalytics', 'Reports & Analytics'),
  _FeatureDefinition('pdfExport', 'PDF Export'),
  _FeatureDefinition('webAccess', 'Web Access'),
  _FeatureDefinition('customBranding', 'Custom Branding'),
  _FeatureDefinition('attendanceManagement', 'Attendance Management'),
  _FeatureDefinition('backup', 'Data Backup'),
  _FeatureDefinition('studentApp', 'Suneha Student App'),
];

String _labelFromKey(String key) {
  final spaced = key
      .replaceAllMapped(
        RegExp(r'([a-z])([A-Z])'),
        (match) => '${match.group(1)} ${match.group(2)}',
      )
      .replaceAll('_', ' ')
      .trim();
  if (spaced.isEmpty) return 'Feature';
  return spaced
      .split(' ')
      .map((word) =>
          word.isEmpty ? word : '${word[0].toUpperCase()}${word.substring(1)}')
      .join(' ');
}

String _featureSummary(UserPlanModel plan) {
  if (plan.features['allPremiumFeatures'] == true) {
    return 'All Premium Features';
  }
  if (plan.features['premiumFeatures'] == true) {
    return 'Premium Features';
  }
  if (plan.features['essentialFeatures'] == true) {
    return 'Essential Features';
  }
  final enabled = plan.features.entries.where((entry) => entry.value).length;
  return enabled > 0 ? '$enabled Features' : 'Plan Features';
}

String _cycleSuffix(BillingCycle cycle) {
  return switch (cycle) {
    BillingCycle.monthly => 'month',
    BillingCycle.sixMonths => '6 months',
    BillingCycle.yearly => 'year',
  };
}

String _money(num value) {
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
  return '₹$buffer';
}
