import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../../services/friendly_error_message.dart';
import '../../../services/library_branding_service.dart';
import '../../expenses_history_screen.dart';
import '../services/reports_excel_exporter.dart';
import '../../fee_history_screen.dart';
import '../../pending_fee_screen.dart';
import '../../student_list_screen.dart';
import '../controllers/reports_controller.dart';
import '../models/report_models.dart';
import '../models/report_period.dart';
import '../widgets/detailed_reports_section.dart';
import '../widgets/report_action_bar.dart';
import '../widgets/report_charts.dart';
import '../widgets/report_formatters.dart';
import '../widgets/report_insights_section.dart';
import '../widgets/report_period_selector.dart';
import '../widgets/report_summary_grid.dart';
import '../widgets/reports_header.dart';

class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key});

  static Future<Uint8List> buildReportPdf({
    required ReportsSnapshot snapshot,
    required String libraryName,
  }) async {
    final resolvedLibraryName = LibraryBrandingService.resolveReceiptLibraryName(
      historicalLibraryName: '',
      currentLibraryName: libraryName,
      fallbackLibraryName: 'Library',
    );
    final document = pw.Document();
    final metrics = [
      snapshot.totalCollection,
      snapshot.pendingFee,
      snapshot.todayCollection,
      snapshot.netProfit,
      snapshot.activeStudents,
      snapshot.expenses,
    ];

    document.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        build: (context) {
          return pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text(
                '$resolvedLibraryName Reports',
                style: pw.TextStyle(fontSize: 24, fontWeight: pw.FontWeight.bold),
              ),
              pw.SizedBox(height: 6),
              pw.Text(snapshot.range.label),
              pw.SizedBox(height: 20),
              pw.TableHelper.fromTextArray(
                headers: const ['Metric', 'Value', 'Trend'],
                data: metrics.map((metric) {
                  return [
                    metric.title,
                    metric.isMoney
                        ? ReportFormatters.money(metric.value)
                        : ReportFormatters.number(metric.value),
                    '${metric.trendPercent.toStringAsFixed(0)}% ${metric.trendLabel}',
                  ];
                }).toList(),
              ),
              pw.Spacer(),
              pw.Divider(color: PdfColors.grey300, thickness: 0.5),
              pw.SizedBox(height: 4),
              pw.Center(
                child: pw.Text(
                  LibraryBrandingService.poweredByFooter,
                  style: const pw.TextStyle(
                    fontSize: 8.5,
                    color: PdfColors.grey600,
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );

    return document.save();
  }

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  late final ReportsController _controller;
  bool _isExporting = false;

  @override
  void initState() {
    super.initState();
    _controller = ReportsController()..load();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final snapshot = _controller.snapshot;
        return Scaffold(
          backgroundColor: const Color(0xfff5f7ff),
          body: SafeArea(
            top: false,
            child: RefreshIndicator(
              onRefresh: () => _controller.load(refresh: true),
              child: CustomScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                slivers: [
                  SliverToBoxAdapter(
                    child: ReportsHeader(
                      onBack: () => Navigator.maybePop(context),
                      onFilter: _showPeriodSheet,
                    ),
                  ),
                  SliverToBoxAdapter(
                    child: ReportActionBar(
                      rangeLabel: _controller.selectedRange.label,
                      onPickDate: _pickCustomRange,
                      onExport: () => _showExportSheet(snapshot),
                    ),
                  ),
                  if (_controller.isLoading && snapshot == null)
                    const SliverFillRemaining(
                      hasScrollBody: false,
                      child: _ReportsLoadingState(),
                    )
                  else if (_controller.errorMessage != null && snapshot == null)
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: _ReportsErrorState(
                        message: _controller.errorMessage!,
                        onRetry: () => _controller.load(),
                      ),
                    )
                  else if (snapshot != null) ...[
                    SliverToBoxAdapter(
                      child: ReportSummaryGrid(
                        metrics: [
                          snapshot.totalCollection,
                          snapshot.pendingFee,
                          snapshot.todayCollection,
                          snapshot.netProfit,
                          snapshot.activeStudents,
                          snapshot.expenses,
                        ],
                      ),
                    ),
                    SliverToBoxAdapter(
                      child: ReportPeriodSelector(
                        selected: _controller.period,
                        onChanged: _handlePeriodChanged,
                      ),
                    ),
                    SliverToBoxAdapter(
                      child: FeeTrendCard(
                        points: snapshot.feeTrend,
                        title: 'Fee Collection Trend',
                        periodLabel: _controller.period.label,
                      ),
                    ),
                    SliverToBoxAdapter(
                      child: IncomeExpenseCard(
                        points: snapshot.incomeExpense,
                        title: 'Income vs Expense',
                        periodLabel: _controller.period.label,
                      ),
                    ),
                    SliverToBoxAdapter(
                      child: StudentGrowthCard(
                        points: snapshot.studentGrowth,
                        title: 'Student Growth',
                        periodLabel: _controller.period.label,
                      ),
                    ),
                    SliverToBoxAdapter(
                      child: ReportInsightsSection(insights: snapshot.insights),
                    ),
                    SliverToBoxAdapter(
                      child: _DetailedReportsCard(
                        child: DetailedReportsSection(
                          onOpenFee: () => _open(const FeeHistoryScreen()),
                          onOpenPending: () => _open(const PendingFeeScreen()),
                          onOpenExpense: () => _open(const ExpensesHistoryScreen()),
                          onOpenStudents: () => _open(const StudentListScreen()),
                        ),
                      ),
                    ),
                  ],
                  const SliverToBoxAdapter(child: SizedBox(height: 24)),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _handlePeriodChanged(ReportPeriod period) async {
    if (period == ReportPeriod.custom) {
      await _pickCustomRange();
      return;
    }
    await _controller.changePeriod(period);
  }

  Future<void> _pickCustomRange() async {
    final now = DateTime.now();
    final current = _controller.customRange;
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 3),
      lastDate: DateTime(now.year + 1),
      initialDateRange: current ??
          DateTimeRange(
            start: DateTime(now.year, now.month),
            end: DateTime(now.year, now.month, now.day),
          ),
    );
    if (picked == null) return;
    await _controller.changePeriod(ReportPeriod.custom, customRange: picked);
  }

  void _showPeriodSheet() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Select Period',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900),
                ),
                const SizedBox(height: 12),
                for (final period in ReportPeriod.values)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(period.label),
                    trailing: _controller.period == period
                        ? const Icon(Icons.check_circle_rounded, color: Color(0xff6d28d9))
                        : null,
                    onTap: () {
                      Navigator.pop(context);
                      _handlePeriodChanged(period);
                    },
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _showExportSheet(ReportsSnapshot? snapshot) {
    if (snapshot == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Reports are still loading.')),
      );
      return;
    }

    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  leading: const Icon(Icons.picture_as_pdf_rounded, color: Color(0xff6d28d9)),
                  title: const Text('Export PDF'),
                  subtitle: const Text('Create a printable report summary.'),
                  onTap: () {
                    Navigator.pop(context);
                    _exportPdf(snapshot);
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.table_chart_rounded, color: Color(0xff16a34a)),
                  title: const Text('Export Excel'),
                  subtitle: const Text('Export summary & trends as an Excel (.xlsx) file.'),
                  onTap: () {
                    Navigator.pop(context);
                    _exportExcel(snapshot);
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _exportPdf(ReportsSnapshot snapshot) async {
    if (_isExporting) return;
    setState(() => _isExporting = true);
    try {
      final libraryName = await LibraryBrandingService().loadCurrentLibraryName();
      final bytes = await ReportsScreen.buildReportPdf(
        snapshot: snapshot,
        libraryName: libraryName,
      );
      await Printing.layoutPdf(onLayout: (_) async => bytes);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(friendlyErrorMessage(e, fallback: 'PDF export failed.')),
          backgroundColor: Colors.red,
        ),
      );
    } finally {
      if (mounted) setState(() => _isExporting = false);
    }
  }

  Future<void> _exportExcel(ReportsSnapshot snapshot) async {
    if (_isExporting) return;
    setState(() => _isExporting = true);
    try {
      final libraryName = await LibraryBrandingService().loadCurrentLibraryName();
      final result = await ReportsExcelExporter.exportAndShare(
        snapshot: snapshot,
        libraryName: libraryName,
      );
      if (!mounted) return;
      final message = result.filePath != null && !result.shared
          ? 'Excel saved: ${result.filePath}'
          : 'Excel report ready: ${result.fileName}';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor: const Color(0xff16a34a),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(friendlyErrorMessage(e, fallback: 'Excel export failed.')),
          backgroundColor: Colors.red,
        ),
      );
    } finally {
      if (mounted) setState(() => _isExporting = false);
    }
  }

  void _open(Widget screen) {
    Navigator.push(context, MaterialPageRoute(builder: (_) => screen));
  }
}

class _DetailedReportsCard extends StatelessWidget {
  const _DetailedReportsCard({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xffe2e8f0)),
      ),
      child: child,
    );
  }
}

class _ReportsLoadingState extends StatelessWidget {
  const _ReportsLoadingState();

  @override
  Widget build(BuildContext context) {
    return const Center(child: CircularProgressIndicator());
  }
}

class _ReportsErrorState extends StatelessWidget {
  const _ReportsErrorState({
    required this.message,
    required this.onRetry,
  });

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline_rounded, color: Color(0xffef4444), size: 42),
            const SizedBox(height: 10),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 12),
            FilledButton(onPressed: onRetry, child: const Text('Retry')),
          ],
        ),
      ),
    );
  }
}
