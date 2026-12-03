import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../../../core/constants/admin_firestore_paths.dart';
import '../models/notification_model.dart';

class NotificationsRepository {
  NotificationsRepository({
    FirebaseFirestore? firestore,
    FirebaseAuth? auth,
  })  : _firestore = firestore ?? FirebaseFirestore.instance,
        _auth = auth ?? FirebaseAuth.instance;

  final FirebaseFirestore _firestore;
  final FirebaseAuth _auth;

  Stream<List<NotificationModel>> watchNotifications({int limit = 50}) {
    return _firestore
        .collection(AdminFirestorePaths.notifications)
        .orderBy('createdAt', descending: true)
        .limit(limit)
        .snapshots()
        .map(
          (snapshot) => snapshot.docs
              .map((doc) => NotificationModel.fromMap(doc.id, doc.data()))
              .toList(growable: false),
        );
  }

  Future<void> createNotification(NotificationWriteRequest request) async {
    final adminUid = _auth.currentUser?.uid ?? '';
    final batch = _firestore.batch();
    final notificationRef =
        _firestore.collection(AdminFirestorePaths.notifications).doc();
    final logRef = _firestore.collection(AdminFirestorePaths.adminLogs).doc();
    final data = request.toMap(adminUid);

    batch.set(notificationRef, {
      ...data,
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });

    batch.set(logRef, {
      'adminUid': adminUid,
      'action': 'create_notification',
      'targetType': 'notification',
      'targetId': notificationRef.id,
      'oldValue': {},
      'newValue': data,
      'createdAt': FieldValue.serverTimestamp(),
    });

    await batch.commit();
  }
}
