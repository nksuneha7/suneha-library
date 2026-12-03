import 'package:cloud_firestore/cloud_firestore.dart';

class NotificationModel {
  final String id;
  final String title;
  final String message;
  final String target;
  final List<String> selectedOwnerUids;
  final String sentBy;
  final bool isActive;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  const NotificationModel({
    required this.id,
    required this.title,
    required this.message,
    required this.target,
    required this.selectedOwnerUids,
    required this.sentBy,
    required this.isActive,
    required this.createdAt,
    required this.updatedAt,
  });

  factory NotificationModel.fromMap(String id, Map<String, dynamic> map) {
    return NotificationModel(
      id: id,
      title: _text(map['title'], fallback: 'Notification'),
      message: _text(map['message']),
      target: _text(map['target'], fallback: 'all'),
      selectedOwnerUids:
          (map['selectedOwnerUids'] as List<dynamic>? ?? const [])
              .map((item) => item.toString())
              .toList(growable: false),
      sentBy: _text(map['sentBy']),
      isActive: map['isActive'] != false,
      createdAt: _toDate(map['createdAt']),
      updatedAt: _toDate(map['updatedAt']),
    );
  }
}

class NotificationWriteRequest {
  final String title;
  final String message;
  final String target;
  final List<String> selectedOwnerUids;
  final bool isActive;

  const NotificationWriteRequest({
    required this.title,
    required this.message,
    required this.target,
    required this.selectedOwnerUids,
    required this.isActive,
  });

  Map<String, dynamic> toMap(String sentBy) {
    return {
      'title': title.trim(),
      'message': message.trim(),
      'target': target,
      'selectedOwnerUids': selectedOwnerUids,
      'sentBy': sentBy,
      'isActive': isActive,
    };
  }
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
