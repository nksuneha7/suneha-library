import '../models/dashboard_stats_model.dart';
import '../services/dashboard_service.dart';

class DashboardController {
  DashboardController({
    DashboardService? service,
  }) : _service = service ?? DashboardService();

  final DashboardService _service;

  Stream<DashboardStatsModel> watchStats() {
    return _service.watchStats();
  }

  Stream<List<RecentPaymentModel>> watchRecentPayments() {
    return _service.watchRecentPayments();
  }

  Stream<List<RecentOwnerModel>> watchRecentOwners() {
    return _service.watchRecentOwners();
  }
}
