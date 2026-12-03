import 'package:flutter/foundation.dart';

import '../../../../services/crash_reporting/crash_report_payload.dart';
import '../models/crash_center_models.dart';
import '../repositories/crash_reports_repository.dart';

class CrashCenterController extends ChangeNotifier {
  CrashCenterController({CrashReportsRepository? repository})
      : _repository = repository ?? FirestoreCrashReportsRepository();

  final CrashReportsRepository _repository;
  final List<CrashReportRecord> _reports = [];
  CrashReportFilter _filter = const CrashReportFilter();
  CrashCenterCounts _counts = CrashCenterCounts.zero;
  Object? _cursor;
  int _requestVersion = 0;
  bool _loading = false;
  bool _loadingMore = false;
  bool _hasMore = true;
  String? _error;

  List<CrashReportRecord> get reports => List.unmodifiable(_reports);
  CrashReportFilter get filter => _filter;
  CrashCenterCounts get counts => _counts;
  bool get loading => _loading;
  bool get loadingMore => _loadingMore;
  bool get hasMore => _hasMore;
  String? get error => _error;

  Future<void> loadInitial() async {
    final version = ++_requestVersion;
    _loading = true;
    _error = null;
    _cursor = null;
    _hasMore = true;
    notifyListeners();
    try {
      final results = await Future.wait<Object>([
        _repository.getPage(filter: _filter),
        _repository.getCounts(),
      ]);
      if (version != _requestVersion) return;
      final page = results[0] as CrashReportPage;
      _reports
        ..clear()
        ..addAll(_unique(page.reports));
      _cursor = page.cursor;
      _hasMore = page.hasMore;
      _counts = results[1] as CrashCenterCounts;
    } catch (error) {
      if (version == _requestVersion) _error = error.toString();
    } finally {
      if (version == _requestVersion) {
        _loading = false;
        notifyListeners();
      }
    }
  }

  Future<void> loadMore() async {
    if (_loading || _loadingMore || !_hasMore) return;
    final version = _requestVersion;
    _loadingMore = true;
    notifyListeners();
    try {
      final page = await _repository.getPage(filter: _filter, cursor: _cursor);
      if (version != _requestVersion) return;
      final known = _reports.map((item) => item.id).toSet();
      _reports.addAll(page.reports.where((item) => known.add(item.id)));
      _cursor = page.cursor;
      _hasMore = page.hasMore;
    } catch (error) {
      if (version == _requestVersion) _error = error.toString();
    } finally {
      if (version == _requestVersion) {
        _loadingMore = false;
        notifyListeners();
      }
    }
  }

  Future<void> setStatus(CrashReportStatus? status) async {
    _filter = _filter.copyWith(status: status, clearStatus: status == null);
    await loadInitial();
  }

  Future<void> setFatal(bool? fatal) async {
    _filter = _filter.copyWith(fatal: fatal, clearFatal: fatal == null);
    await loadInitial();
  }

  Future<int> fingerprintCount(String fingerprint) =>
      _repository.getFingerprintCount(fingerprint);

  Future<void> updateWorkflow(
      CrashReportRecord record, CrashReportStatus status, String note) async {
    await _repository.updateWorkflow(
      record.id,
      CrashWorkflowUpdate(
        status: status,
        adminNote: note,
        expectedUpdatedAt: record.report.updatedAt,
      ),
    );
    await loadInitial();
  }

  List<CrashReportRecord> _unique(List<CrashReportRecord> values) {
    final ids = <String>{};
    return values.where((value) => ids.add(value.id)).toList(growable: false);
  }
}
