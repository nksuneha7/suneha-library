import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

class AccountDeletionScreen extends StatefulWidget {
  const AccountDeletionScreen({super.key});

  @override
  State<AccountDeletionScreen> createState() =>
      _AccountDeletionScreenState();
}

class _AccountDeletionScreenState extends State<AccountDeletionScreen> {
  final _reasonController = TextEditingController();
  final _confirmationController = TextEditingController();

  bool _understand = false;
  bool _submitting = false;

  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;

  @override
  void dispose() {
    _reasonController.dispose();
    _confirmationController.dispose();
    super.dispose();
  }

  DocumentReference<Map<String, dynamic>> get _requestRef {
    final uid = _auth.currentUser!.uid;

    return _firestore
        .collection('account_deletion_requests')
        .doc(uid);
  }

  Future<void> _submitRequest() async {
    final user = _auth.currentUser;

    if (user == null) {
      _showMessage('Your account session has expired. Please login again.');
      return;
    }

    if (!_understand) {
      _showMessage(
        'Please confirm that you understand the account deletion process.',
      );
      return;
    }

    if (_confirmationController.text.trim().toUpperCase() != 'DELETE') {
      _showMessage('Please type DELETE to confirm.');
      return;
    }

    setState(() => _submitting = true);

    try {
      final existing = await _requestRef.get();

      if (existing.exists) {
        _showMessage(
          'A deletion request already exists for this account.',
        );
        return;
      }

      final reason = _reasonController.text.trim();

      await _requestRef.set({
        'ownerUid': user.uid,
        'email': user.email ?? '',
        'reason': reason,
        'status': 'pending',
        'requestedAt': FieldValue.serverTimestamp(),
        'approvedAt': null,
        'scheduledDeleteAt': null,
        'rejectedAt': null,
        'rejectionReason': '',
        'completedAt': null,
        'adminUid': null,
      });

      if (!mounted) return;

      _showMessage(
        'Your account deletion request has been sent to Super Admin.',
      );
    } on FirebaseException catch (e) {
      if (mounted) {
        _showMessage(
          e.message ?? 'Could not submit the deletion request.',
        );
      }
    } catch (_) {
      if (mounted) {
        _showMessage(
          'Something went wrong. Please try again.',
        );
      }
    } finally {
      if (mounted) {
        setState(() => _submitting = false);
      }
    }
  }

