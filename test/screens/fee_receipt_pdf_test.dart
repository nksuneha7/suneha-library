import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:my123/screens/fee_receipt_pdf.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('uses the historical library name from the receipt snapshot', () {
    final receipt = ReceiptData.fromMap(_feeData());
    expect(receipt.libraryName, 'Asha Reading Library');
  });

  test('very long library name still generates an A4 receipt', () async {
    final receipt = ReceiptData.fromMap(
      _feeData(),
      libraryNameOverride:
          'A Very Long Authoritative Library and Study Centre Name for Students',
    );
    final bytes = await FeeReceiptPdf.buildPdf(receipt);
    expect(bytes, isNotEmpty);
  });

  test('valid logo bytes are embedded without breaking PDF generation',
      () async {
    final receipt = ReceiptData.fromMap(_feeData());
    final withoutLogo = await FeeReceiptPdf.buildPdf(receipt);
    final withLogo = await FeeReceiptPdf.buildPdf(
      receipt,
      logoBytes: _onePixelPng,
    );
    expect(withLogo, isNotEmpty);
    expect(withLogo.length, greaterThan(withoutLogo.length));
  });

  test('missing logo uses fallback and still generates', () async {
    final receipt = ReceiptData.fromMap(_feeData());
    expect(receipt.libraryInitials, 'ARL');
    expect(await FeeReceiptPdf.buildPdf(receipt), isNotEmpty);
  });

  test('corrupt logo bytes fall back without failing PDF generation', () async {
    final receipt = ReceiptData.fromMap(_feeData());
    final bytes = await FeeReceiptPdf.buildPdf(
      receipt,
      logoBytes: Uint8List.fromList([1, 2, 3, 4]),
    );
    expect(bytes, isNotEmpty);
  });

  test('old receipt without snapshot name accepts current branding fallback',
      () {
    final data = _feeData()..remove('receiptSnapshot');
    expect(ReceiptData.historicalLibraryName(data), isEmpty);
    final receipt = ReceiptData.fromMap(
      data,
      libraryNameOverride: 'Current Tenant Library',
    );
    expect(receipt.libraryName, 'Current Tenant Library');
  });

  test('branding override leaves immutable financial fields unchanged', () {
    final original = ReceiptData.fromMap(_feeData());
    final branded = ReceiptData.fromMap(
      _feeData(),
      libraryNameOverride: 'Updated Branding Name',
    );
    expect(branded.receiptNo, original.receiptNo);
    expect(branded.currentFee, original.currentFee);
    expect(branded.paidAmount, original.paidAmount);
    expect(branded.remainingPending, original.remainingPending);
    expect(branded.walletUsed, original.walletUsed);
    expect(branded.advanceAdded, original.advanceAdded);
    expect(branded.pendingBefore, original.pendingBefore);
    expect(branded.walletBalanceAfter, original.walletBalanceAfter);
    expect(branded.paidDate, original.paidDate);
    expect(branded.nextDueDate, original.nextDueDate);
    expect(branded.transactionId, original.transactionId);
  });

  test('normal receipt PDF contains one page', () async {
    final bytes = await FeeReceiptPdf.buildPdf(ReceiptData.fromMap(_feeData()));
    final raw = latin1.decode(bytes, allowInvalid: true);
    final pages = RegExp(r'/Type\s*/Page(?!s)').allMatches(raw).length;
    expect(pages, 1);
  });
}

Map<String, dynamic> _feeData() => {
      'id': 'AUTHORITATIVE-PAYMENT-ID',
      'receiptSnapshot': {
        'libraryName': 'Asha Reading Library',
        'receiptNumber': 'RCPT-2026-000001',
        'studentName': 'A Student',
        'studentCode': 'STD-0001',
        'fatherName': 'A Parent',
        'phoneNumber': '9000000000',
        'seatId': 'S-01',
        'studentType': 'Regular',
        'cycleFee': 1200,
        'amountApplied': 800,
        'pendingBefore': 1200,
        'pendingAfter': 400,
        'walletUsed': 100,
        'advanceAdded': 0,
        'walletBalanceAfter': 0,
        'paymentDate': '2026-09-29T10:00:00.000Z',
        'nextDueDate': '11/09/2026',
        'paymentMethod': 'Cash + Wallet',
        'paymentId': 'AUTHORITATIVE-PAYMENT-ID',
        'collectedBy': 'Admin',
        'paymentStatus': 'partial',
      },
    };

final Uint8List _onePixelPng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
);
