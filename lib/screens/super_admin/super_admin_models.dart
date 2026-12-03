class SuperAdminStats {
  final int totalLibraries;
  final int activeLibraries;
  final int expiredLibraries;
  final int trialLibraries;
  final int totalUsers;
  final double lifetimeRevenue;

  const SuperAdminStats({
    required this.totalLibraries,
    required this.activeLibraries,
    required this.expiredLibraries,
    required this.trialLibraries,
    required this.totalUsers,
    required this.lifetimeRevenue,
  });

  factory SuperAdminStats.empty() {
    return const SuperAdminStats(
      totalLibraries: 0,
      activeLibraries: 0,
      expiredLibraries: 0,
      trialLibraries: 0,
      totalUsers: 0,
      lifetimeRevenue: 0,
    );
  }

  factory SuperAdminStats.fromMap(Map<String, dynamic> map) {
    return SuperAdminStats(
      totalLibraries: _toInt(map['totalLibraries']),
      activeLibraries: _toInt(map['activeLibraries']),
      expiredLibraries: _toInt(map['expiredLibraries']),
      trialLibraries: _toInt(map['trialLibraries']),
      totalUsers: _toInt(map['totalUsers']),
      lifetimeRevenue: _toDouble(map['lifetimeRevenue']),
    );
  }
}

class SuperAdminLibrary {
  final String uid;
  final String libraryName;
  final String ownerName;
  final String email;
  final String phone;

  const SuperAdminLibrary({
    required this.uid,
    required this.libraryName,
    required this.ownerName,
    required this.email,
    required this.phone,
  });

  factory SuperAdminLibrary.fromMap(String uid, Map<String, dynamic> map) {
    return SuperAdminLibrary(
      uid: uid,
      libraryName: _text(map['libraryName'], fallback: 'Library'),
      ownerName: _text(
        map['ownerName'] ?? map['libraryOwnerName'],
        fallback: 'Owner',
      ),
      email: _text(map['email']),
      phone: _text(map['phone']),
    );
  }
}

class SuperAdminPlan {
  final String id;
  final String name;
  final double monthlyPrice;
  final double yearlyPrice;

  const SuperAdminPlan({
    required this.id,
    required this.name,
    required this.monthlyPrice,
    required this.yearlyPrice,
  });

  factory SuperAdminPlan.fromMap(String id, Map<String, dynamic> map) {
    return SuperAdminPlan(
      id: id,
      name: _text(map['name'], fallback: id),
      monthlyPrice: _toDouble(map['monthlyPrice']),
      yearlyPrice: _toDouble(map['yearlyPrice']),
    );
  }
}

String _text(dynamic value, {String fallback = ''}) {
  final text = value?.toString().trim() ?? '';
  return text.isEmpty ? fallback : text;
}

int _toInt(dynamic value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '') ?? 0;
}

double _toDouble(dynamic value) {
  if (value is double) return value;
  if (value is num) return value.toDouble();
  return double.tryParse(value?.toString() ?? '') ?? 0;
}
