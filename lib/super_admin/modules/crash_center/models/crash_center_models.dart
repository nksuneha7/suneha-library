import '../../../../services/crash_reporting/crash_report_payload.dart';

class CrashReportRecord {
  final String id;
  final CrashReportPayload report;

  const CrashReportRecord({required this.id, required this.report});

  factory CrashReportRecord.fromMap(String id, Map<String, dynamic> map) {
    return CrashReportRecord(id: id, report: CrashReportPayload.fromMap(map));
  }
}

class CrashReportFilter {
  final CrashReportStatus? status;
  final bool? fatal;
  final DateTime? from;

  const CrashReportFilter({this.status, this.fatal, this.from});

  CrashReportFilter copyWith({
    CrashReportStatus? status,
    bool clearStatus = false,
    bool? fatal,
    bool clearFatal = false,
    DateTime? from,
  }) {
    return CrashReportFilter(
      status: clearStatus ? null : (status ?? this.status),
      fatal: clearFatal ? null : (fatal ?? this.fatal),
      from: from ?? this.from,
    );
  }
}

class CrashReportPage {
  final List<CrashReportRecord> reports;
  final Object? cursor;
  final bool hasMore;

  const CrashReportPage(
      {required this.reports, required this.cursor, required this.hasMore});
}

class CrashCenterCounts {
  final int total;
  final int open;
  final int fatal;
  final int resolved;
  final int last24Hours;

  const CrashCenterCounts({
    required this.total,
    required this.open,
    required this.fatal,
    required this.resolved,
    required this.last24Hours,
  });

  static const zero = CrashCenterCounts(
      total: 0, open: 0, fatal: 0, resolved: 0, last24Hours: 0);
}

class CrashWorkflowUpdate {
  final CrashReportStatus status;
  final String adminNote;
  final DateTime? expectedUpdatedAt;

  const CrashWorkflowUpdate({
    required this.status,
    required this.adminNote,
    required this.expectedUpdatedAt,
  });
}
