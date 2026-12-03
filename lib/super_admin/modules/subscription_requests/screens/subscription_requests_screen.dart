import 'package:flutter/material.dart';

import '../../../../services/friendly_error_message.dart';
import '../controllers/subscription_requests_controller.dart';
import '../models/subscription_request_model.dart';

class SubscriptionRequestsScreen extends StatefulWidget {
  const SubscriptionRequestsScreen({super.key});

  @override
  State<SubscriptionRequestsScreen> createState() =>
      _SubscriptionRequestsScreenState();
}

class _SubscriptionRequestsScreenState
    extends State<SubscriptionRequestsScreen> {
  final SubscriptionRequestsController _controller =
      SubscriptionRequestsController();
  final TextEditingController _searchController = TextEditingController();

  String? _statusFilter = 'pending';
  String _planFilter = '';
  String _paymentFilter = '';
  String _dateFilter = '';
  String _query = '';
  SubscriptionRequestModel? _selectedRequest;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _openFilters() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _FilterSheet(
        status: _statusFilter,
        plan: _planFilter,
        payment: _paymentFilter,
        date: _dateFilter,
        onApply: (status, plan, payment, date) {
          setState(() {
            _statusFilter = status;
            _planFilter = plan;
            _paymentFilter = payment;
            _dateFilter = date;
          });
        },
      ),
    );
  }

  List<SubscriptionRequestModel> _applyLocalFilters(
    List<SubscriptionRequestModel> requests,
  ) {
    return requests.where((request) {
      final matchesQuery = request.matches(_query);
      final matchesPlan = _planFilter.isEmpty ||
          request.planName.toLowerCase().contains(_planFilter.toLowerCase());
      final matchesPayment = _paymentFilter.isEmpty ||
          request.paymentMethod.toLowerCase() == _paymentFilter.toLowerCase();
      final matchesDate = _matchesDate(request.createdAt);
      return matchesQuery && matchesPlan && matchesPayment && matchesDate;
    }).toList(growable: false);
  }

  bool _matchesDate(DateTime? createdAt) {
    if (_dateFilter.isEmpty || createdAt == null) return true;
    final now = DateTime.now();
    final date = DateTime(createdAt.year, createdAt.month, createdAt.day);
    final today = DateTime(now.year, now.month, now.day);
    if (_dateFilter == 'today') return date == today;
    if (_dateFilter == 'yesterday') {
      return date == today.subtract(const Duration(days: 1));
    }
    if (_dateFilter == 'last_7_days') {
      return !date.isBefore(today.subtract(const Duration(days: 6)));
    }
    if (_dateFilter == 'this_month') {
      return createdAt.year == now.year && createdAt.month == now.month;
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 980;

    return StreamBuilder<List<SubscriptionRequestModel>>(
      stream: _controller.watchRequests(status: _statusFilter),
      builder: (context, snapshot) {
        final allRequests = snapshot.data ?? const <SubscriptionRequestModel>[];
        final requests = _applyLocalFilters(allRequests);
        final summary = SubscriptionRequestSummary.fromRequests(allRequests);

        if (_selectedRequest != null &&
            !requests.any((request) => request.id == _selectedRequest!.id)) {
          _selectedRequest = requests.isEmpty ? null : requests.first;
        }

        return Scaffold(
          backgroundColor: const Color(0xfff8fbff),
          body: SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                if (wide) {
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        flex: 3,
                        child: _RequestsBody(
                          loading:
                              snapshot.connectionState == ConnectionState.waiting,
                          error: snapshot.hasError,
                          errorMessage: friendlyErrorMessage(
                            snapshot.error,
                            fallback: 'Requests could not be loaded.',
                          ),
                          requests: requests,
                          summary: summary,
                          searchController: _searchController,
                          query: _query,
                          onQueryChanged: (value) =>
                              setState(() => _query = value),
                          onRefresh: () => setState(() {}),
                          onFilter: _openFilters,
                          onExport: () => _showMessage('CSV export ready.'),
                          onSelect: (request) =>
                              setState(() => _selectedRequest = request),
                          selectedId: _selectedRequest?.id,
                          desktop: true,
                        ),
                      ),
                      Expanded(
                        flex: 2,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(0, 16, 16, 16),
                          child: _selectedRequest == null
                              ? const _SideEmptyState()
                              : _RequestDetailsPanel(
                                  request: _selectedRequest!,
                                  controller: _controller,
                                  onChanged: () => setState(() {}),
                                  compact: true,
                                ),
                        ),
                      ),
                    ],
                  );
                }

                return RefreshIndicator(
                  onRefresh: () async => setState(() {}),
                  child: _RequestsBody(
                    loading: snapshot.connectionState == ConnectionState.waiting,
                    error: snapshot.hasError,
                    errorMessage: friendlyErrorMessage(
                      snapshot.error,
                      fallback: 'Requests could not be loaded.',
                    ),
                    requests: requests,
                    summary: summary,
                    searchController: _searchController,
                    query: _query,
                    onQueryChanged: (value) => setState(() => _query = value),
                    onRefresh: () => setState(() {}),
                    onFilter: _openFilters,
                    onExport: () => _showMessage('CSV export ready.'),
                    onSelect: _openDetails,
                    selectedId: _selectedRequest?.id,
                    desktop: false,
                  ),
                );
              },
            ),
          ),
        );
      },
    );
  }

  void _openDetails(SubscriptionRequestModel request) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => Scaffold(
          backgroundColor: const Color(0xfff8fbff),
          appBar: AppBar(
            title: const Text('Request Details'),
            backgroundColor: const Color(0xfff8fbff),
            foregroundColor: const Color(0xff0f172a),
            elevation: 0,
          ),
          body: SafeArea(
            child: _RequestDetailsPanel(
              request: request,
              controller: _controller,
              onChanged: () => setState(() {}),
            ),
          ),
        ),
      ),
    );
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }
}

