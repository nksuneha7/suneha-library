import '../models/analytics_model.dart';
import '../repositories/analytics_repository.dart';

class AnalyticsService {
  AnalyticsService({
    AnalyticsRepository? repository,
  }) : _repository = repository ?? AnalyticsRepository();

  final AnalyticsRepository _repository;

  Stream<AnalyticsModel> watchAnalytics() {
    return _repository.watchAnalytics();
  }
}
