import 'package:flutter/material.dart';

import '../services/admin_user_service.dart';

class AdminUserDetailScreen extends StatelessWidget {
  final String ownerUid;

  const AdminUserDetailScreen({super.key, required this.ownerUid});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Owner Profile')),
      body: StreamBuilder(
        stream: AdminUserService.instance.userStream(ownerUid),
        builder: (context, snapshot) {
          final data = snapshot.data?.data() ?? {};
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Card(
                child: ListTile(
                  title: Text((data['libraryName'] ?? 'Library').toString()),
                  subtitle: Text((data['email'] ?? '').toString()),
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  FilledButton.icon(
                    onPressed: () => AdminUserService.instance.setBlocked(ownerUid: ownerUid, blocked: false),
                    icon: const Icon(Icons.lock_open_rounded),
                    label: const Text('Unblock'),
                  ),
                  FilledButton.tonalIcon(
                    onPressed: () => AdminUserService.instance.setBlocked(ownerUid: ownerUid, blocked: true, reason: 'Blocked by super admin'),
                    icon: const Icon(Icons.block_rounded),
                    label: const Text('Block'),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              const Text('Library data should open in read-only mode from here.'),
            ],
          );
        },
      ),
    );
  }
}