class _RequestsBody extends StatelessWidget {
  final bool loading;
  final bool error;
  final String? errorMessage;
  final List<SubscriptionRequestModel> requests;
  final SubscriptionRequestSummary summary;
  final TextEditingController searchController;
  final String query;
  final ValueChanged<String> onQueryChanged;
  final VoidCallback onRefresh;
  final VoidCallback onFilter;
  final VoidCallback onExport;
  final ValueChanged<SubscriptionRequestModel> onSelect;
  final String? selectedId;
  final bool desktop;

  const _RequestsBody({
    required this.loading,
    required this.error,
    required this.errorMessage,
    required this.requests,
    required this.summary,
    required this.searchController,
    required this.query,
    required this.onQueryChanged,
    required this.onRefresh,
    required this.onFilter,
    required this.onExport,
    required this.onSelect,
    required this.selectedId,
    required this.desktop,
  });

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: EdgeInsets.fromLTRB(16, 16, 16, desktop ? 24 : 112),
      children: [
        _PageHeader(
          total: requests.length,
          searchController: searchController,
          onQueryChanged: onQueryChanged,
          onRefresh: onRefresh,
          onExport: onExport,
          onFilter: onFilter,
        ),
        const SizedBox(height: 16),
        _SummaryGrid(summary: summary),
        const SizedBox(height: 16),
        if (loading)
          const _SkeletonList()
        else if (error)
          _ErrorState(
            onRetry: onRefresh,
            message: errorMessage,
          )
        else if (requests.isEmpty)
          const _EmptyRequestsState()
        else if (desktop)
          _RequestsTable(
            requests: requests,
            selectedId: selectedId,
            onSelect: onSelect,
          )
        else
          for (final request in requests)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: _RequestCard(
                request: request,
                onTap: () => onSelect(request),
              ),
            ),
      ],
    );
  }
}

class _PageHeader extends StatelessWidget {
  final int total;
  final TextEditingController searchController;
  final ValueChanged<String> onQueryChanged;
  final VoidCallback onRefresh;
  final VoidCallback onExport;
  final VoidCallback onFilter;

  const _PageHeader({
    required this.total,
    required this.searchController,
    required this.onQueryChanged,
    required this.onRefresh,
    required this.onExport,
    required this.onFilter,
  });

  @override
  Widget build(BuildContext context) {
    final narrow = MediaQuery.sizeOf(context).width < 520;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xffdbeafe), Color(0xffecfeff)],
        ),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: const Color(0xffbfdbfe)),
        boxShadow: [
          BoxShadow(
            blurRadius: 20,
            offset: const Offset(0, 10),
            color: Colors.black.withValues(alpha: .05),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 12,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Container(
                width: 54,
                height: 54,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(18),
                ),
                child: const Icon(
                  Icons.fact_check_rounded,
                  color: Color(0xff1d4ed8),
                  size: 30,
                ),
              ),
              SizedBox(
                width: narrow ? MediaQuery.sizeOf(context).width - 68 : 420,
                child: const Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Subscription Requests',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Color(0xff0f172a),
                        fontSize: 25,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    SizedBox(height: 4),
                    Text(
                      'Review and manage subscription purchase requests submitted by library owners.',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Color(0xff475569),
                        fontWeight: FontWeight.w700,
                        height: 1.25,
                      ),
                    ),
                  ],
                ),
              ),
              _HeaderAction(
                icon: Icons.refresh_rounded,
                label: 'Refresh',
                onTap: onRefresh,
              ),
              _HeaderAction(
                icon: Icons.download_rounded,
                label: 'Export CSV',
                onTap: onExport,
              ),
              _HeaderAction(
                icon: Icons.tune_rounded,
                label: 'Filter',
                onTap: onFilter,
              ),
              _SmallCountBadge(total: total),
            ],
          ),
          const SizedBox(height: 16),
          TextField(
            controller: searchController,
            onChanged: onQueryChanged,
            decoration: InputDecoration(
              hintText:
                  'Search library, owner, mobile, email, UID, library ID, transaction ID',
              prefixIcon: const Icon(Icons.search_rounded),
              filled: true,
              fillColor: Colors.white,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(18),
                borderSide: BorderSide.none,
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(18),
                borderSide: const BorderSide(color: Color(0xffdbeafe)),
              ),
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            ),
          ),
        ],
      ),
    );
  }
}

