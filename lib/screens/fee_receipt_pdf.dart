import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../services/friendly_error_message.dart';
import '../services/library_branding_service.dart';

class ReceiptData {
  final String libraryName;
  final String receiptNo;
  final String studentName;
  final String fatherName;
  final String phone;
  final String seatId;
  final String studentType;

  final double currentFee;
  final double paidAmount;
  final double remainingPending;
  final String studentCode;

  final double walletUsed;
  final double advanceAdded;
  final double pendingBefore;
  final double walletBalanceAfter;

  final String paidDate;
  final String nextDueDate;
  final String paymentMode;
  final String transactionId;
  final String collectedBy;
  final String paymentStatus;

  const ReceiptData({
    required this.libraryName,
    required this.receiptNo,
    required this.studentName,
    required this.fatherName,
    required this.phone,
    required this.seatId,
    required this.studentType,
    required this.currentFee,
    required this.paidAmount,
    required this.remainingPending,
    required this.paidDate,
    required this.nextDueDate,
    required this.paymentMode,
    required this.transactionId,
    required this.collectedBy,
    required this.paymentStatus,
    required this.studentCode,
    required this.walletUsed,
    required this.advanceAdded,
    required this.pendingBefore,
    required this.walletBalanceAfter,
  });

  factory ReceiptData.fromMap(
    Map<String, dynamic> feeData, {
    String? libraryNameOverride,
  }) {
    final snapshotRaw = feeData['receiptSnapshot'];

    final snapshot = snapshotRaw is Map
        ? Map<String, dynamic>.from(snapshotRaw)
        : <String, dynamic>{};

    // receiptSnapshot fallback hai,
    // top-level fee transaction values ko priority milegi.
    final data = <String, dynamic>{
      ...feeData,
      ...snapshot,
    };

    final currentFee = _amount(
      data['currentFee'] ??
          data['cycleFee'] ??
          data['monthlyFee'] ??
          data['fee'] ??
          data['totalFee'] ??
          data['feeAmount'] ??
          0,
    );

    final paidAmount = _amount(
      data['paidAmount'] ??
          data['amountApplied'] ??
          data['currentPaidAmount'] ??
          data['amountPaid'] ??
          data['receivedAmount'] ??
          data['amount'] ??
          0,
    );

    final directRemaining = data['remainingPending'] ??
        data['pendingAfter'] ??
        data['remaining'] ??
        data['balance'] ??
        data['pendingAfterPayment'];

    final calculatedRemaining =
        (currentFee - paidAmount).clamp(0, double.infinity).toDouble();

    final remainingPending = directRemaining != null
        ? _amount(directRemaining).clamp(0, double.infinity).toDouble()
        : calculatedRemaining;

    final paymentStatus = _text(
      data['paymentStatus'],
      fallback: remainingPending <= 0
          ? 'Fee Cleared'
          : paidAmount > 0
              ? 'Partially Paid'
              : 'Pending',
    );

    return ReceiptData(
      libraryName: _text(
        libraryNameOverride,
        fallback: _libraryName(data),
      ),
      receiptNo: _shortReceiptNo(data),
      studentName: _text(
        data['studentName'] ?? data['name'],
      ),
      fatherName: _text(
        data['fatherName'] ?? data['guardianName'],
      ),
      phone: _text(
        data['phoneNumber'] ?? data['mobile'] ?? data['phone'],
      ),
      seatId: _text(
        data['seatId'] ?? data['seatLabel'] ?? data['seatNo'],
      ),
      studentType: _text(
        data['studentType'] ?? data['type'],
      ),
      currentFee: currentFee,
      paidAmount: paidAmount,
      remainingPending: remainingPending,
      paidDate: _formatDate(
        data['paymentDate'] ?? data['paidDate'] ?? data['date'],
      ),
      nextDueDate: _formatDate(
        data['nextDueDate'] ?? data['dueDate'],
      ),
      paymentMode: _text(
        data['paymentMode'] ?? data['mode'],
        fallback: 'Cash',
      ),
      transactionId: _text(
        data['transactionId'] ??
            data['txnId'] ??
            data['transaction_id'] ??
            data['paymentId'],
        fallback: '-',
      ),
      studentCode: _text(
        data['studentCode'],
        fallback: '-',
      ),
      walletUsed: _amount(
        data['walletUsed'] ?? 0,
      ),
      advanceAdded: _amount(
        data['advanceAdded'] ?? 0,
      ),
      pendingBefore: _amount(
        data['pendingBefore'] ?? 0,
      ),
      walletBalanceAfter: _amount(
        data['walletBalanceAfter'] ?? 0,
      ),
      collectedBy: _text(
        data['collectedBy'] ?? data['createdBy'],
        fallback: 'Admin',
      ),
      paymentStatus: paymentStatus,
    );
  }

