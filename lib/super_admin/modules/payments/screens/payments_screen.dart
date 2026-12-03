import 'package:flutter/material.dart';

import '../controllers/payments_controller.dart';
import '../widgets/payment_card.dart';
import '../widgets/payment_filter_sheet.dart';
import '../widgets/revenue_summary_card.dart';
import 'add_manual_payment_screen.dart';
import 'payment_details_screen.dart';

class PaymentsScreen extends StatefulWidget {
  const PaymentsScreen({
    super.key,
    this.controller,
  });

  final PaymentsController? controller;

  @override
  State<PaymentsScreen> createState() => _PaymentsScreenState();
}

class _PaymentsScreenState extends State<PaymentsScreen> {
  late final PaymentsController _controller;
  late final bool _ownsController;

  @override
  void initState() {
    super.initState();
    _ownsController = widget.controller == null;
    _controller = widget.controller ?? PaymentsController();
    _controller.addListener(_handleControllerChanged);
    _controller.loadPayments(refresh: true);
  }

  void _handleControllerChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _controller.removeListener(_handleControllerChanged);
    if (_ownsController) _controller.dispose();
    super.dispose();
  }

  void _openFilter() {
    showModalBottomSheet<void>(
      context: context,
      builder: (_) => PaymentFilterSheet(
        selectedStatus: _controller.statusFilter,
        onSelected: (status) {
          _controller.selectStatus(status);
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final payments = _controller.payments;
    final loadFailure = _controller.loadFailure;

    return Scaffold(
      backgroundColor: const Color(0xfff0f9ff),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'super_admin_add_payment',
        onPressed: () async {
          await Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => const AddManualPaymentScreen(),
            ),
          );
          if (!mounted) return;
          await _controller.loadPayments(refresh: true);
        },
        backgroundColor: const Color(0xff0284c7),
        foregroundColor: Colors.white,
        elevation: 6,
        icon: const Icon(Icons.add_rounded),
        label: const Text('Add Payment'),
      ),
      body: RefreshIndicator(
        onRefresh: () => _controller.loadPayments(refresh: true),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 112),
          children: [
            _PaymentsHeader(
              total: _controller.summary?.payments ?? payments.length,
              activeFilter: _controller.statusFilter,
              onFilter: _openFilter,
            ),
            const SizedBox(height: 18),
            RevenueSummaryCard(
              payments: payments,
              summary: _controller.summary,
            ),
            const SizedBox(height: 16),
            if (_controller.isLoading && payments.isEmpty)
              const Center(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: CircularProgressIndicator(),
                ),
              )
            else ...[
              if (_controller.isLoading) ...[
                const LinearProgressIndicator(),
                const SizedBox(height: 12),
              ],
              if (loadFailure != null) ...[
                Container(
                  key: const Key('payments-load-error'),
                  padding: const EdgeInsets.all(22),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(color: const Color(0xfffecaca)),
                  ),
                  child: Text(
                    loadFailure.message,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Color(0xffb91c1c),
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
              ],
              if (_controller.malformedDocumentCount > 0) ...[
                Container(
                  key: const Key('payments-malformed-warning'),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: const Color(0xfffffbeb),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: const Color(0xfffde68a)),
                  ),
                  child: Text(
                    '${_controller.malformedDocumentCount} malformed payment '
                    'record(s) were skipped safely.',
                    style: const TextStyle(
                      color: Color(0xff92400e),
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
              ],
              if (payments.isEmpty && loadFailure == null)
                Container(
                  key: const Key('payments-empty'),
                  padding: const EdgeInsets.all(22),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(color: const Color(0xffbae6fd)),
                  ),
                  child: const Column(
                    children: [
                      Icon(
                        Icons.receipt_long_rounded,
                        color: Color(0xff0284c7),
                        size: 36,
                      ),
                      SizedBox(height: 10),
                      Text(
                        'No payments found.',
                        style: TextStyle(
                          color: Color(0xff0f172a),
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                )
              else
                for (final payment in payments)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: PaymentCard(
                      payment: payment,
                      onTap: () {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => PaymentDetailsScreen(
                              payment: payment,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
            ],
            if (_controller.hasMore && !_controller.isLoading) ...[
              const SizedBox(height: 4),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton(
                  onPressed: _controller.isLoadingMore
                      ? null
                      : () => _controller.loadPayments(refresh: false),
                  child: _controller.isLoadingMore
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Load More'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _PaymentsHeader extends StatelessWidget {
  final int total;
  final String? activeFilter;
  final VoidCallback onFilter;

  const _PaymentsHeader({
    required this.total,
    required this.activeFilter,
    required this.onFilter,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xffe0f2fe), Color(0xffeff6ff)],
        ),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: const Color(0xffbae6fd)),
        boxShadow: [
          BoxShadow(
            blurRadius: 18,
            offset: const Offset(0, 8),
            color: Colors.black.withValues(alpha: 0.05),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(18),
            ),
            child: const Icon(
              Icons.account_balance_wallet_rounded,
              color: Color(0xff0284c7),
              size: 28,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Payments',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Color(0xff0f172a),
                    fontSize: 25,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  activeFilter == null
                      ? 'Manual payments, history and payment status tracking.'
                      : 'Showing ${activeFilter!.toLowerCase()} payments.',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.blueGrey.shade600,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    height: 1.25,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Column(
            children: [
              Material(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                child: InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: onFilter,
                  child: Container(
                    width: 48,
                    height: 48,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: const Color(0xffdbeafe)),
                    ),
                    child: const Icon(
                      Icons.filter_list_rounded,
                      color: Color(0xff0284c7),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '$total',
                style: const TextStyle(
                  color: Color(0xff0369a1),
                  fontSize: 12,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