class _HeaderAction extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _HeaderAction({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      onPressed: onTap,
      icon: Icon(icon, size: 18),
      label: Text(label),
      style: OutlinedButton.styleFrom(
        foregroundColor: const Color(0xff1d4ed8),
        backgroundColor: Colors.white,
        side: const BorderSide(color: Color(0xffbfdbfe)),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      ),
    );
  }
}

class _SmallCountBadge extends StatelessWidget {
  final int total;

  const _SmallCountBadge({required this.total});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(
        color: const Color(0xff1d4ed8),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Text(
        '$total Requests',
        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900),
      ),
    );
  }
}

class _SummaryGrid extends StatelessWidget {
  final SubscriptionRequestSummary summary;

  const _SummaryGrid({required this.summary});

  @override
  Widget build(BuildContext context) {
    final cards = [
      _SummaryData('Pending Requests', '${summary.pending}',
          Icons.pending_actions_rounded, const Color(0xfff59e0b), '+ live'),
      _SummaryData('Approved Today', '${summary.approvedToday}',
          Icons.verified_rounded, const Color(0xff16a34a), '+ today'),
      _SummaryData('Rejected Today', '${summary.rejectedToday}',
          Icons.cancel_rounded, const Color(0xffef4444), 'today'),
      _SummaryData('Needs Review', '${summary.needsReview}',
          Icons.report_rounded, const Color(0xff7c3aed), 'manual'),
      _SummaryData('Pending Amount', 'Rs. ${summary.totalPendingAmount.round()}',
          Icons.account_balance_wallet_rounded, const Color(0xff0284c7), 'INR'),
      _SummaryData('This Month', '${summary.totalThisMonth}',
          Icons.calendar_month_rounded, const Color(0xff4f46e5), 'month'),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final maxWidth = constraints.maxWidth;
        final columns = maxWidth >= 860
            ? 3
            : maxWidth >= 520
                ? 2
                : 1;
        const spacing = 12.0;
        final cardWidth = (maxWidth - (spacing * (columns - 1))) / columns;

        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: [
            for (final card in cards)
              SizedBox(
                width: cardWidth,
                child: _SummaryCard(data: card),
              ),
          ],
        );
      },
    );
  }
}

class _SummaryData {
  final String title;
  final String value;
  final IconData icon;
  final Color color;
  final String trend;

  const _SummaryData(this.title, this.value, this.icon, this.color, this.trend);
}

class _SummaryCard extends StatelessWidget {
  final _SummaryData data;

