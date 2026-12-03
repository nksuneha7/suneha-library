import '../models/analytics_model.dart';
import '../services/analytics_service.dart';

class AnalyticsController {
  AnalyticsController({
    AnalyticsService? service,
  }) : _service = service ?? AnalyticsService();

  final AnalyticsService _service;

  Stream<AnalyticsModel> watchAnalytics() {
    return _service.watchAnalytics();
  }
}
