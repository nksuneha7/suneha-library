import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../models/support_ticket_model.dart';
import '../widgets/user_status_badge.dart';

class AdminSupportScreen extends StatelessWidget {
  const AdminSupportScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance.collection('support_tickets').orderBy('createdAt', descending: true).limit(50).snapshots(),
      builder: (context, snapshot) {
        final docs = snapshot.data?.docs ?? [];
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const Text('Support Tickets', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
            const SizedBox(height: 12),
            for (final doc in docs)
              Builder(builder: (_) {
                final ticket = SupportTicketModel.fromMap(doc.id, doc.data());
                return Card(
                  child: ListTile(
                    title: Text(ticket.subject),
                    subtitle: Text('${ticket.ownerName}\n${ticket.message}'),
                    isThreeLine: true,
                    trailing: UserStatusBadge(status: ticket.status),
                  ),
                );
              }),
          ],
        );
      },
    );
  }
}