  String get studentInitial {
    final clean = studentName.trim();

    if (clean.isEmpty || clean == '-') {
      return 'S';
    }

    return clean[0].toUpperCase();
  }

  String get libraryInitials {
    final clean = libraryName.trim();

    if (clean.isEmpty || clean == '-') {
      return 'LIB';
    }

    final words = clean
        .split(RegExp(r'\s+'))
        .where((word) => word.trim().isNotEmpty)
        .toList();

    if (words.isEmpty) {
      return 'LIB';
    }

    if (words.length == 1) {
      final only = words.first.toUpperCase();

      return only.length <= 4 ? only : only.substring(0, 4);
    }

    return words.take(3).map((word) => word[0].toUpperCase()).join();
  }

  String get dueNote {
    if (remainingPending > 0) {
      return 'Rs. ${_money(remainingPending)} pending remaining.';
    }

    return 'Fee fully paid.';
  }

  String get safeFileName {
    final safeLibrary = libraryName.replaceAll(
      RegExp(r'[^A-Za-z0-9_-]'),
      '_',
    );

    final safeReceipt = receiptNo.replaceAll(
      RegExp(r'[^A-Za-z0-9_-]'),
      '_',
    );

    return '${safeLibrary}_$safeReceipt';
  }

  static String historicalLibraryName(Map<String, dynamic> feeData) {
    final snapshot = feeData['receiptSnapshot'];
    if (snapshot is! Map) return '';
    final value = snapshot['libraryName']?.toString().trim() ?? '';
    return value == '-' ? '' : value;
  }

  static String _libraryName(Map<String, dynamic> feeData) {
    final possibleValues = [
      feeData['libraryName'],
      feeData['library_name'],
      feeData['nameOfLibrary'],
      feeData['libraryTitle'],
      feeData['businessName'],
      feeData['appLibraryName'],
      feeData['library'],
      feeData['name'],
    ];

    for (final value in possibleValues) {
      if (value != null) {
        final text = value.toString().trim();

        if (text.isNotEmpty && text != '-') {
          return text;
        }
      }
    }

    // Agar library information nested map me hai
    final libraryData = feeData['libraryInfo'];

    if (libraryData is Map) {
      final nested = Map<String, dynamic>.from(libraryData);

      final nestedValues = [
        nested['libraryName'],
        nested['name'],
        nested['title'],
        nested['businessName'],
      ];

      for (final value in nestedValues) {
        if (value != null) {
          final text = value.toString().trim();

          if (text.isNotEmpty && text != '-') {
            return text;
          }
        }
      }
    }

    return 'Library';
  }

  static String _text(
    dynamic value, {
    String fallback = '-',
  }) {
    final text = (value ?? '').toString().trim();

    return text.isEmpty ? fallback : text;
  }

  static double _amount(dynamic value) {
    if (value == null) {
      return 0;
    }

    if (value is num) {
      return value.toDouble();
    }

    return double.tryParse(
          value.toString().replaceAll(',', '').trim(),
        ) ??
        0;
  }

  static String _formatDate(dynamic value) {
    final raw = value?.toString().trim() ?? '';

    if (raw.isEmpty) {
      return '-';
    }

    try {
      final date = DateTime.parse(raw);

      return '${date.day.toString().padLeft(2, '0')}/'
          '${date.month.toString().padLeft(2, '0')}/'
          '${date.year}';
    } catch (_) {
      return raw;
    }
  }

