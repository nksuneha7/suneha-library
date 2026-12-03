import 'package:cloud_firestore/cloud_firestore.dart';

class SupportTicketModel {
  final String id;
  final String ownerUid;
  final String ownerName;
  final String phone;
  final String subject;
  final String message;
  final String status;
  final String priority;
  final String adminReply;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  const SupportTicketModel({
    required this.id,
    required this.ownerUid,
    required this.ownerName,
    required this.phone,
    required this.subject,
    required this.message,
    required this.status,
    required this.priority,
    required this.adminReply,
    required this.createdAt,
    required this.updatedAt,
  });

  factory SupportTicketModel.fromMap(String id, Map<String, dynamic> map) {
    return SupportTicketModel(
      id: id,
      ownerUid: _text(map['ownerUid']),
      ownerName: _text(map['ownerName'], fallback: 'Owner'),
      phone: _text(map['phone']),
      subject: _text(map['subject'], fallback: 'Support Ticket'),
      message: _text(map['message']),
      status: _text(map['status'], fallback: 'open'),
      priority: _text(map['priority'], fallback: 'medium'),
      adminReply: _text(map['adminReply']),
      createdAt: _toDate(map['createdAt']),
      updatedAt: _toDate(map['updatedAt']),
    );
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
