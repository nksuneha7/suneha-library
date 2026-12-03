import '../models/dashboard_stats_model.dart';
import '../repositories/dashboard_repository.dart';

class DashboardService {
  DashboardService({
    DashboardRepository? repository,
  }) : _repository = repository ?? DashboardRepository();

  final DashboardRepository _repository;

  Stream<DashboardStatsModel> watchStats() {
    return _repository.watchStats();
  }

  Stream<List<RecentPaymentModel>> watchRecentPayments() {
    return _repository.watchRecentPayments(limit: 5);
  }

  Stream<List<RecentOwnerModel>> watchRecentOwners() {
    return _repository.watchRecentOwners(limit: 5);
  }
}
