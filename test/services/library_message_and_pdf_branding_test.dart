import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:my123/screens/expenses_history_screen.dart';
import 'package:my123/screens/fee_receipt_pdf.dart';
import 'package:my123/screens/reports/models/report_models.dart';
import 'package:my123/screens/reports/models/report_period.dart';
import 'package:my123/screens/reports/screens/reports_screen.dart';
import 'package:my123/services/library_branding_service.dart';
import 'package:my123/services/library_message_formatter.dart';

String _extractPdfStreamText(Uint8List pdfBytes) {
  final raw = latin1.decode(pdfBytes, allowInvalid: true);
  final buffer = StringBuffer();
  final streamPattern = RegExp(r'stream\r?\n([\s\S]*?)\r?\nendstream');
  final textTokenPattern = RegExp(r'\[\(([^)]*)\)\]TJ');

  for (final match in streamPattern.allMatches(raw)) {
    final chunk = latin1.encode(match.group(1) ?? '');
    try {
      final decoded = latin1.decode(zlib.decode(chunk), allowInvalid: true);
      for (final token in textTokenPattern.allMatches(decoded)) {
        buffer.write(token.group(1));
        buffer.write(' ');
      }
    } catch (_) {}
  }

  return buffer.toString();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('LibraryMessageFormatter', () {
    test('studentFeeReminder uses owner library name and powered-by footer', () {
      final pending = LibraryMessageFormatter.studentFeeReminder(
        libraryName: 'Sharma Study Hall',
        studentName: 'Aman',
        pendingAmount: 600,
        totalPaid: 0,
        dueDate: '30/11/2026',
        isDue: true,
      );

      expect(pending, contains('- Sharma Study Hall'));
      expect(pending, contains('Powered by Suneha Library'));
      expect(pending, isNot(contains('- Suneha Library')));

      final paid = LibraryMessageFormatter.studentFeeReminder(
        libraryName: 'Sharma Study Hall',
        studentName: 'Aman',
        pendingAmount: 0,
        totalPaid: 600,
        dueDate: '30/12/2026',
        isDue: false,
      );

      expect(paid, contains('- Sharma Study Hall'));
      expect(paid, contains('Powered by Suneha Library'));
      expect(paid, isNot(contains('- Suneha Library')));
    });

    test('quick reminder, alert reminder, ledger, and receipt use owner name',
        () {
      final quick = LibraryMessageFormatter.studentQuickFeeReminder(
        libraryName: 'Apex Library',
        studentName: 'Riya',
        statusText: 'Pending',
        pendingFee: 500,
        dueDate: '10/12/2026',
      );
      expect(quick, contains('- Apex Library'));
      expect(quick, contains('Powered by Suneha Library'));

      final alert = LibraryMessageFormatter.alertFeeReminder(
        libraryName: 'Apex Library',
        studentName: 'Riya',
        status: 'Overdue',
        pendingAmount: 500,
        dueDate: '10/12/2026',
      );
      expect(alert, contains('This is a fee reminder from Apex Library.'));
      expect(alert, contains('- Apex Library'));
      expect(alert, contains('Powered by Suneha Library'));

      final ledger = LibraryMessageFormatter.studentLedger(
        libraryName: 'Apex Library',
        studentName: 'Riya',
        fatherName: 'Rajesh',
        seatId: 'A-01',
        roomName: 'Hall A',
        phoneNumber: '9876543210',
        studentType: 'Seat Booked',
        paymentLines: const ['1. 01/11/2026 | ₹500 | UPI | Fee Payment'],
        currentCycleFee: 500,
        nextCycleFee: 500,
        totalPaid: 500,
        historyTotal: 500,
        pendingFee: 0,
        status: 'Paid',
        joinDate: '01/11/2026',
        dueDate: '01/12/2026',
        validityDays: 30,
        totalPayments: 1,
      );
      expect(ledger, contains('- Apex Library'));
      expect(ledger, contains('Powered by Suneha Library'));
      expect(ledger, isNot(contains('- Suneha Library')));

      final receipt = LibraryMessageFormatter.feeReceiptWhatsApp(
        libraryName: 'Apex Library',
        receiptNo: 'RCPT-1',
        studentName: 'Riya',
        fatherName: 'Rajesh',
        phone: '9876543210',
        seatId: 'A-01',
        studentType: 'Seat Booked',
        amount: 500,
        feeAmount: 500,
        paymentDate: '01/11/2026',
        beforeDueDate: '-',
        nextDueDate: '01/12/2026',
        validityDays: '30',
      );
      expect(receipt, contains('*APEX LIBRARY*'));
      expect(receipt, contains('Powered by Suneha Library'));
      expect(receipt, isNot(contains('*SUNEHA LIB*')));
    });

    test('falls back to Library when owner library name is blank', () {
      final msg = LibraryMessageFormatter.studentFeeReminder(
        libraryName: '   ',
        studentName: 'Aman',
        pendingAmount: 500,
        totalPaid: 0,
        dueDate: '30/11/2026',
        isDue: true,
      );

      expect(msg, contains('- Library'));
      expect(msg, contains('Powered by Suneha Library'));
    });
  });

  group('PDF branding and footer', () {
    test('FeeReceiptPdf includes owner library name and powered-by footer',
        () async {
      final receipt = ReceiptData.fromMap(const {
        'id': 'PAY-1',
        'receiptSnapshot': {
          'libraryName': 'Apex Reading Room',
          'receiptNumber': 'RCPT-1',
          'studentName': 'Aman',
          'studentCode': 'STD-1',
          'fatherName': 'Ramesh',
          'phoneNumber': '9000000000',
          'seatId': 'S-01',
          'studentType': 'Seat Booked',
          'cycleFee': 800,
          'amountApplied': 800,
          'pendingBefore': 800,
          'pendingAfter': 0,
          'paymentDate': '2026-11-30T10:00:00.000Z',
          'nextDueDate': '30/12/2026',
          'paymentMethod': 'Cash',
          'collectedBy': 'Admin',
          'paymentStatus': 'paid',
        },
      });

      final bytes = await FeeReceiptPdf.buildPdf(receipt);
      final text = _extractPdfStreamText(bytes);
      expect(text, contains('APEX READING ROOM'));
      expect(text, contains(LibraryBrandingService.poweredByFooter));
    });

    test('Reports PDF uses owner library name and powered-by footer',
        () async {
      const metric = ReportMetric(
        title: 'Total Collection',
        value: 12000,
        isMoney: false,
        trendPercent: 10,
        trendLabel: 'vs last month',
      );
      final snapshot = ReportsSnapshot(
        range: ReportDateRange(
          start: DateTime(2026, 11, 1),
          end: DateTime(2026, 11, 30),
          period: ReportPeriod.month,
        ),
        totalCollection: metric,
        pendingFee: metric,
        todayCollection: metric,
        netProfit: metric,
        activeStudents: metric,
        expenses: metric,
        feeTrend: const [],
        incomeExpense: const [],
        studentGrowth: const [],
        insights: const [],
        loadedAt: DateTime(2026, 11, 30),
      );

      final bytes = await ReportsScreen.buildReportPdf(
        snapshot: snapshot,
        libraryName: 'Sharma Study Hall',
      );
      final text = _extractPdfStreamText(bytes);

      expect(text, contains('Sharma Study Hall Reports'));
      expect(text, contains(LibraryBrandingService.poweredByFooter));
      expect(text, isNot(contains('Suneha Library Reports')));
    });

    test('Expense report PDF uses owner library name and powered-by footer',
        () async {
      final bytes = await ExpensesHistoryScreen.buildExpenseReportPdf(
        libraryName: 'Sharma Study Hall',
        filterLabel: 'Monthly',
        fromDateText: '01/11/2026',
        toDateText: '30/11/2026',
        totalRecords: 1,
        totalAmount: 1500,
        tableRows: const [
          ['1', 'Electricity Bill', 'Rs 1500', '15/11/2026', '10:30 AM'],
        ],
      );
      final text = _extractPdfStreamText(bytes);

      expect(text, contains('SHARMA STUDY HALL'));
      expect(text, contains(LibraryBrandingService.poweredByFooter));
      expect(text, isNot(contains('SUNEHA LIB')));
    });
  });
}
