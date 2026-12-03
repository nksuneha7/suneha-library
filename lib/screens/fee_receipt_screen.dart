import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/library_branding_service.dart';
import 'fee_receipt_pdf.dart';

class FeeReceiptScreen extends StatefulWidget {
  final Map<String, dynamic> feeData;

  const FeeReceiptScreen({
    super.key,
    required this.feeData,
  });

  @override
  State<FeeReceiptScreen> createState() => _FeeReceiptScreenState();
}

class _FeeReceiptScreenState extends State<FeeReceiptScreen> {
  late final Future<ReceiptBrandingData> _brandingFuture;

  @override
  void initState() {
    super.initState();
    final receipt = ReceiptData.fromMap(widget.feeData);
    _brandingFuture = LibraryBrandingService().loadReceiptBranding(
      historicalLibraryName: ReceiptData.historicalLibraryName(widget.feeData),
      fallbackLibraryName: receipt.libraryName,
    );
  }

  Future<void> _runPdfAction(
    Future<void> Function(ReceiptData, ReceiptBrandingData) action,
  ) async {
    final branding = await _brandingFuture;
    if (!mounted) return;
    final receipt = ReceiptData.fromMap(
      widget.feeData,
      libraryNameOverride: branding.libraryName,
    );
    await action(receipt, branding);
  }

