import '../models/subscription_plan_model.dart';
import '../services/google_play_catalog_service.dart';
import '../services/plans_service.dart';

class PlansController {
  PlansController({
    PlansService? service,
    GooglePlayCatalogService? playCatalogService,
  })  : _service = service ?? PlansService(),
        _playCatalogService = playCatalogService ?? GooglePlayCatalogService();

  final PlansService _service;
  final GooglePlayCatalogService _playCatalogService;

  Stream<List<SubscriptionPlanModel>> watchPlans() {
    return _service.watchPlans();
  }

  Future<void> savePlan(SubscriptionPlanModel plan) {
    return _service.savePlan(plan);
  }

  Future<String> savePlanAndReturnId(
    SubscriptionPlanModel plan,
  ) {
    return _service.savePlanAndReturnId(plan);
  }

  Future<void> savePlanWithGoogleSync(
    SubscriptionPlanModel plan,
  ) async {
    final planId = await _service.savePlanAndReturnId(plan);

    if (plan.isFirstFreePlan) {
      return;
    }

    try {
      await _playCatalogService.syncPlan(
        planId: planId,
      );
    } on GooglePlayCatalogException {
      // Plan is already safely saved.
      // Backend/Firestore sync status remains "failed" or "pending".
      // The Super Admin can retry Google Play sync from the plan screen.
      return;
    }
  }

  Future<GooglePlayCatalogSyncResult> syncGooglePlayCatalog({
    required String planId,
  }) {
    return _playCatalogService.syncPlan(
      planId: planId,
    );
  }

  Future<void> setPlanActive(String planId, bool isActive) {
    return _service.setPlanActive(planId, isActive);
  }
}
