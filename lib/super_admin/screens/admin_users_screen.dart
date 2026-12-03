import 'package:flutter/material.dart';

import '../services/admin_user_service.dart';
import '../widgets/user_status_badge.dart';
import 'admin_user_detail_screen.dart';

class AdminUsersScreen extends StatefulWidget {
  const AdminUsersScreen({super.key});

  @override
  State<AdminUsersScreen> createState() => _AdminUsersScreenState();
}

class _AdminUsersScreenState extends State<AdminUsersScreen> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: TextField(
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search_rounded),
              hintText: 'Search by name, phone, email, library name',
              border: OutlineInputBorder(),
            ),
            onChanged: (value) => setState(() => _query = value.trim().toLowerCase()),
          ),
        ),
        Expanded(
          child: StreamBuilder(
            stream: AdminUserService.instance.usersStream(),
            builder: (context, snapshot) {
              final docs = snapshot.data?.docs ?? [];
              final filtered = docs.where((doc) {
                final data = doc.data();
                final text = '${data['ownerName']} ${data['libraryOwnerName']} ${data['libraryName']} ${data['email']} ${data['phone']}'.toLowerCase();
                return _query.isEmpty || text.contains(_query);
              }).toList();

              return ListView.separated(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                itemCount: filtered.length,
                separatorBuilder: (_, __) => const SizedBox(height: 8),
                itemBuilder: (context, index) {
                  final doc = filtered[index];
                  final data = doc.data();
                  final name = (data['libraryName'] ?? data['ownerName'] ?? 'Library').toString();
                  final email = (data['email'] ?? '').toString();
                  final status = (data['status'] ?? 'active').toString();
                  return Card(
                    child: ListTile(
                      title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: Text(email),
                      trailing: UserStatusBadge(status: status),
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => AdminUserDetailScreen(ownerUid: doc.id)),
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }
}
