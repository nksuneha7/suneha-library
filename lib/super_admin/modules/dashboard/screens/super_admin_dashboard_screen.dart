import 'package:flutter/material.dart';

import '../controllers/dashboard_controller.dart';
import '../models/dashboard_stats_model.dart';
import '../widgets/dashboard_header.dart';

class SuperAdminDashboardScreen extends StatefulWidget {
  final VoidCallback? onMenuTap;

  const SuperAdminDashboardScreen({
    super.key,
    this.onMenuTap,
  });

  @override
  State<SuperAdminDashboardScreen> createState() =>
      _SuperAdminDashboardScreenState();
}

class _SuperAdminDashboardScreenState extends State<SuperAdminDashboardScreen> {
  final DashboardController _controller = DashboardController();
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  String _quickRange = 'Month';
  String _financeRange = 'Month';
  String _subscriptionRange = 'Month';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final horizontalPadding = width < 420 ? 16.0 : 22.0;

    return Scaffold(
      backgroundColor: const Color(0xfff7f5ff),
      body: StreamBuilder<DashboardStatsModel>(
        stream: _controller.watchStats(),
        builder: (context, statsSnapshot) {
          final stats = statsSnapshot.data ?? DashboardStatsModel.empty();

          return StreamBuilder<List<RecentPaymentModel>>(
            stream: _controller.watchRecentPayments(),
            builder: (context, paymentsSnapshot) {
              final payments = paymentsSnapshot.data ?? const [];

              return StreamBuilder<List<RecentOwnerModel>>(
                stream: _controller.watchRecentOwners(),
                builder: (context, ownersSnapshot) {
                  final owners = ownersSnapshot.data ?? const [];

                  return CustomScrollView(
                    slivers: [
                      SliverToBoxAdapter(
                        child: DashboardHeader(
                          onMenuTap: widget.onMenuTap,
                          onAlertsTap: _showAlertsSheet,
                          searchController: _searchController,
                          onSearchChanged: (value) {
                            setState(() => _searchQuery = value);
                          },
                        ),
                      ),
                      SliverPadding(
                        padding: EdgeInsets.fromLTRB(
                          horizontalPadding,
                          10,
                          horizontalPadding,
                          120,
                        ),
                        sliver: SliverList(
                          delegate: SliverChildListDelegate.fixed(
                            [
                              _DashboardContent(
                                stats: stats,
                                payments: payments,
                                owners: owners,
                                searchQuery: _searchQuery,
                                quickRange: _quickRange,
                                financeRange: _financeRange,
                                subscriptionRange: _subscriptionRange,
                                onQuickRangeChanged: (value) {
                                  setState(() => _quickRange = value);
                                },
                                onFinanceRangeChanged: (value) {
                                  setState(() => _financeRange = value);
                                },
                                onSubscriptionRangeChanged: (value) {
                                  setState(() => _subscriptionRange = value);
                                },
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  );
                },
              );
            },
          );
        },
      ),
    );
  }

  void _showAlertsSheet() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => const _AlertsSheet(),
    );
  }
}

class _DashboardContent extends StatelessWidget {
  final DashboardStatsModel stats;
  final List<RecentPaymentModel> payments;
  final List<RecentOwnerModel> owners;
  final String searchQuery;
  final String quickRange;
  final String financeRange;
  final String subscriptionRange;
  final ValueChanged<String> onQuickRangeChanged;
  final ValueChanged<String> onFinanceRangeChanged;
  final ValueChanged<String> onSubscriptionRangeChanged;

  const _DashboardContent({
    required this.stats,
    required this.payments,
    required this.owners,
    required this.searchQuery,
    required this.quickRange,
    required this.financeRange,
    required this.subscriptionRange,
    required this.onQuickRangeChanged,
    required this.onFinanceRangeChanged,
    required this.onSubscriptionRangeChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sectionTitle(
          'Quick Summary',
          value: quickRange,
          onChanged: onQuickRangeChanged,
        ),
        _DashboardMetricGrid(
          items: [
            _MetricItem(
              title: 'Total Libraries',
              value: _formatInt(stats.totalLibraries),
              icon: Icons.local_library_rounded,
              color: const Color(0xff3b82f6),
            ),
            _MetricItem(
              title: 'Active Libraries',
              value: _formatInt(stats.activeLibraries),
              icon: Icons.verified_rounded,
              color: const Color(0xff16a34a),
            ),
            _MetricItem(
              title: 'Trial Libraries',
              value: _formatInt(stats.trialLibraries),
              icon: Icons.timer_rounded,
              color: const Color(0xfff59e0b),
            ),
            _MetricItem(
              title: 'Blocked Libraries',
              value: _formatInt(stats.blockedLibraries),
              icon: Icons.block_rounded,
              color: const Color(0xffef4444),
            ),
            _MetricItem(
              title: 'Total Owners',
              value: _formatInt(stats.totalOwners),
              icon: Icons.groups_rounded,
              color: const Color(0xff7c3aed),
            ),
            _MetricItem(
              title: 'Expiring Soon',
              value: _formatInt(stats.expiringSoon),
              icon: Icons.event_busy_rounded,
              color: const Color(0xfff97316),
            ),
          ],
        ),
        const SizedBox(height: 22),
        _sectionTitle(
          'Finance Summary',
          value: financeRange,
          onChanged: onFinanceRangeChanged,
        ),
        _DashboardMetricGrid(
          items: [
            _MetricItem(
              title: 'Total Revenue',
              value: _formatMoney(stats.totalRevenue),
              icon: Icons.account_balance_wallet_rounded,
              color: const Color(0xff2563eb),
            ),
            _MetricItem(
              title: 'Monthly Revenue',
              value: _formatMoney(stats.monthlyRevenue),
              icon: Icons.calendar_month_rounded,
              color: const Color(0xff16a34a),
            ),
            _MetricItem(
              title: 'Today Revenue',
              value: _formatMoney(stats.todayRevenue),
              icon: Icons.today_rounded,
              color: const Color(0xff0ea5e9),
            ),
            _MetricItem(
              title: 'Pending Payments',
              value: _formatMoney(stats.pendingPayments),
              icon: Icons.pending_actions_rounded,
              color: const Color(0xfff59e0b),
            ),
            _MetricItem(
              title: 'Failed Payments',
              value: _formatMoney(stats.failedPayments),
              icon: Icons.error_outline_rounded,
              color: const Color(0xffef4444),
            ),
            _MetricItem(
              title: 'Refunds',
              value: _formatMoney(stats.refunds),
              icon: Icons.undo_rounded,
              color: const Color(0xff64748b),
            ),
          ],
        ),
        const SizedBox(height: 22),
        _sectionTitle(
          'Subscription Summary',
          value: subscriptionRange,
          onChanged: onSubscriptionRangeChanged,
        ),
        _DashboardMetricGrid(
          items: [
            _MetricItem(
              title: 'Active Subs',
              value: _formatInt(stats.activeSubscriptions),
              icon: Icons.workspace_premium_rounded,
              color: const Color(0xff16a34a),
            ),
            _MetricItem(
              title: 'Expired Subs',
              value: _formatInt(stats.expiredSubscriptions),
              icon: Icons.event_busy_rounded,
              color: const Color(0xffef4444),
            ),
            _MetricItem(
              title: 'Trial Subs',
              value: _formatInt(stats.trialSubscriptions),
              icon: Icons.schedule_rounded,
              color: const Color(0xfff59e0b),
            ),
            _MetricItem(
              title: 'Cancelled Subs',
              value: _formatInt(stats.cancelledSubscriptions),
              icon: Icons.cancel_rounded,
              color: const Color(0xff64748b),
            ),
            _MetricItem(
              title: 'Renewals Today',
              value: _formatInt(stats.renewalsDueToday),
              icon: Icons.notification_important_rounded,
              color: const Color(0xff7c3aed),
            ),
            _MetricItem(
              title: 'Expiring in 7 Days',
              value: _formatInt(stats.expiringIn7Days),
              icon: Icons.date_range_rounded,
              color: const Color(0xfff97316),
            ),
          ],
        ),
        const SizedBox(height: 22),
        _RecentActivityCard(
          payments: payments,
          owners: owners,
          query: searchQuery,
        ),
      ],
    );
  }

  Widget _sectionTitle(
    String title, {
    required String value,
    required ValueChanged<String> onChanged,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Color(0xff0f1b52),
                fontSize: 20,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
          _RangeDropdown(value: value, onChanged: onChanged),
        ],
      ),
    );
  }
}

