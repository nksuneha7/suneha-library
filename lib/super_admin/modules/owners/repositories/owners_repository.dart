import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../../../core/constants/admin_firestore_paths.dart';
import '../models/owner_model.dart';

class OwnersRepository {
  OwnersRepository({
    FirebaseFirestore? firestore,
    FirebaseAuth? auth,
  })  : _firestore = firestore ?? FirebaseFirestore.instance,
        _auth = auth ?? FirebaseAuth.instance;

  final FirebaseFirestore _firestore;
  final FirebaseAuth _auth;

  Stream<List<OwnerModel>> watchOwners({int limit = 50}) {
    return _firestore
        .collection(AdminFirestorePaths.users)
        .orderBy('updatedAt', descending: true)
        .limit(limit)
        .snapshots()
        .map(
          (snapshot) => snapshot.docs
              .map((doc) => OwnerModel.fromMap(doc.id, doc.data()))
              .toList(growable: false),
        );
  }

  Future<OwnerPage> getOwnersPage({
    int limit = 25,
    DocumentSnapshot<Map<String, dynamic>>? startAfter,
  }) async {
    Query<Map<String, dynamic>> query = _firestore
        .collection(AdminFirestorePaths.users)
        .orderBy('updatedAt', descending: true)
        .limit(limit);

    if (startAfter != null) {
      query = query.startAfterDocument(startAfter);
    }

    final snapshot = await query.get();
    final owners = snapshot.docs
        .map((doc) => OwnerModel.fromMap(doc.id, doc.data()))
        .toList(growable: false);

    return OwnerPage(
      owners: owners,
      lastDocument: snapshot.docs.isEmpty ? startAfter : snapshot.docs.last,
      hasMore: snapshot.docs.length == limit,
    );
  }

  Future<OwnerSummary> getOwnerSummary() async {
    final snapshot = await _firestore
        .collection(AdminFirestorePaths.users)
        .count()
        .get();

    return OwnerSummary(totalOwners: snapshot.count ?? 0);
  }

  Stream<OwnerModel?> watchOwner(String ownerUid) {
    return _firestore
        .collection(AdminFirestorePaths.users)
        .doc(ownerUid)
        .snapshots()
        .map((doc) {
      final data = doc.data();
      if (!doc.exists || data == null) return null;
      return OwnerModel.fromMap(doc.id, data);
    });
  }

  Stream<OwnerAccountStatus> watchAccountStatus(String ownerUid) {
    return _firestore
        .collection(AdminFirestorePaths.users)
        .doc(ownerUid)
        .collection('account_status')
        .doc('current')
        .snapshots()
        .map((doc) => OwnerAccountStatus.fromMap(doc.data() ?? {}));
  }

  Future<void> setBlocked({
    required String ownerUid,
    required bool blocked,
    String reason = '',
  }) async {
    final adminUid = _auth.currentUser?.uid ?? '';
    final batch = _firestore.batch();

    final ownerRef = _firestore.collection(AdminFirestorePaths.users).doc(ownerUid);
    final accountStatusRef = ownerRef.collection('account_status').doc('current');
    final logRef = _firestore.collection(AdminFirestorePaths.adminLogs).doc();

    final statusData = {
      'isBlocked': blocked,
      'blockReason': blocked ? reason.trim() : '',
      'blockedAt': blocked ? FieldValue.serverTimestamp() : null,
      'blockedBy': blocked ? adminUid : '',
      'updatedAt': FieldValue.serverTimestamp(),
    };

    batch.set(
      ownerRef,
      {
        'status': blocked ? 'blocked' : 'active',
        'updatedAt': FieldValue.serverTimestamp(),
      },
      SetOptions(merge: true),
    );

    batch.set(accountStatusRef, statusData, SetOptions(merge: true));

    batch.set(logRef, {
      'adminUid': adminUid,
      'action': blocked ? 'block_user' : 'unblock_user',
      'targetType': 'user',
      'targetId': ownerUid,
      'oldValue': {},
      'newValue': statusData,
      'createdAt': FieldValue.serverTimestamp(),
    });

    await batch.commit();
  }
}
