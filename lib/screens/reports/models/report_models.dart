import 'report_period.dart';

class ReportMetric {
  final String title;
  final num value;
  final bool isMoney;
  final double trendPercent;
  final String trendLabel;

  const ReportMetric({
    required this.title,
    required this.value,
    required this.isMoney,
    required this.trendPercent,
    required this.trendLabel,
  });
}

class ReportChartPoint {
  final String label;
  final double value;

  const ReportChartPoint({
    required this.label,
    required this.value,
  });
}

class IncomeExpensePoint {
  final String label;
  final double income;
  final double expense;

  const IncomeExpensePoint({
    required this.label,
    required this.income,
    required this.expense,
  });
}

class ReportInsight {
  final String title;
  final String value;
  final String subtitle;

  const ReportInsight({
    required this.title,
    required this.value,
    required this.subtitle,
  });
}

class ReportsSnapshot {
  final ReportDateRange range;
  final ReportMetric totalCollection;
  final ReportMetric pendingFee;
  final ReportMetric todayCollection;
  final ReportMetric netProfit;
  final ReportMetric activeStudents;
  final ReportMetric expenses;
  final List<ReportChartPoint> feeTrend;
  final List<IncomeExpensePoint> incomeExpense;
  final List<ReportChartPoint> studentGrowth;
  final List<ReportInsight> insights;
  final DateTime loadedAt;

  const ReportsSnapshot({
    required this.range,
    required this.totalCollection,
    required this.pendingFee,
    required this.todayCollection,
    required this.netProfit,
    required this.activeStudents,
    required this.expenses,
    required this.feeTrend,
    required this.incomeExpense,
    required this.studentGrowth,
    required this.insights,
    required this.loadedAt,
  });
}
