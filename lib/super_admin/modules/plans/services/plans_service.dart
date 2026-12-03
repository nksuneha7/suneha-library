import '../models/subscription_plan_model.dart';
import '../repositories/plans_repository.dart';

class PlansService {
  PlansService({
    PlansRepository? repository,
  }) : _repository = repository ?? PlansRepository();

  final PlansRepository _repository;

  Stream<List<SubscriptionPlanModel>> watchPlans() {
    return _repository.watchPlans();
  }

  Future<void> savePlan(SubscriptionPlanModel plan) async {
    _validatePlan(plan);
    await _repository.savePlan(plan);
  }

  Future<String> savePlanAndReturnId(
    SubscriptionPlanModel plan,
  ) {
    _validatePlan(plan);
    return _repository.savePlan(plan);
  }

  Future<void> setPlanActive(String planId, bool isActive) {
    return _repository.setPlanActive(planId: planId, isActive: isActive);
  }

  void _validatePlan(SubscriptionPlanModel plan) {
    if (plan.name.trim().isEmpty) {
      throw Exception('Plan name required.');
    }
    if (plan.studentLimit < 0 ||
        plan.deviceLimit < 0 ||
        plan.maxRooms < 0 ||
        plan.maxTotalSeats < 0 ||
        plan.maxActiveStudents < 0 ||
        plan.maxShifts < 0 ||
        plan.maxDevices < 0 ||
        plan.maxExpenseEntriesPerMonth < 0 ||
        plan.maxFeePaymentsPerMonth < 0 ||
        plan.maxSeatsPerRoom < 0 ||
        plan.maxSeatCreatePerOperation < 0) {
      throw Exception('Plan limits cannot be negative.');
    }
    if (plan.isFirstFreePlan && plan.trialDays <= 0) {
      throw Exception('Trial days must be greater than 0 for a trial plan.');
    }
    if (plan.trialDays < 0) {
      throw Exception('Trial days cannot be negative.');
    }
    if (plan.maxSeatsPerRoom <= 0) {
      throw Exception('Max seats per room must be greater than 0.');
    }
    if (plan.maxSeatCreatePerOperation <= 0) {
      throw Exception('Seat create limit must be greater than 0.');
    }
    if (plan.maxSeatCreatePerOperation > plan.maxSeatsPerRoom) {
      throw Exception('Seat create limit cannot exceed max seats per room.');
    }
    if (plan.monthlyPrice < 0 ||
        plan.sixMonthPrice < 0 ||
        plan.yearlyPrice < 0) {
      throw Exception('Plan price cannot be negative.');
    }

    if (plan.isFirstFreePlan && plan.playBillingEnabled) {
      throw Exception(
        'Google Play Billing cannot be enabled for a trial plan.',
      );
    }

    if (!plan.isFirstFreePlan && plan.playBillingEnabled) {
      if (plan.playProductId.trim().isEmpty) {
        throw Exception(
          'Google Play Product ID is required.',
        );
      }

      if (!plan.playMonthlyEnabled &&
          !plan.playSixMonthEnabled &&
          !plan.playYearlyEnabled) {
        throw Exception(
          'Enable at least one Google Play billing period.',
        );
      }

      if (plan.playMonthlyEnabled &&
          plan.playMonthlyBasePlanId.trim().isEmpty) {
        throw Exception(
          'Monthly Base Plan ID is required.',
        );
      }

      if (plan.playSixMonthEnabled &&
          plan.playSixMonthBasePlanId.trim().isEmpty) {
        throw Exception(
          '6 Month Base Plan ID is required.',
        );
      }

      if (plan.playYearlyEnabled && plan.playYearlyBasePlanId.trim().isEmpty) {
        throw Exception(
          'Yearly Base Plan ID is required.',
        );
      }
    }
  }
}
