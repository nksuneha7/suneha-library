import 'package:excel/excel.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my123/screens/reports/models/report_models.dart';
import 'package:my123/screens/reports/models/report_period.dart';
import 'package:my123/screens/reports/services/reports_excel_exporter.dart';
import 'package:my123/services/library_branding_service.dart';

ReportsSnapshot _sampleSnapshot() {
  return ReportsSnapshot(
    range: ReportDateRange(
      start: DateTime(2026, 11, 1),
      end: DateTime(2026, 11, 30),
      period: ReportPeriod.month,
    ),
    totalCollection: const ReportMetric(
      title: 'Total Collection',
      value: 45000,
      isMoney: true,
      trendPercent: 12,
      trendLabel: 'vs previous month',
    ),
    pendingFee: const ReportMetric(
      title: 'Pending Fee',
      value: 5200,
      isMoney: true,
      trendPercent: 0,
      trendLabel: 'current pending',
    ),
    todayCollection: const ReportMetric(
      title: "Today's Collection",
      value: 1800,
      isMoney: true,
      trendPercent: 20,
      trendLabel: 'vs yesterday',
    ),
    netProfit: const ReportMetric(
      title: 'Net Profit',
      value: 35000,
      isMoney: true,
      trendPercent: 15,
      trendLabel: 'vs previous month',
    ),
    activeStudents: const ReportMetric(
      title: 'Active Students',
      value: 64,
      isMoney: false,
      trendPercent: 0,
      trendLabel: 'current active',
    ),
    expenses: const ReportMetric(
      title: 'Expenses',
      value: 10000,
      isMoney: true,
      trendPercent: -5,
      trendLabel: 'vs previous month',
    ),
    feeTrend: const [
      ReportChartPoint(label: 'Week 1', value: 12000),
      ReportChartPoint(label: 'Week 2', value: 15000),
    ],
    incomeExpense: const [
      IncomeExpensePoint(label: 'Week 1', income: 12000, expense: 3000),
      IncomeExpensePoint(label: 'Week 2', income: 15000, expense: 2500),
    ],
    studentGrowth: const [
      ReportChartPoint(label: 'Week 1', value: 58),
      ReportChartPoint(label: 'Week 2', value: 64),
    ],
    insights: const [
      ReportInsight(
        title: 'Collection Efficiency',
        value: '89.6%',
        subtitle: 'Share of fees collected on time',
      ),
    ],
    loadedAt: DateTime(2026, 11, 30),
  );
}

List<String> _rowStrings(Sheet sheet, int rowIndex) {
  return sheet
      .row(rowIndex)
      .map((cell) => cell?.value?.toString() ?? '')
      .toList();
}

void main() {
  test('buildWorkbookBytes creates valid multi-sheet Excel with branding', () {
    final bytes = ReportsExcelExporter.buildWorkbookBytes(
      snapshot: _sampleSnapshot(),
      libraryName: 'Sharma Study Hall',
    );

    expect(bytes, isNotEmpty);

    final decoded = Excel.decodeBytes(bytes);
    expect(
      decoded.sheets.keys,
      containsAll([
        'Summary',
        'Fee Trend',
        'Income vs Expense',
        'Student Growth',
      ]),
    );
    expect(decoded.sheets.keys, isNot(contains('Sheet1')));

    final summary = decoded['Summary'];
    expect(_rowStrings(summary, 0).first, 'Sharma Study Hall Reports');

    final allSummaryText = [
      for (var r = 0; r < summary.maxRows; r++) ..._rowStrings(summary, r),
    ].join(' ');
    expect(allSummaryText, contains('Total Collection'));
    expect(allSummaryText, contains('Net Profit'));
    expect(allSummaryText, contains('Collection Efficiency'));
    expect(allSummaryText, contains(LibraryBrandingService.poweredByFooter));
    expect(allSummaryText, isNot(contains('Suneha Library Reports')));

    final feeTrend = decoded['Fee Trend'];
    expect(_rowStrings(feeTrend, 0), ['Period', 'Collection']);
    expect(_rowStrings(feeTrend, 1), ['Week 1', '12000']);

    final incomeExpense = decoded['Income vs Expense'];
    expect(_rowStrings(incomeExpense, 0), ['Period', 'Income', 'Expense', 'Net']);
    expect(_rowStrings(incomeExpense, 1), ['Week 1', '12000', '3000', '9000']);

    final studentGrowth = decoded['Student Growth'];
    expect(_rowStrings(studentGrowth, 0), ['Period', 'Students']);
    expect(_rowStrings(studentGrowth, 2), ['Week 2', '64']);
  });

  test('safeFileName generates sanitized xlsx filename', () {
    final fileName = ReportsExcelExporter.safeFileName('Sharma Study Hall #1!');
    expect(fileName, startsWith('sharma_study_hall_1_reports_'));
    expect(fileName, endsWith('.xlsx'));
  });
}
