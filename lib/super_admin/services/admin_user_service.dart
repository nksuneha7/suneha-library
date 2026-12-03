import 'package:cloud_firestore/cloud_firestore.dart';

import 'admin_log_service.dart';

class AdminUserService {
  AdminUserService._();

  static final AdminUserService instance = AdminUserService._();

  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  Stream<QuerySnapshot<Map<String, dynamic>>> usersStream({int limit = 50}) {
    return _firestore
        .collection('users')
        .orderBy('updatedAt', descending: true)
        .limit(limit)
        .snapshots();
  }

  Stream<DocumentSnapshot<Map<String, dynamic>>> userStream(String ownerUid) {
    return _firestore.collection('users').doc(ownerUid).snapshots();
  }

  Future<void> setBlocked({
    required String ownerUid,
    required bool blocked,
    String reason = '',
  }) async {
    final data = {
      'isBlocked': blocked,
      'blockReason': reason,
      'blockedAt': blocked ? FieldValue.serverTimestamp() : null,
      'updatedAt': FieldValue.serverTimestamp(),
    };

    final batch = _firestore.batch();
    batch.set(
      _firestore.collection('users').doc(ownerUid).collection('account_status').doc('current'),
      data,
      SetOptions(merge: true),
    );
    batch.set(
      _firestore.collection('users').doc(ownerUid),
      {'status': blocked ? 'blocked' : 'active', 'updatedAt': FieldValue.serverTimestamp()},
      SetOptions(merge: true),
    );
    await batch.commit();

    await AdminLogService.instance.log(
      action: blocked ? 'block_user' : 'unblock_user',
      targetType: 'user',
      targetId: ownerUid,
      newValue: data,
    );
  }
}
