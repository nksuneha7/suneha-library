import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../../../core/constants/admin_firestore_paths.dart';
import '../models/subscription_plan_model.dart';

class PlansRepository {
  PlansRepository({
    FirebaseFirestore? firestore,
    FirebaseAuth? auth,
  })  : _firestore = firestore ?? FirebaseFirestore.instance,
        _auth = auth ?? FirebaseAuth.instance;

  final FirebaseFirestore _firestore;
  final FirebaseAuth _auth;

  Stream<List<SubscriptionPlanModel>> watchPlans() {
    return _firestore
        .collection(AdminFirestorePaths.plans)
        .orderBy('sortOrder')
        .snapshots()
        .map(
          (snapshot) => snapshot.docs
              .map((doc) => SubscriptionPlanModel.fromMap(doc.id, doc.data()))
              .toList(growable: false),
        );
  }

  Future<String> savePlan(SubscriptionPlanModel plan) async {
    final planId = plan.id.trim().isEmpty
        ? _firestore.collection(AdminFirestorePaths.plans).doc().id
        : plan.id.trim();

    final adminUid = _auth.currentUser?.uid;

    if (adminUid == null || adminUid.isEmpty) {
      throw Exception('Super Admin authentication required.');
    }

    final planRef =
        _firestore.collection(AdminFirestorePaths.plans).doc(planId);

    final logRef = _firestore.collection(AdminFirestorePaths.adminLogs).doc();

    await _firestore.runTransaction((transaction) async {
      final existingSnapshot = await transaction.get(planRef);

      final nowVersion = existingSnapshot.exists
          ? _toPositiveInt(
              existingSnapshot.data()?['planVersion'],
              fallback: 1,
            )
          : 1;

      final nextVersion = existingSnapshot.exists ? nowVersion + 1 : 1;

      final planToSave = plan.copyWith(
        id: planId,
        planVersion: nextVersion,
      );

      final planData = planToSave.toMap();

      if (existingSnapshot.exists) {
        final oldData = existingSnapshot.data() ?? {};

        final updateData = Map<String, dynamic>.from(planData)
          ..remove('createdAt');

        transaction.update(
          planRef,
          {
            ...updateData,
            'updatedAt': FieldValue.serverTimestamp(),
            'playCatalogSync.status':
                planToSave.isFirstFreePlan ? 'not_applicable' : 'pending',
            'playCatalogSync.lastError': '',
            'playCatalogSync.lastAttemptAt': FieldValue.serverTimestamp(),
          },
        );

        transaction.set(
          logRef,
          {
            'adminUid': adminUid,
            'action': 'update_plan',
            'targetType': 'plan',
            'targetId': planId,
            'oldValue': oldData,
            'newValue': updateData,
            'createdAt': FieldValue.serverTimestamp(),
          },
        );
      } else {
        transaction.set(
          planRef,
          {
            ...planData,
            'createdAt': FieldValue.serverTimestamp(),
            'updatedAt': FieldValue.serverTimestamp(),
          },
        );

        transaction.set(
          logRef,
          {
            'adminUid': adminUid,
            'action': 'create_plan',
            'targetType': 'plan',
            'targetId': planId,
            'oldValue': {},
            'newValue': planData,
            'createdAt': FieldValue.serverTimestamp(),
          },
        );
      }
    });

    return planId;
  }

  Future<void> setPlanActive({
    required String planId,
    required bool isActive,
  }) async {
    final adminUid = _auth.currentUser?.uid ?? '';
    final batch = _firestore.batch();
    final planRef =
        _firestore.collection(AdminFirestorePaths.plans).doc(planId);
    final logRef = _firestore.collection(AdminFirestorePaths.adminLogs).doc();

    batch.set(
      planRef,
      {
        'isActive': isActive,
        'updatedAt': FieldValue.serverTimestamp(),
      },
      SetOptions(merge: true),
    );

    batch.set(logRef, {
      'adminUid': adminUid,
      'action': isActive ? 'enable_plan' : 'disable_plan',
      'targetType': 'plan',
      'targetId': planId,
      'oldValue': {},
      'newValue': {'isActive': isActive},
      'createdAt': FieldValue.serverTimestamp(),
    });

    await batch.commit();
  }
}

int _toPositiveInt(
  dynamic value, {
  required int fallback,
}) {
  if (value is int && value > 0) {
    return value;
  }

  if (value is num &&
      value.isFinite &&
      value == value.roundToDouble() &&
      value > 0) {
    return value.toInt();
  }

  return fallback;
}