  void _showMessage(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  String _formatTimestamp(dynamic value) {
    if (value is! Timestamp) return 'Not available';

    final date = value.toDate();

    final day = date.day.toString().padLeft(2, '0');
    final month = date.month.toString().padLeft(2, '0');
    final year = date.year.toString();

    final hour12 = date.hour == 0
        ? 12
        : date.hour > 12
        ? date.hour - 12
        : date.hour;

    final minute = date.minute.toString().padLeft(2, '0');
    final period = date.hour >= 12 ? 'PM' : 'AM';

    return '$day/$month/$year $hour12:$minute $period';
  }

  Widget _statusCard(Map<String, dynamic> data) {
    final status = (data['status'] ?? 'pending').toString();

    if (status == 'pending') {
      return Card(
        color: const Color(0xfffff7ed),
        child: const Padding(
          padding: EdgeInsets.all(16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Icons.hourglass_top_rounded,
                color: Color(0xffea580c),
              ),
              SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Your account deletion request is waiting for Super Admin approval.',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    if (status == 'approved') {
      return Card(
        color: const Color(0xfffff1f2),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  Icon(
                    Icons.warning_amber_rounded,
                    color: Color(0xffdc2626),
                  ),
                  SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Account deletion approved',
                      style: TextStyle(
                        fontWeight: FontWeight.w900,
                        fontSize: 16,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              const Text(
                'Your account has been scheduled for deletion. '
                    'The Super Admin will manually delete the account after the 24-hour waiting period.',
              ),
              const SizedBox(height: 10),
              Text(
                'Scheduled deletion: ${_formatTimestamp(data['scheduledDeleteAt'])}',
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
      );
    }

    if (status == 'rejected') {
      return Card(
        color: const Color(0xfff0fdf4),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  Icon(
                    Icons.cancel_outlined,
                    color: Color(0xff16a34a),
                  ),
                  SizedBox(width: 10),
                  Text(
                    'Deletion request rejected',
                    style: TextStyle(
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ],
              ),
              if ((data['rejectionReason'] ?? '')
                  .toString()
                  .trim()
                  .isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  'Reason: ${data['rejectionReason']}',
                ),
              ],
            ],
          ),
        ),
      );
    }

    if (status == 'completed') {
      return Card(
        color: const Color(0xfff1f5f9),
        child: const Padding(
          padding: EdgeInsets.all(16),
          child: Text(
            'Your account deletion request has been completed.',
            style: TextStyle(
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      );
    }

    return const SizedBox.shrink();
  }

  Widget _requestForm() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Request account deletion',
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w900,
          ),
        ),
        const SizedBox(height: 8),
        const Text(
          'Submitting this request does not immediately delete your account. '
              'A Super Admin will review your request.',
          style: TextStyle(
            color: Color(0xff64748b),
            height: 1.45,
          ),
        ),
        const SizedBox(height: 22),

        TextField(
          controller: _reasonController,
          maxLines: 4,
          decoration: const InputDecoration(
            labelText: 'Reason for deletion',
            hintText: 'Tell us why you want to delete your account',
            border: OutlineInputBorder(),
            alignLabelWithHint: true,
          ),
        ),

        const SizedBox(height: 18),

        CheckboxListTile(
          value: _understand,
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          title: const Text(
            'I understand that my account and library data may be permanently deleted.',
          ),
          onChanged: _submitting
              ? null
              : (value) {
            setState(() {
              _understand = value ?? false;
            });
          },
        ),

        const SizedBox(height: 10),

        TextField(
          controller: _confirmationController,
          textCapitalization: TextCapitalization.characters,
          decoration: const InputDecoration(
            labelText: 'Type DELETE to confirm',
            hintText: 'DELETE',
            border: OutlineInputBorder(),
          ),
        ),

        const SizedBox(height: 20),

        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xffdc2626),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 15),
            ),
            onPressed: _submitting ? null : _submitRequest,
            icon: _submitting
                ? const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(
                strokeWidth: 2,
              ),
            )
                : const Icon(Icons.delete_forever_rounded),
            label: Text(
              _submitting
                  ? 'Submitting...'
                  : 'Submit Delete Account Request',
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = _auth.currentUser;

    if (user == null) {
      return const Scaffold(
        body: Center(
          child: Text('Please login again.'),
        ),
      );
    }

    return Scaffold(
      backgroundColor: const Color(0xfff7f5fb),
      appBar: AppBar(
        backgroundColor: const Color(0xffdc2626),
        foregroundColor: Colors.white,
        title: const Text(
          'Delete Account',
          style: TextStyle(
            fontWeight: FontWeight.w900,
          ),
        ),
      ),
      body: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: _requestRef.snapshots(),
        builder: (context, snapshot) {
          final data = snapshot.data?.data();

          return ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Card(
                color: const Color(0xfffff1f2),
                child: const Padding(
                  padding: EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.warning_rounded,
                        color: Color(0xffdc2626),
                        size: 34,
                      ),
                      SizedBox(height: 12),
                      Text(
                        'Important',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w900,
                          color: Color(0xff991b1b),
                        ),
                      ),
                      SizedBox(height: 8),
                      Text(
                        'Account deletion is a permanent action. '
                            'Your library information and associated account data '
                            'may be permanently removed by the Super Admin.',
                        style: TextStyle(
                          height: 1.45,
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              const SizedBox(height: 18),

              if (data != null) ...[
                _statusCard(data),
                const SizedBox(height: 18),
              ],

              if (data == null ||
                  (data['status'] ?? '').toString() == 'rejected')
                _requestForm(),
            ],
          );
        },
      ),
    );
  }
}