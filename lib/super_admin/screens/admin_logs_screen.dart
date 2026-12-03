import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

class AdminLogsScreen extends StatelessWidget {
  const AdminLogsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance.collection('admin_logs').orderBy('createdAt', descending: true).limit(100).snapshots(),
      builder: (context, snapshot) {
        final docs = snapshot.data?.docs ?? [];
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const Text('Admin Logs', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
            const SizedBox(height: 12),
            for (final doc in docs)
              Card(
                child: ListTile(
                  title: Text((doc.data()['action'] ?? '').toString()),
                  subtitle: Text('${doc.data()['targetType']} | ${doc.data()['targetId']}'),
                ),
              ),
          ],
        );
      },
    );
  }
}