class _RangeDropdown extends StatelessWidget {
  final String value;
  final ValueChanged<String> onChanged;

  const _RangeDropdown({
    required this.value,
    required this.onChanged,
  });

  static const values = ['Month', 'Week', 'Today', 'Yearly'];

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 38,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xffe5e7eb)),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: value,
          icon: const Icon(
            Icons.keyboard_arrow_down_rounded,
            color: Color(0xff7c3aed),
            size: 20,
          ),
          style: const TextStyle(
            color: Color(0xff0f1b52),
            fontSize: 12,
            fontWeight: FontWeight.w800,
          ),
          items: values.map((item) {
            return DropdownMenuItem<String>(
              value: item,
              child: Text(item),
            );
          }).toList(),
          onChanged: (item) {
            if (item != null) {
              onChanged(item);
            }
          },
        ),
      ),
    );
  }
}

class _DashboardMetricGrid extends StatelessWidget {
  final List<_MetricItem> items;

  const _DashboardMetricGrid({required this.items});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final spacing = constraints.maxWidth < 360 ? 7.0 : 9.0;
        final columns = constraints.maxWidth >= 300 ? 3 : 2;
        final itemWidth =
            (constraints.maxWidth - (spacing * (columns - 1))) / columns;
        final itemHeight = constraints.maxWidth < 360 ? 118.0 : 124.0;

        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: [
            for (final item in items)
              SizedBox(
                width: itemWidth,
                height: itemHeight,
                child: _DashboardMetricCard(item: item),
              ),
          ],
        );
      },
    );
  }
}

