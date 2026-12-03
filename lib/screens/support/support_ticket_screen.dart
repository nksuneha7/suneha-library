import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../services/friendly_error_message.dart';

class SupportTicketScreen extends StatefulWidget {
  const SupportTicketScreen({super.key});

  @override
  State<SupportTicketScreen> createState() => _SupportTicketScreenState();
}

class _SupportTicketScreenState extends State<SupportTicketScreen> {
  final _formKey = GlobalKey<FormState>();
  final _titleController = TextEditingController();
  final _messageController = TextEditingController();

  bool _isSaving = false;
  String _category = 'Fee Issue';
  String _priority = 'Normal';

  static const String _libraryId = 'default_library';

  final List<String> _categories = const [
    'Fee Issue',
    'Seat Issue',
    'Student Issue',
    'Login Issue',
    'Payment Issue',
    'Bug Report',
    'Feature Request',
    'Other',
  ];

  final List<String> _priorities = const [
    'Low',
    'Normal',
    'High',
    'Urgent',
  ];

  @override
  void dispose() {
    _titleController.dispose();
    _messageController.dispose();
    super.dispose();
  }

  String get _uid {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) throw Exception('Please log in to continue.');
    return user.uid;
  }

  CollectionReference<Map<String, dynamic>> get _ticketsRef {
    return FirebaseFirestore.instance
        .collection('users')
        .doc(_uid)
        .collection('libraries')
        .doc(_libraryId)
        .collection('support_tickets');
  }

  InputDecoration _decoration({
    required String label,
    required IconData icon,
    String? hint,
  }) {
    return InputDecoration(
      labelText: label,
      hintText: hint,
      prefixIcon: Icon(icon, color: const Color(0xff4f46e5)),
      filled: true,
      fillColor: Colors.white,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(22),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(22),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(22),
        borderSide: const BorderSide(color: Color(0xff7c3aed), width: 1.5),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(22),
        borderSide: const BorderSide(color: Color(0xffef4444), width: 1.2),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(22),
        borderSide: const BorderSide(color: Color(0xffef4444), width: 1.4),
      ),
    );
  }

  Widget _card({required Widget child}) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(.96),
        borderRadius: BorderRadius.circular(26),
        boxShadow: const [
          BoxShadow(
            color: Color(0x14000000),
            blurRadius: 18,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: child,
    );
  }

  Widget _header() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(30),
        gradient: const LinearGradient(
          colors: [Color(0xff4f46e5), Color(0xff7c3aed), Color(0xff2563eb)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x334f46e5),
            blurRadius: 22,
            offset: Offset(0, 12),
          ),
        ],
      ),
      child: const Row(
        children: [
          CircleAvatar(
            radius: 32,
            backgroundColor: Colors.white24,
            child: Icon(Icons.support_agent_rounded, color: Colors.white, size: 34),
          ),
          SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Create Support Ticket',
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w900,
                    fontSize: 24,
                  ),
                ),
                SizedBox(height: 6),
                Text(
                  'Share issue details so the support team can help you.',
                  style: TextStyle(
                    color: Colors.white70,
                    fontWeight: FontWeight.w700,
                    fontSize: 13.5,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _dropdown({
    required String label,
    required IconData icon,
    required String value,
    required List<String> items,
    required ValueChanged<String?> onChanged,
  }) {
    return DropdownButtonFormField<String>(
      value: value,
      isExpanded: true,
      decoration: _decoration(label: label, icon: icon),
      items: items
          .map(
            (e) => DropdownMenuItem<String>(
          value: e,
          child: Text(
            e,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
        ),
      )
          .toList(),
      onChanged: _isSaving ? null : onChanged,
    );
  }

  Future<void> _submitTicket() async {
    if (!_formKey.currentState!.validate()) return;

    FocusScope.of(context).unfocus();
    setState(() => _isSaving = true);

    try {
      final doc = _ticketsRef.doc();
      final user = FirebaseAuth.instance.currentUser;

      await doc.set({
        'id': doc.id,
        'ownerUid': _uid,
        'libraryId': _libraryId,
        'category': _category,
        'priority': _priority.toLowerCase(),
        'title': _titleController.text.trim(),
        'message': _messageController.text.trim(),
        'status': 'open',
        'supportPhone': '9992160175',
        'supportEmail': 'support.sunehalibrary@gmail.com',
        'userEmail': user?.email ?? '',
        'userPhone': user?.phoneNumber ?? '',
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Support ticket submitted successfully.'),
          backgroundColor: Color(0xff16a34a),
          behavior: SnackBarBehavior.floating,
        ),
      );
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(friendlyErrorMessage(e, fallback: 'Ticket submit failed.')),
          backgroundColor: const Color(0xffef4444),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Widget _tipsBox() {
    return _card(
      child: const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.lightbulb_rounded, color: Color(0xfff59e0b)),
              SizedBox(width: 8),
              Text(
                'How to write issue details',
                style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16),
              ),
            ],
          ),
          SizedBox(height: 10),
          Text(
            '- Which screen has the problem\n'
                '- Which action shows the error\n'
                '- Short student, seat, or fee details\n'
                '- Include the error message if available',
            style: TextStyle(
              color: Color(0xff475569),
              fontWeight: FontWeight.w700,
              height: 1.45,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xfff3f4ff),
      appBar: AppBar(
        elevation: 0,
        title: const Text(
          'Report Problem',
          style: TextStyle(fontWeight: FontWeight.w900),
        ),
        flexibleSpace: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              colors: [Color(0xff4f46e5), Color(0xff7c3aed), Color(0xff2563eb)],
            ),
          ),
        ),
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final maxWidth = constraints.maxWidth > 720 ? 680.0 : double.infinity;

            return SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Center(
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: maxWidth),
                  child: Form(
                    key: _formKey,
                    child: Column(
                      children: [
                        _header(),
                        const SizedBox(height: 16),
                        _card(
                          child: Column(
                            children: [
                              _dropdown(
                                label: 'Issue Category',
                                icon: Icons.category_rounded,
                                value: _category,
                                items: _categories,
                                onChanged: (value) {
                                  if (value == null) return;
                                  setState(() => _category = value);
                                },
                              ),
                              const SizedBox(height: 14),
                              _dropdown(
                                label: 'Priority',
                                icon: Icons.flag_rounded,
                                value: _priority,
                                items: _priorities,
                                onChanged: (value) {
                                  if (value == null) return;
                                  setState(() => _priority = value);
                                },
                              ),
                              const SizedBox(height: 14),
                              TextFormField(
                                controller: _titleController,
                                enabled: !_isSaving,
                                textCapitalization: TextCapitalization.sentences,
                                decoration: _decoration(
                                  label: 'Issue Title',
                                  hint: 'Example: Pending fee is not updating',
                                  icon: Icons.title_rounded,
                                ),
                                validator: (value) {
                                  final text = value?.trim() ?? '';
                                  if (text.isEmpty) return 'Title is required';
                                  if (text.length < 5) return 'Please write a clearer title';
                                  return null;
                                },
                              ),
                              const SizedBox(height: 14),
                              TextFormField(
                                controller: _messageController,
                                enabled: !_isSaving,
                                minLines: 5,
                                maxLines: 8,
                                textCapitalization: TextCapitalization.sentences,
                                decoration: _decoration(
                                  label: 'Describe Issue',
                                  hint: 'Write your problem in detail...',
                                  icon: Icons.description_rounded,
                                ),
                                validator: (value) {
                                  final text = value?.trim() ?? '';
                                  if (text.isEmpty) return 'Message is required';
                                  if (text.length < 15) return 'Please add more issue details';
                                  return null;
                                },
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                        _tipsBox(),
                        const SizedBox(height: 22),
                        SizedBox(
                          width: double.infinity,
                          height: 58,
                          child: ElevatedButton.icon(
                            onPressed: _isSaving ? null : _submitTicket,
                            icon: _isSaving
                                ? const SizedBox(
                              height: 20,
                              width: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                                : const Icon(Icons.send_rounded),
                            label: Text(
                              _isSaving ? 'Submitting...' : 'Submit Ticket',
                              style: const TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xff4f46e5),
                              foregroundColor: Colors.white,
                              disabledBackgroundColor: const Color(0xffc4b5fd),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(22),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 20),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
