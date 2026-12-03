import 'package:flutter/material.dart';

import '../models/log_model.dart';

class LogCard extends StatelessWidget {
  final LogModel log;
  final VoidCallback onTap;

  const LogCard({
    super.key,
    required this.log,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      elevation: 0,
      child: ListTile(
        onTap: onTap,
        leading: const CircleAvatar(child: Icon(Icons.history_rounded)),
        title: Text(
          log.action.isEmpty ? 'Admin action' : log.action,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.w900),
        ),
        subtitle: Text(
          '${log.targetType} • ${log.targetId}\n${log.adminName.isEmpty ? log.adminUid : log.adminName}',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        isThreeLine: true,
      ),
    );
  }
}
