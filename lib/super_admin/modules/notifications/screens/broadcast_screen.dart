import 'package:flutter/material.dart';

import '../../../../services/friendly_error_message.dart';
import '../controllers/notifications_controller.dart';
import '../models/notification_model.dart';
import '../widgets/notification_card.dart';

class BroadcastScreen extends StatefulWidget {
  const BroadcastScreen({super.key});

  @override
  State<BroadcastScreen> createState() => _BroadcastScreenState();
}

class _BroadcastScreenState extends State<BroadcastScreen> {
  final NotificationsController _controller = NotificationsController();
  final TextEditingController _titleController = TextEditingController();
  final TextEditingController _messageController = TextEditingController();
  final TextEditingController _selectedUidsController = TextEditingController();
  String _target = 'all';
  bool _isActive = true;
  bool _isSaving = false;

  @override
  void dispose() {
    _titleController.dispose();
    _messageController.dispose();
    _selectedUidsController.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (_isSaving) return;
    setState(() => _isSaving = true);

    try {
      await _controller.createNotification(
        NotificationWriteRequest(
          title: _titleController.text,
          message: _messageController.text,
          target: _target,
          selectedOwnerUids: _selectedUidsController.text
              .split(',')
              .map((item) => item.trim())
              .where((item) => item.isNotEmpty)
              .toList(growable: false),
          isActive: _isActive,
        ),
      );
      _titleController.clear();
      _messageController.clear();
      _selectedUidsController.clear();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Notification saved.')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(friendlyErrorMessage(e, fallback: 'Notification save failed.')),
          backgroundColor: Colors.red,
        ),
      );
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<NotificationModel>>(
      stream: _controller.watchNotifications(),
      builder: (context, snapshot) {
        final notifications = snapshot.data ?? const [];
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const Text(
              'Broadcast Messages',
              style: TextStyle(fontSize: 24, fontWeight: FontWeight.w900),
            ),
            const SizedBox(height: 4),
            Text(
              'Create app notices, offers, reminders and update messages.',
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 14),
            Card(
              elevation: 0,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    TextField(
                      controller: _titleController,
                      decoration: const InputDecoration(
                        labelText: 'Title',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _messageController,
                      maxLines: 4,
                      decoration: const InputDecoration(
                        labelText: 'Message',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      initialValue: _target,
                      decoration: const InputDecoration(
                        labelText: 'Target',
                        border: OutlineInputBorder(),
                      ),
                      items: const [
                        DropdownMenuItem(value: 'all', child: Text('all')),
                        DropdownMenuItem(value: 'active', child: Text('active')),
                        DropdownMenuItem(value: 'expired', child: Text('expired')),
                        DropdownMenuItem(value: 'selected', child: Text('selected')),
                      ],
                      onChanged: (value) {
                        if (value != null) setState(() => _target = value);
                      },
                    ),
                    if (_target == 'selected') ...[
                      const SizedBox(height: 12),
                      TextField(
                        controller: _selectedUidsController,
                        decoration: const InputDecoration(
                          labelText: 'Selected owner UIDs, comma separated',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ],
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Active'),
                      value: _isActive,
                      onChanged: (value) => setState(() => _isActive = value),
                    ),
                    Align(
                      alignment: Alignment.centerRight,
                      child: FilledButton.icon(
                        onPressed: _isSaving ? null : _send,
                        icon: _isSaving
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.send_rounded),
                        label: Text(_isSaving ? 'Saving...' : 'Save Message'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            const Text(
              'Recent Messages',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
            ),
            const SizedBox(height: 8),
            if (notifications.isEmpty)
              const Card(
                elevation: 0,
                child: Padding(
                  padding: EdgeInsets.all(18),
                  child: Text('No notifications found.'),
                ),
              )
            else
              for (final notification in notifications)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: NotificationCard(notification: notification),
                ),
          ],
        );
      },
    );
  }
}