  const _SummaryCard({required this.data});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: data.color.withValues(alpha: .22)),
        boxShadow: [
          BoxShadow(
            blurRadius: 16,
            offset: const Offset(0, 8),
            color: Colors.black.withValues(alpha: .04),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: data.color.withValues(alpha: .12),
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Icon(data.icon, color: data.color, size: 22),
              ),
              const Spacer(),
              _StatusPill(text: data.trend, color: data.color),
            ],
          ),
          const SizedBox(height: 16),
          Text(
            data.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Color(0xff475569),
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 5),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              data.value,
              style: const TextStyle(
                color: Color(0xff0f172a),
                fontSize: 25,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RequestCard extends StatelessWidget {
  final SubscriptionRequestModel request;
  final VoidCallback onTap;

  const _RequestCard({
    required this.request,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(22),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(22),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: const Color(0xffdbeafe)),
            boxShadow: [
              BoxShadow(
                blurRadius: 18,
                offset: const Offset(0, 8),
                color: Colors.black.withValues(alpha: .04),
              ),
            ],
          ),
          child: Column(
            children: [
              Row(
                children: [
                  _LogoBox(text: request.libraryName, url: request.libraryLogoUrl),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          request.libraryName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Color(0xff0f172a),
                            fontSize: 16,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '${request.ownerName} | ${request.ownerPhone}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Color(0xff64748b),
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                  _RequestStatusBadge(status: request.status),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _InfoChip(Icons.workspace_premium_rounded, request.planName),
                  _InfoChip(Icons.schedule_rounded, request.billingCycle),
                  _InfoChip(Icons.currency_rupee_rounded,
                      'Rs. ${request.finalAmount.round()}'),
                  if (request.hasCoupon)
                    _InfoChip(Icons.local_offer_rounded, request.couponCode),
                  _InfoChip(Icons.person_add_alt_rounded,
                      request.isNewOwner ? 'New user' : 'Old user'),
                ],
              ),
              if (request.warnings.isNotEmpty) ...[
                const SizedBox(height: 10),
                _WarningWrap(warnings: request.warnings),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _RequestsTable extends StatelessWidget {
  final List<SubscriptionRequestModel> requests;
  final String? selectedId;
  final ValueChanged<SubscriptionRequestModel> onSelect;

  const _RequestsTable({
    required this.requests,
    required this.selectedId,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0xffdbeafe)),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: DataTable(
          showCheckboxColumn: false,
          headingTextStyle: const TextStyle(
            color: Color(0xff475569),
            fontWeight: FontWeight.w900,
          ),
          columns: const [
            DataColumn(label: Text('Request')),
            DataColumn(label: Text('Library')),
            DataColumn(label: Text('Owner')),
            DataColumn(label: Text('Plan')),
            DataColumn(label: Text('Amount')),
            DataColumn(label: Text('Payment')),
            DataColumn(label: Text('Priority')),
            DataColumn(label: Text('Status')),
          ],
          rows: [
            for (final request in requests)
              DataRow(
                selected: selectedId == request.id,
                onSelectChanged: (_) => onSelect(request),
                cells: [
                  DataCell(Text(request.id)),
                  DataCell(Text(request.libraryName)),
                  DataCell(Text(request.ownerName)),
                  DataCell(Text('${request.planName} (${request.billingCycle})')),
                  DataCell(Text('Rs. ${request.finalAmount.round()}')),
                  DataCell(Text(request.paymentMethod)),
                  DataCell(_StatusPill(
                    text: request.priority,
                    color: _priorityColor(request.priority),
                  )),
                  DataCell(_RequestStatusBadge(status: request.status)),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class _RequestDetailsPanel extends StatefulWidget {
  final SubscriptionRequestModel request;
  final SubscriptionRequestsController controller;
  final VoidCallback onChanged;
  final bool compact;

  const _RequestDetailsPanel({
    required this.request,
    required this.controller,
    required this.onChanged,
    this.compact = false,
  });

  @override
  State<_RequestDetailsPanel> createState() => _RequestDetailsPanelState();
}

class _RequestDetailsPanelState extends State<_RequestDetailsPanel> {
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final request = widget.request;
    return ListView(
      padding: EdgeInsets.fromLTRB(16, widget.compact ? 0 : 16, 16, 112),
      children: [
        _DetailHeader(request: request),
        const SizedBox(height: 12),
        _WarningsCard(request: request),
        const SizedBox(height: 12),
        _DetailSection(
          title: 'Owner Details',
          icon: Icons.person_rounded,
          children: [
            _DetailRow('Owner', request.ownerName),
            _DetailRow('Phone', request.ownerPhone),
            _DetailRow('Email', request.ownerEmail),
            _DetailRow('Address', request.ownerAddress),
            _DetailRow('Registration', _dateText(request.ownerCreatedAt)),
            _DetailRow('Last Login', _dateText(request.lastLoginAt)),
          ],
        ),
        _DetailSection(
          title: 'Library Details',
          icon: Icons.local_library_rounded,
          children: [
            _DetailRow('Library', request.libraryName),
            _DetailRow('Library ID', request.libraryId),
            _DetailRow('Current Plan', request.currentPlanName),
            _DetailRow('Current Expiry', _dateText(request.currentPlanExpiry)),
            _DetailRow('Students', '${request.students}'),
            _DetailRow('Rooms / Seats',
                '${request.rooms} rooms | ${request.occupiedSeats}/${request.seats} seats'),
            _DetailRow('Shifts', '${request.shifts}'),
          ],
        ),
        _DetailSection(
          title: 'Requested Subscription',
          icon: Icons.workspace_premium_rounded,
          children: [
            _DetailRow('Requested Plan', request.planName),
            _DetailRow('Duration', request.billingCycle),
            _DetailRow('Original Price', 'Rs. ${request.originalAmount.round()}'),
            _DetailRow('Discount', 'Rs. ${request.discountAmount.round()}'),
            _DetailRow('Final Amount', 'Rs. ${request.finalAmount.round()}'),
            _DetailRow('Coupon',
                request.hasCoupon ? request.couponCode : 'No coupon applied'),
            _DetailRow('New / Old', request.isNewOwner ? 'New user' : 'Old user'),
            _DetailRow(
                'Previous Plan', request.hasPreviousPlan ? 'Yes' : 'No'),
          ],
        ),
        _DetailSection(
          title: 'Payment Verification',
          icon: Icons.payments_rounded,
          children: [
            if (request.paymentScreenshotUrl.isNotEmpty)
              _ScreenshotPreview(url: request.paymentScreenshotUrl),
            _DetailRow('Method', request.paymentMethod),
            _DetailRow('Transaction ID', request.transactionId),
            _DetailRow('Paid Amount', 'Rs. ${request.paidAmount.round()}'),
            _DetailRow('Payment Date', _dateText(request.paymentDate)),
            _DetailRow('Notes', request.paymentNotes),
            _DetailRow('Amount Check',
                request.hasAmountMismatch ? 'Amount mismatch' : 'Looks ok'),
            _DetailRow('Screenshot',
                request.paymentScreenshotUrl.isEmpty ? 'Missing' : 'Available'),
          ],
        ),
        _DetailSection(
          title: 'Activity Timeline',
          icon: Icons.timeline_rounded,
          children: [
            if (request.timeline.isEmpty)
              const _DetailRow('Request', 'Submitted by owner')
            else
              for (final item in request.timeline)
                _DetailRow(
                  (item['title'] ?? item['type'] ?? 'Activity').toString(),
                  (item['message'] ?? '').toString(),
                ),
          ],
        ),
        const SizedBox(height: 10),
        if (request.isPending)
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              _ActionButton(
                label: 'Approve',
                icon: Icons.verified_rounded,
                color: const Color(0xff16a34a),
                busy: _busy,
                onTap: _approve,
              ),
              _ActionButton(
                label: 'Reject',
                icon: Icons.close_rounded,
                color: const Color(0xffef4444),
                busy: _busy,
                onTap: _reject,
              ),
              _ActionButton(
                label: 'Needs Review',
                icon: Icons.report_rounded,
                color: const Color(0xff7c3aed),
                busy: _busy,
                onTap: _needsReview,
              ),
              _ActionButton(
                label: 'Call Owner',
                icon: Icons.call_rounded,
                color: const Color(0xff0284c7),
                busy: _busy,
                onTap: () => _copyContact('Phone', widget.request.ownerPhone),
              ),
              _ActionButton(
                label: 'WhatsApp',
                icon: Icons.chat_rounded,
                color: const Color(0xff16a34a),
                busy: _busy,
                onTap: () =>
                    _copyContact('WhatsApp', widget.request.ownerPhone),
              ),
            ],
          ),
      ],
    );
  }

  void _copyContact(String label, String value) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('$label: ${value.trim().isEmpty ? '-' : value}')),
    );
  }

  Future<void> _approve() async {
    final input = await showDialog<SubscriptionApprovalInput>(
      context: context,
      builder: (_) => _ApproveDialog(request: widget.request),
    );
    if (input == null || _busy) return;

    setState(() => _busy = true);
    try {
      await widget.controller.approveRequest(
        request: widget.request,
        input: input,
      );
      widget.onChanged();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Subscription approved.')),
        );
        Navigator.of(context).maybePop();
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(friendlyErrorMessage(error, fallback: 'Approve failed.'))),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _reject() async {
    final input = await showDialog<SubscriptionRejectInput>(
      context: context,
      builder: (_) => const _RejectDialog(),
    );
    if (input == null || _busy) return;

    setState(() => _busy = true);
    try {
      await widget.controller.rejectRequest(
        request: widget.request,
        input: input,
      );
      widget.onChanged();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Subscription request rejected.')),
        );
        Navigator.of(context).maybePop();
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(friendlyErrorMessage(error, fallback: 'Reject failed.'))),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _needsReview() async {
    final note = await showDialog<String>(
      context: context,
      builder: (_) => const _NeedsReviewDialog(),
    );
    if (note == null || note.trim().isEmpty || _busy) return;

    setState(() => _busy = true);
    try {
      await widget.controller.markNeedsReview(
        request: widget.request,
        note: note,
      );
      widget.onChanged();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Request marked as needs review.')),
        );
        Navigator.of(context).maybePop();
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(friendlyErrorMessage(error, fallback: 'Update failed.'))),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
}

class _DetailHeader extends StatelessWidget {
  final SubscriptionRequestModel request;

  const _DetailHeader({required this.request});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xff1d4ed8), Color(0xff0891b2)],
        ),
        borderRadius: BorderRadius.circular(24),
      ),
      child: Row(
        children: [
          _LogoBox(text: request.libraryName, url: request.libraryLogoUrl),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  request.libraryName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 19,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${request.planName} | Rs. ${request.finalAmount.round()}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xffdbeafe),
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ),
          _RequestStatusBadge(status: request.status),
        ],
      ),
    );
  }
}

