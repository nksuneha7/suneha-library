import 'package:cloud_firestore/cloud_firestore.dart';

import '../screens/super_admin/super_admin_models.dart';
import '../super_admin/services/admin_log_service.dart';

class SuperAdminService {
  SuperAdminService._();

  static final SuperAdminService instance = SuperAdminService._();

  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  Stream<SuperAdminStats> statsStream() {
    return _firestore
        .collection('platform_stats')
        .doc('current')
        .snapshots()
        .map((doc) => SuperAdminStats.fromMap(doc.data() ?? {}));
  }

  Stream<QuerySnapshot<Map<String, dynamic>>> librariesStream({
    int limit = 50,
  }) {
    return _firestore
        .collection('users')
        .orderBy('updatedAt', descending: true)
        .limit(limit)
        .snapshots();
  }

  Stream<QuerySnapshot<Map<String, dynamic>>> plansStream() {
    return _firestore
        .collection('plans')
        .orderBy('sortOrder')
        .snapshots();
  }

  Future<void> setLibrarySuspended({
    required String uid,
    required bool suspended,
  }) async {
    final status = suspended ? 'suspended' : 'active';

    await _firestore
        .collection('users')
        .doc(uid)
        .collection('subscription')
        .doc('current')
        .set({
      'status': status,
      'locked': suspended,
      'updatedAt': FieldValue.serverTimestamp(),
      'updatedBy': 'super_admin',
    }, SetOptions(merge: true));

    await AdminLogService.instance.log(
      action: suspended ? 'suspend_library' : 'unsuspend_library',
      targetType: 'subscription',
      targetId: uid,
      newValue: {
        'status': status,
        'locked': suspended,
      },
    );
  }
}
