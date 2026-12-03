import 'crash_report_payload.dart';

abstract interface class CrashReportSink {
  Future<void> record(CrashReportPayload payload);
}

abstract interface class CrashSessionContextSink {
  Future<void> clearSessionContext();

  Future<void> setSessionContext({
    required String ownerUid,
    required String libraryId,
  });
}
