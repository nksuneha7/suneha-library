import 'package:flutter/material.dart';

class DetailedReportsSection extends StatelessWidget {
  const DetailedReportsSection({
    super.key,
    required this.onOpenFee,
    required this.onOpenPending,
    required this.onOpenExpense,
    required this.onOpenStudents,
  });

  final VoidCallback onOpenFee;
  final VoidCallback onOpenPending;
  final VoidCallback onOpenExpense;
  final VoidCallback onOpenStudents;

  @override
  Widget build(BuildContext context) {
    final items = [
      _ReportItem(
        title: 'Fee Collection Report',
        subtitle: 'Daily, Weekly, Monthly',
        icon: Icons.description_rounded,
        color: const Color(0xff6d28d9),
        onTap: onOpenFee,
      ),
      _ReportItem(
        title: 'Pending Fee Report',
        subtitle: 'All Pending & Due Payments',
        icon: Icons.account_balance_wallet_rounded,
        color: const Color(0xffef4444),
        onTap: onOpenPending,
      ),
      _ReportItem(
        title: 'Expense Report',
        subtitle: 'Category wise Expenses',
        icon: Icons.receipt_rounded,
        color: const Color(0xfff97316),
        onTap: onOpenExpense,
      ),
      _ReportItem(
        title: 'Student Report',
        subtitle: 'Active, Inactive & Left Students',
        icon: Icons.person_rounded,
        color: const Color(0xff2563eb),
        onTap: onOpenStudents,
      ),
      _ReportItem(
        title: 'Room Report',
        subtitle: 'Room Occupancy & Details',
        icon: Icons.home_rounded,
        color: const Color(0xff16a34a),
        onTap: () => _showComingSoon(context, 'Room Report'),
      ),
      _ReportItem(
        title: 'Payment Mode Report',
        subtitle: 'Cash, UPI, Bank Transfer',
        icon: Icons.credit_card_rounded,
        color: const Color(0xff14b8a6),
        onTap: () => _showComingSoon(context, 'Payment Mode Report'),
      ),
    ];

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 26),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Detailed Reports',
            style: TextStyle(
              color: Color(0xff0f172a),
              fontSize: 20,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 10),
          LayoutBuilder(
            builder: (context, constraints) {
              final columns = constraints.maxWidth >= 720 ? 2 : 1;
              return GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: items.length,
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: columns,
                  mainAxisSpacing: 0,
                  crossAxisSpacing: 14,
                  childAspectRatio: columns == 1 ? 5.2 : 4.4,
                ),
                itemBuilder: (context, index) => _DetailedReportTile(item: items[index]),
              );
            },
          ),
        ],
      ),
    );
  }

  void _showComingSoon(BuildContext context, String title) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('$title will be connected with its detailed screen next.')),
    );
  }
}

class _DetailedReportTile extends StatelessWidget {
  const _DetailedReportTile({required this.item});

  final _ReportItem item;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: item.onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: const BoxDecoration(
          border: Border(
            bottom: BorderSide(color: Color(0xffe2e8f0)),
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                color: item.color.withValues(alpha: 0.11),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(item.icon, color: item.color),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    item.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Color(0xff0f172a),
                      fontWeight: FontWeight.w900,
                      fontSize: 15,
                    ),
                  ),
                  Text(
                    item.subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Color(0xff475569),
                      fontWeight: FontWeight.w600,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right_rounded, color: Color(0xff334155)),
          ],
        ),
      ),
    );
  }
}

class _ReportItem {
  final String title;
  final String subtitle;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  const _ReportItem({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.color,
    required this.onTap,
  });
}