  static String _shortReceiptNo(
    Map<String, dynamic> feeData,
  ) {
    final raw = _text(
      feeData['receiptNumber'] ??
          feeData['receiptNo'] ??
          feeData['receiptId'] ??
          feeData['id'],
      fallback: '',
    );

    if (raw.isEmpty) {
      return 'RCPT-UNAVAILABLE';
    }

    return raw.toUpperCase();
  }
}

class FeeReceiptPdf {
  const FeeReceiptPdf._();

  static Future<Uint8List> buildPdf(
    ReceiptData r, {
    Uint8List? logoBytes,
  }) async {
    final usableLogoBytes = await _validatedLogoBytes(logoBytes);
    final doc = pw.Document();

    pw.Widget kv(
      String label,
      String value, {
      bool bold = false,
      PdfColor? valueColor,
    }) {
      return pw.Padding(
        padding: const pw.EdgeInsets.symmetric(vertical: 5),
        child: pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Expanded(
              flex: 4,
              child: pw.Text(
                label,
                style: const pw.TextStyle(
                  color: PdfColor.fromInt(0xff475569),
                  fontSize: 10,
                ),
              ),
            ),
            pw.Text(
              ':  ',
              style: const pw.TextStyle(
                fontSize: 10,
              ),
            ),
            pw.Expanded(
              flex: 5,
              child: pw.Text(
                value.trim().isEmpty ? '-' : value,
                style: pw.TextStyle(
                  color: valueColor ?? const PdfColor.fromInt(0xff0f172a),
                  fontSize: 10.5,
                  fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
                ),
              ),
            ),
          ],
        ),
      );
    }

    pw.Widget section(
      String title,
      PdfColor color,
      List<pw.Widget> children,
    ) {
      return pw.Container(
        width: double.infinity,
        margin: const pw.EdgeInsets.only(top: 12),
        padding: const pw.EdgeInsets.all(12),
        decoration: pw.BoxDecoration(
          color: PdfColors.white,
          borderRadius: pw.BorderRadius.circular(12),
          border: pw.Border.all(
            color: const PdfColor.fromInt(0xffe2e8f0),
          ),
        ),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text(
              title,
              style: pw.TextStyle(
                color: color,
                fontSize: 14,
                fontWeight: pw.FontWeight.bold,
              ),
            ),
            pw.SizedBox(height: 7),
            pw.Container(
              height: 1,
              color: const PdfColor.fromInt(0xffe2e8f0),
            ),
            pw.SizedBox(height: 7),
            ...children,
          ],
        ),
      );
    }

    pw.Widget topMini(
      String title,
      String value,
      PdfColor color,
    ) {
      return pw.Expanded(
        child: pw.Container(
          padding: const pw.EdgeInsets.all(10),
          decoration: pw.BoxDecoration(
            color: PdfColors.white,
            borderRadius: pw.BorderRadius.circular(10),
            border: pw.Border.all(
              color: color,
              width: .6,
            ),
          ),
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text(
                title,
                style: const pw.TextStyle(
                  fontSize: 9,
                  color: PdfColor.fromInt(0xff475569),
                ),
              ),
              pw.SizedBox(height: 4),
              pw.Text(
                value,
                maxLines: 2,
                style: pw.TextStyle(
                  fontSize: 12,
                  color: color,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
            ],
          ),
        ),
      );
    }

    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(22),
        build: (context) {
          return pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.stretch,
            children: [
              pw.Container(
                padding: const pw.EdgeInsets.all(18),
                decoration: pw.BoxDecoration(
                  color: const PdfColor.fromInt(0xfff8fafc),
                  borderRadius: pw.BorderRadius.circular(18),
                  border: pw.Border.all(
                    color: const PdfColor.fromInt(0xffcbd5e1),
                  ),
                ),
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                // HEADER
                pw.Row(
                  children: [
                    pw.Container(
                      width: 60,
                      height: 60,
                      decoration: pw.BoxDecoration(
                        shape: pw.BoxShape.circle,
                        color: const PdfColor.fromInt(0xff6d28d9),
                        border: pw.Border.all(
                          color: const PdfColor.fromInt(0xffa78bfa),
                          width: 2,
                        ),
                      ),
                      child: usableLogoBytes != null
                          ? pw.ClipOval(
                              child: pw.Image(
                                pw.MemoryImage(usableLogoBytes),
                                width: 56,
                                height: 56,
                                fit: pw.BoxFit.cover,
                              ),
                            )
                          : pw.Center(
                              child: pw.Text(
                                r.libraryInitials,
                                textAlign: pw.TextAlign.center,
                                maxLines: 2,
                                style: pw.TextStyle(
                                  color: PdfColors.white,
                                  fontSize: 13,
                                  fontWeight: pw.FontWeight.bold,
                                ),
                              ),
                            ),
                    ),
                    pw.SizedBox(width: 16),
                    pw.Expanded(
                      child: pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.start,
                        children: [
                          pw.Text(
                            r.libraryName.toUpperCase(),
                            maxLines: 2,
                            style: pw.TextStyle(
                              fontSize: 22,
                              fontWeight: pw.FontWeight.bold,
                              color: const PdfColor.fromInt(
                                0xff0f172a,
                              ),
                            ),
                          ),
                          pw.Text(
                            'Fee Payment Receipt',
                            style: const pw.TextStyle(
                              fontSize: 13,
                              color: PdfColor.fromInt(
                                0xff64748b,
                              ),
                            ),
                          ),
                          pw.SizedBox(height: 7),
                          pw.Container(
                            padding: const pw.EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: pw.BoxDecoration(
                              color: r.remainingPending <= 0
                                  ? const PdfColor.fromInt(
                                      0xffdcfce7,
                                    )
                                  : r.paidAmount > 0
                                      ? const PdfColor.fromInt(
                                          0xffffedd5,
                                        )
                                      : const PdfColor.fromInt(
                                          0xfffee2e2,
                                        ),
                              borderRadius: pw.BorderRadius.circular(14),
                            ),
                            child: pw.Text(
                              r.paymentStatus,
                              style: pw.TextStyle(
                                color: r.remainingPending <= 0
                                    ? const PdfColor.fromInt(
                                        0xff16a34a,
                                      )
                                    : r.paidAmount > 0
                                        ? const PdfColor.fromInt(
                                            0xffea580c,
                                          )
                                        : const PdfColor.fromInt(
                                            0xffdc2626,
                                          ),
                                fontWeight: pw.FontWeight.bold,
                                fontSize: 10,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),

                pw.SizedBox(height: 16),

                // SUMMARY
                pw.Row(
                  children: [
                    topMini(
                      'Current Fee',
                      'Rs. ${_money(r.currentFee)}',
                      const PdfColor.fromInt(0xff2563eb),
                    ),
                    pw.SizedBox(width: 9),
                    topMini(
                      'Paid Amount',
                      'Rs. ${_money(r.paidAmount)}',
                      const PdfColor.fromInt(0xff16a34a),
                    ),
                    pw.SizedBox(width: 9),
                    topMini(
                      'Remaining',
                      'Rs. ${_money(r.remainingPending)}',
                      r.remainingPending <= 0
                          ? const PdfColor.fromInt(
                              0xff16a34a,
                            )
                          : const PdfColor.fromInt(
                              0xffdc2626,
                            ),
                    ),
                    pw.SizedBox(width: 9),
                    topMini(
                      'Status',
                      r.paymentStatus,
                      const PdfColor.fromInt(0xff7c3aed),
                    ),
                  ],
                ),

                // STUDENT DETAILS
                section(
                  'Student Details',
                  const PdfColor.fromInt(0xff7c3aed),
                  [
                    pw.Row(
                      children: [
                        pw.Expanded(
                          child: pw.Column(
                            children: [
                              kv(
                                'Receipt No',
                                r.receiptNo,
                                bold: true,
                              ),
                              kv(
                                'Student Name',
                                r.studentName,
                                bold: true,
                              ),
                              kv(
                                'Student Code',
                                r.studentCode,
                                bold: true,
                              ),
                              kv(
                                'Father Name',
                                r.fatherName,
                                bold: true,
                              ),
                            ],
                          ),
                        ),
                        pw.SizedBox(width: 18),
                        pw.Expanded(
                          child: pw.Column(
                            children: [
                              kv(
                                'Mobile',
                                r.phone,
                                bold: true,
                              ),
                              kv(
                                'Seat ID',
                                r.seatId,
                                bold: true,
                              ),
                              kv(
                                'Student Type',
                                r.studentType,
                                bold: true,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),

                // PAYMENT DETAILS
                section(
                  'Current Payment Details',
                  const PdfColor.fromInt(0xff16a34a),
                  [
                    pw.Row(
                      children: [
                        pw.Expanded(
                          child: pw.Column(
                            children: [
                              kv(
                                'Current Fee',
                                'Rs. ${_money(r.currentFee)}',
                                bold: true,
                                valueColor: const PdfColor.fromInt(
                                  0xff2563eb,
                                ),
                              ),
                              kv(
                                'Paid Amount',
                                'Rs. ${_money(r.paidAmount)}',
                                bold: true,
                                valueColor: const PdfColor.fromInt(
                                  0xff16a34a,
                                ),
                              ),
                              kv(
                                'Wallet Used',
                                'Rs. ${_money(r.walletUsed)}',
                              ),
                              kv(
                                'Advance Added',
                                'Rs. ${_money(r.advanceAdded)}',
                              ),
                              kv(
                                'Remaining Pending',
                                'Rs. ${_money(r.remainingPending)}',
                                bold: true,
                                valueColor: r.remainingPending <= 0
                                    ? const PdfColor.fromInt(
                                        0xff16a34a,
                                      )
                                    : const PdfColor.fromInt(
                                        0xffdc2626,
                                      ),
                              ),
                            ],
                          ),
                        ),
                        pw.SizedBox(width: 18),
                        pw.Expanded(
                          child: pw.Column(
                            children: [
                              kv(
                                'Payment Status',
                                r.paymentStatus,
                                bold: true,
                              ),
                              kv(
                                'Payment Mode',
                                r.paymentMode,
                                bold: true,
                              ),
                              kv(
                                'Transaction ID',
                                r.transactionId,
                              ),
                              kv(
                                'Payment Date',
                                r.paidDate,
                                bold: true,
                              ),
                              kv(
                                'Collected By',
                                r.collectedBy,
                              ),
                              kv(
                                'Pending Before',
                                'Rs. ${_money(r.pendingBefore)}',
                              ),
                              kv(
                                'Wallet Balance After',
                                'Rs. ${_money(r.walletBalanceAfter)}',
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),

                // DUE SUMMARY
                section(
                  'Due Summary',
                  const PdfColor.fromInt(0xffea580c),
                  [
                    pw.Row(
                      children: [
                        pw.Expanded(
                          child: kv(
                            'Next Due Date',
                            r.nextDueDate,
                            bold: true,
                          ),
                        ),
                        pw.SizedBox(width: 18),
                        pw.Expanded(
                          child: kv(
                            'Note',
                            r.dueNote,
                            bold: true,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),

                pw.SizedBox(height: 12),

                // VERIFY SECTION
                pw.Container(
                  padding: const pw.EdgeInsets.all(10),
                  decoration: pw.BoxDecoration(
                    color: const PdfColor.fromInt(
                      0xfff0fdf4,
                    ),
                    borderRadius: pw.BorderRadius.circular(12),
                    border: pw.Border.all(
                      color: const PdfColor.fromInt(
                        0xffbbf7d0,
                      ),
                    ),
                  ),
                  child: pw.Row(
                    children: [
                      pw.Container(
                        width: 70,
                        height: 70,
                        decoration: pw.BoxDecoration(
                          color: PdfColors.white,
                          border: pw.Border.all(
                            color: const PdfColor.fromInt(
                              0xff0f172a,
                            ),
                            width: 1,
                          ),
                        ),
                        child: pw.Center(
                          child: pw.Text(
                            'QR',
                            style: pw.TextStyle(
                              color: const PdfColor.fromInt(
                                0xff0f172a,
                              ),
                              fontSize: 24,
                              fontWeight: pw.FontWeight.bold,
                            ),
                          ),
                        ),
                      ),
                      pw.SizedBox(width: 16),
                      pw.Expanded(
                        child: pw.Column(
                          crossAxisAlignment: pw.CrossAxisAlignment.start,
                          children: [
                            pw.Text(
                              'Scan to verify receipt',
                              style: pw.TextStyle(
                                fontSize: 14,
                                fontWeight: pw.FontWeight.bold,
                                color: const PdfColor.fromInt(
                                  0xff0f172a,
                                ),
                              ),
                            ),
                            pw.SizedBox(height: 5),
                            pw.Text(
                              'Generated by ${r.libraryName}',
                              style: const pw.TextStyle(
                                fontSize: 10,
                                color: PdfColor.fromInt(
                                  0xff64748b,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      pw.Container(
                        width: 32,
                        height: 32,
                        decoration: const pw.BoxDecoration(
                          shape: pw.BoxShape.circle,
                          color: PdfColor.fromInt(
                            0xff22c55e,
                          ),
                        ),
                        child: pw.Center(
                          child: pw.Text(
                            'OK',
                            style: pw.TextStyle(
                              color: PdfColors.white,
                              fontSize: 10,
                              fontWeight: pw.FontWeight.bold,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          pw.SizedBox(height: 6),
          pw.Center(
            child: pw.Text(
              LibraryBrandingService.poweredByFooter,
              style: const pw.TextStyle(
                fontSize: 8.5,
                color: PdfColor.fromInt(0xff94a3b8),
              ),
            ),
          ),
        ],
      );
        },
      ),
    );

    return doc.save();
  }

  static Future<File> savePdfFile(
    ReceiptData r, {
    Uint8List? logoBytes,
  }) async {
    final bytes = await buildPdf(r, logoBytes: logoBytes);

    final dir = await getApplicationDocumentsDirectory();

    final file = File(
      '${dir.path}/${r.safeFileName}.pdf',
    );

    await file.writeAsBytes(
      bytes,
      flush: true,
    );

    return file;
  }

  static Future<void> sharePdf(
    BuildContext context,
    ReceiptData r, {
    Uint8List? logoBytes,
  }) async {
    try {
      if (!context.mounted) return;

      final bytes = await buildPdf(r, logoBytes: logoBytes);

      if (!context.mounted) return;

      await Printing.sharePdf(
        bytes: bytes,
        filename: '${r.safeFileName}.pdf',
      );
    } catch (e) {
      if (!context.mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            friendlyErrorMessage(
              e,
              fallback: 'PDF share failed.',
            ),
          ),
        ),
      );
    }
  }

  static Future<void> downloadPdf(
    BuildContext context,
    ReceiptData r, {
    Uint8List? logoBytes,
  }) async {
    try {
      if (!context.mounted) return;

      final file = await savePdfFile(r, logoBytes: logoBytes);

      if (!context.mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'PDF saved: ${file.path}',
          ),
        ),
      );
    } catch (e) {
      if (!context.mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            friendlyErrorMessage(
              e,
              fallback: 'PDF save failed.',
            ),
          ),
        ),
      );
    }
  }

  static Future<void> printPdf(
    BuildContext context,
    ReceiptData r, {
    Uint8List? logoBytes,
  }) async {
    try {
      if (!context.mounted) return;

      final bytes = await buildPdf(r, logoBytes: logoBytes);

      if (!context.mounted) return;

      await Printing.layoutPdf(
        onLayout: (_) async => bytes,
      );
    } catch (e) {
      if (!context.mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            friendlyErrorMessage(
              e,
              fallback: 'Print failed.',
            ),
          ),
        ),
      );
    }
  }

  static Future<Uint8List?> _validatedLogoBytes(Uint8List? bytes) async {
    if (bytes == null || bytes.isEmpty || bytes.length > 1024 * 1024) {
      return null;
    }
    try {
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      frame.image.dispose();
      codec.dispose();
      return bytes;
    } catch (error) {
      debugPrint('Library logo could not be decoded for PDF: $error');
      return null;
    }
  }
}

String _money(double value) {
  if (value % 1 == 0) {
    return value.toStringAsFixed(0);
  }

  return value.toStringAsFixed(2);
}
