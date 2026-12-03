import 'package:flutter/material.dart';

import '../models/report_models.dart';

class ReportInsightsSection extends StatelessWidget {
  const ReportInsightsSection({
    super.key,
    required this.insights,
  });

  final List<ReportInsight> insights;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Quick Insights',
            style: TextStyle(
              color: Color(0xff0f172a),
              fontSize: 20,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 10),
          LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth;
              final columns = width >= 760 ? 4 : 2;
              final extent = width < 360
                  ? 118.0
                  : width < 430
                      ? 124.0
                      : 112.0;
              return GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: insights.length,
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: columns,
                  mainAxisSpacing: 10,
                  crossAxisSpacing: 10,
                  mainAxisExtent: extent,
                ),
                itemBuilder: (context, index) {
                  return _InsightCard(
                    insight: insights[index],
                    style: _insightStyles[index % _insightStyles.length],
                  );
                },
              );
            },
          ),
        ],
      ),
    );
  }
}

class _InsightCard extends StatelessWidget {
  const _InsightCard({required this.insight, required this.style});

  final ReportInsight insight;
  final _InsightStyle style;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final small = constraints.maxWidth < 170;
        return Container(
          padding: EdgeInsets.all(small ? 10 : 12),
          decoration: BoxDecoration(
            color: style.background,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: style.border),
          ),
          child: small
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _InsightIcon(style: style, small: true),
                    const Spacer(),
                    _InsightText(insight: insight, style: style, small: true),
                  ],
                )
              : Row(
                  children: [
                    _InsightIcon(style: style),
                    const SizedBox(width: 12),
                    Expanded(child: _InsightText(insight: insight, style: style)),
                  ],
                ),
        );
      },
    );
  }
}

class _InsightIcon extends StatelessWidget {
  const _InsightIcon({required this.style, this.small = false});

  final _InsightStyle style;
  final bool small;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: small ? 42 : 52,
      height: small ? 42 : 52,
      decoration: BoxDecoration(
        color: style.color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(small ? 12 : 14),
      ),
      child: Icon(style.icon, color: style.color, size: small ? 24 : 30),
    );
  }
}

class _InsightText extends StatelessWidget {
  const _InsightText({
    required this.insight,
    required this.style,
    this.small = false,
  });

  final ReportInsight insight;
  final _InsightStyle style;
  final bool small;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text(
          insight.title,
          maxLines: small ? 2 : 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: const Color(0xff0f172a),
            fontWeight: FontWeight.w800,
            fontSize: small ? 11.5 : 13,
            height: 1.1,
          ),
        ),
        Text(
          insight.value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: const Color(0xff08113f),
            fontWeight: FontWeight.w900,
            fontSize: small ? 16 : 18,
          ),
        ),
        Text(
          insight.subtitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: style.color,
            fontWeight: FontWeight.w700,
            fontSize: small ? 10.5 : 12,
          ),
        ),
      ],
    );
  }
}

class _InsightStyle {
  final IconData icon;
  final Color color;
  final Color background;
  final Color border;

  const _InsightStyle({
    required this.icon,
    required this.color,
    required this.background,
    required this.border,
  });
}

const _insightStyles = [
  _InsightStyle(
    icon: Icons.trending_up_rounded,
    color: Color(0xff16a34a),
    background: Color(0xfff0fdf4),
    border: Color(0xffbbf7d0),
  ),
  _InsightStyle(
    icon: Icons.groups_rounded,
    color: Color(0xffef4444),
    background: Color(0xfffff1f2),
    border: Color(0xffffcdd2),
  ),
  _InsightStyle(
    icon: Icons.meeting_room_rounded,
    color: Color(0xff2563eb),
    background: Color(0xffeff6ff),
    border: Color(0xffbfdbfe),
  ),
  _InsightStyle(
    icon: Icons.bar_chart_rounded,
    color: Color(0xfff97316),
    background: Color(0xfffffbeb),
    border: Color(0xfffed7aa),
  ),
];
