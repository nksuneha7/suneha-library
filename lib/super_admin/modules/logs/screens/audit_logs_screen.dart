import 'package:flutter/material.dart';

import '../controllers/logs_controller.dart';
import '../models/log_model.dart';
import '../widgets/log_card.dart';

class AuditLogsScreen extends StatefulWidget {
  const AuditLogsScreen({super.key});

  @override
  State<AuditLogsScreen> createState() => _AuditLogsScreenState();
}

class _AuditLogsScreenState extends State<AuditLogsScreen> {
  final LogsController _controller = LogsController();
  String? _targetType;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<LogModel>>(
      stream: _controller.watchLogs(targetType: _targetType),
      builder: (context, snapshot) {
        final logs = snapshot.data ?? const [];

        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const Text(
              'Admin Logs',
              style: TextStyle(fontSize: 24, fontWeight: FontWeight.w900),
            ),
            const SizedBox(height: 4),
            Text(
              'Who changed what, when, and which record was affected.',
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              children: [
                _FilterChip(
                  label: 'All',
                  selected: _targetType == null,
                  onTap: () => setState(() => _targetType = null),
                ),
                for (final type in [
                  'user',
                  'plan',
                  'subscription',
                  'payment',
                  'app_config',
                  'support_ticket',
                ])
                  _FilterChip(
                    label: type,
                    selected: _targetType == type,
                    onTap: () => setState(() => _targetType = type),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            if (snapshot.connectionState == ConnectionState.waiting)
              const Center(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: CircularProgressIndicator(),
                ),
              )
            else if (logs.isEmpty)
              const Card(
                elevation: 0,
                child: Padding(
                  padding: EdgeInsets.all(18),
                  child: Text('No logs found.'),
                ),
              )
            else
              for (final log in logs)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: LogCard(
                    log: log,
                    onTap: () => _showLog(context, log),
                  ),
                ),
          ],
        );
      },
    );
  }

  void _showLog(BuildContext context, LogModel log) {
    showDialog<void>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: Text(log.action.isEmpty ? 'Admin Log' : log.action),
          content: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                _Line(label: 'Admin', value: log.adminName.isEmpty ? log.adminUid : log.adminName),
                _Line(label: 'Target Type', value: log.targetType),
                _Line(label: 'Target ID', value: log.targetId),
                _Line(label: 'New Value', value: log.newValue.toString()),
                if (log.oldValue.isNotEmpty)
                  _Line(label: 'Old Value', value: log.oldValue.toString()),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close'),
            ),
          ],
        );
      },
    );
  }
}

class _FilterChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _FilterChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => onTap(),
    );
  }
}

class _Line extends StatelessWidget {
  final String label;
  final String value;

  const _Line({
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text('$label: ${value.isEmpty ? '-' : value}'),
    );
  }
}
