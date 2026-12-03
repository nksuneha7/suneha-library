import 'package:cloud_firestore/cloud_firestore.dart';

class OwnerModel {
  final String uid;
  final String libraryName;
  final String ownerName;
  final String email;
  final String phone;
  final String userId;
  final String status;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  const OwnerModel({
    required this.uid,
    required this.libraryName,
    required this.ownerName,
    required this.email,
    required this.phone,
    required this.userId,
    required this.status,
    required this.createdAt,
    required this.updatedAt,
  });

  bool get isBlocked => status.toLowerCase() == 'blocked';

  factory OwnerModel.fromMap(String uid, Map<String, dynamic> map) {
    return OwnerModel(
      uid: uid,
      libraryName: _text(map['libraryName'], fallback: 'Library'),
      ownerName: _text(
        map['ownerName'] ?? map['libraryOwnerName'],
        fallback: 'Owner',
      ),
      email: _text(map['email']),
      phone: _text(map['phone']),
      userId: _text(map['userId']),
      status: _text(map['status'], fallback: 'active'),
      createdAt: _toDate(map['createdAt']),
      updatedAt: _toDate(map['updatedAt']),
    );
  }

  bool matches(String query) {
    final clean = query.trim().toLowerCase();
    if (clean.isEmpty) return true;

    return '$libraryName $ownerName $email $phone $userId'
        .toLowerCase()
        .contains(clean);
  }
}

class OwnerAccountStatus {
  final bool isBlocked;
  final String blockReason;
  final DateTime? blockedAt;
  final String blockedBy;
  final DateTime? updatedAt;

  const OwnerAccountStatus({
    required this.isBlocked,
    required this.blockReason,
    required this.blockedAt,
    required this.blockedBy,
    required this.updatedAt,
  });

  factory OwnerAccountStatus.empty() {
    return const OwnerAccountStatus(
      isBlocked: false,
      blockReason: '',
      blockedAt: null,
      blockedBy: '',
      updatedAt: null,
    );
  }

  factory OwnerAccountStatus.fromMap(Map<String, dynamic> map) {
    return OwnerAccountStatus(
      isBlocked: map['isBlocked'] == true,
      blockReason: _text(map['blockReason']),
      blockedAt: _toDate(map['blockedAt']),
      blockedBy: _text(map['blockedBy']),
      updatedAt: _toDate(map['updatedAt']),
    );
  }
}

class OwnerPage {
  final List<OwnerModel> owners;
  final DocumentSnapshot<Map<String, dynamic>>? lastDocument;
  final bool hasMore;

  const OwnerPage({
    required this.owners,
    required this.lastDocument,
    required this.hasMore,
  });
}

class OwnerSummary {
  final int totalOwners;

  const OwnerSummary({
    required this.totalOwners,
  });
}

String _text(dynamic value, {String fallback = ''}) {
  final text = value?.toString().trim() ?? '';
  return text.isEmpty ? fallback : text;
}

DateTime? _toDate(dynamic value) {
  if (value is Timestamp) return value.toDate();
  if (value is DateTime) return value;
  return DateTime.tryParse(value?.toString() ?? '');
}
