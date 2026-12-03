import 'package:flutter/material.dart';

enum ReportPeriod {
  today('Today'),
  week('Week'),
  month('Month'),
  year('Year'),
  custom('Custom');

  const ReportPeriod(this.label);

  final String label;
}

class ReportDateRange {
  final DateTime start;
  final DateTime end;
  final ReportPeriod period;

  const ReportDateRange({
    required this.start,
    required this.end,
    required this.period,
  });

  DateTime get exclusiveEnd => DateTime(end.year, end.month, end.day + 1);

  String get label {
    return '${_format(start)} - ${_format(end)}';
  }

  static ReportDateRange fromPeriod(
    ReportPeriod period, {
    DateTimeRange? customRange,
    DateTime? now,
  }) {
    final today = now ?? DateTime.now();
    final day = DateTime(today.year, today.month, today.day);

    switch (period) {
      case ReportPeriod.today:
        return ReportDateRange(start: day, end: day, period: period);
      case ReportPeriod.week:
        final start = day.subtract(Duration(days: day.weekday - 1));
        return ReportDateRange(start: start, end: day, period: period);
      case ReportPeriod.month:
        return ReportDateRange(
          start: DateTime(day.year, day.month),
          end: day,
          period: period,
        );
      case ReportPeriod.year:
        return ReportDateRange(
          start: DateTime(day.year),
          end: day,
          period: period,
        );
      case ReportPeriod.custom:
        final range = customRange;
        if (range == null) {
          return ReportDateRange(
            start: DateTime(day.year, day.month),
            end: day,
            period: ReportPeriod.month,
          );
        }
        return ReportDateRange(
          start: DateTime(range.start.year, range.start.month, range.start.day),
          end: DateTime(range.end.year, range.end.month, range.end.day),
          period: period,
        );
    }
  }

  static String _format(DateTime date) {
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return '${date.day.toString().padLeft(2, '0')} ${months[date.month - 1]} ${date.year}';
  }
}
