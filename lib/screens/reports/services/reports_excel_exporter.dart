import 'dart:io';

import 'package:excel/excel.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../../services/library_branding_service.dart';
import '../models/report_models.dart';
import '../widgets/report_formatters.dart';

class ExcelExportResult {
  const ExcelExportResult({
    required this.fileName,
    required this.filePath,
    required this.shared,
  });

  final String fileName;
  final String? filePath;
  final bool shared;
}

/// Builds and exports multi-sheet `.xlsx` workbooks for library reports.
class ReportsExcelExporter {
  const ReportsExcelExporter._();

  static const String xlsxMimeType =
      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';

  static Uint8List buildWorkbookBytes({
    required ReportsSnapshot snapshot,
    required String libraryName,
  }) {
    final resolvedLibraryName = LibraryBrandingService.resolveReceiptLibraryName(
      historicalLibraryName: '',
      currentLibraryName: libraryName,
      fallbackLibraryName: 'Library',
    );

    final excel = Excel.createExcel();
    const summarySheetName = 'Summary';
    excel.rename('Sheet1', summarySheetName);

    final summarySheet = excel[summarySheetName];
    final titleStyle = CellStyle(bold: true, fontSize: 14);
    final headerStyle = CellStyle(bold: true);

    summarySheet.appendRow([
      TextCellValue('$resolvedLibraryName Reports'),
    ]);
    summarySheet
        .cell(CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: 0))
        .cellStyle = titleStyle;

    summarySheet.appendRow([
      TextCellValue('Period'),
      TextCellValue(snapshot.range.label),
    ]);
    summarySheet.appendRow([TextCellValue('')]);

    final metricsHeaderRowIndex = summarySheet.maxRows;
    summarySheet.appendRow([
      TextCellValue('Metric'),
      TextCellValue('Value'),
      TextCellValue('Formatted'),
      TextCellValue('Trend (%)'),
      TextCellValue('Trend Note'),
    ]);
    _styleRow(summarySheet, metricsHeaderRowIndex, 5, headerStyle);

    final metrics = [
      snapshot.totalCollection,
      snapshot.pendingFee,
      snapshot.todayCollection,
      snapshot.netProfit,
      snapshot.activeStudents,
      snapshot.expenses,
    ];

    for (final metric in metrics) {
      summarySheet.appendRow([
        TextCellValue(metric.title),
        metric.isMoney
            ? DoubleCellValue(metric.value.toDouble())
            : IntCellValue(metric.value.round()),
        TextCellValue(
          metric.isMoney
              ? ReportFormatters.money(metric.value)
              : ReportFormatters.number(metric.value),
        ),
        DoubleCellValue(metric.trendPercent),
        TextCellValue(metric.trendLabel),
      ]);
    }

    if (snapshot.insights.isNotEmpty) {
      summarySheet.appendRow([TextCellValue('')]);
      final insightHeaderRowIndex = summarySheet.maxRows;
      summarySheet.appendRow([
        TextCellValue('Insight'),
        TextCellValue('Value'),
        TextCellValue('Details'),
      ]);
      _styleRow(summarySheet, insightHeaderRowIndex, 3, headerStyle);

      for (final insight in snapshot.insights) {
        summarySheet.appendRow([
          TextCellValue(insight.title),
          TextCellValue(insight.value),
          TextCellValue(insight.subtitle),
        ]);
      }
    }

    summarySheet.appendRow([TextCellValue('')]);
    summarySheet.appendRow([
      TextCellValue(LibraryBrandingService.poweredByFooter),
    ]);

    _appendTrendSheet(
      excel: excel,
      sheetName: 'Fee Trend',
      headers: const ['Period', 'Collection'],
      headerStyle: headerStyle,
      rows: snapshot.feeTrend
          .map(
            (point) => <CellValue?>[
              TextCellValue(point.label),
              DoubleCellValue(point.value),
            ],
          )
          .toList(),
    );

