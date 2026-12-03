import 'package:flutter/material.dart';

import '../../../../services/friendly_error_message.dart';
import '../controllers/owners_controller.dart';
import '../models/owner_model.dart';
import '../widgets/owner_status_tile.dart';

class OwnerDetailsScreen extends StatefulWidget {
  final String ownerUid;

  const OwnerDetailsScreen({
    super.key,
    required this.ownerUid,
  });

  @override
  State<OwnerDetailsScreen> createState() => _OwnerDetailsScreenState();
}

class _OwnerDetailsScreenState extends State<OwnerDetailsScreen> {
  final OwnersController _controller = OwnersController();
  bool _isSaving = false;

  Future<void> _blockOwner() async {
    final reason = await _askReason();
    if (reason == null || reason.trim().isEmpty) return;

    await _runAction(
      () => _controller.blockOwner(widget.ownerUid, reason),
      'Owner blocked.',
    );
  }

  Future<void> _unblockOwner() async {
    await _runAction(
      () => _controller.unblockOwner(widget.ownerUid),
      'Owner unblocked.',
    );
  }

  Future<void> _runAction(
    Future<void> Function() action,
    String message,
  ) async {
    if (_isSaving) return;
    setState(() => _isSaving = true);

    try {
      await action();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(message)),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(friendlyErrorMessage(e, fallback: 'Owner update failed.')),
          backgroundColor: Colors.red,
        ),
      );
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<String?> _askReason() async {
    final controller = TextEditingController();
    try {
      return showDialog<String>(
        context: context,
        builder: (context) {
          return AlertDialog(
            title: const Text('Block reason'),
            content: TextField(
              controller: controller,
              autofocus: true,
              decoration: const InputDecoration(
                hintText: 'Reason',
                border: OutlineInputBorder(),
              ),
              maxLines: 3,
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, controller.text),
                child: const Text('Block'),
              ),
            ],
          );
        },
      );
    } finally {
      controller.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Owner Details'),
      ),
      body: StreamBuilder<OwnerModel?>(
        stream: _controller.watchOwner(widget.ownerUid),
        builder: (context, ownerSnapshot) {
          final owner = ownerSnapshot.data;

          if (ownerSnapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }

          if (owner == null) {
            return const Center(child: Text('Owner not found.'));
          }

          return StreamBuilder<OwnerAccountStatus>(
            stream: _controller.watchAccountStatus(widget.ownerUid),
            builder: (context, statusSnapshot) {
              final accountStatus =
                  statusSnapshot.data ?? OwnerAccountStatus.empty();
              final isBlocked = owner.isBlocked || accountStatus.isBlocked;

              return ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Card(
                    elevation: 0,
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  owner.libraryName,
                                  style: const TextStyle(
                                    fontSize: 22,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                              ),
                              OwnerStatusTile(
                                status: isBlocked ? 'blocked' : owner.status,
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          _InfoRow(label: 'Owner', value: owner.ownerName),
                          _InfoRow(label: 'Email', value: owner.email),
                          _InfoRow(label: 'Phone', value: owner.phone),
                          _InfoRow(label: 'User ID', value: owner.userId),
                          _InfoRow(label: 'UID', value: owner.uid),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Card(
                    elevation: 0,
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Account Control',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          const SizedBox(height: 10),
                          if (accountStatus.blockReason.isNotEmpty)
                            Text('Reason: ${accountStatus.blockReason}'),
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 10,
                            runSpacing: 10,
                            children: [
                              FilledButton.icon(
                                onPressed: _isSaving || isBlocked
                                    ? null
                                    : _blockOwner,
                                icon: const Icon(Icons.block_rounded),
                                label: const Text('Block User'),
                              ),
                              FilledButton.tonalIcon(
                                onPressed: _isSaving || !isBlocked
                                    ? null
                                    : _unblockOwner,
                                icon: const Icon(Icons.lock_open_rounded),
                                label: const Text('Unblock User'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              );
            },
          );
        },
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  final String label;
  final String value;

  const _InfoRow({
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 86,
            child: Text(
              label,
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value.isEmpty ? '-' : value,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}
