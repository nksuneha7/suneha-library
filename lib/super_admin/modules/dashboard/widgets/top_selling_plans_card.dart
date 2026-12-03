import 'package:flutter/material.dart';

import '../models/dashboard_stats_model.dart';
import 'dashboard_card.dart';

class TopSellingPlansCard extends StatelessWidget {
  final List<TopSellingPlanModel> plans;

  const TopSellingPlansCard({
    super.key,
    required this.plans,
  });

  @override
  Widget build(BuildContext context) {
    final colors = [
      const Color(0xffffb020),
      const Color(0xff93c5fd),
      const Color(0xfffdba74),
      const Color(0xffc4b5fd),
      const Color(0xff86efac),
    ];

    return DashboardCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: const BoxDecoration(
                  color: Color(0xffe8f0ff),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.workspace_premium_rounded,
                  color: Color(0xff2563eb),
                ),
              ),
              const SizedBox(width: 10),
              const Expanded(
                child: Text(
                  'Top Selling Plans',
                  style: TextStyle(
                    color: Color(0xff111a4e),
                    fontSize: 17,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              const Text(
                'View All',
                style: TextStyle(
                  color: Color(0xff6d28d9),
                  fontSize: 13,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const Icon(
                Icons.chevron_right_rounded,
                color: Color(0xff6d28d9),
                size: 20,
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (plans.isEmpty)
            const _EmptyText(message: 'No plan sales found.')
          else
            Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: const Color(0xffece9fb)),
              ),
              child: Column(
                children: [
                  for (var i = 0; i < plans.length && i < 5; i++)
                    _PlanRow(
                      index: i + 1,
                      plan: plans[i],
                      color: colors[i % colors.length],
                      showDivider: i < plans.length - 1 && i < 4,
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _PlanRow extends StatelessWidget {
  final int index;
  final TopSellingPlanModel plan;
  final Color color;
  final bool showDivider;

  const _PlanRow({
    required this.index,
    required this.plan,
    required this.color,
    required this.showDivider,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        border: showDivider
            ? const Border(bottom: BorderSide(color: Color(0xffece9fb)))
            : null,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      child: Row(
        children: [
          CircleAvatar(
            radius: 15,
            backgroundColor: color,
            child: Text(
              '$index',
              style: const TextStyle(
                color: Color(0xff111a4e),
                fontSize: 13,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              plan.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Color(0xff111a4e),
                fontSize: 14,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                _money(plan.price),
                style: const TextStyle(
                  color: Color(0xff111a4e),
                  fontSize: 14,
                  fontWeight: FontWeight.w900,
                ),
              ),
              Text(
                '${_formatInt(plan.sales)} Sales',
                style: const TextStyle(
                  color: Color(0xff66718f),
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _EmptyText extends StatelessWidget {
  final String message;

  const _EmptyText({required this.message});

  @override
  Widget build(BuildContext context) {
    return Text(
      message,
      style: const TextStyle(
        color: Color(0xff66718f),
        fontWeight: FontWeight.w700,
      ),
    );
  }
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
