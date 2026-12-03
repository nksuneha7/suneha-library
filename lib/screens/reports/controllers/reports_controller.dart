import 'package:flutter/material.dart';

import '../models/report_models.dart';
import '../models/report_period.dart';
import '../repositories/reports_repository.dart';

class ReportsController extends ChangeNotifier {
  ReportsController({ReportsRepository? repository})
      : _repository = repository ?? ReportsRepository();

  final ReportsRepository _repository;

  ReportPeriod _period = ReportPeriod.month;
  DateTimeRange? _customRange;
  ReportsSnapshot? _snapshot;
  String? _errorMessage;
  bool _isLoading = false;
  int _requestId = 0;

  ReportPeriod get period => _period;
  DateTimeRange? get customRange => _customRange;
  ReportsSnapshot? get snapshot => _snapshot;
  String? get errorMessage => _errorMessage;
  bool get isLoading => _isLoading;

  ReportDateRange get selectedRange => ReportDateRange.fromPeriod(
        _period,
        customRange: _customRange,
      );

  Future<void> load({bool refresh = false}) async {
    final requestId = ++_requestId;
    if (!refresh) {
      _isLoading = true;
      notifyListeners();
    }

    try {
      final data = await _repository.loadReports(selectedRange);
      if (requestId != _requestId) return;
      _snapshot = data;
      _errorMessage = null;
    } catch (error, stackTrace) {
      if (requestId != _requestId) return;
      debugPrint('REPORTS_LOAD_ERROR: $error');
      debugPrintStack(stackTrace: stackTrace);
      _errorMessage = 'Reports could not be loaded. Please try again.';
    } finally {
      if (requestId == _requestId) {
        _isLoading = false;
        notifyListeners();
      }
    }
  }

  Future<void> changePeriod(ReportPeriod period, {DateTimeRange? customRange}) async {
    _period = period;
    _customRange = customRange;
    await load();
  }
}
