import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my123/services/crash_reporting/crash_report_payload.dart';
import 'package:my123/super_admin/modules/crash_center/controllers/crash_center_controller.dart';
import 'package:my123/super_admin/modules/crash_center/models/crash_center_models.dart';
import 'package:my123/super_admin/modules/crash_center/repositories/crash_reports_repository.dart';
import 'package:my123/super_admin/modules/crash_center/screens/crash_center_screen.dart';

void main() {
  testWidgets(
      'phone layout renders cards, badges, and details without overflow',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 780));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await _pump(tester, _UiRepository(reports: [_record()]));
    expect(find.text('Crash Center'), findsOneWidget);
    expect(find.byType(DataTable), findsNothing);
    expect(find.text('StateError'), findsOneWidget);
    await tester.tap(find.text('StateError'));
    await tester.pumpAndSettle();
    expect(find.text('Source location'), findsOneWidget);
    expect(
      find.text('File: lib/screens/student_view_screen.dart'),
      findsOneWidget,
    );
    expect(
      find.text('Function: _StudentViewScreenState._openReceipt'),
      findsOneWidget,
    );
    expect(find.text('Line / Column: 657 : 18'), findsOneWidget);
    expect(find.text('Sanitized stack trace'), findsOneWidget);
    expect(find.byType(SelectableText), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('desktop layout uses a responsive data table', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await _pump(tester, _UiRepository(reports: [_record()]));
    expect(find.byType(DataTable), findsOneWidget);
    expect(find.text('Fatal only'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('empty and error states are actionable', (tester) async {
    await _pump(tester, _UiRepository(reports: const []));
    expect(find.byKey(const Key('crash-empty')), findsOneWidget);

    await tester.pumpWidget(MaterialApp(
        home: CrashCenterScreen(
            key: const ValueKey('error-screen'),
            controller: CrashCenterController(
                repository: _UiRepository(error: StateError('offline'))))));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('crash-error')), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
  });

  testWidgets('long stack trace remains scrollable with no overflow',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(600, 700));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await _pump(
        tester,
        _UiRepository(reports: [
          _record(stack: List.filled(300, '#0 long frame').join('\n'))
        ]));
    await tester.tap(find.text('StateError'));
    await tester.pumpAndSettle();
    expect(find.byType(SingleChildScrollView), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}

Future<void> _pump(WidgetTester tester, _UiRepository repository) async {
  await tester.pumpWidget(MaterialApp(
      home: CrashCenterScreen(
          controller: CrashCenterController(repository: repository))));
  await tester.pumpAndSettle();
}

class _UiRepository implements CrashReportsRepository {
  final List<CrashReportRecord> reports;
  final Object? error;
  _UiRepository({this.reports = const [], this.error});

  @override
  Future<CrashReportPage> getPage(
      {required CrashReportFilter filter,
      Object? cursor,
      int limit = 25}) async {
    if (error != null) throw error!;
    return CrashReportPage(reports: reports, cursor: null, hasMore: false);
  }

  @override
  Future<CrashCenterCounts> getCounts() async {
    if (error != null) throw error!;
    return CrashCenterCounts(
        total: reports.length,
        open: reports.length,
        fatal: reports.length,
        resolved: 0,
        last24Hours: reports.length);
  }

  @override
  Future<int> getFingerprintCount(String fingerprint) async => 1;
  @override
  Future<void> updateWorkflow(
      String reportId, CrashWorkflowUpdate update) async {}
}

CrashReportRecord _record({
  String stack =
      '#0 _StudentViewScreenState._openReceipt (package:my123/screens/student_view_screen.dart:657:18)',
}) =>
    CrashReportRecord(
      id: 'report-1',
      report: CrashReportPayload(
        fingerprint: List.filled(64, 'a').join(),
        ownerUid: 'owner-1234567890',
        libraryId: 'default_library',
        deviceInstallId: '0123456789012345678901234567A91F',
        deviceManufacturer: 'Samsung',
        deviceModel: 'SM-A146B',
        platform: 'android',
        androidVersion: '15',
        androidSdkInt: 35,
        appVersion: '2.3.0',
        buildNumber: '45',
        environment: 'debug',
        routeName: '/fees',
        screenName: 'Fee payment',
        moduleName: 'fees',
        operationName: 'submit',
        errorType: 'StateError',
        errorMessage: 'A safe error message',
        stackTrace: stack,
        fatal: true,
        source: 'test',
        receivedAt: DateTime.utc(2026, 1, 1),
        updatedAt: DateTime.utc(2026, 1, 1),
      ),
    );