class _DashboardMetricCard extends StatelessWidget {
  final _MetricItem item;

  const _DashboardMetricCard({required this.item});

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final isSmall = width < 370;

    return Container(
      padding: EdgeInsets.all(isSmall ? 8 : 9),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: item.color.withValues(alpha: 0.16)),
        boxShadow: [
          BoxShadow(
            blurRadius: 18,
            offset: const Offset(0, 8),
            color: Colors.black.withValues(alpha: 0.05),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: isSmall ? 34 : 38,
            height: isSmall ? 34 : 38,
            decoration: BoxDecoration(
              color: item.color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Icon(item.icon, color: item.color, size: isSmall ? 18 : 20),
          ),
          const SizedBox(height: 8),
          Text(
            item.title,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: const Color(0xff475569),
              fontSize: isSmall ? 9.5 : 10.5,
              fontWeight: FontWeight.w800,
              height: 1.15,
            ),
          ),
          const SizedBox(height: 8),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              item.value,
              style: TextStyle(
                color: const Color(0xff0f1b52),
                fontSize: isSmall ? 20 : 22,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MetricItem {
  final String title;
  final String value;
  final IconData icon;
  final Color color;

  const _MetricItem({
    required this.title,
    required this.value,
    required this.icon,
    required this.color,
  });
}

class _RecentActivityCard extends StatelessWidget {
  final List<RecentPaymentModel> payments;
  final List<RecentOwnerModel> owners;
  final String query;

  const _RecentActivityCard({
    required this.payments,
    required this.owners,
    required this.query,
  });

  @override
  Widget build(BuildContext context) {
    final activities = <_ActivityItem>[
      ...payments.map(
        (payment) => _ActivityItem(
          title: payment.ownerName,
          subtitle: '${payment.planName} subscription - ${payment.status}',
          trailing: _formatMoney(payment.finalAmount),
          date: payment.paidAt,
          icon: Icons.payments_rounded,
          color: _statusColor(payment.status),
        ),
      ),
      ...owners.map(
        (owner) => _ActivityItem(
          title: owner.libraryName,
          subtitle: 'Owner ${owner.ownerName} joined',
          trailing: owner.status,
          date: owner.createdAt,
          icon: Icons.local_library_rounded,
          color: const Color(0xff2563eb),
        ),
      ),
    ]..sort((a, b) {
        final ad = a.date ?? DateTime.fromMillisecondsSinceEpoch(0);
        final bd = b.date ?? DateTime.fromMillisecondsSinceEpoch(0);
        return bd.compareTo(ad);
      });

    final cleanQuery = query.trim().toLowerCase();
    final filtered = cleanQuery.isEmpty
        ? activities
        : activities.where((item) {
            return '${item.title} ${item.subtitle} ${item.trailing}'
                .toLowerCase()
                .contains(cleanQuery);
          }).toList();
    final visible = filtered.take(6).toList();

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: const Color(0xffe5e7eb)),
        boxShadow: [
          BoxShadow(
            blurRadius: 18,
            offset: const Offset(0, 8),
            color: Colors.black.withValues(alpha: 0.05),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Recent Activity',
            style: TextStyle(
              color: Color(0xff0f1b52),
              fontSize: 20,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 12),
          if (visible.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 18),
              child: Center(
                child: Text(
                  'No recent activity found.',
                  style: TextStyle(
                    color: Color(0xff64748b),
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            )
          else
            for (final item in visible) _ActivityTile(item: item),
        ],
      ),
    );
  }
}

class _ActivityTile extends StatelessWidget {
  final _ActivityItem item;

  const _ActivityTile({required this.item});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xfff8fafc),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xffe2e8f0)),
      ),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: item.color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(15),
            ),
            child: Icon(item.icon, color: item.color),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xff0f172a),
                    fontSize: 15,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  item.subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xff64748b),
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            item.trailing,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: item.color,
              fontSize: 12,
              fontWeight: FontWeight.w900,
            ),
          ),
        ],
      ),
    );
  }
}

class _ActivityItem {
  final String title;
  final String subtitle;
  final String trailing;
  final DateTime? date;
  final IconData icon;
  final Color color;

  const _ActivityItem({
    required this.title,
    required this.subtitle,
    required this.trailing,
    required this.date,
    required this.icon,
    required this.color,
  });
}

