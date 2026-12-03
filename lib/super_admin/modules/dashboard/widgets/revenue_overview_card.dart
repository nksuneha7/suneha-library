import 'package:flutter/material.dart';

import '../models/dashboard_stats_model.dart';
import 'dashboard_card.dart';

class RevenueOverviewCard extends StatelessWidget {
  final DashboardStatsModel stats;

  const RevenueOverviewCard({
    super.key,
    required this.stats,
  });

  @override
  Widget build(BuildContext context) {
    return DashboardCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Revenue Overview',
                  style: TextStyle(
                    color: Color(0xff111a4e),
                    fontSize: 18,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              const _FilterPill(label: 'This Month'),
            ],
          ),
          const SizedBox(height: 18),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 8,
            children: [
              Text(
                _money(stats.monthlyRevenue),
                style: const TextStyle(
                  color: Color(0xff10194f),
                  fontSize: 31,
                  fontWeight: FontWeight.w900,
                ),
              ),
              _GrowthBadge(percent: stats.monthlyGrowthPercent),
            ],
          ),
          const SizedBox(height: 16),
          SizedBox(
            height: 150,
            child: CustomPaint(
              painter: _LineChartPainter(stats.revenueChartValues),
              child: const SizedBox.expand(),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _MiniRevenueCard(
                  label: 'This Month',
                  value: _money(stats.monthlyRevenue),
                  change: _percent(stats.monthlyGrowthPercent),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _MiniRevenueCard(
                  label: 'Last Month',
                  value: _money(stats.lastMonthRevenue),
                  change: '',
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _MiniRevenueCard(
                  label: 'This Year',
                  value: _money(stats.yearlyRevenue),
                  change: _percent(stats.yearlyGrowthPercent),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _GrowthBadge extends StatelessWidget {
  final double percent;

  const _GrowthBadge({required this.percent});

  @override
  Widget build(BuildContext context) {
    final positive = percent >= 0;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: positive ? const Color(0xffe7f8ee) : const Color(0xffffe7e7),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        '${positive ? '↑' : '↓'} ${percent.abs().toStringAsFixed(1)}% vs last month',
        style: TextStyle(
          color: positive ? const Color(0xff14944a) : const Color(0xffef4444),
          fontSize: 12,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

class _FilterPill extends StatelessWidget {
  final String label;

  const _FilterPill({required this.label});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xffe5e7ff)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: const TextStyle(
              color: Color(0xff536080),
              fontSize: 12,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(width: 5),
          const Icon(
            Icons.keyboard_arrow_down_rounded,
            color: Color(0xff536080),
            size: 18,
          ),
        ],
      ),
    );
  }
}

class _MiniRevenueCard extends StatelessWidget {
  final String label;
  final String value;
  final String change;

  const _MiniRevenueCard({
    required this.label,
    required this.value,
    required this.change,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xffe9e7fb)),
      ),
      child: Column(
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Color(0xff75809d),
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 5),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              style: const TextStyle(
                color: Color(0xff10194f),
                fontSize: 15,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
          if (change.isNotEmpty) ...[
            const SizedBox(height: 5),
            Text(
              change,
              style: const TextStyle(
                color: Color(0xff16a34a),
                fontSize: 11,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _LineChartPainter extends CustomPainter {
  final List<double> values;

  const _LineChartPainter(this.values);

  @override
  void paint(Canvas canvas, Size size) {
    final gridPaint = Paint()
      ..color = const Color(0xffdfe3f5)
      ..strokeWidth = 1;

    for (var i = 0; i < 4; i++) {
      final y = size.height * (i + 1) / 5;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    if (values.length < 2) return;

    final maxValue = values.reduce((a, b) => a > b ? a : b);
    if (maxValue <= 0) return;

    final linePaint = Paint()
      ..color = const Color(0xff7c3aed)
      ..strokeWidth = 2.4
      ..style = PaintingStyle.stroke;
    final fillPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          const Color(0xff8b5cf6).withValues(alpha: 0.28),
          const Color(0xff8b5cf6).withValues(alpha: 0.02),
        ],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height));

    final step = size.width / (values.length - 1);
    final path = Path();
    final fillPath = Path();

    for (var i = 0; i < values.length; i++) {
      final x = i * step;
      final y = size.height - (values[i] / maxValue) * size.height;
      if (i == 0) {
        path.moveTo(x, y);
        fillPath.moveTo(x, size.height);
        fillPath.lineTo(x, y);
      } else {
        path.lineTo(x, y);
        fillPath.lineTo(x, y);
      }
    }
    fillPath.lineTo(size.width, size.height);
    fillPath.close();

    canvas.drawPath(fillPath, fillPaint);
    canvas.drawPath(path, linePaint);

    final dotPaint = Paint()..color = Colors.white;
    final dotBorder = Paint()
      ..color = const Color(0xff7c3aed)
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke;
    for (var i = 0; i < values.length; i++) {
      final point =
          Offset(i * step, size.height - (values[i] / maxValue) * size.height);
      canvas.drawCircle(point, 3.2, dotPaint);
      canvas.drawCircle(point, 3.2, dotBorder);
    }
  }

  @override
  bool shouldRepaint(covariant _LineChartPainter oldDelegate) {
    return oldDelegate.values != values;
  }
}

String _money(double value) {
  return '₹${_formatInt(value.round())}';
}

String _percent(double value) {
  final prefix = value >= 0 ? '↑' : '↓';
  return '$prefix ${value.abs().toStringAsFixed(1)}%';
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
