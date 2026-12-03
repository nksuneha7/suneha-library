import 'package:cloud_firestore/cloud_firestore.dart';

class LogModel {
  final String id;
  final String adminUid;
  final String adminName;
  final String action;
  final String targetType;
  final String targetId;
  final Map<String, dynamic> oldValue;
  final Map<String, dynamic> newValue;
  final String ipAddress;
  final String deviceInfo;
  final DateTime? createdAt;

  const LogModel({
    required this.id,
    required this.adminUid,
    required this.adminName,
    required this.action,
    required this.targetType,
    required this.targetId,
    required this.oldValue,
    required this.newValue,
    required this.ipAddress,
    required this.deviceInfo,
    required this.createdAt,
  });

  factory LogModel.fromMap(String id, Map<String, dynamic> map) {
    return LogModel(
      id: id,
      adminUid: _text(map['adminUid']),
      adminName: _text(map['adminName']),
      action: _text(map['action']),
      targetType: _text(map['targetType']),
      targetId: _text(map['targetId']),
      oldValue: Map<String, dynamic>.from(map['oldValue'] ?? {}),
      newValue: Map<String, dynamic>.from(map['newValue'] ?? {}),
      ipAddress: _text(map['ipAddress']),
      deviceInfo: _text(map['deviceInfo']),
      createdAt: _toDate(map['createdAt']),
    );
  }
}

String _text(dynamic value) => value?.toString().trim() ?? '';

DateTime? _toDate(dynamic value) {
  if (value is Timestamp) return value.toDate();
  if (value is DateTime) return value;
  return DateTime.tryParse(value?.toString() ?? '');
}
