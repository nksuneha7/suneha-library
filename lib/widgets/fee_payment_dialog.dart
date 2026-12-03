import 'dart:async';

import 'package:flutter/material.dart';

import '../models/student_model.dart';
import '../services/fee_payment_calculation.dart';
import '../services/fee_payment_submission_coordinator.dart';
import '../services/library_branding_service.dart';
import '../services/notification_service.dart';
import '../screens/fee_receipt_pdf.dart';

class FeePaymentRequest {
  final double cashAmount;
  final double walletAmountToUse;
  final bool allowAdvance;

  const FeePaymentRequest({
    required this.cashAmount,
    required this.walletAmountToUse,
    required this.allowAdvance,
  });
}

Future<FeePaymentRequest?> showFeePaymentDialog(
  BuildContext context, {
  required StudentModel student,
  bool showReceiptAfterPayment = true,
  Future<Map<String, dynamic>> Function(FeePaymentRequest request)?
      onPaymentConfirmed,
}) {
  return showDialog<FeePaymentRequest>(
    context: context,
    barrierDismissible: false,
    builder: (_) => FeePaymentDialog(
      student: student,
      showReceiptAfterPayment: showReceiptAfterPayment,
      onPaymentConfirmed: onPaymentConfirmed,
    ),
  );
}

class FeePaymentDialog extends StatefulWidget {
  final StudentModel student;
  final bool showReceiptAfterPayment;
  final Future<Map<String, dynamic>> Function(FeePaymentRequest request)?
      onPaymentConfirmed;

  const FeePaymentDialog({
    super.key,
    required this.student,
    this.showReceiptAfterPayment = true,
    this.onPaymentConfirmed,
  });

  @override
  State<FeePaymentDialog> createState() => _FeePaymentDialogState();
}

class _FeePaymentDialogState extends State<FeePaymentDialog> {
  late final TextEditingController _cashController;
  bool _useWallet = false;
  bool _submitting = false;
  String? _errorText;
  Map<String, dynamic>? _receiptData;
  Future<ReceiptBrandingData>? _brandingFuture;

  StudentModel get student => widget.student;
  double get pending => student.pendingFee;
  double get wallet => student.advanceBalance;
  double get automaticallyApplied => student.automaticallyAppliedWallet;
  bool get canChooseWallet =>
      pending > 0 && wallet > 0 && automaticallyApplied <= 0;
  double get requestedWallet =>
      _useWallet && canChooseWallet ? wallet.clamp(0, pending) : 0;
  double get cash => double.tryParse(_cashController.text.trim()) ?? 0;

  FeePaymentCalculation get preview => calculateFeePayment(
        pendingFee: pending,
        advanceBalance: wallet,
        cashAmount: cash,
        requestedWalletAmount: requestedWallet,
        allowAdvance: true,
      );

  @override
  void initState() {
    super.initState();
    final initial = pending > 0 ? pending : student.feeAmount;
    _cashController = TextEditingController(text: initial.toStringAsFixed(0));
  }

  @override
  void dispose() {
    _cashController.dispose();
    super.dispose();
  }

  void _toggleWallet(bool selected) {
    setState(() {
      _useWallet = selected;
      final amount =
          selected ? (pending - requestedWallet).clamp(0, pending) : pending;
      _cashController.text = amount.toStringAsFixed(0);
      _errorText = null;
    });
  }

  Future<void> _confirm() async {
    final calculation = preview;
    if (calculation.cashReceived <= 0 && calculation.walletUsed <= 0) {
      setState(() => _errorText = pending > 0
          ? 'Enter a cash amount or select wallet balance.'
          : 'Enter an advance amount greater than zero.');
      return;
    }
    if (_submitting) return;
    setState(() {
      _submitting = true;
      _errorText = null;
    });
    final request = FeePaymentRequest(
      cashAmount: calculation.cashReceived,
      walletAmountToUse: calculation.walletUsed,
      allowAdvance: pending <= 0 || calculation.addedToWallet > 0,
    );
    final submit = widget.onPaymentConfirmed;
    if (submit == null) {
      Navigator.of(context).pop(request);
      return;
    }
    try {
      final receiptData = await submit(request);
      final totalPaid = calculation.cashReceived + calculation.walletUsed;
      unawaited(NotificationService.instance.showFeeReceived(
        amount: totalPaid.toStringAsFixed(0),
        studentName: widget.student.studentName.isNotEmpty
            ? widget.student.studentName
            : 'Student',
      ));
      if (!mounted) return;
      if (!widget.showReceiptAfterPayment) {
        Navigator.of(context).pop(request);
        return;
      }
      setState(() {
        _receiptData = receiptData;
        _submitting = false;
      });
    } catch (error) {
      if (!mounted) return;
      final message = feePaymentSubmissionErrorMessage(
        error,
        fallback: 'Payment update failed.',
      );
      setState(() {
        _submitting = false;
        _errorText = message;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(message), backgroundColor: Colors.red),
      );
    }
  }

