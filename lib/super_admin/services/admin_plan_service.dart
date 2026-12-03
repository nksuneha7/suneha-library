import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/plan_model.dart';
import 'admin_log_service.dart';

class AdminPlanService {
  AdminPlanService._();

  static final AdminPlanService instance = AdminPlanService._();

  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  Stream<List<PlanModel>> plansStream() {
    return _firestore.collection('plans').orderBy('sortOrder').snapshots().map(
          (snapshot) => snapshot.docs
              .map((doc) => PlanModel.fromMap(doc.id, doc.data()))
              .toList(),
        );
  }

  Future<void> savePlan(PlanModel plan) async {
    await _firestore.collection('plans').doc(plan.id).set(
      {
        ...plan.toMap(),
        'updatedAt': FieldValue.serverTimestamp(),
        'createdAt': FieldValue.serverTimestamp(),
      },
      SetOptions(merge: true),
    );

    await AdminLogService.instance.log(
      action: 'save_plan',
      targetType: 'plan',
      targetId: plan.id,
      newValue: plan.toMap(),
    );
  }

  Future<void> setPlanActive(String planId, bool isActive) async {
    await _firestore.collection('plans').doc(planId).set(
      {'isActive': isActive, 'updatedAt': FieldValue.serverTimestamp()},
      SetOptions(merge: true),
    );

    await AdminLogService.instance.log(
      action: isActive ? 'enable_plan' : 'disable_plan',
      targetType: 'plan',
      targetId: planId,
      newValue: {'isActive': isActive},
    );
  }
}