    _appendTrendSheet(
      excel: excel,
      sheetName: 'Income vs Expense',
      headers: const ['Period', 'Income', 'Expense', 'Net'],
      headerStyle: headerStyle,
      rows: snapshot.incomeExpense
          .map(
            (point) => <CellValue?>[
              TextCellValue(point.label),
              DoubleCellValue(point.income),
              DoubleCellValue(point.expense),
              DoubleCellValue(point.income - point.expense),
            ],
          )
          .toList(),
    );

    _appendTrendSheet(
      excel: excel,
      sheetName: 'Student Growth',
      headers: const ['Period', 'Students'],
      headerStyle: headerStyle,
      rows: snapshot.studentGrowth
          .map(
            (point) => <CellValue?>[
              TextCellValue(point.label),
              DoubleCellValue(point.value),
            ],
          )
          .toList(),
    );

    final encoded = excel.encode();
    if (encoded == null || encoded.isEmpty) {
      throw StateError('Excel workbook could not be generated.');
    }

    return Uint8List.fromList(encoded);
  }

  static void _styleRow(
    Sheet sheet,
    int rowIndex,
    int columnCount,
    CellStyle style,
  ) {
    for (var col = 0; col < columnCount; col++) {
      sheet
          .cell(CellIndex.indexByColumnRow(columnIndex: col, rowIndex: rowIndex))
          .cellStyle = style;
    }
  }

  static void _appendTrendSheet({
    required Excel excel,
    required String sheetName,
    required List<String> headers,
    required CellStyle headerStyle,
    required List<List<CellValue?>> rows,
  }) {
    final sheet = excel[sheetName];
    sheet.appendRow(headers.map(TextCellValue.new).toList());
    _styleRow(sheet, 0, headers.length, headerStyle);
    for (final row in rows) {
      sheet.appendRow(row);
    }
  }

  static String safeFileName(String libraryName) {
    final clean = libraryName
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    final prefix = clean.isEmpty ? 'library' : clean;
    return '${prefix}_reports_${DateTime.now().millisecondsSinceEpoch}.xlsx';
  }

  static Future<ExcelExportResult> exportAndShare({
    required ReportsSnapshot snapshot,
    required String libraryName,
  }) async {
    final resolvedLibraryName = LibraryBrandingService.resolveReceiptLibraryName(
      historicalLibraryName: '',
      currentLibraryName: libraryName,
      fallbackLibraryName: 'Library',
    );
    final bytes = buildWorkbookBytes(
      snapshot: snapshot,
      libraryName: resolvedLibraryName,
    );
    final fileName = safeFileName(resolvedLibraryName);

    if (kIsWeb) {
      final result = await Share.shareXFiles(
        [
          XFile.fromData(
            bytes,
            mimeType: xlsxMimeType,
            name: fileName,
          ),
        ],
        subject: '$resolvedLibraryName Reports',
      );
      return ExcelExportResult(
        fileName: fileName,
        filePath: null,
        shared: result.status != ShareResultStatus.unavailable,
      );
    }

    final docsDir = await getApplicationDocumentsDirectory();
    final primaryFile = File('${docsDir.path}/$fileName');
    await primaryFile.writeAsBytes(bytes, flush: true);

    String savedPath = primaryFile.path;
    try {
      final downloadDir = Directory('/storage/emulated/0/Download');
      if (await downloadDir.exists()) {
        final downloadFile = File('${downloadDir.path}/$fileName');
        await downloadFile.writeAsBytes(bytes, flush: true);
        savedPath = downloadFile.path;
      }
    } catch (_) {}

    var shared = false;
    try {
      final result = await Share.shareXFiles(
        [
          XFile(
            primaryFile.path,
            mimeType: xlsxMimeType,
            name: fileName,
          ),
        ],
        subject: '$resolvedLibraryName Reports',
      );
      shared = result.status != ShareResultStatus.unavailable;
    } catch (_) {}

    return ExcelExportResult(
      fileName: fileName,
      filePath: savedPath,
      shared: shared,
    );
  }
}
