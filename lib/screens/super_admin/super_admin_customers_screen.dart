import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../../services/super_admin_service.dart';
import 'super_admin_models.dart';
import 'super_admin_widgets.dart';

class SuperAdminCustomersScreen extends StatelessWidget {
  const SuperAdminCustomersScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: SuperAdminService.instance.librariesStream(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }

        final docs = snapshot.data?.docs ?? [];

        if (docs.isEmpty) {
          return const SuperAdminEmptyState(
            title: 'No libraries found',
            message: 'Registered library accounts will appear here.',
            icon: Icons.business_rounded,
          );
        }

        return ListView.separated(
          padding: const EdgeInsets.all(16),
          itemCount: docs.length,
          separatorBuilder: (_, __) => const SizedBox(height: 8),
          itemBuilder: (context, index) {
            final doc = docs[index];
            final library = SuperAdminLibrary.fromMap(doc.id, doc.data());

            return Card(
              child: ListTile(
                leading: const CircleAvatar(
                  child: Icon(Icons.business_rounded),
                ),
                title: Text(
                  library.libraryName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text('${library.ownerName}\n${library.email}'),
                isThreeLine: true,
                trailing: PopupMenuButton<String>(
                  onSelected: (value) async {
                    if (value == 'suspend') {
                      await SuperAdminService.instance.setLibrarySuspended(
                        uid: doc.id,
                        suspended: true,
                      );
                    }
                    if (value == 'activate') {
                      await SuperAdminService.instance.setLibrarySuspended(
                        uid: doc.id,
                        suspended: false,
                      );
                    }
                  },
                  itemBuilder: (context) => const [
                    PopupMenuItem(
                      value: 'activate',
                      child: Text('Activate'),
                    ),
                    PopupMenuItem(
                      value: 'suspend',
                      child: Text('Suspend'),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}