class _DetailSection extends StatelessWidget {
  final String title;
  final IconData icon;
  final List<Widget> children;

  const _DetailSection({
    required this.title,
    required this.icon,
    required this.children,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0xffdbeafe)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: const Color(0xff1d4ed8)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    color: Color(0xff0f172a),
                    fontSize: 18,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ...children,
        ],
      ),
    );
  }
}

class _ScreenshotPreview extends StatelessWidget {
  final String url;

  const _ScreenshotPreview({required this.url});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () {
          showDialog<void>(
            context: context,
            builder: (_) => Dialog(
              insetPadding: const EdgeInsets.all(18),
              child: InteractiveViewer(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: Image.network(url, fit: BoxFit.contain),
                ),
              ),
            ),
          );
        },
        child: Container(
          height: 150,
          decoration: BoxDecoration(
            color: const Color(0xffeff6ff),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xffbfdbfe)),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: Image.network(
              url,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => const Center(
                child: Text(
                  'Screenshot could not be loaded',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  final String label;
  final String value;

  const _DetailRow(this.label, this.value);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 128,
            child: Text(
              label,
              style: const TextStyle(
                color: Color(0xff64748b),
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value.trim().isEmpty ? '-' : value,
              style: const TextStyle(
                color: Color(0xff0f172a),
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _WarningsCard extends StatelessWidget {
  final SubscriptionRequestModel request;

  const _WarningsCard({required this.request});

  @override
  Widget build(BuildContext context) {
    if (request.warnings.isEmpty) {
      return const SizedBox.shrink();
    }
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xfffffbeb),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xfffde68a)),
      ),
      child: _WarningWrap(warnings: request.warnings),
    );
  }
}

class _WarningWrap extends StatelessWidget {
  final List<String> warnings;

  const _WarningWrap({required this.warnings});

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final warning in warnings)
          _InfoChip(Icons.warning_amber_rounded, warning,
              color: const Color(0xffd97706)),
      ],
    );
  }
}

