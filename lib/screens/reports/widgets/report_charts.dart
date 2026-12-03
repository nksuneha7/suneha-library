import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/report_models.dart';

class FeeTrendCard extends StatelessWidget {
  const FeeTrendCard({
    super.key,
    required this.points,
    required this.title,
    required this.periodLabel,
  });

  final List<ReportChartPoint> points;
  final String title;
  final String periodLabel;

  @override
  Widget build(BuildContext context) {
    return _ChartShell(
      title: title,
      periodLabel: periodLabel,
      child: SizedBox(
        height: _chartHeight(context),
        child: CustomPaint(
          painter: _LineChartPainter(points: points),
          child: const SizedBox.expand(),
        ),
      ),
    );
  }
}

class IncomeExpenseCard extends StatelessWidget {
  const IncomeExpenseCard({
    super.key,
    required this.points,
    required this.title,
    required this.periodLabel,
  });

  final List<IncomeExpensePoint> points;
  final String title;
  final String periodLabel;

  @override
  Widget build(BuildContext context) {
    return _ChartShell(
      title: title,
      periodLabel: periodLabel,
      legend: const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _LegendDot(color: Color(0xff22c55e), label: 'Income'),
          SizedBox(width: 14),
          _LegendDot(color: Color(0xffef4444), label: 'Expense'),
        ],
      ),
      child: SizedBox(
        height: _chartHeight(context),
        child: CustomPaint(
          painter: _BarComparePainter(points: points),
          child: const SizedBox.expand(),
        ),
      ),
    );
  }
}

class StudentGrowthCard extends StatelessWidget {
  const StudentGrowthCard({
    super.key,
    required this.points,
    required this.title,
    required this.periodLabel,
  });

  final List<ReportChartPoint> points;
  final String title;
  final String periodLabel;

  @override
  Widget build(BuildContext context) {
    return _ChartShell(
      title: title,
      periodLabel: periodLabel,
      child: SizedBox(
        height: _chartHeight(context),
        child: CustomPaint(
          painter: _BarChartPainter(points: points),
          child: const SizedBox.expand(),
        ),
      ),
    );
  }
}

double _chartHeight(BuildContext context) {
  final width = MediaQuery.sizeOf(context).width;
  if (width < 360) return 122;
  if (width < 430) return 132;
  return 150;
}

class _ChartShell extends StatelessWidget {
  const _ChartShell({
    required this.title,
    required this.periodLabel,
    required this.child,
    this.legend,
  });

  final String title;
  final String periodLabel;
  final Widget child;
  final Widget? legend;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 14),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xffe2e8f0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    color: Color(0xff0f172a),
                    fontWeight: FontWeight.w900,
                    fontSize: 16,
                  ),
                ),
              ),
              if (legend != null) legend!,
              if (legend == null)
                _PeriodPill(label: periodLabel),
            ],
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }
}

class _PeriodPill extends StatelessWidget {
  const _PeriodPill({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xffe2e8f0)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: const TextStyle(
              color: Color(0xff0f172a),
              fontWeight: FontWeight.w800,
              fontSize: 12,
            ),
          ),
          const Icon(Icons.keyboard_arrow_down_rounded, size: 18),
        ],
      ),
    );
  }
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(width: 10, height: 10, color: color),
        const SizedBox(width: 6),
        Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
      ],
    );
  }
}

class _LineChartPainter extends CustomPainter {
  const _LineChartPainter({required this.points});

  final List<ReportChartPoint> points;

