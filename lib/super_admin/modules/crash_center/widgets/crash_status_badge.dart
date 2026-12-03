import 'package:flutter/material.dart';

import '../../../../services/crash_reporting/crash_report_payload.dart';

class CrashStatusBadge extends StatelessWidget {
  final CrashReportStatus status;

  const CrashStatusBadge({super.key, required this.status});

  @override
  Widget build(BuildContext context) {
    final (color, icon) = switch (status) {
      CrashReportStatus.open => (
          const Color(0xffdc2626),
          Icons.error_outline_rounded
        ),
      CrashReportStatus.investigating => (
          const Color(0xffd97706),
          Icons.manage_search_rounded
        ),
      CrashReportStatus.resolved => (
          const Color(0xff16a34a),
          Icons.check_circle_outline_rounded
        ),
      CrashReportStatus.ignored => (
          const Color(0xff64748b),
          Icons.visibility_off_outlined
        ),
    };
    return Semantics(
      label: 'Status ${status.name}',
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(99),
          border: Border.all(color: color.withValues(alpha: 0.25)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: color),
            const SizedBox(width: 5),
            Text(
              status.name,
              style: TextStyle(
                  color: color, fontSize: 12, fontWeight: FontWeight.w900),
            ),
          ],
        ),
      ),
    );
  }
}