  Future<void> _runReceiptAction(
    Future<void> Function(ReceiptData receipt, ReceiptBrandingData branding)
        action,
  ) async {
    final feeData = _receiptData;
    if (feeData == null) return;
    try {
      _brandingFuture ??= LibraryBrandingService().loadReceiptBranding(
        historicalLibraryName: (feeData['libraryName'] ?? '').toString(),
        fallbackLibraryName: (feeData['libraryName'] ?? '').toString(),
      );
      final branding = await _brandingFuture!;
      if (!mounted) return;
      await action(
        ReceiptData.fromMap(
          feeData,
          libraryNameOverride: branding.libraryName,
        ),
        branding,
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Receipt action failed: $error')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final receiptData = _receiptData;
    if (receiptData != null) {
      final receipt = ReceiptData.fromMap(receiptData);

      final room =
      (receiptData['roomName'] ??
          receiptData['room'] ??
          receiptData['roomId'] ??
          '-')
          .toString();

      final totalFee =
          ((receiptData['feeAmount'] as num?)?.toDouble()) ??
              student.feeAmount;
      final paidThisCycle = (totalFee - receipt.remainingPending)
          .clamp(0, totalFee)
          .toDouble();

      final screenSize = MediaQuery.sizeOf(context);

      final bool verySmallPhone = screenSize.width < 360;
      final bool shortPhone = screenSize.height < 700;

      final double horizontalInset =
      verySmallPhone ? 8 : 16;

      final double dialogWidth =
      screenSize.width < 600
          ? screenSize.width - (horizontalInset * 2)
          : 520;

      final double dialogMaxHeight =
          screenSize.height * 0.92;

      Widget paymentRow({
        required IconData icon,
        required Color iconColor,
        required String label,
        required String value,
        Color? valueColor,
        bool highlight = false,
      }) {
        return Container(
          padding: EdgeInsets.symmetric(
            horizontal: verySmallPhone ? 8 : 10,
            vertical: shortPhone ? 8 : 10,
          ),
          decoration: BoxDecoration(
            color: highlight
                ? const Color(0xffecfdf5)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: iconColor.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Icon(
                  icon,
                  color: iconColor,
                  size: 19,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    color: const Color(0xff64748b),
                    fontSize: verySmallPhone ? 11 : 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  value.trim().isEmpty ? '-' : value,
                  textAlign: TextAlign.end,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: valueColor ??
                        (highlight
                            ? const Color(0xff15803d)
                            : const Color(0xff111827)),
                    fontSize: verySmallPhone ? 12 : 13,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ],
          ),
        );
      }

      Widget receiptActionButton({
        required double width,
        required Key key,
        required IconData icon,
        required String title,
        required String subtitle,
        required Color color,
        required VoidCallback onPressed,
      }) {
        return SizedBox(
          width: width,
          height: verySmallPhone ? 68 : 74,
          child: OutlinedButton(
            key: key,
            onPressed: onPressed,
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(
                horizontal: 6,
                vertical: 7,
              ),
              backgroundColor: color.withValues(alpha: 0.08),
              foregroundColor: color,
              side: BorderSide(
                color: color.withValues(alpha: 0.18),
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(15),
              ),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  icon,
                  size: verySmallPhone ? 21 : 24,
                ),
                const SizedBox(height: 3),
                Text(
                  title,
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: verySmallPhone ? 10 : 11,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: color.withValues(alpha: 0.72),
                    fontSize: verySmallPhone ? 8 : 9,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        );
      }

      return Dialog(
        backgroundColor: Colors.white,
        insetPadding: EdgeInsets.symmetric(
          horizontal: horizontalInset,
          vertical: 12,
        ),
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(26),
        ),
        child: SizedBox(
          width: dialogWidth,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: dialogMaxHeight,
            ),
            child: Column(
              children: [
                // =========================
                // FIXED SUCCESS HEADER
                // =========================
                Container(
                  width: double.infinity,
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        Color(0xff00a86b),
                        Color(0xff00d97e),
                      ],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                  ),
                  child: Stack(
                    children: [
                      Positioned(
                        right: -45,
                        bottom: -65,
                        child: Container(
                          width: 180,
                          height: 120,
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(
                              alpha: 0.12,
                            ),
                            shape: BoxShape.circle,
                          ),
                        ),
                      ),

                      Padding(
                        padding: EdgeInsets.fromLTRB(
                          verySmallPhone ? 14 : 20,
                          shortPhone ? 12 : 16,
                          48,
                          shortPhone ? 12 : 16,
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: verySmallPhone ? 58 : 70,
                              height: verySmallPhone ? 58 : 70,
                              decoration: BoxDecoration(
                                color: const Color(0xff16a34a),
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: Colors.white70,
                                  width: 4,
                                ),
                              ),
                              child: Icon(
                                Icons.check_rounded,
                                color: Colors.white,
                                size: verySmallPhone ? 36 : 44,
                              ),
                            ),

                            const SizedBox(width: 14),

                            Expanded(
                              child: Column(
                                crossAxisAlignment:
                                CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    'Fee Paid Successfully',
                                    key: const Key(
                                      'fee-payment-success-title',
                                    ),
                                    maxLines: 2,
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize:
                                      verySmallPhone ? 17 : 20,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    'Receipt generated successfully',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize:
                                      verySmallPhone ? 10 : 12,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),

                      Positioned(
                        top: 8,
                        right: 8,
                        child: Material(
                          color: const Color(0x33000000),
                          shape: const CircleBorder(),
                          child: IconButton(
                            constraints: const BoxConstraints(
                              minWidth: 38,
                              minHeight: 38,
                            ),
                            padding: EdgeInsets.zero,
                            onPressed: () =>
                                Navigator.of(context).pop(),
                            icon: const Icon(
                              Icons.close_rounded,
                              color: Colors.white,
                              size: 22,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                // =========================
                // ONLY MIDDLE AREA SCROLLS
                // =========================
                Expanded(
                  child: SingleChildScrollView(
                    padding: EdgeInsets.all(
                      verySmallPhone ? 12 : 16,
                    ),
                    child: Column(
                      key: const Key(
                        'fee-payment-inline-receipt',
                      ),
                      crossAxisAlignment:
                      CrossAxisAlignment.stretch,
                      children: [
                        // STUDENT SUMMARY
                        Container(
                          padding: EdgeInsets.all(
                            verySmallPhone ? 12 : 14,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xfffafafa),
                            borderRadius:
                            BorderRadius.circular(18),
                            border: Border.all(
                              color: const Color(0xffe5e7eb),
                            ),
                          ),
                          child: Row(
                            children: [
                              CircleAvatar(
                                radius:
                                verySmallPhone ? 25 : 29,
                                backgroundColor:
                                const Color(0xffede9fe),
                                child: Text(
                                  receipt.studentName
                                      .trim()
                                      .isEmpty
                                      ? 'S'
                                      : receipt.studentName
                                      .trim()[0]
                                      .toUpperCase(),
                                  style: TextStyle(
                                    color:
                                    const Color(0xff6d28d9),
                                    fontSize:
                                    verySmallPhone ? 19 : 22,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                              ),

                              const SizedBox(width: 12),

                              Expanded(
                                child: Column(
                                  crossAxisAlignment:
                                  CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      receipt.studentName,
                                      maxLines: 1,
                                      overflow:
                                      TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: const Color(
                                          0xff111827,
                                        ),
                                        fontSize:
                                        verySmallPhone
                                            ? 15
                                            : 17,
                                        fontWeight:
                                        FontWeight.w900,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      receipt.studentCode,
                                      style: const TextStyle(
                                        color:
                                        Color(0xff64748b),
                                        fontSize: 12,
                                        fontWeight:
                                        FontWeight.w700,
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      'Seat: ${receipt.seatId}  •  $room',
                                      maxLines: 1,
                                      overflow:
                                      TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color:
                                        Color(0xff64748b),
                                        fontSize: 11,
                                        fontWeight:
                                        FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ),
                              ),

                              if (!verySmallPhone)
                                Container(
                                  padding:
                                  const EdgeInsets.symmetric(
                                    horizontal: 9,
                                    vertical: 6,
                                  ),
                                  decoration: BoxDecoration(
                                    color:
                                    const Color(0xffdcfce7),
                                    borderRadius:
                                    BorderRadius.circular(30),
                                  ),
                                  child: const Row(
                                    mainAxisSize:
                                    MainAxisSize.min,
                                    children: [
                                      Icon(
                                        Icons.circle,
                                        color:
                                        Color(0xff16a34a),
                                        size: 8,
                                      ),
                                      SizedBox(width: 5),
                                      Text(
                                        'Success',
                                        style: TextStyle(
                                          color:
                                          Color(0xff15803d),
                                          fontSize: 10,
                                          fontWeight:
                                          FontWeight.w800,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                            ],
                          ),
                        ),

                        const SizedBox(height: 12),

                        // =========================
                        // ONLY IMPORTANT PAYMENT DATA
                        // =========================
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius:
                            BorderRadius.circular(18),
                            border: Border.all(
                              color: const Color(0xffe5e7eb),
                            ),
                          ),
                          child: Column(
                            children: [
                              paymentRow(
                                icon:
                                Icons.receipt_long_rounded,
                                iconColor:
                                const Color(0xff2563eb),
                                label: 'Total Fee',
                                value:
                                '₹${formatIndianAmount(totalFee)}',
                              ),

                              const Divider(height: 1),

                              paymentRow(
                                icon:
                                Icons.currency_rupee_rounded,
                                iconColor:
                                const Color(0xff16a34a),
                                label: 'This Payment',
                                value:
                                '₹${formatIndianAmount(receipt.paidAmount)}',
                                highlight: true,
                              ),

                              const Divider(height: 1),

                              paymentRow(
                                icon: Icons.payments_rounded,
                                iconColor: const Color(0xff0d9488),
                                label: 'Paid This Cycle',
                                value:
                                '₹${formatIndianAmount(paidThisCycle)}',
                              ),

                              if (receipt.walletUsed > 0) ...[
                                const Divider(height: 1),
                                paymentRow(
                                  icon: Icons
                                      .account_balance_wallet_rounded,
                                  iconColor:
                                  const Color(0xff7c3aed),
                                  label: 'Wallet Used',
                                  value:
                                  '₹${formatIndianAmount(receipt.walletUsed)}',
                                ),
                              ],

                              const Divider(height: 1),

                              paymentRow(
                                icon:
                                Icons.schedule_rounded,
                                iconColor:
                                const Color(0xffe11d48),
                                label: 'Pending Fee',
                                value:
                                '₹${formatIndianAmount(receipt.remainingPending)}',
                                valueColor:
                                const Color(0xffe11d48),
                              ),

                              const Divider(height: 1),

                              paymentRow(
                                icon: Icons
                                    .calendar_month_rounded,
                                iconColor:
                                const Color(0xff2563eb),
                                label: 'Payment Date',
                                value: receipt.paidDate,
                              ),

                              if (receipt.nextDueDate
                                  .trim()
                                  .isNotEmpty) ...[
                                const Divider(height: 1),
                                paymentRow(
                                  icon:
                                  Icons.event_rounded,
                                  iconColor:
                                  const Color(0xfff97316),
                                  label: 'Next Due Date',
                                  value: receipt.nextDueDate,
                                ),
                              ],

                              const Divider(height: 1),

                              paymentRow(
                                icon: Icons
                                    .description_outlined,
                                iconColor:
                                const Color(0xff64748b),
                                label: 'Transaction ID',
                                value: receipt.transactionId,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

                // =========================
                // FIXED BOTTOM ACTION AREA
                // =========================
                Container(
                  width: double.infinity,
                  padding: EdgeInsets.fromLTRB(
                    verySmallPhone ? 12 : 16,
                    10,
                    verySmallPhone ? 12 : 16,
                    14,
                  ),
                  decoration: const BoxDecoration(
                    color: Colors.white,
                    border: Border(
                      top: BorderSide(
                        color: Color(0xffe5e7eb),
                      ),
                    ),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      LayoutBuilder(
                        builder: (
                            context,
                            constraints,
                            ) {
                          final width =
                              constraints.maxWidth;

                          final double buttonWidth;

                          if (width < 310) {
                            buttonWidth = width;
                          } else if (width < 410) {
                            buttonWidth =
                                (width - 10) / 2;
                          } else {
                            buttonWidth =
                                (width - 20) / 3;
                          }

                          return Wrap(
                            spacing: 10,
                            runSpacing: 10,
                            alignment:
                            WrapAlignment.center,
                            children: [
                              receiptActionButton(
                                width: buttonWidth,
                                key: const Key(
                                  'fee-payment-whatsapp',
                                ),
                                icon:
                                Icons.chat_rounded,
                                title: 'WhatsApp',
                                subtitle: 'Share Receipt',
                                color:
                                const Color(0xff16a34a),
                                onPressed: () {
                                  _runReceiptAction(
                                        (
                                        receipt,
                                        branding,
                                        ) =>
                                        FeeReceiptPdf
                                            .sharePdf(
                                          context,
                                          receipt,
                                          logoBytes:
                                          branding.logoBytes,
                                        ),
                                  );
                                },
                              ),

                              receiptActionButton(
                                width: buttonWidth,
                                key: const Key(
                                  'fee-payment-download',
                                ),
                                icon:
                                Icons.download_rounded,
                                title: 'Download',
                                subtitle: 'Save as PDF',
                                color:
                                const Color(0xff2563eb),
                                onPressed: () {
                                  _runReceiptAction(
                                        (
                                        receipt,
                                        branding,
                                        ) =>
                                        FeeReceiptPdf
                                            .downloadPdf(
                                          context,
                                          receipt,
                                          logoBytes:
                                          branding.logoBytes,
                                        ),
                                  );
                                },
                              ),

                              receiptActionButton(
                                width: buttonWidth,
                                key: const Key(
                                  'fee-payment-print',
                                ),
                                icon:
                                Icons.print_rounded,
                                title: 'Print',
                                subtitle: 'Take a Print',
                                color:
                                const Color(0xff7c3aed),
                                onPressed: () {
                                  _runReceiptAction(
                                        (
                                        receipt,
                                        branding,
                                        ) =>
                                        FeeReceiptPdf
                                            .printPdf(
                                          context,
                                          receipt,
                                          logoBytes:
                                          branding.logoBytes,
                                        ),
                                  );
                                },
                              ),
                            ],
                          );
                        },
                      ),

                      const SizedBox(height: 10),

                      Container(
                        height: 48,
                        decoration: BoxDecoration(
                          gradient:
                          const LinearGradient(
                            colors: [
                              Color(0xff4f46e5),
                              Color(0xff7c3aed),
                            ],
                          ),
                          borderRadius:
                          BorderRadius.circular(15),
                        ),
                        child: Material(
                          color: Colors.transparent,
                          child: InkWell(
                            key: const Key(
                              'fee-payment-success-close',
                            ),
                            borderRadius:
                            BorderRadius.circular(15),
                            onTap: () =>
                                Navigator.of(context).pop(),
                            child: const Center(
                              child: Text(
                                'Done',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 15,
                                  fontWeight:
                                  FontWeight.w900,
                                ),
                              ),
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
        ),
      );
    }

    final calculation = preview;

    final currentCycleFee =
    student.currentCycleFee > 0 ? student.currentCycleFee : student.feeAmount;

    final currentCyclePending =
    calculation.feeBalanceBefore.clamp(0, currentCycleFee).toDouble();

    final currentCyclePaid =
    (currentCycleFee - currentCyclePending)
        .clamp(0, currentCycleFee)
        .toDouble();

    return PopScope(
      canPop: !_submitting,
      child: AlertDialog(
        insetPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 24,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
        ),

        // HEADER
        titlePadding: EdgeInsets.zero,
        title: Container(
          padding: const EdgeInsets.all(18),
          decoration: const BoxDecoration(
            borderRadius: BorderRadius.vertical(
              top: Radius.circular(24),
            ),
            gradient: LinearGradient(
              colors: [
                Color(0xff10b981),
                Color(0xff06b6d4),
              ],
            ),
          ),
          child: const Row(
            children: [
              CircleAvatar(
                backgroundColor: Colors.white24,
                child: Icon(
                  Icons.currency_rupee_rounded,
                  color: Colors.white,
                ),
              ),
              SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Pay Fee',
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                    fontSize: 20,
                  ),
                ),
              ),
            ],
          ),
        ),

        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [

                // STUDENT INFO
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: const Color(0xfff8fafc),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: const Color(0xffe5e7eb),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        student.studentName,
                        key: const Key('fee-payment-student-name'),
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: Color(0xff111827),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Seat: ${student.seatId}',
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          color: Color(0xff475569),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Father: ${student.fatherName}',
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          color: Color(0xff475569),
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 14),

                // FEE / PAID / PENDING
                Row(
                  children: [
                    Expanded(
                      child: _FeePopupInfoBox(
                        label: 'Fee',
                        value: '₹${formatIndianAmount(currentCycleFee)}',
                        backgroundColor:
                        const Color(0xffeef2ff),
                        textColor:
                        const Color(0xff4f46e5),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _FeePopupInfoBox(
                        label: 'Paid',
                        value: '₹${formatIndianAmount(currentCyclePaid)}',
                        backgroundColor:
                        const Color(0xffecfdf5),
                        textColor:
                        const Color(0xff059669),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _FeePopupInfoBox(
                        label: 'Pending',
                        value: '₹${formatIndianAmount(currentCyclePending)}',
                        backgroundColor:
                        const Color(0xfffff1f2),
                        textColor:
                        const Color(0xffe11d48),
                        valueKey:
                        const Key('fee-balance-value'),
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 14),

                if (pending <= 0) ...[
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xffecfdf5),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: const Color(0xffbbf7d0),
                      ),
                    ),
                    child: const Text(
                      'No fee is currently due.',
                      key: Key('no-fee-due-message'),
                      style: TextStyle(
                        color: Color(0xff047857),
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                ],

                // AUTO WALLET INFO
                if (automaticallyApplied > 0) ...[
                  Container(
                    key: const Key('wallet-already-applied-row'),
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xffecfdf5),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: const Color(0xffbbf7d0),
                      ),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.check_circle_rounded,
                          color: Color(0xff16a34a),
                        ),
                        const SizedBox(width: 8),
                        const Expanded(
                          child: Text(
                            'Wallet balance applied',
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              color: Color(0xff166534),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '₹${formatIndianAmount(automaticallyApplied)}',
                          key: const Key('wallet-applied-value'),
                          style: const TextStyle(
                            fontWeight: FontWeight.w900,
                            color: Color(0xff166534),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                ],

                // MANUAL WALLET
                if (canChooseWallet) ...[
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xffecfdf5),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: const Color(0xffbbf7d0),
                      ),
                    ),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            const Expanded(
                              child: Text(
                                'Wallet Balance',
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xff166534),
                                ),
                              ),
                            ),
                            Text(
                              '₹${formatIndianAmount(calculation.walletBalanceBefore)}',
                              key: const Key('wallet-balance-value'),
                              style: const TextStyle(
                                fontWeight: FontWeight.w900,
                                color: Color(0xff166534),
                              ),
                            ),
                          ],
                        ),
                        CheckboxListTile(
                          key: const Key('use-wallet-checkbox'),
                          contentPadding: EdgeInsets.zero,
                          value: _useWallet,
                          activeColor: const Color(0xff16a34a),
                          controlAffinity:
                          ListTileControlAffinity.leading,
                          title: Text(
                            'Use Advance Wallet ₹${formatIndianAmount(wallet.clamp(0, pending))}',
                            style: const TextStyle(
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          subtitle: Text(
                            _useWallet
                                ? 'Cash to collect: ₹${formatIndianAmount(calculation.cashRequiredToClear)}'
                                : 'Wallet balance: ₹${formatIndianAmount(wallet)}',
                            style: const TextStyle(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          onChanged: _submitting
                              ? null
                              : (value) {
                            _toggleWallet(value ?? false);
                          },
                        ),
                        const Divider(height: 12, color: Color(0xffbbf7d0)),
                        Row(
                          children: [
                            const Expanded(
                              child: Text(
                                'Wallet Applied',
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xff166534),
                                ),
                              ),
                            ),
                            Text(
                              '₹${formatIndianAmount(calculation.walletUsed)}',
                              key: const Key('wallet-applied-value'),
                              style: const TextStyle(
                                fontWeight: FontWeight.w900,
                                color: Color(0xff059669),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            const Expanded(
                              child: Text(
                                'Cash Required',
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xff166534),
                                ),
                              ),
                            ),
                            Text(
                              '₹${formatIndianAmount(calculation.cashRequiredToClear)}',
                              key: const Key('cash-required-value'),
                              style: const TextStyle(
                                fontWeight: FontWeight.w900,
                                color: Color(0xff111827),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                ],

                // AMOUNT FIELD
                TextField(
                  key: const Key('fee-payment-cash-field'),
                  controller: _cashController,
                  enabled: !_submitting,
                  keyboardType:
                  const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  onChanged: (_) {
                    setState(() {
                      _errorText = null;
                    });
                  },
                  decoration: InputDecoration(
                    labelText: pending > 0
                        ? 'Enter Fee Amount'
                        : 'Enter Advance Amount',
                    hintText: pending > 0
                        ? 'Pending ₹${pending.toStringAsFixed(0)}'
                        : 'Enter amount',
                    prefixIcon: const Icon(
                      Icons.payments_rounded,
                    ),
                    errorText: _errorText,
                    filled: true,
                    fillColor: const Color(0xfff8fafc),
                    border: OutlineInputBorder(
                      borderRadius:
                      BorderRadius.circular(16),
                      borderSide: const BorderSide(
                        color: Color(0xffd1d5db),
                      ),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius:
                      BorderRadius.circular(16),
                      borderSide: const BorderSide(
                        color: Color(0xffd1d5db),
                      ),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius:
                      BorderRadius.circular(16),
                      borderSide: const BorderSide(
                        color: Color(0xff10b981),
                        width: 1.6,
                      ),
                    ),
                  ),
                ),

                if (calculation.addedToWallet > 0) ...[
                  const SizedBox(height: 12),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xfff5f3ff),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: const Color(0xffddd6fe),
                      ),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.account_balance_wallet_rounded,
                          size: 18,
                          color: Color(0xff7c3aed),
                        ),
                        const SizedBox(width: 8),
                        const Expanded(
                          child: Text(
                            'Added to Wallet',
                            style: TextStyle(
                              color: Color(0xff4c1d95),
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        Text(
                          '₹${formatIndianAmount(calculation.addedToWallet)}',
                          key: const Key('added-to-wallet-value'),
                          style: const TextStyle(
                            color: Color(0xff5b21b6),
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),

        actionsPadding:
        const EdgeInsets.fromLTRB(16, 0, 16, 16),

        actions: [
          TextButton(
            onPressed: _submitting
                ? null
                : () => Navigator.of(context).pop(),
            child: const Text(
              'Cancel',
              style: TextStyle(
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          ElevatedButton.icon(
            key: const Key('fee-payment-confirm'),
            onPressed: _submitting ? null : _confirm,
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xff10b981),
              foregroundColor: Colors.white,
              elevation: 0,
              padding: const EdgeInsets.symmetric(
                horizontal: 18,
                vertical: 12,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            icon: _submitting
                ? const SizedBox(
              height: 18,
              width: 18,
              child: CircularProgressIndicator(
                strokeWidth: 2.2,
                color: Colors.white,
              ),
            )
                : const Icon(
              Icons.check_circle_rounded,
            ),
            label: Text(
              _submitting
                  ? 'Processing...'
                  : 'Pay Now',
              style: const TextStyle(
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _FeePopupInfoBox extends StatelessWidget {
  final String label;
  final String value;
  final Color backgroundColor;
  final Color textColor;
  final Key? valueKey;

  const _FeePopupInfoBox({
    required this.label,
    required this.value,
    required this.backgroundColor,
    required this.textColor,
    this.valueKey,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        vertical: 12,
        horizontal: 8,
      ),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: textColor.withValues(alpha: 0.18),
        ),
      ),
      child: Column(
        children: [
          Text(
            label,
            style: TextStyle(
              color: textColor,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            value,
            key: valueKey,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Color(0xff111827),
              fontSize: 15,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}

// ignore: unused_element
class _InlineReceiptView extends StatelessWidget {
  const _InlineReceiptView({required this.feeData});

  final Map<String, dynamic> feeData;

  @override
  Widget build(BuildContext context) {
    final receipt = ReceiptData.fromMap(feeData);
    final room =
        (feeData['roomName'] ?? feeData['room'] ?? feeData['roomId'] ?? '-')
            .toString();
    return Column(
      key: const Key('fee-payment-inline-receipt'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Icon(
          Icons.check_circle_rounded,
          color: Color(0xff16a34a),
          size: 48,
        ),
        const SizedBox(height: 8),
        _ReceiptValueRow(label: 'Student Name', value: receipt.studentName),
        _ReceiptValueRow(label: 'Student Code', value: receipt.studentCode),
        _ReceiptValueRow(label: 'Seat', value: receipt.seatId),
        _ReceiptValueRow(label: 'Room', value: room),
        _ReceiptValueRow(
          label: 'Amount Paid',
          value: '₹${formatIndianAmount(receipt.paidAmount)}',
        ),
        _ReceiptValueRow(
          label: 'Wallet Used',
          value: '₹${formatIndianAmount(receipt.walletUsed)}',
        ),
        _ReceiptValueRow(
          label: 'Remaining Pending Fee',
          value: '₹${formatIndianAmount(receipt.remainingPending)}',
        ),
        _ReceiptValueRow(label: 'Payment Date', value: receipt.paidDate),
        _ReceiptValueRow(label: 'Next Due Date', value: receipt.nextDueDate),
        _ReceiptValueRow(
          label: 'Receipt / Transaction ID',
          value: receipt.transactionId,
        ),
      ],
    );
  }
}

class _ReceiptValueRow extends StatelessWidget {
  const _ReceiptValueRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(
              label,
              style: const TextStyle(color: Color(0xff475569)),
            ),
          ),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              value.trim().isEmpty ? '-' : value,
              textAlign: TextAlign.end,
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ),
    );
  }
}

class FeePaymentSummary extends StatelessWidget {
  final FeePaymentCalculation calculation;
  final bool noFeeDue;
  final double automaticallyAppliedWallet;
  final bool canChooseWallet;
  final bool useWallet;
  final ValueChanged<bool> onUseWalletChanged;
  final String nextDueDate;

  const FeePaymentSummary({
    super.key,
    required this.calculation,
    required this.noFeeDue,
    required this.automaticallyAppliedWallet,
    required this.canChooseWallet,
    required this.useWallet,
    required this.onUseWalletChanged,
    required this.nextDueDate,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('fee-payment-summary'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: const Color(0xffe5e7eb),
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0D000000),
            blurRadius: 12,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Row(
            children: [
              Icon(
                Icons.account_balance_wallet_outlined,
                size: 20,
                color: Color(0xff7c3aed),
              ),
              SizedBox(width: 8),
              Text(
                'Payment Summary',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w900,
                  color: Color(0xff111827),
                ),
              ),
            ],
          ),

          const SizedBox(height: 14),

          if (noFeeDue) ...[
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xffecfdf5),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Text(
                'No fee is currently due.',
                key: Key('no-fee-due-message'),
                style: TextStyle(
                  color: Color(0xff047857),
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            const SizedBox(height: 12),
          ],

          Row(
            children: [
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xfffff7ed),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        automaticallyAppliedWallet > 0
                            ? 'Remaining Fee'
                            : 'Pending Fee',
                        style: const TextStyle(
                          fontSize: 11,
                          color: Color(0xff64748b),
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        '₹${formatIndianAmount(calculation.feeBalanceBefore)}',
                        key: const Key('fee-balance-value'),
                        style: const TextStyle(
                          fontSize: 18,
                          color: Color(0xffea580c),
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              const SizedBox(width: 10),

              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xfff5f3ff),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Amount to Pay',
                        style: TextStyle(
                          fontSize: 11,
                          color: Color(0xff64748b),
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        '₹${formatIndianAmount(calculation.cashRequiredToClear)}',
                        key: const Key('cash-required-value'),
                        style: const TextStyle(
                          fontSize: 18,
                          color: Color(0xff7c3aed),
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 12),

          Row(
            children: [
              const Icon(
                Icons.account_balance_wallet_rounded,
                size: 18,
                color: Color(0xff059669),
              ),
              const SizedBox(width: 7),
              const Expanded(
                child: Text(
                  'Wallet Balance',
                  style: TextStyle(
                    color: Color(0xff475569),
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Text(
                '₹${formatIndianAmount(calculation.walletBalanceBefore)}',
                key: const Key('wallet-balance-value'),
                style: const TextStyle(
                  color: Color(0xff111827),
                  fontWeight: FontWeight.w900,
                ),
              ),
            ],
          ),

          if (noFeeDue && nextDueDate.trim().isNotEmpty) ...[
            const SizedBox(height: 10),
            _TextRow(
              label: 'Next Due Date',
              value: nextDueDate,
            ),
          ],

          if (automaticallyAppliedWallet > 0) ...[
            const SizedBox(height: 10),
            _CheckedWalletRow(
              key: const Key('wallet-already-applied-row'),
              label: 'Wallet balance applied',
              amount: automaticallyAppliedWallet,
            ),
          ] else if (canChooseWallet) ...[
            const SizedBox(height: 8),
            Container(
              decoration: BoxDecoration(
                color: const Color(0xffecfdf5),
                borderRadius: BorderRadius.circular(14),
              ),
              child: CheckboxListTile(
                key: const Key('use-wallet-checkbox'),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 8,
                ),
                dense: true,
                value: useWallet,
                activeColor: const Color(0xff059669),
                onChanged: (value) =>
                    onUseWalletChanged(value ?? false),
                title: const Text(
                  'Use wallet balance',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                subtitle: Text(
                  'Use up to ₹${formatIndianAmount(
                    calculation.walletBalanceBefore.clamp(
                      0,
                      calculation.feeBalanceBefore,
                    ),
                  )}',
                ),
                controlAffinity:
                ListTileControlAffinity.leading,
              ),
            ),
          ],

          if (automaticallyAppliedWallet > 0 ||
              calculation.walletUsed > 0) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Wallet Applied',
                    style: TextStyle(
                      color: Color(0xff475569),
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Text(
                  '₹${formatIndianAmount(
                    automaticallyAppliedWallet > 0
                        ? automaticallyAppliedWallet
                        : calculation.walletUsed,
                  )}',
                  key: const Key('wallet-applied-value'),
                  style: const TextStyle(
                    color: Color(0xff059669),
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

// ignore: unused_element
class _PaymentBreakdown extends StatelessWidget {
  final FeePaymentCalculation calculation;

  const _PaymentBreakdown({required this.calculation});

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('fee-payment-breakdown'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xfff8fafc),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xffe2e8f0)),
      ),
      child: Column(
        children: [
          const Align(
            alignment: Alignment.centerLeft,
            child: Text(
              'Payment Breakdown',
              style: TextStyle(fontWeight: FontWeight.w900),
            ),
          ),
          const SizedBox(height: 8),
          _MoneyRow(
              label: 'Fee Balance Before', value: calculation.feeBalanceBefore),
          _MoneyRow(label: 'Wallet Used', value: calculation.walletUsed),
          _MoneyRow(label: 'Cash Payment', value: calculation.cashReceived),
          _MoneyRow(
              label: 'Applied to Fee', value: calculation.totalAppliedToFee),
          if (calculation.addedToWallet > 0)
            _MoneyRow(
              label: 'Added to Wallet',
              value: calculation.addedToWallet,
              valueKey: const Key('added-to-wallet-value'),
            ),
          _MoneyRow(
              label: 'Fee Balance After', value: calculation.remainingFee),
          _MoneyRow(
            label: 'Wallet Balance After',
            value: calculation.walletBalanceAfter,
          ),
        ],
      ),
    );
  }
}

class _CheckedWalletRow extends StatelessWidget {
  final String label;
  final double amount;

  const _CheckedWalletRow(
      {super.key, required this.label, required this.amount});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          const Icon(Icons.check_circle_rounded, color: Color(0xff16a34a)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(label,
                style: const TextStyle(fontWeight: FontWeight.w800)),
          ),
          Text(
            '₹${formatIndianAmount(amount)}',
            style: const TextStyle(fontWeight: FontWeight.w900),
          ),
        ],
      ),
    );
  }
}

class _MoneyRow extends StatelessWidget {
  final String label;
  final double value;
  final Key? valueKey;

  const _MoneyRow({required this.label, required this.value, this.valueKey});

  @override
  Widget build(BuildContext context) {
    return _TextRow(
      label: label,
      value: '₹${formatIndianAmount(value)}',
      valueKey: valueKey,
    );
  }
}

class _TextRow extends StatelessWidget {
  final String label;
  final String value;
  final Key? valueKey;

  const _TextRow({required this.label, required this.value, this.valueKey});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: const TextStyle(color: Color(0xff475569)),
            ),
          ),
          Text(
            value,
            key: valueKey,
            style: const TextStyle(
              color: Color(0xff0f172a),
              fontWeight: FontWeight.w900,
            ),
          ),
        ],
      ),
    );
  }
}
