import 'package:flutter/material.dart';

import '../models/dashboard_stats_model.dart';
import 'dashboard_card.dart';

class RecentOwnersCard extends StatelessWidget {
  final List<RecentOwnerModel> owners;

  const RecentOwnersCard({
    super.key,
    required this.owners,
  });

  @override
  Widget build(BuildContext context) {
    return DashboardCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _CardHeader(title: 'Recent Library Owners'),
          const SizedBox(height: 12),
          if (owners.isEmpty)
            const _EmptyText(message: 'No recent owners found.')
          else
            for (var i = 0; i < owners.length; i++)
              _OwnerRow(owner: owners[i], showDivider: i < owners.length - 1),
        ],
      ),
    );
  }
}

class _OwnerRow extends StatelessWidget {
  final RecentOwnerModel owner;
  final bool showDivider;

  const _OwnerRow({
    required this.owner,
    required this.showDivider,
  });

  @override
  Widget build(BuildContext context) {
    final initial = owner.libraryName.trim().isEmpty
        ? 'L'
        : owner.libraryName.trim()[0].toUpperCase();
    final isActive = owner.status.toLowerCase() != 'blocked';

    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(
        border: showDivider
            ? const Border(bottom: BorderSide(color: Color(0xffeef0fb)))
            : null,
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 20,
            backgroundColor: const Color(0xffede9fe),
            child: Text(
              initial,
              style: const TextStyle(
                color: Color(0xff6d28d9),
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  owner.libraryName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xff111a4e),
                    fontSize: 14,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  owner.email,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xff65708e),
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                _date(owner.createdAt),
                style: const TextStyle(
                  color: Color(0xff65708e),
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 7),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                decoration: BoxDecoration(
                  color: isActive
                      ? const Color(0xffdcfce7)
                      : const Color(0xffffe7e7),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  isActive ? 'Active' : 'Blocked',
                  style: TextStyle(
                    color: isActive
                        ? const Color(0xff15803d)
                        : const Color(0xffef4444),
                    fontSize: 10.5,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _CardHeader extends StatelessWidget {
  final String title;

  const _CardHeader({required this.title});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: const TextStyle(
              color: Color(0xff111a4e),
              fontSize: 18,
              fontWeight: FontWeight.w900,
            ),
          ),
        ),
        const Text(
          'View All',
          style: TextStyle(
            color: Color(0xff6d28d9),
            fontSize: 13,
            fontWeight: FontWeight.w900,
          ),
        ),
        const Icon(Icons.chevron_right_rounded, color: Color(0xff6d28d9)),
      ],
    );
  }
}

class _EmptyText extends StatelessWidget {
  final String message;

  const _EmptyText({required this.message});

  @override
  Widget build(BuildContext context) {
    return Text(
      message,
      style: const TextStyle(
        color: Color(0xff66718f),
        fontWeight: FontWeight.w700,
      ),
    );
  }
}

String _date(DateTime? date) {
  if (date == null) return '';
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  return '${date.day} ${months[date.month - 1]} ${date.year}';
}
