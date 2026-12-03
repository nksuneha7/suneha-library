import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../../core/constants/admin_firestore_paths.dart';
import '../../../services/friendly_error_message.dart';

class SuperAdminAccessCheck {
  final String uid;
  final String email;
  final bool documentExists;
  final bool isActive;
  final String role;
  final List<String> fieldNames;
  final String? error;

  const SuperAdminAccessCheck({
    required this.uid,
    required this.email,
    required this.documentExists,
    required this.isActive,
    required this.role,
    this.fieldNames = const [],
    this.error,
  });

  bool get allowed => documentExists && isActive && role == 'super_admin';

  String get message {
    if (error != null) return error!;
    if (uid.isEmpty) return 'Please log in to continue.';
    if (!documentExists) {
      return 'No Super Admin profile was found for this UID.';
    }
    if (!isActive) return 'This Super Admin account is not active.';
    if (role != 'super_admin') return 'This account does not have the Super Admin role.';
    return 'Super Admin access is active.';
  }
}

class SuperAdminAuthService {
  SuperAdminAuthService._();

  static final SuperAdminAuthService instance = SuperAdminAuthService._();

  final FirebaseAuth _auth = FirebaseAuth.instance;
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  User? get currentUser => _auth.currentUser;

  Future<bool> isCurrentUserSuperAdmin() async {
    final check = await checkCurrentUserSuperAdminAccess();
    return check.allowed;
  }

  Future<SuperAdminAccessCheck> checkCurrentUserSuperAdminAccess() async {
    final user = _auth.currentUser;
    if (user == null) {
      return const SuperAdminAccessCheck(
        uid: '',
        email: '',
        documentExists: false,
        isActive: false,
        role: '',
      );
    }

    try {
      final doc = await _firestore
          .collection(AdminFirestorePaths.superAdmins)
          .doc(user.uid)
          .get(const GetOptions(source: Source.server));

      final data = doc.data();
      if (!doc.exists || data == null) {
        return SuperAdminAccessCheck(
          uid: user.uid,
          email: user.email ?? '',
          documentExists: false,
          isActive: false,
          role: '',
        );
      }

      final normalizedData = <String, dynamic>{
        for (final entry in data.entries)
          entry.key.toString().trim().toLowerCase(): entry.value,
      };
      final role =
          normalizedData['role']?.toString().trim().toLowerCase() ?? '';

      return SuperAdminAccessCheck(
        uid: user.uid,
        email: user.email ?? '',
        documentExists: true,
        isActive: normalizedData['isactive'] == true,
        role: role,
        fieldNames: data.keys.map((key) => key.toString()).toList()
          ..sort(),
      );
    } catch (error) {
      return SuperAdminAccessCheck(
        uid: user.uid,
        email: user.email ?? '',
        documentExists: false,
        isActive: false,
        role: '',
        error: friendlyErrorMessage(error, fallback: 'Super Admin access check failed.'),
      );
    }
  }
}