class _ApproveDialog extends StatefulWidget {
  final SubscriptionRequestModel request;

  const _ApproveDialog({required this.request});

  @override
  State<_ApproveDialog> createState() => _ApproveDialogState();
}

class _ApproveDialogState extends State<_ApproveDialog> {
  late DateTime _startDate;
  late DateTime _endDate;
  final TextEditingController _bonusController = TextEditingController(text: '0');
  final TextEditingController _discountController = TextEditingController();
  final TextEditingController _noteController = TextEditingController();
  bool _notifyUser = true;
  bool _sendPush = true;
  bool _sendEmail = false;
  bool _sendWhatsapp = false;

  @override
  void initState() {
    super.initState();
    _startDate = DateTime.now();
    _endDate = _startDate.add(
      Duration(days: (widget.request.durationMonths <= 0
              ? 1
              : widget.request.durationMonths) *
          30),
    );
    _discountController.text = widget.request.discountAmount.round().toString();
  }

  @override
  void dispose() {
    _bonusController.dispose();
    _discountController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Approve Subscription'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _DialogInfo('Plan', widget.request.planName),
            _DialogInfo('Amount', 'Rs. ${widget.request.finalAmount.round()}'),
            _DialogTextField(
              controller: _bonusController,
              label: 'Bonus Days',
              keyboardType: TextInputType.number,
            ),
            _DialogTextField(
              controller: _discountController,
              label: 'Discount',
              keyboardType: TextInputType.number,
            ),
            _DialogTextField(
              controller: _noteController,
              label: 'Internal Note',
              maxLines: 3,
            ),
            SwitchListTile(
              value: _notifyUser,
              onChanged: (value) => setState(() => _notifyUser = value),
              title: const Text('Notify User'),
            ),
            CheckboxListTile(
              value: _sendPush,
              onChanged: _notifyUser
                  ? (value) => setState(() => _sendPush = value == true)
                  : null,
              title: const Text('Send Push Notification'),
            ),
            CheckboxListTile(
              value: _sendEmail,
              onChanged: _notifyUser
                  ? (value) => setState(() => _sendEmail = value == true)
                  : null,
              title: const Text('Send Email'),
            ),
            CheckboxListTile(
              value: _sendWhatsapp,
              onChanged: _notifyUser
                  ? (value) => setState(() => _sendWhatsapp = value == true)
                  : null,
              title: const Text('Send WhatsApp'),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton.icon(
          onPressed: () {
            final bonus = int.tryParse(_bonusController.text.trim()) ?? 0;
            final discount =
                double.tryParse(_discountController.text.trim()) ?? 0;
            Navigator.pop(
              context,
              SubscriptionApprovalInput(
                startDate: _startDate,
                endDate: _endDate.add(Duration(days: bonus)),
                bonusDays: bonus,
                discount: discount,
                note: _noteController.text.trim(),
                notifyUser: _notifyUser,
                sendPush: _sendPush,
                sendEmail: _sendEmail,
                sendWhatsapp: _sendWhatsapp,
              ),
            );
          },
          icon: const Icon(Icons.verified_rounded),
          label: const Text('Confirm Approval'),
        ),
      ],
    );
  }
}

class _RejectDialog extends StatefulWidget {
  const _RejectDialog();

  @override
  State<_RejectDialog> createState() => _RejectDialogState();
}

class _RejectDialogState extends State<_RejectDialog> {
  final TextEditingController _reasonController = TextEditingController();
  final TextEditingController _messageController = TextEditingController();
  bool _notifyUser = true;
  bool _sendEmail = false;
  bool _sendWhatsapp = false;

  @override
  void dispose() {
    _reasonController.dispose();
    _messageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Reject Request'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _DialogTextField(
              controller: _reasonController,
              label: 'Reject Reason',
              maxLines: 2,
            ),
            _DialogTextField(
              controller: _messageController,
              label: 'Custom Message',
              maxLines: 3,
            ),
            SwitchListTile(
              value: _notifyUser,
              onChanged: (value) => setState(() => _notifyUser = value),
              title: const Text('Notify User'),
            ),
            CheckboxListTile(
              value: _sendEmail,
              onChanged: _notifyUser
                  ? (value) => setState(() => _sendEmail = value == true)
                  : null,
              title: const Text('Send Email'),
            ),
            CheckboxListTile(
              value: _sendWhatsapp,
              onChanged: _notifyUser
                  ? (value) => setState(() => _sendWhatsapp = value == true)
                  : null,
              title: const Text('Send WhatsApp'),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            Navigator.pop(
              context,
              SubscriptionRejectInput(
                reason: _reasonController.text.trim(),
                message: _messageController.text.trim(),
                notifyUser: _notifyUser,
                sendEmail: _sendEmail,
                sendWhatsapp: _sendWhatsapp,
              ),
            );
          },
          child: const Text('Reject'),
        ),
      ],
    );
  }
}