  @override
  void paint(Canvas canvas, Size size) {
    _drawGrid(canvas, size);
    if (points.isEmpty) return;

    final maxValue = math.max(points.map((point) => point.value).fold<double>(0, math.max), 1);
    final usableHeight = size.height - 28;
    final usableWidth = size.width - 18;
    final path = Path();
    final fillPath = Path();

    for (var i = 0; i < points.length; i++) {
      final x = 9 + (points.length == 1 ? usableWidth / 2 : usableWidth * i / (points.length - 1));
      final y = 8 + usableHeight - (points[i].value / maxValue * usableHeight);
      if (i == 0) {
        path.moveTo(x, y);
        fillPath.moveTo(x, size.height - 20);
        fillPath.lineTo(x, y);
      } else {
        path.lineTo(x, y);
        fillPath.lineTo(x, y);
      }
    }
    fillPath.lineTo(size.width - 9, size.height - 20);
    fillPath.close();

    canvas.drawPath(
      fillPath,
      Paint()
        ..shader = const LinearGradient(
          colors: [Color(0x556d28d9), Color(0x006d28d9)],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ).createShader(Offset.zero & size),
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = const Color(0xff5b21d6)
        ..strokeWidth = 3
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round,
    );

    final labelPaint = TextPainter(textDirection: TextDirection.ltr);
    for (var i = 0; i < points.length; i++) {
      final x = 9 + (points.length == 1 ? usableWidth / 2 : usableWidth * i / (points.length - 1));
      final y = 8 + usableHeight - (points[i].value / maxValue * usableHeight);
      canvas.drawCircle(Offset(x, y), 4, Paint()..color = Colors.white);
      canvas.drawCircle(
        Offset(x, y),
        4,
        Paint()
          ..color = const Color(0xff5b21d6)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
      if (i == 0 || i == points.length - 1 || i == points.length ~/ 2) {
        labelPaint.text = TextSpan(
          text: points[i].label,
          style: const TextStyle(color: Color(0xff64748b), fontSize: 11),
        );
        labelPaint.layout();
        final labelX =
            (x - labelPaint.width / 2).clamp(0, size.width - labelPaint.width).toDouble();
        labelPaint.paint(canvas, Offset(labelX, size.height - 14));
      }
    }
  }

  @override
  bool shouldRepaint(covariant _LineChartPainter oldDelegate) => oldDelegate.points != points;
}

class _BarComparePainter extends CustomPainter {
  const _BarComparePainter({required this.points});

  final List<IncomeExpensePoint> points;

  @override
  void paint(Canvas canvas, Size size) {
    _drawGrid(canvas, size);
    if (points.isEmpty) return;
    final maxValue = math.max(
      points.map((point) => math.max(point.income, point.expense)).fold<double>(0, math.max),
      1,
    );
    final width = size.width / points.length;
    for (var i = 0; i < points.length; i++) {
      final x = i * width + width * 0.28;
      final incomeHeight = (points[i].income / maxValue) * (size.height - 36);
      final expenseHeight = (points[i].expense / maxValue) * (size.height - 36);
      _drawRoundedBar(canvas, Rect.fromLTWH(x, size.height - 24 - incomeHeight, width * 0.16, incomeHeight), const Color(0xff22c55e));
      _drawRoundedBar(canvas, Rect.fromLTWH(x + width * 0.24, size.height - 24 - expenseHeight, width * 0.16, expenseHeight), const Color(0xffef4444));
      _drawLabel(canvas, points[i].label, Offset(i * width + width / 2, size.height - 16), size.width);
    }
  }

  @override
  bool shouldRepaint(covariant _BarComparePainter oldDelegate) => oldDelegate.points != points;
}

class _BarChartPainter extends CustomPainter {
  const _BarChartPainter({required this.points});

  final List<ReportChartPoint> points;

  @override
  void paint(Canvas canvas, Size size) {
    _drawGrid(canvas, size);
    if (points.isEmpty) return;
    final maxValue = math.max(points.map((point) => point.value).fold<double>(0, math.max), 1);
    final width = size.width / points.length;
    for (var i = 0; i < points.length; i++) {
      final height = (points[i].value / maxValue) * (size.height - 36);
      final rect = Rect.fromLTWH(i * width + width * 0.32, size.height - 24 - height, width * 0.36, height);
      _drawRoundedBar(canvas, rect, const Color(0xff6d28d9));
      _drawLabel(canvas, points[i].label, Offset(i * width + width / 2, size.height - 16), size.width);
    }
  }

  @override
  bool shouldRepaint(covariant _BarChartPainter oldDelegate) => oldDelegate.points != points;
}

void _drawGrid(Canvas canvas, Size size) {
  final paint = Paint()
    ..color = const Color(0xffe2e8f0)
    ..strokeWidth = 1;
  for (var i = 1; i <= 3; i++) {
    final y = (size.height - 24) * i / 4;
    canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
  }
}

void _drawRoundedBar(Canvas canvas, Rect rect, Color color) {
  canvas.drawRRect(
    RRect.fromRectAndRadius(rect, const Radius.circular(4)),
    Paint()..color = color,
  );
}

void _drawLabel(Canvas canvas, String text, Offset center, double maxWidth) {
  final painter = TextPainter(
    text: TextSpan(
      text: text,
      style: const TextStyle(color: Color(0xff64748b), fontSize: 11),
    ),
    textDirection: TextDirection.ltr,
    maxLines: 1,
    ellipsis: '',
  )..layout(maxWidth: 64);
  painter.paint(
    canvas,
    Offset(
      (center.dx - painter.width / 2).clamp(0, maxWidth - painter.width).toDouble(),
      center.dy,
    ),
  );
}
