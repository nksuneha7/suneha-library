import 'package:flutter/material.dart';

class ReportActionBar extends StatelessWidget {
  const ReportActionBar({
    super.key,
    required this.rangeLabel,
    required this.onPickDate,
    required this.onExport,
  });

  final String rangeLabel;
  final VoidCallback onPickDate;
  final VoidCallback onExport;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 560;
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
          child: Wrap(
            spacing: 10,
            runSpacing: 10,
            alignment: WrapAlignment.spaceBetween,
            children: [
              ConstrainedBox(
                constraints: BoxConstraints(
                  minWidth: wide ? 260 : constraints.maxWidth - 32,
                  maxWidth: wide ? constraints.maxWidth - 170 : constraints.maxWidth - 32,
                ),
                child: _ActionChip(
                  icon: Icons.calendar_month_rounded,
                  text: rangeLabel,
                  trailing: Icons.keyboard_arrow_down_rounded,
                  onTap: onPickDate,
                  filled: false,
                ),
              ),
              ConstrainedBox(
                constraints: BoxConstraints(
                  minWidth: wide ? 140 : 128,
                  maxWidth: wide ? 150 : 150,
                ),
                child: _ActionChip(
                  icon: Icons.download_rounded,
                  text: 'Export',
                  trailing: Icons.keyboard_arrow_down_rounded,
                  onTap: onExport,
                  filled: true,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _ActionChip extends StatelessWidget {
  const _ActionChip({
    required this.icon,
    required this.text,
    required this.trailing,
    required this.onTap,
    required this.filled,
  });

  final IconData icon;
  final String text;
  final IconData trailing;
  final VoidCallback onTap;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).width < 380;
    return Material(
      color: filled ? const Color(0xff5b21d6) : Colors.white,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 12 : 14,
            vertical: compact ? 11 : 12,
          ),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: filled ? Colors.transparent : const Color(0xffdbe4f0),
            ),
            boxShadow: const [
              BoxShadow(
                color: Color(0x0f000000),
                blurRadius: 14,
                offset: Offset(0, 8),
              ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                color: filled ? Colors.white : const Color(0xff475569),
                size: compact ? 21 : 23,
              ),
              SizedBox(width: compact ? 8 : 10),
              Flexible(
                child: Text(
                  text,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: filled ? Colors.white : const Color(0xff334155),
                    fontSize: compact ? 14 : 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              SizedBox(width: compact ? 6 : 8),
              Icon(
                trailing,
                color: filled ? Colors.white : const Color(0xff475569),
                size: compact ? 20 : 22,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
