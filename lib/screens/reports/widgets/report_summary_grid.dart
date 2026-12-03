import 'package:flutter/material.dart';

import '../models/report_models.dart';
import 'report_formatters.dart';

class ReportSummaryGrid extends StatelessWidget {
  const ReportSummaryGrid({
    super.key,
    required this.metrics,
  });

  final List<ReportMetric> metrics;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final horizontalPadding = width < 360 ? 12.0 : 16.0;
        final spacing = width < 360 ? 8.0 : 10.0;
        final availableWidth = width - (horizontalPadding * 2);
        final maxColumns = width >= 1000
            ? 4
            : width >= 700
                ? 3
                : 2;
        final columns = ((availableWidth + spacing) / (150 + spacing))
            .floor()
            .clamp(2, maxColumns)
            .toInt();
        final cardExtent = width < 360
            ? 136.0
            : width < 430
                ? 142.0
                : width < 700
                    ? 148.0
                    : 150.0;
        return GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          padding: EdgeInsets.symmetric(horizontal: horizontalPadding, vertical: 8),
          itemCount: metrics.length,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            mainAxisSpacing: spacing,
            crossAxisSpacing: spacing,
            mainAxisExtent: cardExtent,
          ),
          itemBuilder: (context, index) {
            return ReportMetricCard(
              metric: metrics[index],
              style: _styles[index % _styles.length],
            );
          },
        );
      },
    );
  }
}

class ReportMetricCard extends StatelessWidget {
  const ReportMetricCard({
    super.key,
    required this.metric,
    required this.style,
  });

  final ReportMetric metric;
  final _MetricStyle style;

  @override
  Widget build(BuildContext context) {
    final positive = metric.trendPercent > 0;
    final negative = metric.trendPercent < 0;
    final value = metric.isMoney
        ? ReportFormatters.money(metric.value)
        : ReportFormatters.number(metric.value);

    return LayoutBuilder(
      builder: (context, constraints) {
        final small = constraints.maxWidth < 170;
        final trendColor = positive
            ? const Color(0xff16a34a)
            : negative
                ? const Color(0xffef4444)
                : const Color(0xff64748b);
        final trendText = positive || negative
            ? '${metric.trendPercent.abs().toStringAsFixed(0)}% ${metric.trendLabel}'
            : 'No change';

        return Container(
          padding: EdgeInsets.all(small ? 10 : 12),
          decoration: BoxDecoration(
            color: style.background,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: style.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: small ? 38 : 42,
                    height: small ? 38 : 42,
                    decoration: BoxDecoration(
                      color: style.iconBg,
                      borderRadius: BorderRadius.circular(13),
                    ),
                    child: Icon(style.icon, color: style.color, size: small ? 20 : 23),
                  ),
                  SizedBox(width: small ? 8 : 10),
                  Expanded(
                    child: Text(
                      metric.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: const Color(0xff334155),
                        fontWeight: FontWeight.w800,
                        fontSize: small ? 11.5 : 12.5,
                        height: 1.1,
                      ),
                    ),
                  ),
                ],
              ),
              const Spacer(),
              SizedBox(
                width: double.infinity,
                height: small ? 28 : 32,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    value,
                    maxLines: 1,
                    softWrap: false,
                    style: TextStyle(
                      color: const Color(0xff08113f),
                      fontWeight: FontWeight.w900,
                      fontSize: small ? 22 : 25,
                    ),
                  ),
                ),
              ),
              SizedBox(height: small ? 4 : 6),
              Row(
                children: [
                  Icon(
                    positive
                        ? Icons.arrow_upward_rounded
                        : negative
                            ? Icons.arrow_downward_rounded
                            : Icons.remove_rounded,
                    color: trendColor,
                    size: small ? 15 : 17,
                  ),
                  SizedBox(width: small ? 3 : 4),
                  Flexible(
                    child: Text(
                      trendText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: trendColor,
                        fontWeight: FontWeight.w800,
                        fontSize: small ? 10.5 : 11.5,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

class _MetricStyle {
  final IconData icon;
  final Color color;
  final Color iconBg;
  final Color background;
  final Color border;

  const _MetricStyle({
    required this.icon,
    required this.color,
    required this.iconBg,
    required this.background,
    required this.border,
  });
}

const _styles = [
  _MetricStyle(
    icon: Icons.account_balance_wallet_rounded,
    color: Color(0xff16a34a),
    iconBg: Color(0xffdcfce7),
    background: Color(0xfff8fffb),
    border: Color(0xffbbf7d0),
  ),
  _MetricStyle(
    icon: Icons.wallet_rounded,
    color: Color(0xffef4444),
    iconBg: Color(0xffffe4e6),
    background: Color(0xfffffbfb),
    border: Color(0xffffcdd2),
  ),
  _MetricStyle(
    icon: Icons.receipt_long_rounded,
    color: Color(0xff6d28d9),
    iconBg: Color(0xffede9fe),
    background: Color(0xfffbfaff),
    border: Color(0xffddd6fe),
  ),
  _MetricStyle(
    icon: Icons.trending_up_rounded,
    color: Color(0xff2563eb),
    iconBg: Color(0xffdbeafe),
    background: Color(0xfff8fbff),
    border: Color(0xffbfdbfe),
  ),
  _MetricStyle(
    icon: Icons.groups_rounded,
    color: Color(0xfff59e0b),
    iconBg: Color(0xfffff7ed),
    background: Color(0xfffffbf3),
    border: Color(0xfffed7aa),
  ),
  _MetricStyle(
    icon: Icons.business_center_rounded,
    color: Color(0xfff97316),
    iconBg: Color(0xffffedd5),
    background: Color(0xfffffbf7),
    border: Color(0xffffd6a8),
  ),
];
