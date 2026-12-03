import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/dashboard_stats_model.dart';
import 'dashboard_card.dart';

class SubscriptionStatusCard extends StatelessWidget {
  final DashboardStatsModel stats;

  const SubscriptionStatusCard({
    super.key,
    required this.stats,
  });

  @override
  Widget build(BuildContext context) {
    final total = stats.activeSubscriptions +
        stats.trialUsers +
        stats.expiredSubscriptions +
        stats.cancelledSubscriptions;

    return DashboardCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Subscription Status',
            style: TextStyle(
              color: Color(0xff111a4e),
              fontSize: 18,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 18),
          LayoutBuilder(
            builder: (context, constraints) {
              final useColumn = constraints.maxWidth < 360;
              final chart = AspectRatio(
                aspectRatio: 1,
                child: CustomPaint(
                  painter: _DonutPainter(
                    active: stats.activeSubscriptions,
                    trial: stats.trialUsers,
                    expired: stats.expiredSubscriptions,
                    cancelled: stats.cancelledSubscriptions,
                  ),
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _formatInt(total),
                          style: const TextStyle(
                            color: Color(0xff10194f),
                            fontSize: 25,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        const Text(
                          'Total',
                          style: TextStyle(
                            color: Color(0xff66718f),
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
              final legend = Column(
                children: [
                  _LegendItem(
                    color: const Color(0xff22c55e),
                    title: 'Active',
                    value:
                        '${_formatInt(stats.activeSubscriptions)} (${_percent(stats.activeSubscriptions, total)})',
                  ),
                  _LegendItem(
                    color: const Color(0xfff59e0b),
                    title: 'Trial',
                    value:
                        '${_formatInt(stats.trialUsers)} (${_percent(stats.trialUsers, total)})',
                  ),
                  _LegendItem(
                    color: const Color(0xffef4444),
                    title: 'Expired',
                    value:
                        '${_formatInt(stats.expiredSubscriptions)} (${_percent(stats.expiredSubscriptions, total)})',
                  ),
                  _LegendItem(
                    color: const Color(0xff9ca3af),
                    title: 'Cancelled',
                    value:
                        '${_formatInt(stats.cancelledSubscriptions)} (${_percent(stats.cancelledSubscriptions, total)})',
                  ),
                ],
              );

              if (useColumn) {
                return Column(
                  children: [
                    chart,
                    const SizedBox(height: 14),
                    legend,
                  ],
                );
              }

              return Row(
                children: [
                  Expanded(flex: 5, child: chart),
                  const SizedBox(width: 18),
                  Expanded(flex: 4, child: legend),
                ],
              );
            },
          ),
          const Divider(height: 30, color: Color(0xffe7e7f7)),
          InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () {},
            child: const Row(
              children: [
                Expanded(
                  child: Text(
                    'View Detailed Report',
                    style: TextStyle(
                      color: Color(0xff6d28d9),
                      fontSize: 16,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
                Icon(Icons.arrow_forward_rounded, color: Color(0xff6d28d9)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _LegendItem extends StatelessWidget {
  final Color color;
  final String title;
  final String value;

  const _LegendItem({
    required this.color,
    required this.title,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          Container(
            width: 12,
            height: 12,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    color: Color(0xff56617f),
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(
                  value,
                  style: const TextStyle(
                    color: Color(0xff10194f),
                    fontSize: 12,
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

class _DonutPainter extends CustomPainter {
  final int active;
  final int trial;
  final int expired;
  final int cancelled;

  const _DonutPainter({
    required this.active,
    required this.trial,
    required this.expired,
    required this.cancelled,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final total = active + trial + expired + cancelled;
    if (total <= 0) return;

    final rect = Offset.zero & size;
    final strokeWidth = size.width * 0.22;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.butt;

    final segments = [
      (active / total, const Color(0xff22c55e)),
      (trial / total, const Color(0xfff59e0b)),
      (expired / total, const Color(0xffef4444)),
      (cancelled / total, const Color(0xff9ca3af)),
    ];

    var start = -math.pi / 2;
    for (final segment in segments) {
      if (segment.$1 <= 0) continue;
      paint.color = segment.$2;
      final sweep = segment.$1 * math.pi * 2;
      canvas.drawArc(
        rect.deflate(strokeWidth / 2),
        start,
        sweep - 0.035,
        false,
        paint,
      );
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(covariant _DonutPainter oldDelegate) {
    return oldDelegate.active != active ||
        oldDelegate.trial != trial ||
        oldDelegate.expired != expired ||
        oldDelegate.cancelled != cancelled;
  }
}

String _percent(int value, int total) {
  if (total <= 0) return '0.0%';
  return '${((value / total) * 100).toStringAsFixed(1)}%';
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
