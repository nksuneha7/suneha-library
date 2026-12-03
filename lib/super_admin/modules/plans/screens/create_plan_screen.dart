import 'package:flutter/material.dart';

import '../controllers/plans_controller.dart';
import '../models/subscription_plan_model.dart';
import '../widgets/plan_form.dart';

class CreatePlanScreen extends StatelessWidget {
  final bool isTrialPlan;

  const CreatePlanScreen({
    super.key,
    this.isTrialPlan = false,
  });

  @override
  Widget build(BuildContext context) {
    final controller = PlansController();

    return Scaffold(
      backgroundColor: const Color(0xfff0f9ff),
      appBar: AppBar(
        backgroundColor: const Color(0xffe0f2fe),
        foregroundColor: const Color(0xff0f172a),
        elevation: 0,
        title: Text(isTrialPlan ? 'Create Trial Plan' : 'Create Main Plan'),
      ),
      body: PlanForm(
        initialPlan: SubscriptionPlanModel.empty().copyWith(
          isFirstFreePlan: isTrialPlan,
        ),
        onSubmit: controller.savePlanWithGoogleSync,
      ),
    );
  }
}
