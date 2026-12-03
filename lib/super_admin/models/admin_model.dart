class AdminModel {
  final String uid;
  final String name;
  final String email;
  final String phone;
  final String role;
  final bool isActive;
  final Map<String, bool> permissions;

  const AdminModel({
    required this.uid,
    required this.name,
    required this.email,
    required this.phone,
    required this.role,
    required this.isActive,
    required this.permissions,
  });

  bool get isSuperAdmin => role == 'super_admin' && isActive;

  factory AdminModel.fromMap(String uid, Map<String, dynamic> map) {
    final rawPermissions = Map<String, dynamic>.from(map['permissions'] ?? {});
    return AdminModel(
      uid: uid,
      name: _text(map['name']),
      email: _text(map['email']),
      phone: _text(map['phone']),
      role: _text(map['role']),
      isActive: map['isActive'] == true,
      permissions: rawPermissions.map((key, value) => MapEntry(key, value == true)),
    );
  }
}

String _text(dynamic value) => value?.toString().trim() ?? '';
