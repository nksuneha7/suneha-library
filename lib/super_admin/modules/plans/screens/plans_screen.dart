import 'package:flutter/material.dart';

import '../../../../services/friendly_error_message.dart';
import '../controllers/plans_controller.dart';
import '../models/subscription_plan_model.dart';
import '../widgets/plan_card.dart';
import 'create_plan_screen.dart';
import 'edit_plan_screen.dart';

class PlansScreen extends StatefulWidget {
  const PlansScreen({super.key});

  @override
  State<PlansScreen> createState() => _PlansScreenState();
}

class _PlansScreenState extends State<PlansScreen> {
  final PlansController _controller = PlansController();
  final Set<String> _syncingPlanIds = <String>{};

  Future<void> _togglePlan(SubscriptionPlanModel plan, bool isActive) async {
    try {
      await _controller.setPlanActive(plan.id, isActive);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(isActive ? 'Plan enabled.' : 'Plan disabled.')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content:
              Text(friendlyErrorMessage(e, fallback: 'Plan update failed.')),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  Future<void> _retryGooglePlaySync(
    SubscriptionPlanModel plan,
  ) async {
    if (_syncingPlanIds.contains(plan.id)) {
      return;
    }

    setState(() {
      _syncingPlanIds.add(plan.id);
    });

    try {
      await _controller.syncGooglePlayCatalog(
        planId: plan.id,
      );

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Google Play sync completed successfully.',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            friendlyErrorMessage(
              e,
              fallback: 'Google Play sync failed.',
            ),
          ),
          backgroundColor: Colors.red,
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          _syncingPlanIds.remove(plan.id);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<SubscriptionPlanModel>>(
      stream: _controller.watchPlans(),
      builder: (context, snapshot) {
        final plans = snapshot.data ?? const [];

        return Scaffold(
          backgroundColor: const Color(0xfff0f9ff),
          floatingActionButton: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              FloatingActionButton.extended(
                heroTag: 'add_trial_plan',
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => const CreatePlanScreen(
                        isTrialPlan: true,
                      ),
                    ),
                  );
                },
                backgroundColor: const Color(0xff16a34a),
                foregroundColor: Colors.white,
                elevation: 6,
                icon: const Icon(Icons.timer_rounded),
                label: const Text('Add Trial Plan'),
              ),
              const SizedBox(height: 10),
              FloatingActionButton.extended(
                heroTag: 'add_main_plan',
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const CreatePlanScreen()),
                  );
                },
                backgroundColor: const Color(0xff0284c7),
                foregroundColor: Colors.white,
                elevation: 6,
                icon: const Icon(Icons.add_rounded),
                label: const Text('Add Main Plan'),
              ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 18, 16, 112),
            children: [
              _PlansHeader(total: plans.length),
              const SizedBox(height: 18),
              if (snapshot.connectionState == ConnectionState.waiting)
                const Center(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: CircularProgressIndicator(),
                  ),
                )
              else if (plans.isEmpty)
                Container(
                  padding: const EdgeInsets.all(22),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(color: const Color(0xffbae6fd)),
                  ),
                  child: const Column(
                    children: [
                      Icon(
                        Icons.add_card_rounded,
                        color: Color(0xff0284c7),
                        size: 36,
                      ),
                      SizedBox(height: 10),
                      Text(
                        'No plans found. Add your first SaaS plan.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: Color(0xff0f172a),
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                )
              else
                for (final plan in plans)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 14),
                    child: PlanCard(
                      plan: plan,
                      isGooglePlaySyncing: _syncingPlanIds.contains(plan.id),
                      onRetryGooglePlaySync: () => _retryGooglePlaySync(plan),
                      onEdit: () {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => EditPlanScreen(plan: plan),
                          ),
                        );
                      },
                      onActiveChanged: (value) => _togglePlan(plan, value),
                    ),
                  ),
            ],
          ),
        );
      },
    );
  }
}

class _PlansHeader extends StatelessWidget {
  final int total;

  const _PlansHeader({required this.total});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xffe0f2fe), Color(0xffeff6ff)],
        ),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: const Color(0xffbae6fd)),
        boxShadow: [
          BoxShadow(
            blurRadius: 18,
            offset: const Offset(0, 8),
            color: Colors.black.withValues(alpha: 0.05),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(18),
            ),
            child: const Icon(
              Icons.workspace_premium_rounded,
              color: Color(0xff0284c7),
              size: 28,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Plans',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Color(0xff0f172a),
                    fontSize: 25,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  'Configure limits, pricing and enabled SaaS features.',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.blueGrey.shade600,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    height: 1.25,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xffdbeafe)),
            ),
            child: Column(
              children: [
                Text(
                  '$total',
                  style: const TextStyle(
                    color: Color(0xff0369a1),
                    fontSize: 18,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const Text(
                  'plans',
                  style: TextStyle(
                    color: Color(0xff64748b),
                    fontSize: 11,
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