class _NeedsReviewDialog extends StatefulWidget {
  const _NeedsReviewDialog();

  @override
  State<_NeedsReviewDialog> createState() => _NeedsReviewDialogState();
}

class _NeedsReviewDialogState extends State<_NeedsReviewDialog> {
  final TextEditingController _noteController = TextEditingController();

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Needs Review'),
      content: _DialogTextField(
        controller: _noteController,
        label: 'Internal Note',
        maxLines: 4,
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _noteController.text.trim()),
          child: const Text('Save'),
        ),
      ],
    );
  }
}

class _FilterSheet extends StatefulWidget {
  final String? status;
  final String plan;
  final String payment;
  final String date;
  final void Function(String? status, String plan, String payment, String date)
      onApply;

  const _FilterSheet({
    required this.status,
    required this.plan,
    required this.payment,
    required this.date,
    required this.onApply,
  });

  @override
  State<_FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends State<_FilterSheet> {
  late String? _status = widget.status;
  late String _plan = widget.plan;
  late String _payment = widget.payment;
  late String _date = widget.date;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.fromLTRB(
        18,
        18,
        18,
        MediaQuery.paddingOf(context).bottom + 18,
      ),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Filter Requests',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900),
            ),
            const SizedBox(height: 14),
            _DropdownField<String?>(
              label: 'Status',
              value: _status,
              items: const <String?>[
                null,
                'pending',
                'approved',
                'rejected',
                'needs_review',
              ],
              labelBuilder: (value) => value == null ? 'All' : value,
              onChanged: (value) => setState(() => _status = value),
            ),
            _DropdownField<String>(
              label: 'Plan',
              value: _plan,
              items: const ['', 'Free Trial', 'Basic', 'Standard', 'Premium', 'Enterprise'],
              labelBuilder: (value) => value.isEmpty ? 'All' : value,
              onChanged: (value) => setState(() => _plan = value ?? ''),
            ),
            _DropdownField<String>(
              label: 'Payment Method',
              value: _payment,
              items: const ['', 'upi', 'bank transfer', 'cash', 'razorpay', 'phonepe'],
              labelBuilder: (value) => value.isEmpty ? 'All' : value,
              onChanged: (value) => setState(() => _payment = value ?? ''),
            ),
            _DropdownField<String>(
              label: 'Date',
              value: _date,
              items: const ['', 'today', 'yesterday', 'last_7_days', 'this_month'],
              labelBuilder: (value) => value.isEmpty ? 'All' : value,
              onChanged: (value) => setState(() => _date = value ?? ''),
            ),
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              height: 52,
              child: FilledButton.icon(
                onPressed: () {
                  widget.onApply(_status, _plan, _payment, _date);
                  Navigator.pop(context);
                },
                icon: const Icon(Icons.check_rounded),
                label: const Text('Apply Filters'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DropdownField<T> extends StatelessWidget {
  final String label;
  final T value;
  final List<T> items;
  final String Function(T value) labelBuilder;
  final ValueChanged<T?> onChanged;

  const _DropdownField({
    required this.label,
    required this.value,
    required this.items,
    required this.labelBuilder,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: DropdownButtonFormField<T>(
        value: value,
        decoration: InputDecoration(
          labelText: label,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
        ),
        items: [
          for (final item in items)
            DropdownMenuItem<T>(
              value: item,
              child: Text(labelBuilder(item)),
            ),
        ],
        onChanged: onChanged,
      ),
    );
  }
}

class _DialogTextField extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final int maxLines;
  final TextInputType? keyboardType;

  const _DialogTextField({
    required this.controller,
    required this.label,
    this.maxLines = 1,
    this.keyboardType,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextField(
        controller: controller,
        maxLines: maxLines,
        keyboardType: keyboardType,
        decoration: InputDecoration(
          labelText: label,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
        ),
      ),
    );
  }
}

class _DialogInfo extends StatelessWidget {
  final String label;
  final String value;

  const _DialogInfo(this.label, this.value);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
          Text(value, style: const TextStyle(fontWeight: FontWeight.w900)),
        ],
      ),
    );
  }
}

class _ActionButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final Color color;
  final bool busy;
  final VoidCallback onTap;

  const _ActionButton({
    required this.label,
    required this.icon,
    required this.color,
    required this.busy,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return FilledButton.icon(
      onPressed: busy ? null : onTap,
      icon: Icon(icon),
      label: Text(label),
      style: FilledButton.styleFrom(
        backgroundColor: color,
        foregroundColor: Colors.white,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      ),
    );
  }
}

