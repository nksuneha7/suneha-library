import 'package:flutter/material.dart';

import '../models/dashboard_stats_model.dart';
import 'dashboard_card.dart';

class MonthlyRevenueCard extends StatelessWidget {
  final DashboardStatsModel stats;

  const MonthlyRevenueCard({
    super.key,
    required this.stats,
  });

  @override
  Widget build(BuildContext context) {
    return DashboardCard(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isNarrow = constraints.maxWidth < 340;
          final summary = _RevenueSummary(stats: stats);
          final chart = SizedBox(
            height: 100,
            child: CustomPaint(
              painter: _BarSparkPainter(stats.revenueChartValues),
              child: const SizedBox.expand(),
            ),
          );

          if (isNarrow) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                summary,
                const SizedBox(height: 18),
                chart,
              ],
            );
          }

          return Row(
            children: [
              Expanded(child: summary),
              const SizedBox(width: 18),
              Expanded(child: chart),
            ],
          );
        },
      ),
    );
  }
}

class _RevenueSummary extends StatelessWidget {
  final DashboardStatsModel stats;

  const _RevenueSummary({required this.stats});

  @override
  Widget build(BuildContext context) {
    final positive = stats.monthlyGrowthPercent >= 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: const Color(0xffeee7ff),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(
                Icons.account_balance_wallet_rounded,
                color: Color(0xff7c3aed),
                size: 18,
              ),
            ),
            const SizedBox(width: 9),
            const Expanded(
              child: Text(
                'Monthly Revenue',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: Color(0xff56617f),
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 24),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            _money(stats.monthlyRevenue),
            style: const TextStyle(
              color: Color(0xff10194f),
              fontSize: 32,
              fontWeight: FontWeight.w900,
            ),
          ),
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: positive ? const Color(0xffe7f8ee) : const Color(0xffffe7e7),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Text(
            '${positive ? '↑' : '↓'} ${stats.monthlyGrowthPercent.abs().toStringAsFixed(1)}% vs last month',
            style: TextStyle(
              color:
                  positive ? const Color(0xff14944a) : const Color(0xffef4444),
              fontSize: 13,
              fontWeight: FontWeight.w900,
            ),
          ),
        ),
      ],
    );
  }
}

class _BarSparkPainter extends CustomPainter {
  final List<double> values;

  const _BarSparkPainter(this.values);

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty) return;
    final maxValue = values.reduce((a, b) => a > b ? a : b);
    if (maxValue <= 0) return;

    final barWidth = size.width / (values.length * 2.4);
    final gap = barWidth * 1.35;
    final paint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0xffa78bfa), Color(0xff7c3aed)],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height));

    for (var i = 0; i < values.length; i++) {
      final height = size.height * values[i] / maxValue;
      final x = i * (barWidth + gap);
      final rect = RRect.fromRectAndRadius(
        Rect.fromLTWH(x, size.height - height, barWidth, height),
        const Radius.circular(8),
      );
      canvas.drawRRect(rect, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _BarSparkPainter oldDelegate) {
    return oldDelegate.values != values;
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
