import 'package:flutter/material.dart';

import '../controllers/plans_controller.dart';
import '../models/subscription_plan_model.dart';
import '../widgets/plan_form.dart';

class EditPlanScreen extends StatelessWidget {
  final SubscriptionPlanModel plan;

  const EditPlanScreen({
    super.key,
    required this.plan,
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
        title: const Text('Edit Plan'),
      ),
      body: PlanForm(
        initialPlan: plan,
        onSubmit: controller.savePlanWithGoogleSync,
      ),
    );
  }
}
