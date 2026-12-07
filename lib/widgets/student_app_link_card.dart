import 'package:flutter/material.dart';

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
    this.unlinkFn,
    this.resetDeviceFn,
    this.onOpenApprovalRequests,
  });

  final StudentModel student;
  final bool autoLoad;
  final bool? isReadOnlyOverride;
  final Future<StudentAppLinkStatus?> Function(String studentId)?
      loadLinkStatusFn;
  final Future<void> Function(String studentId)? unlinkFn;
  final Future<void> Function(String studentId)? resetDeviceFn;
  final VoidCallback? onOpenApprovalRequests;

  @override
  State<StudentAppLinkCard> createState() => _StudentAppLinkCardState();
}

class _StudentAppLinkCardState extends State<StudentAppLinkCard> {
  StudentAppLinkStatus? _status;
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

  Future<void> _confirmResetDevice() async {
    final deviceLabel = _status?.boundDeviceLabel.isNotEmpty == true
        ? _status!.boundDeviceLabel
        : 'primary phone';
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Reset Registered Phone?'),
        content: Text(
          'Unlock $deviceLabel for ${widget.student.studentName}? Their next QR attendance scan will lock to the new phone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Reset Phone'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;

    setState(() => _isBusy = true);
    try {
      final id = widget.student.id.trim();
      if (widget.resetDeviceFn != null) {
        await widget.resetDeviceFn!(id);
      } else {
        await AttendanceService.instance.resetStudentDeviceLock(id);
      }
      if (!mounted) return;
      setState(() {
        if (_status != null) {
          _status = StudentAppLinkStatus(
            isLinked: _status!.isLinked,
            studentAuthUid: _status!.studentAuthUid,
            globalStudentCode: _status!.globalStudentCode,
            studentEmail: _status!.studentEmail,
            linkedAt: _status!.linkedAt,
            hasBoundDevice: false,
            boundDeviceLabel: '',
          );
        }
        _isBusy = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Device lock reset. Student can now bind a new phone.'),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _isBusy = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            friendlyErrorMessage(e, fallback: 'Could not reset device lock.'),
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
          'Disconnect ${widget.student.studentName} from Suneha Student? They will lose access to seat details and Desk QR attendance until re-approved.',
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
      final id = widget.student.id.trim();
      if (widget.unlinkFn != null) {
        await widget.unlinkFn!(id);
      } else {
        await AttendanceService.instance.unlinkStudentApp(id);
      }
      if (!mounted) return;
      setState(() {
        _status = const StudentAppLinkStatus.unlinked();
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
    final hasBoundDevice = _status?.hasBoundDevice == true;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final cardBg = isDark ? const Color(0xff1e293b) : Colors.white;
    final cardBorder =
        isDark ? const Color(0xff334155) : const Color(0xffe2e8f0);
    final titleColor =
        isDark ? const Color(0xfff8fafc) : const Color(0xff0f172a);
    final mutedColor =
        isDark ? const Color(0xff94a3b8) : const Color(0xff64748b);
    final seatLabel = widget.student.seatId.trim().isNotEmpty
        ? widget.student.seatId.trim()
        : 'Assigned Seat';
    final codeLabel = widget.student.studentCode.trim().isNotEmpty
        ? widget.student.studentCode.trim()
        : 'Student ID';

    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 340 ||
            MediaQuery.textScalerOf(context).scale(1) > 1.25;

        return Container(
          padding: EdgeInsets.all(compact ? 12 : 14),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: cardBorder),
            boxShadow: isDark
                ? const <BoxShadow>[]
                : const <BoxShadow>[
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
                        : (isDark
                            ? const Color(0xff2e1065)
                            : const Color(0xffede9fe)),
                    child: Icon(
                      linked
                          ? Icons.phonelink_lock_rounded
                          : Icons.verified_user_outlined,
                      color: linked
                          ? const Color(0xff16a34a)
                          : const Color(0xff7c3aed),
                      size: 19,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Suneha Student App',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: titleColor,
                            fontWeight: FontWeight.w900,
                            fontSize: 15,
                          ),
                        ),
                        Text(
                          linked ? 'Connected & Verified' : 'Not Connected',
                          style: TextStyle(
                            color:
                                linked ? const Color(0xff16a34a) : mutedColor,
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
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: isDark
                        ? const Color(0xff052e16)
                        : const Color(0xfff0fdf4),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: isDark
                          ? const Color(0xff166534)
                          : const Color(0xffbbf7d0),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _status!.studentEmail.isNotEmpty
                            ? _status!.studentEmail
                            : 'Verified Student Account',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: isDark
                              ? const Color(0xffbbf7d0)
                              : const Color(0xff166534),
                          fontWeight: FontWeight.w900,
                          fontSize: 13,
                        ),
                      ),
                      if (_status!.globalStudentCode.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          'Student App ID: ${_status!.globalStudentCode}',
                          style: TextStyle(
                            color: isDark
                                ? const Color(0xff86efac)
                                : const Color(0xff15803d),
                            fontWeight: FontWeight.w700,
                            fontSize: 11.5,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Container(
                  key: const ValueKey('device-lock-status-box'),
                  width: double.infinity,
                  padding: const EdgeInsets.all(11),
                  decoration: BoxDecoration(
                    color: hasBoundDevice
                        ? (isDark
                            ? const Color(0xff172554)
                            : const Color(0xffeff6ff))
                        : (isDark
                            ? const Color(0xff1e293b)
                            : const Color(0xfff8fafc)),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: hasBoundDevice
                          ? (isDark
                              ? const Color(0xff1d4ed8)
                              : const Color(0xffbfdbfe))
                          : cardBorder,
                    ),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        hasBoundDevice
                            ? Icons.smartphone_rounded
                            : Icons.phone_android_outlined,
                        size: 18,
                        color: hasBoundDevice
                            ? const Color(0xff2563eb)
                            : mutedColor,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          hasBoundDevice
                              ? 'Device Locked: ${_status!.boundDeviceLabel.isNotEmpty ? _status!.boundDeviceLabel : 'Primary Phone'} (Anti-Proxy Active)'
                              : 'Phone Lock: Will lock automatically on student\'s next Desk QR scan.',
                          style: TextStyle(
                            color: hasBoundDevice
                                ? (isDark
                                    ? const Color(0xffbfdbfe)
                                    : const Color(0xff1e40af))
                                : mutedColor,
                            fontWeight: FontWeight.w700,
                            fontSize: 12,
                            height: 1.35,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                if (!isReadOnly) ...[
                  const SizedBox(height: 10),
                  if (compact)
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (hasBoundDevice) ...[
                          OutlinedButton.icon(
                            key: const ValueKey('reset-student-device-button'),
                            onPressed: _isBusy ? null : _confirmResetDevice,
                            icon: const Icon(Icons.phonelink_erase_rounded,
                                size: 17),
                            label: const Text('Reset Phone Lock'),
                          ),
                          const SizedBox(height: 8),
                        ],
                        OutlinedButton.icon(
                          key: const ValueKey('unlink-student-app-button'),
                          onPressed: _isBusy ? null : _confirmUnlink,
                          style: OutlinedButton.styleFrom(
                            foregroundColor: const Color(0xffdc2626),
                            side: const BorderSide(color: Color(0xfffecaca)),
                          ),
                          icon: const Icon(Icons.link_off_rounded, size: 17),
                          label: const Text('Unlink Student App'),
                        ),
                      ],
                    )
                  else
                    Row(
                      children: [
                        if (hasBoundDevice) ...[
                          Expanded(
                            child: OutlinedButton.icon(
                              key:
                                  const ValueKey('reset-student-device-button'),
                              onPressed: _isBusy ? null : _confirmResetDevice,
                              icon: const Icon(
                                Icons.phonelink_erase_rounded,
                                size: 17,
                              ),
                              label: const Text(
                                'Reset Phone Lock',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                        ],
                        Expanded(
                          child: OutlinedButton.icon(
                            key: const ValueKey('unlink-student-app-button'),
                            onPressed: _isBusy ? null : _confirmUnlink,
                            style: OutlinedButton.styleFrom(
                              foregroundColor: const Color(0xffdc2626),
                              side: const BorderSide(color: Color(0xfffecaca)),
                            ),
                            icon: const Icon(Icons.link_off_rounded, size: 17),
                            label: const Text(
                              'Unlink App',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                      ],
                    ),
                ],
              ] else ...[
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: isDark
                        ? const Color(0xff1e1b4b)
                        : const Color(0xfff5f3ff),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: isDark
                          ? const Color(0xff4c1d95)
                          : const Color(0xffddd6fe),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Owner Approval Verification',
                        style: TextStyle(
                          color: isDark
                              ? const Color(0xffddd6fe)
                              : const Color(0xff5b21b6),
                          fontWeight: FontWeight.w900,
                          fontSize: 12.5,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Ask ${widget.student.studentName} to open Suneha Student App → Claim Seat using Name, Seat ($seatLabel), Student ID ($codeLabel) & Phone, then approve in Menu → Student Requests.',
                        style: TextStyle(
                          color: isDark
                              ? const Color(0xffc4b5fd)
                              : const Color(0xff4c1d95),
                          fontWeight: FontWeight.w600,
                          fontSize: 12,
                          height: 1.35,
                        ),
                      ),
                    ],
                  ),
                ),
                if (widget.onOpenApprovalRequests != null && !isReadOnly) ...[
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      key: const ValueKey('open-approval-requests-button'),
                      onPressed: widget.onOpenApprovalRequests,
                      icon: const Icon(Icons.how_to_reg_rounded, size: 18),
                      label: const Text('Review Approval Requests'),
                    ),
                  ),
                ],
              ],
            ],
          ),
        );
      },
    );
  }
}