  @override
  Widget build(BuildContext context) {
    final receipt = _ReceiptUiData.fromMap(widget.feeData);

    final width = MediaQuery.sizeOf(context).width;
    final isWide = width >= 680;
    final maxWidth = isWide ? 920.0 : double.infinity;

    return Scaffold(
      backgroundColor: const Color(0xffeef4ff),
      appBar: AppBar(
        elevation: 0,
        foregroundColor: Colors.white,
        title: const Text(
          'Fee Receipt',
          style: TextStyle(fontWeight: FontWeight.w900),
        ),
        flexibleSpace: const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [Color(0xff4f46e5), Color(0xff7c3aed), Color(0xffec4899)],
              begin: Alignment.centerLeft,
              end: Alignment.centerRight,
            ),
          ),
        ),
        actions: [
          IconButton(
            onPressed: () => _runPdfAction(
              (receipt, branding) => FeeReceiptPdf.sharePdf(
                context,
                receipt,
                logoBytes: branding.logoBytes,
              ),
            ),
            icon: const Icon(Icons.share_rounded),
            tooltip: 'Share PDF',
          ),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: maxWidth),
              child: _GlassCard(
                padding: EdgeInsets.all(isWide ? 24 : 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _Header(receipt: receipt, isWide: isWide),
                    const SizedBox(height: 18),
                    _SummaryGrid(receipt: receipt, isWide: isWide),
                    const SizedBox(height: 14),
                    _StudentSection(receipt: receipt, isWide: isWide),
                    _PaymentSection(receipt: receipt, isWide: isWide),
                    _DueSection(receipt: receipt, isWide: isWide),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
          decoration: const BoxDecoration(
            color: Colors.white,
            boxShadow: [
              BoxShadow(
                color: Color(0x14000000),
                blurRadius: 16,
                offset: Offset(0, -6),
              ),
            ],
          ),
          child: Row(
            children: [
              _BottomButton(
                title: 'WhatsApp',
                icon: Icons.share_rounded,
                color: const Color(0xff059669),
                filled: true,
                onTap: () => _runPdfAction(
                  (receipt, branding) => FeeReceiptPdf.sharePdf(
                    context,
                    receipt,
                    logoBytes: branding.logoBytes,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              _BottomButton(
                title: 'Download',
                icon: Icons.picture_as_pdf_rounded,
                color: const Color(0xff7c3aed),
                onTap: () => _runPdfAction(
                  (receipt, branding) => FeeReceiptPdf.downloadPdf(
                    context,
                    receipt,
                    logoBytes: branding.logoBytes,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              _BottomButton(
                title: 'Print',
                icon: Icons.print_rounded,
                color: const Color(0xff7c3aed),
                onTap: () => _runPdfAction(
                  (receipt, branding) => FeeReceiptPdf.printPdf(
                    context,
                    receipt,
                    logoBytes: branding.logoBytes,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ReceiptUiData {
  final String libraryName;
  final String receiptNo;
  final String studentName;
  final String studentCode;
  final String fatherName;
  final String phone;
  final String seatId;
  final String studentType;
  final double currentFee;
  final double paidAmount;
  final double walletUsed;
  final double advanceAdded;
  final double pendingBefore;
  final double walletBalanceAfter;
  final double remainingPending;
  final String paymentStatus;
  final String paymentMode;
  final String transactionId;
  final String paidDate;
  final String collectedBy;
  final String nextDueDate;

  const _ReceiptUiData({
    required this.libraryName,
    required this.receiptNo,
    required this.studentName,
    required this.studentCode,
    required this.fatherName,
    required this.phone,
    required this.seatId,
    required this.studentType,
    required this.currentFee,
    required this.paidAmount,
    required this.walletUsed,
    required this.advanceAdded,
    required this.pendingBefore,
    required this.walletBalanceAfter,
    required this.remainingPending,
    required this.paymentStatus,
    required this.paymentMode,
    required this.transactionId,
    required this.paidDate,
    required this.collectedBy,
    required this.nextDueDate,
  });

  factory _ReceiptUiData.fromMap(Map<String, dynamic> map) {
    final snapshot = map['receiptSnapshot'] is Map
        ? Map<String, dynamic>.from(map['receiptSnapshot'] as Map)
        : <String, dynamic>{};

    final currentFee = _toDouble(
      snapshot['cycleFee'] ??
          map['currentFee'] ??
          map['fee'] ??
          map['monthlyFee'] ??
          map['feeAmount'] ??
          map['totalFee'] ??
          0,
    );

    final paidAmount = _toDouble(
      snapshot['amountApplied'] ??
          map['paidAmount'] ??
          map['amount'] ??
          map['totalPaid'] ??
          map['paidFee'] ??
          map['paid'] ??
          map['amountPaid'] ??
          map['currentPaid'] ??
          map['receivedAmount'] ??
          0,
    );

    final remainingPending = _toDouble(
      snapshot['pendingAfter'] ??
          map['remainingPending'] ??
          map['remaining'] ??
          map['balance'] ??
          map['pendingAmount'] ??
          map['pendingFee'] ??
          0,
    ).clamp(0, double.infinity).toDouble();

    final storedStatus = _text(
      map['receiptStatus'] ?? snapshot['paymentStatus'],
    ).toLowerCase();

    final status = storedStatus == 'paid'
        ? 'Fee Cleared'
        : storedStatus == 'partial'
            ? 'Partially Paid'
            : storedStatus == 'advance'
                ? 'Advance'
                : remainingPending <= 0
                    ? 'Fee Cleared'
                    : paidAmount > 0
                        ? 'Partially Paid'
                        : 'Pending';

    return _ReceiptUiData(
      libraryName: _text(
        snapshot['libraryName'] ?? map['libraryName'] ?? 'Library',
      ),
      receiptNo: _text(
        snapshot['receiptNumber'] ??
            map['receiptNumber'] ??
            map['receiptNo'] ??
            map['receiptId'] ??
            '-',
      ),
      studentName: _text(
        snapshot['studentName'] ?? map['studentName'] ?? map['name'] ?? '-',
      ),
      studentCode: _text(
        snapshot['studentCode'] ?? map['studentCode'] ?? '-',
      ),
      fatherName: _text(
        snapshot['fatherName'] ??
            map['fatherName'] ??
            map['guardianName'] ??
            '-',
      ),
      phone: _text(
        snapshot['phoneNumber'] ??
            map['phoneNumber'] ??
            map['phone'] ??
            map['mobile'] ??
            '-',
      ),
      seatId: _text(
        snapshot['seatId'] ??
            map['seatId'] ??
            map['seatNo'] ??
            map['seat'] ??
            '-',
      ),
      studentType: _text(
        snapshot['studentType'] ?? map['studentType'] ?? map['type'] ?? '-',
      ),
      currentFee: currentFee,
      paidAmount: paidAmount,
      remainingPending: remainingPending,
      paymentStatus: status,
      paymentMode: _text(
        snapshot['paymentMethod'] ??
            map['paymentMethod'] ??
            map['paymentMode'] ??
            map['mode'] ??
            'Cash',
      ),
      transactionId: _text(
        snapshot['paymentId'] ??
            map['paymentId'] ??
            map['transactionId'] ??
            map['txnId'] ??
            '-',
      ),
      paidDate: _text(
        snapshot['paymentDate'] ??
            map['paymentDate'] ??
            map['paidDate'] ??
            map['date'] ??
            '-',
      ),
      collectedBy: _text(
        snapshot['collectedBy'] ??
            map['collectedBy'] ??
            map['createdBy'] ??
            'Admin',
      ),
      nextDueDate: _text(
        snapshot['nextDueDate'] ?? map['nextDueDate'] ?? map['dueDate'] ?? '-',
      ),
      walletUsed: _toDouble(
        snapshot['walletUsed'] ?? 0,
      ),
      advanceAdded: _toDouble(
        snapshot['advanceAdded'] ?? 0,
      ),
      pendingBefore: _toDouble(
        snapshot['pendingBefore'] ?? 0,
      ),
      walletBalanceAfter: _toDouble(
        snapshot['walletBalanceAfter'] ?? 0,
      ),
    );
  }

  String get studentInitial {
    final clean = studentName.trim();
    if (clean.isEmpty || clean == '-') return 'S';
    return clean.characters.first.toUpperCase();
  }

  String get dueNote {
    if (remainingPending > 0) {
      return '₹ ${_money(remainingPending)} pending remaining.';
    }
    return 'Fee fully paid.';
  }

  static String _text(dynamic value) {
    final text = value?.toString().trim() ?? '';
    return text.isEmpty ? '-' : text;
  }

  static double _toDouble(dynamic value) {
    if (value == null) return 0;
    if (value is num) return value.toDouble();
    return double.tryParse(value.toString().replaceAll(',', '').trim()) ?? 0;
  }
}

class _Header extends StatelessWidget {
  final _ReceiptUiData receipt;
  final bool isWide;

  const _Header({
    required this.receipt,
    required this.isWide,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: isWide ? 98 : 72,
          height: isWide ? 98 : 72,
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: const LinearGradient(
              colors: [Color(0xff581c87), Color(0xff7c3aed)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            border: Border.all(color: const Color(0xffc084fc), width: 2),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.menu_book_rounded,
                  color: Colors.white, size: 24),
              const SizedBox(height: 3),
              Flexible(
                child: Text(
                  receipt.libraryName,
                  maxLines: 2,
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 8.5,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ],
          ),
        ),
        SizedBox(width: isWide ? 20 : 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                receipt.libraryName,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: const Color(0xff0f172a),
                  fontWeight: FontWeight.w900,
                  fontSize: isWide ? 32 : 24,
                  letterSpacing: .3,
                  height: 1.05,
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                'Modern Fee Receipt',
                style: TextStyle(
                  color: Color(0xff64748b),
                  fontWeight: FontWeight.w800,
                  fontSize: 15,
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _Badge(
                    text: receipt.paymentStatus,
                    icon: Icons.check_circle_rounded,
                    color: receipt.remainingPending <= 0
                        ? const Color(0xff16a34a)
                        : receipt.paidAmount > 0
                            ? const Color(0xffea580c)
                            : const Color(0xffdc2626),
                  ),
                  const _Badge(
                    text: 'Verified',
                    icon: Icons.verified_user_rounded,
                    color: Color(0xff2563eb),
                  ),
                ],
              ),
            ],
          ),
        ),
        Container(
          width: isWide ? 80 : 56,
          height: isWide ? 80 : 56,
          decoration: const BoxDecoration(
            shape: BoxShape.circle,
            color: Color(0xffede9fe),
          ),
          child: Center(
            child: Text(
              receipt.studentInitial,
              style: TextStyle(
                color: const Color(0xff7c3aed),
                fontSize: isWide ? 32 : 24,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _SummaryGrid extends StatelessWidget {
  final _ReceiptUiData receipt;
  final bool isWide;

  const _SummaryGrid({
    required this.receipt,
    required this.isWide,
  });

  @override
  Widget build(BuildContext context) {
    return GridView.count(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      crossAxisCount: isWide ? 4 : 2,
      crossAxisSpacing: 10,
      mainAxisSpacing: 10,
      childAspectRatio: isWide ? 2.05 : 1.65,
      children: [
        _SummaryCard(
          title: 'Current Fee',
          value: '₹ ${_money(receipt.currentFee)}',
          icon: Icons.payments_rounded,
          color: const Color(0xff2563eb),
        ),
        _SummaryCard(
          title: 'Paid Amount',
          value: '₹ ${_money(receipt.paidAmount)}',
          icon: Icons.account_balance_wallet_rounded,
          color: const Color(0xff16a34a),
        ),
        _SummaryCard(
          title: 'Remaining',
          value: '₹ ${_money(receipt.remainingPending)}',
          icon: Icons.pending_actions_rounded,
          color: receipt.remainingPending <= 0
              ? const Color(0xff16a34a)
              : const Color(0xffdc2626),
        ),
        _SummaryCard(
          title: 'Status',
          value: receipt.paymentStatus,
          icon: Icons.verified_rounded,
          color: const Color(0xff7c3aed),
        ),
      ],
    );
  }
}

class _StudentSection extends StatelessWidget {
  final _ReceiptUiData receipt;
  final bool isWide;

  const _StudentSection({
    required this.receipt,
    required this.isWide,
  });

  @override
  Widget build(BuildContext context) {
    return _Section(
      title: 'Student Details',
      icon: Icons.person_rounded,
      color: const Color(0xff7c3aed),
      trailing: OutlinedButton.icon(
        onPressed: () async {
          await Clipboard.setData(ClipboardData(text: receipt.receiptNo));
          if (!context.mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Receipt number copied')),
          );
        },
        icon: const Icon(Icons.copy_rounded, size: 16),
        label: const Text('Copy'),
        style: OutlinedButton.styleFrom(
          foregroundColor: const Color(0xff7c3aed),
          side: const BorderSide(color: Color(0xffc4b5fd)),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      ),
      children: [
        _TwoColumnRows(
          isWide: isWide,
          left: [
            _InfoRow('Receipt No', receipt.receiptNo, bold: true),
            _InfoRow('Student Name', receipt.studentName, bold: true),
            if (receipt.studentCode != '-')
              _InfoRow('Student Code', receipt.studentCode, bold: true),
            _InfoRow('Father Name', receipt.fatherName, bold: true),
          ],
          right: [
            _InfoRow('Mobile', receipt.phone, bold: true),
            _InfoRow('Seat ID', receipt.seatId, bold: true),
            _InfoRow('Student Type', receipt.studentType, bold: true),
          ],
        ),
      ],
    );
  }
}

class _PaymentSection extends StatelessWidget {
  final _ReceiptUiData receipt;
  final bool isWide;

  const _PaymentSection({
    required this.receipt,
    required this.isWide,
  });

  @override
  Widget build(BuildContext context) {
    return _Section(
      title: 'Current Payment Details',
      icon: Icons.credit_card_rounded,
      color: const Color(0xff16a34a),
      children: [
        _TwoColumnRows(
          isWide: isWide,
          left: [
            _InfoRow(
              'Current Fee',
              '₹ ${_money(receipt.currentFee)}',
              bold: true,
            ),
            _InfoRow(
              'Paid Amount',
              '₹ ${_money(receipt.paidAmount)}',
              bold: true,
            ),
            _InfoRow(
              'Wallet Used',
              '₹ ${_money(receipt.walletUsed)}',
              bold: true,
            ),
            _InfoRow(
              'Advance Added',
              '₹ ${_money(receipt.advanceAdded)}',
              bold: true,
            ),
            _InfoRow(
              'Remaining Pending',
              '₹ ${_money(receipt.remainingPending)}',
              bold: true,
            ),
          ],
          right: [
            _InfoRow(
              'Payment Status',
              receipt.paymentStatus,
              bold: true,
            ),
            _InfoRow(
              'Payment Mode',
              receipt.paymentMode,
              bold: true,
            ),
            _InfoRow(
              'Transaction ID',
              receipt.transactionId,
            ),
            _InfoRow(
              'Paid Date',
              receipt.paidDate,
              bold: true,
            ),
            _InfoRow(
              'Collected By',
              receipt.collectedBy,
            ),
            _InfoRow(
              'Pending Before',
              '₹ ${_money(receipt.pendingBefore)}',
              bold: true,
            ),
            _InfoRow(
              'Wallet Balance After',
              '₹ ${_money(receipt.walletBalanceAfter)}',
              bold: true,
            ),
          ],
        ),
      ],
    );
  }
}

class _DueSection extends StatelessWidget {
  final _ReceiptUiData receipt;
  final bool isWide;

  const _DueSection({
    required this.receipt,
    required this.isWide,
  });

  @override
  Widget build(BuildContext context) {
    return _Section(
      title: 'Due Summary',
      icon: Icons.event_note_rounded,
      color: const Color(0xffea580c),
      children: [
        _TwoColumnRows(
          isWide: isWide,
          left: [
            _InfoRow('Next Due Date', receipt.nextDueDate, bold: true),
          ],
          right: [
            _InfoRow('Note', receipt.dueNote, bold: true),
          ],
        ),
        _VerifyBox(receipt: receipt),
        const SizedBox(height: 10),
        _ContactBox(receipt: receipt),
      ],
    );
  }
}

class _GlassCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;

  const _GlassCard({
    required this.child,
    required this.padding,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(.94),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: const Color(0xffcbd5e1)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x16000000),
            blurRadius: 20,
            offset: Offset(0, 10),
          ),
        ],
      ),
      child: child,
    );
  }
}

class _Section extends StatelessWidget {
  final String title;
  final IconData icon;
  final Color color;
  final List<Widget> children;
  final Widget? trailing;

  const _Section({
    required this.title,
    required this.icon,
    required this.color,
    required this.children,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      margin: const EdgeInsets.only(top: 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xffe2e8f0)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0d000000),
            blurRadius: 12,
            offset: Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        children: [
          Row(
            children: [
              Icon(icon, color: color, size: 22),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    color: color,
                    fontWeight: FontWeight.w900,
                    fontSize: 17,
                  ),
                ),
              ),
              if (trailing != null) Flexible(child: trailing!),
            ],
          ),
          const SizedBox(height: 10),
          Divider(color: color.withOpacity(.18), height: 1),
          const SizedBox(height: 10),
          ...children,
        ],
      ),
    );
  }
}

class _TwoColumnRows extends StatelessWidget {
  final List<Widget> left;
  final List<Widget> right;
  final bool isWide;

  const _TwoColumnRows({
    required this.left,
    required this.right,
    required this.isWide,
  });

  @override
  Widget build(BuildContext context) {
    if (!isWide) return Column(children: [...left, ...right]);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: Column(children: left)),
        Container(
          width: 1,
          constraints: const BoxConstraints(minHeight: 92),
          color: const Color(0xffe2e8f0),
          margin: const EdgeInsets.symmetric(horizontal: 14),
        ),
        Expanded(child: Column(children: right)),
      ],
    );
  }
}

class _InfoRow extends StatelessWidget {
  final String label;
  final String value;
  final bool bold;

  const _InfoRow(
    this.label,
    this.value, {
    this.bold = false,
  });

  @override
  Widget build(BuildContext context) {
    final safeValue = value.trim().isEmpty ? '-' : value.trim();

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5.5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 5,
            child: Text(
              label,
              style: const TextStyle(
                color: Color(0xff475569),
                fontWeight: FontWeight.w700,
                fontSize: 13,
              ),
            ),
          ),
          const Text(
            ':',
            style: TextStyle(
              color: Color(0xff64748b),
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            flex: 6,
            child: Text(
              safeValue,
              overflow: TextOverflow.visible,
              style: TextStyle(
                color: const Color(0xff0f172a),
                fontWeight: bold ? FontWeight.w900 : FontWeight.w800,
                fontSize: 13,
                height: 1.25,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  final String title;
  final String value;
  final IconData icon;
  final Color color;

  const _SummaryCard({
    required this.title,
    required this.value,
    required this.icon,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: color.withOpacity(.06),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: color.withOpacity(.18)),
      ),
      child: Row(
        children: [
          _SoftIcon(icon: icon, color: color),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xff334155),
                    fontWeight: FontWeight.w800,
                    fontSize: 12,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  value,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: color,
                    fontWeight: FontWeight.w900,
                    fontSize: 17,
                    height: 1.05,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SoftIcon extends StatelessWidget {
  final IconData icon;
  final Color color;

  const _SoftIcon({
    required this.icon,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 42,
      height: 42,
      decoration: BoxDecoration(
        color: color.withOpacity(.11),
        shape: BoxShape.circle,
      ),
      child: Icon(icon, color: color, size: 22),
    );
  }
}

class _Badge extends StatelessWidget {
  final String text;
  final IconData icon;
  final Color color;

  const _Badge({
    required this.text,
    required this.icon,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: color.withOpacity(.09),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withOpacity(.20)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: color, size: 16),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              text,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: color,
                fontWeight: FontWeight.w900,
                fontSize: 13,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _VerifyBox extends StatelessWidget {
  final _ReceiptUiData receipt;

  const _VerifyBox({
    required this.receipt,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xfff0fdf4),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xffbbf7d0)),
      ),
      child: Row(
        children: [
          Container(
            width: 68,
            height: 68,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xffd1d5db)),
            ),
            child: const Icon(
              Icons.qr_code_2_rounded,
              color: Color(0xff0f172a),
              size: 52,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Scan to verify receipt',
                  style: TextStyle(
                    color: Color(0xff0f172a),
                    fontWeight: FontWeight.w900,
                    fontSize: 14,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  'Receipt No: ${receipt.receiptNo}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xff64748b),
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 5),
                const Text(
                  'This is a computer generated receipt.',
                  style: TextStyle(
                    color: Color(0xff64748b),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          const CircleAvatar(
            radius: 18,
            backgroundColor: Color(0xff22c55e),
            child: Icon(Icons.check_rounded, color: Colors.white),
          ),
        ],
      ),
    );
  }
}

class _ContactBox extends StatelessWidget {
  final _ReceiptUiData receipt;

  const _ContactBox({
    required this.receipt,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xfffaf5ff),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xffede9fe)),
      ),
      child: Row(
        children: [
          const Icon(Icons.phone_rounded, color: Color(0xff7c3aed), size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              receipt.phone == '-' ? '-' : '+91 ${receipt.phone}',
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontWeight: FontWeight.w700,
                color: Color(0xff475569),
              ),
            ),
          ),
          Container(width: 1, height: 26, color: const Color(0xffddd6fe)),
          const SizedBox(width: 8),
          const Icon(Icons.business_rounded,
              color: Color(0xff7c3aed), size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              receipt.libraryName,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontWeight: FontWeight.w700,
                color: Color(0xff475569),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BottomButton extends StatelessWidget {
  final String title;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;
  final bool filled;

  const _BottomButton({
    required this.title,
    required this.icon,
    required this.color,
    required this.onTap,
    this.filled = false,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: SizedBox(
        height: 52,
        child: ElevatedButton.icon(
          onPressed: onTap,
          icon: Icon(icon, size: 20),
          label: FittedBox(
            child: Text(
              title,
              style: const TextStyle(
                fontWeight: FontWeight.w900,
                fontSize: 14,
              ),
            ),
          ),
          style: ElevatedButton.styleFrom(
            elevation: filled ? 5 : 0,
            backgroundColor: filled ? color : Colors.white,
            foregroundColor: filled ? Colors.white : color,
            side: BorderSide(color: color, width: 1.2),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
          ),
        ),
      ),
    );
  }
}

String _money(double value) {
  if (value % 1 == 0) return value.toStringAsFixed(0);
  return value.toStringAsFixed(2);
}
