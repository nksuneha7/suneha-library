import 'package:flutter/material.dart';

import 'dashboard_card.dart';

class QuickActionsCard extends StatelessWidget {
  const QuickActionsCard({super.key});

  @override
  Widget build(BuildContext context) {
    const actions = [
      _QuickActionData('Add Plan', Icons.layers_rounded, Color(0xff7c3aed),
          Color(0xfff1e7ff)),
      _QuickActionData('Add Subscription', Icons.add_card_rounded,
          Color(0xff16a34a), Color(0xffe6f8ed)),
      _QuickActionData('Add Payment', Icons.payments_rounded, Color(0xfff59e0b),
          Color(0xfffff4dc)),
      _QuickActionData('Notifications', Icons.notifications_none_rounded,
          Color(0xffec4899), Color(0xffffe4ef)),
      _QuickActionData(
          'Users', Icons.groups_rounded, Color(0xff2563eb), Color(0xffe8f0ff)),
      _QuickActionData('Reports', Icons.bar_chart_rounded, Color(0xff7c3aed),
          Color(0xfff1e7ff)),
    ];

    return DashboardCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Quick Actions',
            style: TextStyle(
              color: Color(0xff111a4e),
              fontSize: 18,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 16),
          LayoutBuilder(
            builder: (context, constraints) {
              final columns = constraints.maxWidth >= 720
                  ? 6
                  : constraints.maxWidth < 360
                      ? 2
                      : 3;
              final itemWidth =
                  (constraints.maxWidth - (10 * (columns - 1))) / columns;
              return Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (final action in actions)
                    SizedBox(
                      width: itemWidth,
                      child: _ActionTile(data: action),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _QuickActionData {
  final String label;
  final IconData icon;
  final Color color;
  final Color tint;

  const _QuickActionData(this.label, this.icon, this.color, this.tint);
}

class _ActionTile extends StatelessWidget {
  final _QuickActionData data;

  const _ActionTile({required this.data});

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minHeight: 96),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xffece9fb)),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(color: data.tint, shape: BoxShape.circle),
            child: Icon(data.icon, color: data.color, size: 23),
          ),
          const SizedBox(height: 8),
          Text(
            data.label,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Color(0xff111a4e),
              fontSize: 11.5,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}
