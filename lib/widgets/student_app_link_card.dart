import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/student_model.dart';
import '../screens/subscription_access_gate.dart';
import '../services/attendance_service.dart';
import '../services/friendly_error_message.dart';

class StudentAppLinkCard extends StatefulWidget {
  const StudentAppLinkCard({
    super.key,
    required this.student,
    this.autoLoad = true,
    this.isReadOnlyOverride,
    this.loadLinkStatusFn,
    this.createLinkCodeFn,
    this.unlinkFn,
  });

  final StudentModel student;
  final bool autoLoad;
  final bool? isReadOnlyOverride;
  final Future<StudentAppLinkStatus?> Function(String studentId)?
      loadLinkStatusFn;
  final Future<StudentLinkCodeResult> Function(String studentId)?
      createLinkCodeFn;
  final Future<void> Function(String studentId)? unlinkFn;

  @override
  State<StudentAppLinkCard> createState() => _StudentAppLinkCardState();
}

class _StudentAppLinkCardState extends State<StudentAppLinkCard> {
  StudentAppLinkStatus? _status;
  StudentLinkCodeResult? _activeCode;
  bool _isLoading = false;
  bool _isBusy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.autoLoad && widget.student.id.trim().isNotEmpty) {
      _loadStatus();
    }
  }

  @override
  void didUpdateWidget(covariant StudentAppLinkCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.student.id != widget.student.id) {
      _status = null;
      _activeCode = null;
      _error = null;
      if (widget.autoLoad && widget.student.id.trim().isNotEmpty) {
        _loadStatus();
      }
    }
  }

  bool _effectiveReadOnly(BuildContext context) {
    if (widget.isReadOnlyOverride != null) return widget.isReadOnlyOverride!;
    return context
            .dependOnInheritedWidgetOfExactType<SubscriptionAccessScope>()
            ?.access
            .isReadOnly ??
        false;
  }

  Future<void> _loadStatus() async {
    final id = widget.student.id.trim();
    if (id.isEmpty) return;
    if (widget.loadLinkStatusFn == null &&
        AttendanceService.instance.currentOwnerUidOrNull == null) {
      return;
    }
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final result = await (widget.loadLinkStatusFn != null
          ? widget.loadLinkStatusFn!(id)
          : AttendanceService.instance.loadStudentAppLink(id));
      if (!mounted) return;
      setState(() {
        _status = result ?? const StudentAppLinkStatus.unlinked();
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _error = friendlyErrorMessage(
          e,
          fallback: 'Unable to check Student App connection.',
        );
      });
    }
  }

  Future<void> _generateCode() async {
    final id = widget.student.id.trim();
    if (id.isEmpty || _isBusy) return;
    setState(() {
      _isBusy = true;
      _error = null;
    });
    try {
      final result = await (widget.createLinkCodeFn != null
          ? widget.createLinkCodeFn!(id)
          : AttendanceService.instance.createStudentLinkCode(id));
      if (!mounted) return;
      setState(() {
        _activeCode = result;
        _isBusy = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _isBusy = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            friendlyErrorMessage(e, fallback: 'Could not generate link code.'),
          ),
        ),
      );
    }
  }

  Future<void> _confirmUnlink() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Unlink Student App?'),
        content: Text(
          'Disconnect ${widget.student.studentName} from Suneha Student? The student will no longer see seat details or scan Desk QR until re-linked.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xffef4444),
              foregroundColor: Colors.white,
            ),
            child: const Text('Unlink'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;

    setState(() => _isBusy = true);
    try {
      if (widget.unlinkFn != null) {
        await widget.unlinkFn!(widget.student.id.trim());
      } else {
        await AttendanceService.instance.unlinkStudentApp(
          widget.student.id.trim(),
        );
      }
      if (!mounted) return;
      setState(() {
        _status = const StudentAppLinkStatus.unlinked();
        _activeCode = null;
        _isBusy = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Student App disconnected.')),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _isBusy = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            friendlyErrorMessage(e, fallback: 'Unable to unlink Student App.'),
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isReadOnly = _effectiveReadOnly(context);
    final linked = _status?.isLinked == true;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0xffe2e8f0)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0c000000),
            blurRadius: 16,
            offset: Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 17,
                backgroundColor: linked
                    ? const Color(0xffdcfce7)
                    : const Color(0xffeff6ff),
                child: Icon(
                  linked ? Icons.phonelink_lock_rounded : Icons.link_rounded,
                  color: linked
                      ? const Color(0xff16a34a)
                      : const Color(0xff2563eb),
                  size: 19,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Suneha Student App',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Color(0xff0f172a),
                        fontWeight: FontWeight.w900,
                        fontSize: 15,
                      ),
                    ),
                    Text(
                      linked ? 'Connected' : 'Not Connected',
                      style: TextStyle(
                        color: linked
                            ? const Color(0xff16a34a)
                            : const Color(0xff64748b),
                        fontWeight: FontWeight.w800,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Refresh Link Status',
                onPressed: _isLoading ? null : _loadStatus,
                icon: const Icon(Icons.refresh_rounded, size: 20),
              ),
            ],
          ),
          if (_isLoading || _isBusy) ...[
            const SizedBox(height: 8),
            const LinearProgressIndicator(minHeight: 2.5),
          ],
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(
              _error!,
              style: const TextStyle(
                color: Color(0xffb91c1c),
                fontWeight: FontWeight.w700,
                fontSize: 12,
              ),
            ),
          ],
          const SizedBox(height: 10),
          if (linked) ...[
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xfff0fdf4),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xffbbf7d0)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _status!.studentEmail.isNotEmpty
                              ? _status!.studentEmail
                              : 'Verified Student Account',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Color(0xff166534),
                            fontWeight: FontWeight.w900,
                            fontSize: 13,
                          ),
                        ),
                        if (_status!.globalStudentCode.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            'Student App ID: ${_status!.globalStudentCode}',
                            style: const TextStyle(
                              color: Color(0xff15803d),
                              fontWeight: FontWeight.w700,
                              fontSize: 11.5,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (!isReadOnly)
                    TextButton(
                      onPressed: _isBusy ? null : _confirmUnlink,
                      style: TextButton.styleFrom(
                        foregroundColor: const Color(0xffdc2626),
                      ),
                      child: const Text(
                        'Unlink',
                        style: TextStyle(fontWeight: FontWeight.w900),
                      ),
                    ),
                ],
              ),
            ),
          ] else ...[
            const Text(
              'Connect this student to Suneha Student App so they can view seat/shift/fee info and scan Desk QR for Check-In & Check-Out.',
              style: TextStyle(
                color: Color(0xff64748b),
                fontWeight: FontWeight.w600,
                fontSize: 12,
              ),
            ),
            if (_activeCode != null) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xfff5f3ff),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xffddd6fe)),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'One-Time Link Code (valid 15 min)',
                            style: TextStyle(
                              color: Color(0xff6d28d9),
                              fontWeight: FontWeight.w700,
                              fontSize: 11,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            _activeCode!.code,
                            style: const TextStyle(
                              color: Color(0xff4c1d95),
                              fontWeight: FontWeight.w900,
                              fontSize: 22,
                              letterSpacing: 3,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Copy Code',
                      onPressed: () async {
                        await Clipboard.setData(
                          ClipboardData(text: _activeCode!.code),
                        );
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Link code copied')),
                        );
                      },
                      icon: const Icon(
                        Icons.copy_rounded,
                        color: Color(0xff6d28d9),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: (isReadOnly || _isBusy) ? null : _generateCode,
                icon: const Icon(Icons.qr_code_rounded, size: 18),
                label: Text(
                  _activeCode == null
                      ? 'Generate 6-Digit Link Code'
                      : 'Generate New Code',
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xff2563eb),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
