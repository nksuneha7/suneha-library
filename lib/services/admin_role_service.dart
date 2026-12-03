import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

class AdminRoleService {
  AdminRoleService._();

  static final AdminRoleService instance = AdminRoleService._();

  final FirebaseAuth _auth = FirebaseAuth.instance;
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  Future<bool> isCurrentUserSuperAdmin() async {
    final user = _auth.currentUser;
    if (user == null) return false;

    final adminDoc =
        await _firestore.collection('super_admins').doc(user.uid).get();

    final data = adminDoc.data();
    if (!adminDoc.exists || data == null) return false;

    return data['isActive'] == true &&
        data['role']?.toString().toLowerCase() == 'super_admin';
  }
}
