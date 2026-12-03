import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../models/admin_model.dart';

class AdminAuthService {
  AdminAuthService._();

  static final AdminAuthService instance = AdminAuthService._();

  final FirebaseAuth _auth = FirebaseAuth.instance;
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  Future<AdminModel?> currentAdmin() async {
    final user = _auth.currentUser;
    if (user == null) return null;

    final doc = await _firestore.collection('super_admins').doc(user.uid).get();
    if (!doc.exists || doc.data() == null) return null;

    final admin = AdminModel.fromMap(doc.id, doc.data()!);
    return admin.isSuperAdmin ? admin : null;
  }

  Future<bool> isSuperAdmin() async {
    return (await currentAdmin()) != null;
  }
}