class _AlertsSheet extends StatelessWidget {
  const _AlertsSheet();

  @override
  Widget build(BuildContext context) {
    final bottomPadding = MediaQuery.paddingOf(context).bottom;

    return DraggableScrollableSheet(
      initialChildSize: 0.82,
      minChildSize: 0.45,
      maxChildSize: 0.95,
      builder: (context, controller) {
        return Container(
          padding: EdgeInsets.fromLTRB(16, 12, 16, 16 + bottomPadding),
          decoration: const BoxDecoration(
            color: Color(0xfff8f7ff),
            borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
          ),
          child: Column(
            children: [
              Container(
                width: 46,
                height: 5,
                decoration: BoxDecoration(
                  color: const Color(0xffcbd5e1),
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: const Color(0xffede9fe),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: const Icon(
                      Icons.notifications_active_rounded,
                      color: Color(0xff7c3aed),
                    ),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Super Admin Alerts',
                          style: TextStyle(
                            color: Color(0xff0f1b52),
                            fontSize: 20,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        Text(
                          'Subscription, payments, login and support alerts',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: Color(0xff64748b),
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Expanded(
                child: ListView(
                  controller: controller,
                  children: const [
                    _AlertGroup(
                      title: 'Subscription Alerts',
                      icon: Icons.workspace_premium_rounded,
                      color: Color(0xffef4444),
                      items: [
                        'Subscription has expired.',
                        'Subscription expires today.',
                        'Subscription expires in the next 3 days.',
                        'Trial is about to expire.',
                        'Renewal payment is pending.',
                      ],
                    ),
                    _AlertGroup(
                      title: 'Payment Alerts',
                      icon: Icons.payments_rounded,
                      color: Color(0xff16a34a),
                      items: [
                        'Naya payment receive hua.',
                        'Payment failed.',
                        'Refund hua.',
                      ],
                    ),
                    _AlertGroup(
                      title: 'Library Alerts',
                      icon: Icons.local_library_rounded,
                      color: Color(0xff2563eb),
                      items: [
                        'Nayi library register hui.',
                        'Library block hui.',
                        'Library unblock hui.',
                        'Owner ne profile complete ki.',
                      ],
                    ),
                    _AlertGroup(
                      title: 'Device/Login Alerts',
                      icon: Icons.devices_rounded,
                      color: Color(0xfff59e0b),
                      items: [
                        'Naye device se login.',
                        'Suspicious login.',
                        'Too many login attempts.',
                      ],
                    ),
                    _AlertGroup(
                      title: 'System Alerts',
                      icon: Icons.settings_suggest_rounded,
                      color: Color(0xff64748b),
                      items: [
                        'Naya app version available.',
                        'Firebase storage limit high.',
                        'Backup failed.',
                        'Server maintenance required.',
                      ],
                    ),
                    _AlertGroup(
                      title: 'Support Alerts',
                      icon: Icons.support_agent_rounded,
                      color: Color(0xff7c3aed),
                      items: [
                        'Nayi support ticket.',
                        'Ticket reply pending.',
                        'High priority complaint.',
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _AlertGroup extends StatelessWidget {
  final String title;
  final IconData icon;
  final Color color;
  final List<String> items;

  const _AlertGroup({
    required this.title,
    required this.icon,
    required this.color,
    required this.items,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: color.withValues(alpha: 0.16)),
        boxShadow: [
          BoxShadow(
            blurRadius: 14,
            offset: const Offset(0, 7),
            color: Colors.black.withValues(alpha: 0.04),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(icon, color: color, size: 20),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    color: Color(0xff0f1b52),
                    fontSize: 16,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  '${items.length}',
                  style: TextStyle(
                    color: color,
                    fontSize: 12,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          for (final item in items)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.circle,
                    color: color,
                    size: 7,
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      item,
                      style: const TextStyle(
                        color: Color(0xff334155),
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        height: 1.25,
                      ),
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

String _formatInt(int value) {
  final text = value.toString();
  final buffer = StringBuffer();
  for (var i = 0; i < text.length; i++) {
    final reverseIndex = text.length - i;
    buffer.write(text[i]);
    if (reverseIndex > 1 && reverseIndex % 3 == 1) {
      buffer.write(',');
    }
  }
  return buffer.toString();
}

String _formatMoney(double value) {
  return 'Rs. ${_formatInt(value.round())}';
}

Color _statusColor(String status) {
  switch (status.toLowerCase()) {
    case 'paid':
    case 'active':
    case 'success':
      return const Color(0xff16a34a);
    case 'failed':
    case 'expired':
    case 'blocked':
      return const Color(0xffef4444);
    case 'pending':
    case 'trial':
      return const Color(0xfff59e0b);
    case 'refunded':
    case 'cancelled':
      return const Color(0xff64748b);
    default:
      return const Color(0xff2563eb);
  }
}
