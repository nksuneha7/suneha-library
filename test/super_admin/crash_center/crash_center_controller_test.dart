import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:my123/services/crash_reporting/crash_report_payload.dart';
import 'package:my123/super_admin/modules/crash_center/controllers/crash_center_controller.dart';
import 'package:my123/super_admin/modules/crash_center/models/crash_center_models.dart';
import 'package:my123/super_admin/modules/crash_center/repositories/crash_reports_repository.dart';

void main() {
  test(
      'initial load maps aggregation counts and removes duplicate document IDs',
      () async {
    final repository = _FakeRepository()
      ..pages.add(CrashReportPage(
          reports: [_record('a'), _record('a')], cursor: 'p1', hasMore: true));
    final controller = CrashCenterController(repository: repository);
    await controller.loadInitial();
    expect(controller.reports.map((e) => e.id), ['a']);
    expect(controller.counts.total, 5);
    expect(controller.hasMore, isTrue);
  });

  test('load more is guarded and prevents duplicate IDs', () async {
    final repository = _FakeRepository()
      ..pages.add(
          CrashReportPage(reports: [_record('a')], cursor: 'p1', hasMore: true))
      ..pages.add(CrashReportPage(
          reports: [_record('a'), _record('b')], cursor: 'p2', hasMore: false));
    final controller = CrashCenterController(repository: repository);
    await controller.loadInitial();
    await Future.wait([controller.loadMore(), controller.loadMore()]);
    expect(controller.reports.map((e) => e.id), ['a', 'b']);
    expect(repository.pageCalls, 2);
    expect(controller.hasMore, isFalse);
  });

  test('refresh ignores a stale earlier response', () async {
    final repository = _DeferredRepository();
    final controller = CrashCenterController(repository: repository);
    final first = controller.loadInitial();
    final second = controller.loadInitial();
    repository.completers[1].complete(CrashReportPage(
        reports: [_record('new')], cursor: null, hasMore: false));
    await second;
    repository.completers[0].complete(CrashReportPage(
        reports: [_record('old')], cursor: null, hasMore: false));
    await first;
    expect(controller.reports.single.id, 'new');
  });

  test('status workflow forwards expected version metadata', () async {
    final repository = _FakeRepository()
      ..pages.add(CrashReportPage(
          reports: [_record('a')], cursor: null, hasMore: false))
      ..pages.add(
          const CrashReportPage(reports: [], cursor: null, hasMore: false));
    final controller = CrashCenterController(repository: repository);
    await controller.loadInitial();
    await controller.updateWorkflow(
        controller.reports.single, CrashReportStatus.resolved, ' fixed ');
    expect(repository.lastUpdate?.status, CrashReportStatus.resolved);
    expect(repository.lastUpdate?.adminNote, ' fixed ');
  });
}

class _FakeRepository implements CrashReportsRepository {
  final pages = <CrashReportPage>[];
  int pageCalls = 0;
  CrashWorkflowUpdate? lastUpdate;

  @override
  Future<CrashReportPage> getPage(
      {required CrashReportFilter filter,
      Object? cursor,
      int limit = 25}) async {
    return pages[pageCalls++];
  }

  @override
  Future<CrashCenterCounts> getCounts() async => const CrashCenterCounts(
      total: 5, open: 2, fatal: 1, resolved: 2, last24Hours: 3);

  @override
  Future<int> getFingerprintCount(String fingerprint) async => 2;

  @override
  Future<void> updateWorkflow(
          String reportId, CrashWorkflowUpdate update) async =>
      lastUpdate = update;
}

class _DeferredRepository implements CrashReportsRepository {
  final completers = <Completer<CrashReportPage>>[];

  @override
  Future<CrashReportPage> getPage(
      {required CrashReportFilter filter, Object? cursor, int limit = 25}) {
    final completer = Completer<CrashReportPage>();
    completers.add(completer);
    return completer.future;
  }

  @override
  Future<CrashCenterCounts> getCounts() async => CrashCenterCounts.zero;
  @override
  Future<int> getFingerprintCount(String fingerprint) async => 0;
  @override
  Future<void> updateWorkflow(
      String reportId, CrashWorkflowUpdate update) async {}
}

CrashReportRecord _record(String id) =>
    CrashReportRecord(id: id, report: _payload());

CrashReportPayload _payload() => CrashReportPayload(
      fingerprint: List.filled(64, 'a').join(),
      ownerUid: 'owner',
      libraryId: 'default_library',
      deviceInstallId: 'install',
      deviceManufacturer: 'Samsung',
      deviceModel: 'Phone',
      platform: 'android',
      androidVersion: '15',
      androidSdkInt: 35,
      appVersion: '1.0.0',
      buildNumber: '1',
      environment: 'debug',
      routeName: '/home',
      screenName: 'home',
      moduleName: 'home',
      operationName: 'load',
      errorType: 'StateError',
      errorMessage: 'error',
      stackTrace: '#0 frame',
      fatal: true,
      source: 'test',
      receivedAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
    );
