import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import 'admin_log_service.dart';

class AccountDeletionRequestService {
  AccountDeletionRequestService._();

  static final AccountDeletionRequestService instance =
  AccountDeletionRequestService._();

  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;

  CollectionReference<Map<String, dynamic>> get _requests =>
      _firestore.collection('account_deletion_requests');

  Stream<QuerySnapshot<Map<String, dynamic>>> requestsStream() {
    return _requests
        .orderBy('requestedAt', descending: true)
        .snapshots();
  }

  /// Super Admin approves the deletion request.
  ///
  /// No deletion time/countdown is stored.
  /// The owner will simply see that the account will be deleted
  /// within 24 hours.
  Future<void> approve(String ownerUid) async {
    final adminUid = _auth.currentUser?.uid;

    if (adminUid == null) {
      throw StateError('Super Admin session not found.');
    }

    final ref = _requests.doc(ownerUid);

    final snapshot = await ref.get();

    if (!snapshot.exists) {
      throw StateError('Deletion request not found.');
    }

    final data = snapshot.data()!;

    if (data['status'] != 'pending') {
      throw StateError(
        'Only pending deletion requests can be approved.',
      );
    }

    await ref.update({
      'status': 'approved',
      'approvedAt': FieldValue.serverTimestamp(),
      'adminUid': adminUid,
      'adminMessage':
      'Your account deletion request has been approved. '
          'Your account will be deleted within 24 hours. '
          'If you did not request this, please contact Super Admin immediately.',
    });

    await AdminLogService.instance.log(
      action: 'approve_account_deletion',
      targetType: 'user',
      targetId: ownerUid,
      newValue: {
        'status': 'approved',
        'message':
        'Account will be deleted within 24 hours.',
      },
    );
  }

  /// Super Admin rejects the deletion request.
  Future<void> reject({
    required String ownerUid,
    required String reason,
  }) async {
    final adminUid = _auth.currentUser?.uid;

    if (adminUid == null) {
      throw StateError('Super Admin session not found.');
    }

    final ref = _requests.doc(ownerUid);

    final snapshot = await ref.get();

    if (!snapshot.exists) {
      throw StateError('Deletion request not found.');
    }

    final data = snapshot.data()!;

    if (data['status'] != 'pending') {
      throw StateError(
        'Only pending deletion requests can be rejected.',
      );
    }

    final cleanReason = reason.trim();

    await ref.update({
      'status': 'rejected',
      'rejectedAt': FieldValue.serverTimestamp(),
      'rejectionReason': cleanReason,
      'adminUid': adminUid,
      'adminMessage': cleanReason.isEmpty
          ? 'Your account deletion request was rejected by Super Admin.'
          : 'Your account deletion request was rejected: $cleanReason',
    });

    await AdminLogService.instance.log(
      action: 'reject_account_deletion',
      targetType: 'user',
      targetId: ownerUid,
      newValue: {
        'status': 'rejected',
        'reason': cleanReason,
      },
    );
  }

  /// Mark the request as completed after the Super Admin
  /// has manually deleted the user's account/data.
  ///
  /// There is intentionally NO local/device time check here.
  /// Super Admin is responsible for completing the manual deletion
  /// within the communicated 24-hour period.
  Future<void> markCompleted(String ownerUid) async {
    final adminUid = _auth.currentUser?.uid;

    if (adminUid == null) {
      throw StateError('Super Admin session not found.');
    }

    final ref = _requests.doc(ownerUid);

    final snapshot = await ref.get();

    if (!snapshot.exists) {
      throw StateError('Deletion request not found.');
    }

    final data = snapshot.data()!;

    if (data['status'] != 'approved') {
      throw StateError(
        'Only approved requests can be marked completed.',
      );
    }

    await ref.update({
      'status': 'completed',
      'completedAt': FieldValue.serverTimestamp(),
      'adminUid': adminUid,
      'adminMessage':
      'Your account deletion has been completed by Super Admin.',
    });

    await AdminLogService.instance.log(
      action: 'complete_account_deletion',
      targetType: 'user',
      targetId: ownerUid,
      newValue: {
        'status': 'completed',
      },
    );
  }

  /// Remove a deletion request.
  Future<void> removeRequest(String ownerUid) async {
    await _requests.doc(ownerUid).delete();
  }
}