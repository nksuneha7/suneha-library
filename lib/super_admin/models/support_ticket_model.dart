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
  final Timestamp? createdAt;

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
  });

  factory SupportTicketModel.fromMap(String id, Map<String, dynamic> map) {
    return SupportTicketModel(
      id: id,
      ownerUid: _text(map['ownerUid']),
      ownerName: _text(map['ownerName']),
      phone: _text(map['phone']),
      subject: _text(map['subject']),
      message: _text(map['message']),
      status: _text(map['status']),
      priority: _text(map['priority']),
      adminReply: _text(map['adminReply']),
      createdAt: map['createdAt'] is Timestamp ? map['createdAt'] as Timestamp : null,
    );
  }
}

String _text(dynamic value) => value?.toString().trim() ?? '';
