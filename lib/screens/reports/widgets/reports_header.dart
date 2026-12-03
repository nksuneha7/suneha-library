import 'package:flutter/material.dart';

class ReportsHeader extends StatelessWidget {
  const ReportsHeader({
    super.key,
    required this.onBack,
    required this.onFilter,
  });

  final VoidCallback onBack;
  final VoidCallback onFilter;

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    final compact = MediaQuery.sizeOf(context).width < 380;
    return Container(
      padding: EdgeInsets.fromLTRB(
        compact ? 16 : 20,
        top + (compact ? 12 : 16),
        compact ? 16 : 20,
        compact ? 18 : 22,
      ),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0xff4f46e5), Color(0xff6d28d9), Color(0xff1e3a8a)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(26)),
      ),
      child: Row(
        children: [
          _HeaderButton(icon: Icons.menu_rounded, onTap: onBack),
          const SizedBox(width: 18),
          Expanded(
            child: Text(
              'Reports',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: Colors.white,
                fontSize: compact ? 26 : 28,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
          _HeaderButton(icon: Icons.filter_alt_outlined, onTap: onFilter),
        ],
      ),
    );
  }
}

class _HeaderButton extends StatelessWidget {
  const _HeaderButton({required this.icon, required this.onTap});

  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).width < 380;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(18),
      child: Container(
        width: compact ? 44 : 48,
        height: compact ? 44 : 48,
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: Colors.white.withValues(alpha: 0.2)),
        ),
        child: Icon(icon, color: Colors.white, size: compact ? 26 : 28),
      ),
    );
  }
}