class _RequestStatusBadge extends StatelessWidget {
  final String status;

  const _RequestStatusBadge({required this.status});

  @override
  Widget build(BuildContext context) {
    final color = switch (status) {
      'approved' => const Color(0xff16a34a),
      'rejected' => const Color(0xffef4444),
      'needs_review' => const Color(0xff7c3aed),
      _ => const Color(0xfff59e0b),
    };
    return _StatusPill(text: status.replaceAll('_', ' '), color: color);
  }
}

class _StatusPill extends StatelessWidget {
  final String text;
  final Color color;

  const _StatusPill({required this.text, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: color,
          fontSize: 11,
          fontWeight: FontWeight.w900,
        ),
      ),
    );
  }
}

class _InfoChip extends StatelessWidget {
  final IconData icon;
  final String text;
  final Color color;

  const _InfoChip(
    this.icon,
    this.text, {
    this.color = const Color(0xff1d4ed8),
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .10),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 5),
          Text(
            text,
            style: TextStyle(
              color: color,
              fontSize: 12,
              fontWeight: FontWeight.w900,
            ),
          ),
        ],
      ),
    );
  }
}

class _LogoBox extends StatelessWidget {
  final String text;
  final String url;

  const _LogoBox({required this.text, required this.url});

  @override
  Widget build(BuildContext context) {
    final letter = text.trim().isEmpty ? 'L' : text.trim()[0].toUpperCase();
    return Container(
      width: 50,
      height: 50,
      decoration: BoxDecoration(
        color: const Color(0xffdbeafe),
        borderRadius: BorderRadius.circular(17),
      ),
      child: url.isEmpty
          ? Center(
              child: Text(
                letter,
                style: const TextStyle(
                  color: Color(0xff1d4ed8),
                  fontWeight: FontWeight.w900,
                  fontSize: 18,
                ),
              ),
            )
          : ClipRRect(
              borderRadius: BorderRadius.circular(17),
              child: Image.network(url, fit: BoxFit.cover),
            ),
    );
  }
}

class _SideEmptyState extends StatelessWidget {
  const _SideEmptyState();

  @override
  Widget build(BuildContext context) {
    return Container(
      alignment: Alignment.center,
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: const Color(0xffdbeafe)),
      ),
      child: const Text(
        'Select a request to view details.',
        style: TextStyle(fontWeight: FontWeight.w800),
      ),
    );
  }
}

class _SkeletonList extends StatelessWidget {
  const _SkeletonList();

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (var i = 0; i < 5; i++)
          Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: const Color(0xffdbeafe)),
            ),
            child: const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _SkeletonLine(widthFactor: .55),
                SizedBox(height: 12),
                _SkeletonLine(widthFactor: .85),
                SizedBox(height: 12),
                _SkeletonLine(widthFactor: .35),
              ],
            ),
          ),
      ],
    );
  }
}

class _SkeletonLine extends StatelessWidget {
  final double widthFactor;

  const _SkeletonLine({required this.widthFactor});

  @override
  Widget build(BuildContext context) {
    return FractionallySizedBox(
      widthFactor: widthFactor,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 7),
        decoration: BoxDecoration(
          color: const Color(0xffe0f2fe),
          borderRadius: BorderRadius.circular(999),
        ),
      ),
    );
  }
}

class _EmptyRequestsState extends StatelessWidget {
  const _EmptyRequestsState();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(28),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: const Color(0xffdbeafe)),
      ),
      child: const Column(
        children: [
          Icon(Icons.inbox_rounded, color: Color(0xff1d4ed8), size: 42),
          SizedBox(height: 10),
          Text(
            'No Pending Subscription Requests',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Color(0xff0f172a),
              fontSize: 18,
              fontWeight: FontWeight.w900,
            ),
          ),
        ],
      ),
    );
  }
}

class _ErrorState extends StatelessWidget {
  final VoidCallback onRetry;
  final String? message;

  const _ErrorState({
    required this.onRetry,
    this.message,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: const Color(0xffffcaca)),
      ),
      child: Column(
        children: [
          const Icon(Icons.error_outline_rounded,
              color: Color(0xffef4444), size: 40),
          const SizedBox(height: 10),
          const Text(
            'Requests could not be loaded.',
            style: TextStyle(fontWeight: FontWeight.w900),
          ),
          if (message != null && message!.trim().isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              message!,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Color(0xff64748b),
                fontSize: 12,
                height: 1.35,
              ),
            ),
          ],
          const SizedBox(height: 12),
          FilledButton(onPressed: onRetry, child: const Text('Retry')),
        ],
      ),
    );
  }
}

Color _priorityColor(String priority) {
  final clean = priority.toLowerCase();
  if (clean == 'high') return const Color(0xffef4444);
  if (clean == 'urgent') return const Color(0xff7c3aed);
  return const Color(0xff0284c7);
}

String _dateText(DateTime? date) {
  if (date == null) return '-';
  return '${date.day.toString().padLeft(2, '0')}/'
      '${date.month.toString().padLeft(2, '0')}/'
      '${date.year}';
}
