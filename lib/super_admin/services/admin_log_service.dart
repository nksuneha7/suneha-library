import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

class AdminLogService {
  AdminLogService._();

  static final AdminLogService instance = AdminLogService._();

  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;

  Future<void> log({
    required String action,
    required String targetType,
    required String targetId,
    Map<String, dynamic>? oldValue,
    Map<String, dynamic>? newValue,
  }) async {
    final user = _auth.currentUser;
    if (user == null) return;

    await _firestore.collection('admin_logs').add({
      'adminUid': user.uid,
      'adminName': user.displayName ?? user.email ?? 'Super Admin',
      'action': action,
      'targetType': targetType,
      'targetId': targetId,
      'oldValue': oldValue ?? {},
      'newValue': newValue ?? {},
      'createdAt': FieldValue.serverTimestamp(),
    });
  }
}
