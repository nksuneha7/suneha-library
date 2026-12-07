import 'package:cached_network_image/cached_network_image.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/attendance_models.dart';
import '../models/student_model.dart';
import '../services/app_control_preferences.dart';
import '../services/fee_payment_calculation.dart';
import '../services/trusted_due_date_policy.dart';
import '../services/trusted_time_service.dart';
import '../services/fee_payment_submission_coordinator.dart';
import '../services/firestore_service.dart';
import '../services/friendly_error_message.dart';
import '../services/library_branding_service.dart';
import '../services/library_message_formatter.dart';
import '../services/owner_data_change_notifier.dart';
import '../widgets/fee_payment_dialog.dart';
import '../widgets/student_app_link_card.dart';
import '../widgets/student_attendance_calendar_card.dart';
import 'add_student_screen.dart';
import 'fee_history_screen.dart';
import 'student_requests_screen.dart';

import 'change_seat_screen.dart';

class StudentViewScreen extends StatefulWidget {
  final StudentModel student;
  final DateTime? trustedNowUtc;
  final bool refreshOnOpen;
  final Widget Function(StudentModel student)? editStudentBuilder;
  final Future<StudentModel?> Function(String studentId)? loadStudentById;
  final StudentMonthlyAttendanceLoader? attendanceMonthLoader;

  const StudentViewScreen({
    super.key,
    required this.student,
    this.trustedNowUtc,
    this.refreshOnOpen = true,
    this.editStudentBuilder,
    this.loadStudentById,
    this.attendanceMonthLoader,
  });

  @override
  State<StudentViewScreen> createState() => _StudentViewScreenState();
}

class _StudentViewScreenState extends State<StudentViewScreen> {
  bool _isDeleting = false;
  bool _isSubmittingFee = false;
  late StudentModel _student;

  @override
  void initState() {
    super.initState();
    _student = widget.student;
    OwnerDataChangeNotifier.instance.addListener(_handleOwnerDataChange);
    if (widget.refreshOnOpen) {
      _loadLatestStudent();
    }
  }

  @override
  void dispose() {
    OwnerDataChangeNotifier.instance.removeListener(_handleOwnerDataChange);
    super.dispose();
  }

  void _handleOwnerDataChange() {
    final change = OwnerDataChangeNotifier.instance.lastChange;
    final ownerUid = FirebaseAuth.instance.currentUser?.uid;
    if (!mounted ||
        change == null ||
        ownerUid == null ||
        change.ownerUid != ownerUid ||
        change.type != OwnerDataChangeType.shiftFeeUpdated) {
      return;
    }
    for (final student in change.updatedStudents) {
      if (student.id != _student.id) continue;
      setState(() => _student = student);
      return;
    }
  }

  @override
  void didUpdateWidget(covariant StudentViewScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.student.id != widget.student.id) {
      _student = widget.student;
      if (widget.refreshOnOpen) {
        _loadLatestStudent();
      }
    }
  }

  Future<void> _loadLatestStudent() async {
    try {
      final latest = await (widget.loadStudentById?.call(_student.id) ??
          FirestoreService.instance.getStudentById(_student.id));
      if (!mounted || latest == null) return;
      setState(() {
        _student = latest;
      });
    } catch (e) {
      debugPrint('Student profile focused refresh failed: $e');
    }
  }

  DateTime? _parseDate(String value) {
    try {
      final text = value.trim();
      if (text.isEmpty) return null;
      if (text.contains('/')) {
        final parts = text.split('/');
        if (parts.length != 3) return null;
        final d = int.tryParse(parts[0].trim());
        final m = int.tryParse(parts[1].trim());
        final y = int.tryParse(parts[2].trim());
        if (d == null || m == null || y == null) return null;
        return DateTime(y, m, d);
      }
      final parsed = DateTime.tryParse(text);
      if (parsed == null) return null;
      return DateTime(parsed.year, parsed.month, parsed.day);
    } catch (_) {
      return null;
    }
  }

  int _daysLeft(StudentModel student) {
    final due = _parseDate(student.dueDate);
    if (due == null) return 9999;
    final trustedNow =
        widget.trustedNowUtc ?? TrustedTimeService.instance.nowUtc;
    if (trustedNow == null) return 9999;
    return daysUntilDueAt(dueDate: due, trustedNowUtc: trustedNow);
  }

  bool _isDemo(StudentModel student) {
    return student.studentType.trim().toLowerCase() == 'demo';
  }

  bool _isDue(StudentModel student) {
    if (_isDemo(student)) return false;
    return _daysLeft(student) <= 0;
  }

  double _pendingFee(StudentModel student) {
    if (_isDemo(student)) return 0;
    return student.pendingFee;
  }

  String _statusText(StudentModel student) {
    if (_isDemo(student)) return 'Demo';
    final pending = _pendingFee(student);
    final days = _daysLeft(student);
    if (days < 0) return 'Overdue';
    if (days == 0) return 'Due Today';
    if (days <= 3) return 'Due Soon';
    if (pending > 0) return 'Pending';
    return 'Active';
  }

  Color _statusColor(StudentModel student) {
    final s = _statusText(student).toLowerCase();
    if (s.contains('overdue') || s.contains('pending'))
      return const Color(0xffef4444);
    if (s.contains('due')) return const Color(0xfff97316);
    if (s.contains('demo')) return const Color(0xff7c3aed);
    return const Color(0xff16a34a);
  }

  String _daysLabel(StudentModel student) {
    final days = _daysLeft(student);
    if (days == 9999) return '-';
    if (days < 0) return '${days.abs()} Days Late';
    if (days == 0) return 'Due Today';
    return '$days Days Left';
  }

  Future<void> _callStudent(String phone) async {
    final cleanPhone = phone.replaceAll(RegExp(r'[^0-9+]'), '');
    if (cleanPhone.isEmpty) return;
    final uri = Uri.parse('tel:$cleanPhone');
    if (await canLaunchUrl(uri)) await launchUrl(uri);
  }

  Future<void> _whatsAppStudent(StudentModel student) async {
    final phone = student.phoneNumber.replaceAll(RegExp(r'[^0-9]'), '');
    if (phone.isEmpty) return;
    final libraryName = await LibraryBrandingService().loadCurrentLibraryName();
    final message = LibraryMessageFormatter.studentQuickFeeReminder(
      libraryName: libraryName,
      studentName: student.studentName,
      statusText: _statusText(student),
      pendingFee: _pendingFee(student),
      dueDate: student.dueDate,
    );
    final uri = Uri.parse(
        'https://wa.me/91$phone?text=${Uri.encodeComponent(message)}');
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  double _numToDouble(dynamic value) {
    if (value is double) return value;
    if (value is num) return value.toDouble();
    return double.tryParse(value?.toString() ?? '') ?? 0;
  }

  DateTime? _transactionDate(Map<String, dynamic> data) {
    final createdAt = data['createdAt'];
    if (createdAt is Timestamp) return createdAt.toDate();

    final paymentDate = data['paymentDate'];
    if (paymentDate is Timestamp) return paymentDate.toDate();
    if (paymentDate is String) return DateTime.tryParse(paymentDate);

    return null;
  }

  String _ledgerDateText(DateTime? date) {
    if (date == null) return '-';
    return '${date.day.toString().padLeft(2, '0')}/'
        '${date.month.toString().padLeft(2, '0')}/'
        '${date.year}';
  }

  String _safeLedgerText(dynamic value, {String fallback = '-'}) {
    final text = value?.toString().trim() ?? '';
    return text.isEmpty ? fallback : text;
  }

  Future<List<Map<String, dynamic>>> _loadStudentPayments(
      String studentId) async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null || uid.isEmpty) return [];

    final snap = await FirebaseFirestore.instance
        .collection('users')
        .doc(uid)
        .collection('libraries')
        .doc('default_library')
        .collection('fee_transactions')
        .where('studentId', isEqualTo: studentId)
        .get(const GetOptions(source: Source.serverAndCache));

    final payments = snap.docs.map((doc) {
      final data = doc.data();
      return {
        ...data,
        'docId': doc.id,
      };
    }).toList();

    payments.sort((a, b) {
      final ad = _transactionDate(a) ?? DateTime.fromMillisecondsSinceEpoch(0);
      final bd = _transactionDate(b) ?? DateTime.fromMillisecondsSinceEpoch(0);
      return ad.compareTo(bd);
    });

    return payments;
  }

  Future<void> _sendCompleteLedgerToStudent(StudentModel student) async {
    final phone = student.phoneNumber.replaceAll(RegExp(r'[^0-9]'), '');
    if (phone.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Student phone number is missing'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    try {
      final paymentsFuture = _loadStudentPayments(student.id);
      final libraryNameFuture =
          LibraryBrandingService().loadCurrentLibraryName();
      final payments = await paymentsFuture;
      final libraryName = await libraryNameFuture;
      final pending = _pendingFee(student);
      final status = _statusText(student);

      double historyTotal = 0;
      final paymentLines = <String>[];

      if (payments.isEmpty) {
        paymentLines.add('No payment history found.');
      } else {
        for (var i = 0; i < payments.length; i++) {
          final data = payments[i];
          final amount = _numToDouble(
            data['amount'] ?? data['paidAmount'] ?? data['feeAmount'],
          );
          historyTotal += amount;

          final date = _ledgerDateText(_transactionDate(data));
          final mode =
              _safeLedgerText(data['paymentMode'], fallback: 'Cash/UPI');
          final type =
              _safeLedgerText(data['paymentType'], fallback: 'Fee Payment');
          final beforeDue = _safeLedgerText(data['beforeDueDate']);
          final nextDue = _safeLedgerText(data['nextDueDate']);

          paymentLines.add(
            '${i + 1}. $date | ₹${amount.toStringAsFixed(0)} | $mode | $type\n'
            '   Previous Due: $beforeDue | Next Due: $nextDue',
          );
        }
      }

      final message = LibraryMessageFormatter.studentLedger(
        libraryName: libraryName,
        studentName: student.studentName,
        fatherName: student.fatherName,
        seatId: student.seatId,
        roomName: student.roomName,
        phoneNumber: student.phoneNumber,
        studentType: student.studentType,
        paymentLines: paymentLines,
        currentCycleFee: student.currentCycleFee,
        nextCycleFee: student.feeAmount,
        totalPaid: student.totalPaid,
        historyTotal: historyTotal,
        pendingFee: pending,
        status: status,
        joinDate: student.joinDate,
        dueDate: student.dueDate,
        validityDays: student.validityDays,
        totalPayments: payments.length,
      );

      final uri = Uri.parse(
        'https://wa.me/91$phone?text=${Uri.encodeComponent(message)}',
      );

      if (await canLaunchUrl(uri)) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      } else if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not open WhatsApp'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(friendlyErrorMessage(e, fallback: 'Ledger failed.')),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<bool?> _showPayFeeDialog(StudentModel student) async {
    var paymentCompleted = false;
    final showReceiptAfterPayment =
        await AppControlPreferences.instance.loadShowFeeReceiptAfterPayment();
    if (!mounted) return false;
    await showFeePaymentDialog(
      context,
      student: student,
      showReceiptAfterPayment: showReceiptAfterPayment,
      onPaymentConfirmed: (request) async {
        if (_isSubmittingFee) {
          throw StateError('A fee payment is already being processed.');
        }
        setState(() => _isSubmittingFee = true);
        try {
          final ownerUid = FirebaseAuth.instance.currentUser?.uid;
          if (ownerUid == null || ownerUid.isEmpty) {
            throw Exception('Please log in to continue.');
          }

          Map<String, dynamic>? committedFeeData;
          final result = await FeePaymentSubmissionCoordinator.instance.submit(
            ownerUid: ownerUid,
            libraryId: FirestoreService.defaultLibraryId,
            studentId: student.id,
            requestedCashAmount: request.cashAmount,
            requestedWalletAmount: request.walletAmountToUse,
            allowAdvance: request.allowAdvance,
            submitPayment: (paymentId) => FirestoreService.instance.addFee(
              paymentId: paymentId,
              student: student,
              amount: request.cashAmount,
              walletAmountToUse: request.walletAmountToUse,
              allowAdvance: request.allowAdvance,
            ),
            lookupCommittedPayment:
                FirestoreService.instance.getFeeTransactionById,
            beforePendingCleanup: (confirmedResult) async {
              committedFeeData = await FirestoreService.instance
                  .getFeeTransactionById(confirmedResult.feeTransactionId);
              if (committedFeeData == null) {
                throw Exception(
                  'Confirmed fee transaction could not be loaded.',
                );
              }
            },
          );
          final authoritativeFeeData = committedFeeData;
          if (authoritativeFeeData == null) {
            throw Exception('Confirmed fee transaction could not be loaded.');
          }
          if (!mounted) {
            throw StateError('Student details screen is no longer available.');
          }

          setState(() => _student = result.updatedStudent);
          paymentCompleted = true;
          return <String, dynamic>{
            ...authoritativeFeeData,
            ...feePaymentReceiptTransactionReferences(result),
            'studentName':
                authoritativeFeeData['studentName'] ?? student.studentName,
            'studentCode':
                authoritativeFeeData['studentCode'] ?? student.studentCode,
            'fatherName':
                authoritativeFeeData['fatherName'] ?? student.fatherName,
            'phone': authoritativeFeeData['phone'] ?? student.phoneNumber,
            'mobile': authoritativeFeeData['mobile'] ?? student.phoneNumber,
            'seatId': authoritativeFeeData['seatId'] ?? student.seatId,
            'roomId': authoritativeFeeData['roomId'] ?? student.roomId,
            'roomName': authoritativeFeeData['roomName'] ?? student.roomName,
            'studentType':
                authoritativeFeeData['studentType'] ?? student.studentType,
            'paidAmount': authoritativeFeeData['amount'] ?? result.amountPaid,
            'remainingPending': result.remainingPending,
            'paymentDate': authoritativeFeeData['paymentDate'],
            'nextDueDate': result.updatedStudent.dueDate,
            'dueDate': result.updatedStudent.dueDate,
            'totalPaid': result.updatedStudent.totalPaid,
            'paidFee': result.updatedStudent.totalPaid,
            'cashAmount': result.cashAmount,
            'walletUsed': result.walletUsed,
            'totalApplied': result.amountPaid,
          };
        } finally {
          if (mounted) {
            setState(() => _isSubmittingFee = false);
          }
        }
      },
    );
    return paymentCompleted;
  }

  void _openChangeSeat(StudentModel student) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ChangeSeatScreen(student: student),
      ),
    );
  }

  Future<void> _deleteStudent(StudentModel student) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        title: const Text('Delete Student?',
            style: TextStyle(fontWeight: FontWeight.w900)),
        content: Text(
            'Do you want to delete ${student.studentName}? The assigned seat will also become vacant.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xffdc2626),
                foregroundColor: Colors.white),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    try {
      setState(() => _isDeleting = true);
      await FirestoreService.instance.deleteStudent(student.id);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${student.studentName} has been deleted.'),
          backgroundColor: const Color(0xffdc2626),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(friendlyErrorMessage(e, fallback: 'Delete failed.')),
          backgroundColor: const Color(0xffdc2626),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } finally {
      if (mounted) setState(() => _isDeleting = false);
    }
  }

  Future<void> _openEdit(StudentModel student) async {
    final changed = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) =>
            widget.editStudentBuilder?.call(student) ??
            AddStudentScreen(student: student),
      ),
    );
    if (changed == true && mounted) {
      await _loadLatestStudent();
    }
  }

  void _openHistory() {
    Navigator.push(
        context, MaterialPageRoute(builder: (_) => const FeeHistoryScreen()));
  }

  void _openReceipt(StudentModel student) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => FeeHistoryScreen(
          studentId: student.id,
          studentName: student.studentName,
        ),
      ),
    );
  }

  void _comingSoon(String title) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
          content: Text('$title feature can be added in a future update.'),
          behavior: SnackBarBehavior.floating),
    );
  }

  Widget _miniInfoBox({
    required String title,
    required String value,
    required IconData icon,
    required Color color,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withOpacity(.08),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withOpacity(.18)),
      ),
      child: Row(
        children: [
          CircleAvatar(
              radius: 20,
              backgroundColor: color.withOpacity(.14),
              child: Icon(icon, color: color, size: 22)),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontWeight: FontWeight.w900, color: Color(0xff111827))),
                const SizedBox(height: 2),
                Text(value,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        color: Color(0xff64748b),
                        fontWeight: FontWeight.w600,
                        fontSize: 12.5)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _glassCard(
      {required Widget child,
      EdgeInsetsGeometry padding = const EdgeInsets.all(14)}) {
    return Container(
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(.94),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: Colors.white.withOpacity(.9)),
        boxShadow: const [
          BoxShadow(
              color: Color(0x12000000), blurRadius: 18, offset: Offset(0, 9))
        ],
      ),
      child: child,
    );
  }

  Widget _chip(
      {required String text,
      required IconData icon,
      required Color color,
      VoidCallback? onTap}) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(99),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: color.withOpacity(.09),
          borderRadius: BorderRadius.circular(99),
          border: Border.all(color: color.withOpacity(.18)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: color, size: 15),
            const SizedBox(width: 6),
            Flexible(
                child: Text(text,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        color: color,
                        fontWeight: FontWeight.w900,
                        fontSize: 12))),
          ],
        ),
      ),
    );
  }

  Widget _profilePhoto(StudentModel student) {
    final initial = student.studentName.trim().isEmpty
        ? 'S'
        : student.studentName.trim()[0].toUpperCase();

    final photoUrl = student.photoUrl.trim();

    Widget fallback() {
      return Container(
        color: const Color(0xffede9fe),
        alignment: Alignment.center,
        child: Text(
          initial,
          style: const TextStyle(
            color: Color(0xff7c3aed),
            fontSize: 42,
            fontWeight: FontWeight.w900,
          ),
        ),
      );
    }

    return Stack(
      clipBehavior: Clip.none,
      children: [
        Container(
          height: 94,
          width: 94,
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: Colors.white,
            border: Border.all(
              color: Colors.white,
              width: 1,
            ),
            boxShadow: const [
              BoxShadow(
                color: Color(0x22000000),
                blurRadius: 16,
                offset: Offset(0, 8),
              ),
            ],
          ),
          child: ClipOval(
            child: photoUrl.isEmpty
                ? fallback()
                : CachedNetworkImage(
                    imageUrl: photoUrl,
                    fit: BoxFit.cover,
                    memCacheWidth: 240,
                    memCacheHeight: 240,
                    placeholder: (context, url) {
                      return Container(
                        color: const Color(0xffede9fe),
                        alignment: Alignment.center,
                        child: const SizedBox(
                          width: 24,
                          height: 24,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Color(0xff7c3aed),
                          ),
                        ),
                      );
                    },
                    errorWidget: (context, url, error) {
                      return fallback();
                    },
                  ),
          ),
        ),
        Positioned(
          right: -2,
          bottom: -2,
          child: Container(
            height: 34,
            width: 34,
            decoration: BoxDecoration(
              color: const Color(0xff7c3aed),
              shape: BoxShape.circle,
              border: Border.all(
                color: Colors.white,
                width: 3,
              ),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x28000000),
                  blurRadius: 10,
                  offset: Offset(0, 5),
                ),
              ],
            ),
            child: const Icon(
              Icons.camera_alt_rounded,
              color: Colors.white,
              size: 18,
            ),
          ),
        ),
      ],
    );
  }

  Widget _profileLine(
      {required IconData icon,
      required String text,
      Color color = const Color(0xff5b21b6),
      Widget? trailing}) {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        children: [
          Icon(icon, color: color, size: 18),
          const SizedBox(width: 9),
          Expanded(
              child: Text(text.trim().isEmpty ? '-' : text,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      color: Color(0xff475569),
                      fontWeight: FontWeight.w800,
                      fontSize: 13.5))),
          if (trailing != null) ...[const SizedBox(width: 8), trailing],
        ],
      ),
    );
  }

  Widget _topProfile(StudentModel student, bool compact) {
    final info = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          student.studentName.trim().isEmpty
              ? 'Unknown Student'
              : student.studentName,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
              color: Color(0xff0f172a),
              fontSize: 24,
              fontWeight: FontWeight.w900),
        ),
        if (student.studentCode.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            student.studentCode,
            style: const TextStyle(
              color: Color(0xff5b35f5),
              fontWeight: FontWeight.w900,
            ),
          ),
        ],
        const SizedBox(height: 7),
        Align(
          alignment: Alignment.centerLeft,
          child: _chip(
            text: 'Total Paid ₹${formatIndianAmount(student.totalPaid)}',
            icon: Icons.payments_rounded,
            color: const Color(0xff2563eb),
          ),
        ),
        _profileLine(
          icon: Icons.event_seat_rounded,
          text:
              'Seat No.  ${student.seatId.trim().isEmpty ? '-' : student.seatId}',
          trailing: _chip(
            text: 'Change Seat',
            icon: Icons.swap_horiz_rounded,
            color: const Color(0xff7c3aed),
            onTap: () => _openChangeSeat(student),
          ),
        ),
        _profileLine(
            icon: Icons.meeting_room_rounded,
            text:
                'Room  ${student.roomName.trim().isEmpty ? '-' : student.roomName}',
            color: const Color(0xff2563eb)),
        _profileLine(
            icon: Icons.call_rounded,
            text: student.phoneNumber,
            trailing: const Icon(Icons.chat_rounded,
                color: Color(0xff16a34a), size: 18)),
        _profileLine(
            icon: Icons.calendar_month_rounded,
            text:
                'Joined on ${student.joinDate.trim().isEmpty ? '-' : student.joinDate}'),
        _profileLine(
            icon: Icons.person_add_alt_1_rounded, text: 'Referred by -'),
      ],
    );

    return _glassCard(
      child: Column(
        children: [
          if (compact)
            Column(
              children: [
                _profilePhoto(student),
                const SizedBox(height: 14),
                info,
              ],
            )
          else
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _profilePhoto(student),
                const SizedBox(width: 16),
                Expanded(child: info),
              ],
            ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _thinAction(
                  title: 'Edit Details',
                  icon: Icons.edit_rounded,
                  color: const Color(0xff7c3aed),
                  onTap: () => _openEdit(student),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _thinAction(
                  title: 'Change Seat',
                  icon: Icons.swap_horiz_rounded,
                  color: const Color(0xff16a34a),
                  onTap: () => _openChangeSeat(student),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _thinAction(
                  title: 'Deactivate',
                  icon: Icons.power_settings_new_rounded,
                  color: const Color(0xffef4444),
                  onTap: () => _comingSoon('Deactivate'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  DateTime? _seatChangeDate(dynamic value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    if (value is String) return DateTime.tryParse(value);
    return null;
  }

  String _seatChangeValue(Map<String, dynamic> record, List<String> keys) {
    for (final key in keys) {
      final value = record[key]?.toString().trim() ?? '';
      if (value.isNotEmpty) return value;
    }
    return '';
  }

  Widget _seatChangeSummary(StudentModel student) {
    final history = [...student.seatChangeHistory];
    history.sort((a, b) {
      final ad = _seatChangeDate(a['changedAt']) ??
          DateTime.fromMillisecondsSinceEpoch(0);
      final bd = _seatChangeDate(b['changedAt']) ??
          DateTime.fromMillisecondsSinceEpoch(0);
      return bd.compareTo(ad);
    });

    if (history.isNotEmpty) {
      return Container(
        margin: const EdgeInsets.only(top: 12, bottom: 2),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: const Color(0xfff5f3ff),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xffddd6fe)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.swap_horiz_rounded,
                  color: Color(0xff7c3aed),
                  size: 18,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    history.length == 1
                        ? 'Seat Change Record'
                        : 'Seat Change History (${history.length})',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Color(0xff4c1d95),
                      fontSize: 13.5,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            ...history.map((record) {
              final oldRoom = _seatChangeValue(record, ['oldRoomName']);
              final oldSeat = _seatChangeValue(record, [
                'oldSeatCode',
                'oldSeatId',
                'oldSeatNo',
              ]);
              final newRoom = _seatChangeValue(record, ['newRoomName']);
              final newSeat = _seatChangeValue(record, [
                'newSeatCode',
                'newSeatId',
                'newSeatNo',
              ]);
              final changedAt = _seatChangeDate(record['changedAt']);
              final oldText = '${_dash(oldRoom)} • ${_dash(oldSeat)}';
              final newText = '${_dash(newRoom)} • ${_dash(newSeat)}';

              return Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(.92),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xffe9d5ff)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      changedAt == null
                          ? 'Seat Changed'
                          : 'Seat Changed • ${_shortDate(changedAt)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Color(0xff4c1d95),
                        fontSize: 12,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: _seatMoveTile(
                            label: 'Before',
                            value: oldText,
                            color: const Color(0xff64748b),
                          ),
                        ),
                        const Padding(
                          padding: EdgeInsets.symmetric(horizontal: 8),
                          child: Icon(
                            Icons.arrow_forward_rounded,
                            color: Color(0xff7c3aed),
                            size: 18,
                          ),
                        ),
                        Expanded(
                          child: _seatMoveTile(
                            label: 'Now',
                            value: newText,
                            color: const Color(0xff16a34a),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              );
            }),
          ],
        ),
      );
    }

    if (student.previousSeatId.trim().isEmpty &&
        student.previousRoomName.trim().isEmpty) {
      return const SizedBox.shrink();
    }

    final oldText =
        '${_dash(student.previousRoomName)} • ${_dash(student.previousSeatId)}';
    final newText = '${_dash(student.roomName)} • ${_dash(student.seatId)}';

    return Container(
      margin: const EdgeInsets.only(top: 10, bottom: 4),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xfff5f3ff),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xffddd6fe)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.swap_horiz_rounded,
                color: Color(0xff7c3aed),
                size: 18,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  student.lastSeatChangedAt == null
                      ? 'Seat Changed'
                      : 'Seat Changed • ${_shortDate(student.lastSeatChangedAt!)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xff4c1d95),
                    fontSize: 13,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _seatMoveTile(
                  label: 'Before',
                  value: oldText,
                  color: const Color(0xff64748b),
                ),
              ),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 8),
                child: Icon(
                  Icons.arrow_forward_rounded,
                  color: Color(0xff7c3aed),
                  size: 18,
                ),
              ),
              Expanded(
                child: _seatMoveTile(
                  label: 'Now',
                  value: newText,
                  color: const Color(0xff16a34a),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _seatMoveTile({
    required String label,
    required String value,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withOpacity(.18)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              color: color,
              fontSize: 11,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Color(0xff0f172a),
              fontSize: 12,
              height: 1.2,
              fontWeight: FontWeight.w900,
            ),
          ),
        ],
      ),
    );
  }

  String _dash(String value) => value.trim().isEmpty ? '-' : value.trim();

  String _shortDate(DateTime date) {
    return '${date.day.toString().padLeft(2, '0')}/'
        '${date.month.toString().padLeft(2, '0')}/'
        '${date.year}';
  }

  Widget _accountCard({required bool clear, required double pending}) {
    final color = clear ? const Color(0xff16a34a) : const Color(0xffef4444);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
          color: color.withOpacity(.07),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: color.withOpacity(.16))),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Account Status',
                    style: TextStyle(
                        color: Color(0xff475569),
                        fontWeight: FontWeight.w800,
                        fontSize: 12)),
                const SizedBox(height: 4),
                Text(clear ? 'All Clear' : 'Action Needed',
                    style: TextStyle(
                        color: color,
                        fontSize: 19,
                        fontWeight: FontWeight.w900)),
                const SizedBox(height: 4),
                Text(
                    clear
                        ? 'No pending amount'
                        : 'Pending ₹${pending.toStringAsFixed(0)}',
                    style: const TextStyle(
                        color: Color(0xff334155),
                        fontWeight: FontWeight.w700,
                        fontSize: 12.5)),
              ],
            ),
          ),
          CircleAvatar(
              radius: 23,
              backgroundColor: color,
              child: Icon(
                  clear ? Icons.check_rounded : Icons.priority_high_rounded,
                  color: Colors.white)),
        ],
      ),
    );
  }

  Widget _dueCard(StudentModel student) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
          color: const Color(0xff7c3aed).withOpacity(.06),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: const Color(0xff7c3aed).withOpacity(.14))),
      child: Row(
        children: [
          CircleAvatar(
              radius: 21,
              backgroundColor: const Color(0xff7c3aed).withOpacity(.10),
              child: const Icon(Icons.calendar_month_rounded,
                  color: Color(0xff7c3aed))),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Next Due Date',
                    style: TextStyle(
                        color: Color(0xff475569),
                        fontWeight: FontWeight.w800,
                        fontSize: 12)),
                const SizedBox(height: 4),
                Text(student.dueDate.trim().isEmpty ? '-' : student.dueDate,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        color: Color(0xff0f172a),
                        fontWeight: FontWeight.w900,
                        fontSize: 17)),
                const SizedBox(height: 3),
                Text(_daysLabel(student),
                    style: TextStyle(
                        color: _daysLeft(student) <= 0
                            ? const Color(0xffef4444)
                            : const Color(0xff16a34a),
                        fontWeight: FontWeight.w900,
                        fontSize: 12.5)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _thinAction(
      {required String title,
      required IconData icon,
      required Color color,
      required VoidCallback onTap}) {
    return SizedBox(
      height: 42,
      child: OutlinedButton.icon(
        onPressed: onTap,
        icon: Icon(icon, size: 18),
        label: FittedBox(
            child: Text(title,
                style: const TextStyle(fontWeight: FontWeight.w900))),
        style: OutlinedButton.styleFrom(
            foregroundColor: color,
            side: BorderSide(color: color.withOpacity(.35)),
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14))),
      ),
    );
  }

  Widget _summaryTile({
    required String title,
    required String value,
    required String subtitle,
    required IconData icon,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: color.withOpacity(.06),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withOpacity(.14)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 15,
                backgroundColor: color.withOpacity(.12),
                child: Icon(icon, color: color, size: 17),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: color,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              maxLines: 1,
              style: const TextStyle(
                color: Color(0xff0f172a),
                fontWeight: FontWeight.w900,
                fontSize: 20,
              ),
            ),
          ),
          const SizedBox(height: 3),
          Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Color(0xff64748b),
              fontWeight: FontWeight.w700,
              fontSize: 10.5,
            ),
          ),
        ],
      ),
    );
  }

  Widget _feeSummary(StudentModel student) {
    final pending = _pendingFee(student);
    final currentCycleFee = student.currentCycleFee;
    final hasUpcomingFeeChange =
        (student.feeAmount - currentCycleFee).abs() >= 0.01;

    final items = <Widget>[
      _summaryTile(
        title: 'Current Cycle Fee',
        value: '₹${formatIndianAmount(currentCycleFee)}',
        subtitle: 'Charged this cycle',
        icon: Icons.request_quote_rounded,
        color: const Color(0xff7c3aed),
      ),
      _summaryTile(
        title: 'Current Pending',
        value: '₹${formatIndianAmount(pending)}',
        subtitle: pending <= 0 ? 'Clear' : 'Pending',
        icon: Icons.description_rounded,
        color: const Color(0xff2563eb),
      ),
      _summaryTile(
        title: 'Wallet Balance',
        value: '₹${formatIndianAmount(student.advanceBalance)}',
        subtitle: 'Advance available',
        icon: Icons.savings_rounded,
        color: const Color(0xff0f766e),
      ),
      _summaryTile(
        title: 'Next Due Date',
        value: student.dueDate.trim().isEmpty ? '-' : student.dueDate,
        subtitle: _daysLabel(student),
        icon: Icons.event_rounded,
        color: const Color(0xffef4444),
      ),
      _summaryTile(
        title: 'Billing Cycle',
        value: '${student.validityDays} days',
        subtitle: 'Recurring interval',
        icon: Icons.autorenew_rounded,
        color: const Color(0xff7c3aed),
      ),
      _summaryTile(
        title: 'Fee Status',
        value: _statusText(student),
        subtitle: pending <= 0 ? 'Clear' : 'Action needed',
        icon: Icons.verified_rounded,
        color: _statusColor(student),
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _glassCard(
          padding: const EdgeInsets.all(10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(4, 2, 4, 10),
                child: Row(
                  children: [
                    Icon(
                      Icons.account_balance_wallet_rounded,
                      color: Color(0xff2563eb),
                      size: 20,
                    ),
                    SizedBox(width: 8),
                    Text(
                      'Fee Overview',
                      style: TextStyle(
                        color: Color(0xff0f172a),
                        fontSize: 17,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ],
                ),
              ),
              LayoutBuilder(
                builder: (context, constraints) {
                  final spacing = constraints.maxWidth < 360 ? 8.0 : 10.0;
                  final columns = constraints.maxWidth < 390 ? 2 : 3;
                  final itemWidth =
                      (constraints.maxWidth - ((columns - 1) * spacing)) /
                          columns;

                  return Wrap(
                    spacing: spacing,
                    runSpacing: spacing,
                    children: items
                        .map(
                          (item) => SizedBox(width: itemWidth, child: item),
                        )
                        .toList(),
                  );
                },
              ),
            ],
          ),
        ),
        if (hasUpcomingFeeChange) ...[
          const SizedBox(height: 10),
          Container(
            key: const Key('upcoming-fee-change'),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xffeff6ff),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: const Color(0xffbfdbfe)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.info_rounded, color: Color(0xff2563eb)),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Upcoming Fee Change',
                        style: TextStyle(
                          color: Color(0xff1d4ed8),
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'From the next due date, the monthly fee will be ₹${formatIndianAmount(student.feeAmount)}.',
                        style: const TextStyle(
                          color: Color(0xff334155),
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _quickActions(StudentModel student) {
    final actions = [
      _quickActionData(
        'Pay Fee',
        Icons.payments_rounded,
        const Color(0xff16a34a),
        () async {
          final updated = await _showPayFeeDialog(student);
          if (updated == true && mounted) {
            setState(() {});
          }
        },
      ),
      _quickActionData('History', Icons.receipt_long_rounded,
          const Color(0xfff97316), _openHistory),
      _quickActionData('WhatsApp', Icons.chat_rounded, const Color(0xff16a34a),
          () => _whatsAppStudent(student)),
      _quickActionData('Call', Icons.call_rounded, const Color(0xff2563eb),
          () => _callStudent(student.phoneNumber)),
      _quickActionData('Receipt', Icons.download_rounded,
          const Color(0xff7c3aed), () => _openReceipt(student)),
      _quickActionData('Ledger', Icons.article_rounded, const Color(0xff0f766e),
          () => _sendCompleteLedgerToStudent(student)),
    ];

    return _glassCard(
      padding: const EdgeInsets.all(10),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final columns = constraints.maxWidth < 390 ? 3 : 6;
          final spacing = constraints.maxWidth < 390 ? 8.0 : 6.0;
          final itemWidth =
              (constraints.maxWidth - ((columns - 1) * spacing)) / columns;

          return Wrap(
            spacing: spacing,
            runSpacing: spacing,
            children: actions
                .map(
                  (action) => SizedBox(
                    width: itemWidth,
                    child: _quickActionTile(
                      title: action.title,
                      icon: action.icon,
                      color: action.color,
                      onTap: action.onTap,
                    ),
                  ),
                )
                .toList(),
          );
        },
      ),
    );
  }

  _QuickActionData _quickActionData(
    String title,
    IconData icon,
    Color color,
    VoidCallback onTap,
  ) {
    return _QuickActionData(title, icon, color, onTap);
  }

  Widget _quickActionTile(
      {required String title,
      required IconData icon,
      required Color color,
      required VoidCallback onTap}) {
    return Material(
      color: color.withOpacity(.08),
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: color, size: 24),
              const SizedBox(height: 6),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  title,
                  maxLines: 1,
                  style: TextStyle(
                    color: color,
                    fontWeight: FontWeight.w900,
                    fontSize: 11.5,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _quickDivider() =>
      Container(width: 1, height: 42, color: const Color(0xffe2e8f0));

  Widget _quickAction(
      {required String title,
      required IconData icon,
      required Color color,
      required VoidCallback onTap}) {
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: color, size: 25),
              const SizedBox(height: 5),
              FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(title,
                      style: TextStyle(
                          color: color,
                          fontWeight: FontWeight.w900,
                          fontSize: 11.5))),
            ],
          ),
        ),
      ),
    );
  }

  Widget _sectionHeader(
      {required String title,
      required IconData icon,
      required Color color,
      Widget? trailing}) {
    return Row(
      children: [
        CircleAvatar(
            radius: 18,
            backgroundColor: color.withOpacity(.10),
            child: Icon(icon, color: color, size: 20)),
        const SizedBox(width: 9),
        Expanded(
            child: Text(title,
                style: const TextStyle(
                    color: Color(0xff0f172a),
                    fontWeight: FontWeight.w900,
                    fontSize: 16))),
        if (trailing != null) trailing,
      ],
    );
  }

  Widget _miniOutlineButton(
      {required String title,
      required IconData icon,
      required Color color,
      required VoidCallback onTap}) {
    return SizedBox(
      height: 35,
      child: OutlinedButton.icon(
        onPressed: onTap,
        icon: Icon(icon, size: 16),
        label: Text(title, style: const TextStyle(fontWeight: FontWeight.w900)),
        style: OutlinedButton.styleFrom(
            foregroundColor: color,
            side: BorderSide(color: color.withOpacity(.28)),
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            padding: const EdgeInsets.symmetric(horizontal: 10)),
      ),
    );
  }

  Widget _detailText(String label, String value, {IconData? icon}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      decoration: BoxDecoration(
        color: const Color(0xfff8fafc),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xffe2e8f0)),
      ),
      child: Row(
        children: [
          if (icon != null) ...[
            Icon(icon, size: 17, color: const Color(0xff7c3aed)),
            const SizedBox(width: 8),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xff64748b),
                    fontWeight: FontWeight.w800,
                    fontSize: 10.5,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  value.trim().isEmpty ? '-' : value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xff0f172a),
                    fontWeight: FontWeight.w900,
                    fontSize: 12.5,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _studentDetails(StudentModel student) {
    final details = <Widget>[
      if (student.studentCode.isNotEmpty)
        _detailText('Student Code', student.studentCode,
            icon: Icons.confirmation_number_rounded),
      _detailText('Full Name', student.studentName, icon: Icons.person_rounded),
      _detailText('Father Name', student.fatherName, icon: Icons.badge_rounded),
      _detailText('Guardian Phone', student.phoneNumber,
          icon: Icons.call_rounded),
      _detailText('Home Phone', student.homePhone,
          icon: Icons.phone_in_talk_rounded),
      _detailText('Student Type', student.studentType,
          icon: Icons.school_rounded),
      _detailText('Seat ID', student.seatId, icon: Icons.event_seat_rounded),
      _detailText('Room Name', student.roomName,
          icon: Icons.meeting_room_rounded),
      _detailText('Shift', student.shiftName, icon: Icons.schedule_rounded),
      _detailText(
        'Shift Time',
        '${student.shiftStartTime} - ${student.shiftEndTime}',
        icon: Icons.access_time_rounded,
      ),
      _detailText('Due Date', student.dueDate,
          icon: Icons.calendar_month_rounded),
    ];

    return _glassCard(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionHeader(
            title: 'Student Details',
            icon: Icons.person_rounded,
            color: const Color(0xff7c3aed),
            trailing: _miniOutlineButton(
              title: 'Edit',
              icon: Icons.edit_rounded,
              color: const Color(0xff7c3aed),
              onTap: () => _openEdit(student),
            ),
          ),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, constraints) {
              final spacing = constraints.maxWidth < 360 ? 8.0 : 10.0;
              final columns = constraints.maxWidth < 430 ? 2 : 3;
              final itemWidth =
                  (constraints.maxWidth - ((columns - 1) * spacing)) / columns;

              return Wrap(
                spacing: spacing,
                runSpacing: spacing,
                children: details
                    .map(
                      (item) => SizedBox(
                        width: itemWidth,
                        child: item,
                      ),
                    )
                    .toList(),
              );
            },
          ),
          _seatChangeSummary(student),
        ],
      ),
    );
  }

  Widget _timeline(StudentModel student) {
    final pending = _pendingFee(student);
    return _glassCard(
      child: Column(
        children: [
          _sectionHeader(
            title: 'Fee Timeline',
            icon: Icons.account_tree_rounded,
            color: const Color(0xff7c3aed),
            trailing: TextButton(
                onPressed: _openHistory,
                child: const Text('View All',
                    style: TextStyle(fontWeight: FontWeight.w900))),
          ),
          const SizedBox(height: 8),
          _timelineItem(
              active: true,
              title: 'Fee Paid',
              subtitle:
                  student.joinDate.trim().isEmpty ? '-' : student.joinDate,
              amount: '₹${student.totalPaid.toStringAsFixed(0)}',
              tag: 'Paid',
              color: const Color(0xff16a34a),
              isLast: false),
          _timelineItem(
              active: false,
              title: 'Due Date',
              subtitle: student.dueDate.trim().isEmpty ? '-' : student.dueDate,
              amount: '₹${pending.toStringAsFixed(0)}',
              tag: pending <= 0 ? 'Upcoming' : 'Pending',
              color: pending <= 0
                  ? const Color(0xff2563eb)
                  : const Color(0xffef4444),
              isLast: false),
          _timelineItem(
              active: false,
              title: 'Due Amount',
              subtitle: pending <= 0 ? 'No pending amount' : 'Payment required',
              amount: '₹${pending.toStringAsFixed(0)}',
              tag: pending <= 0 ? 'Clear' : 'Due',
              color: pending <= 0
                  ? const Color(0xff16a34a)
                  : const Color(0xffef4444),
              isLast: true),
        ],
      ),
    );
  }

  Widget _timelineItem(
      {required bool active,
      required String title,
      required String subtitle,
      required String amount,
      required String tag,
      required Color color,
      required bool isLast}) {
    return IntrinsicHeight(
      child: Row(
        children: [
          SizedBox(
            width: 22,
            child: Column(
              children: [
                Container(
                    height: 12,
                    width: 12,
                    decoration: BoxDecoration(
                        color: active ? color : const Color(0xff94a3b8),
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 2))),
                if (!isLast)
                  Expanded(
                      child: Container(
                          width: 2,
                          margin: const EdgeInsets.symmetric(vertical: 2),
                          color: const Color(0xffe2e8f0))),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Container(
              padding: const EdgeInsets.only(bottom: 12),
              margin: const EdgeInsets.only(bottom: 2),
              decoration: const BoxDecoration(
                  border: Border(bottom: BorderSide(color: Color(0xffeef2f7)))),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(subtitle,
                            style: const TextStyle(
                                color: Color(0xff64748b),
                                fontWeight: FontWeight.w700,
                                fontSize: 12)),
                        const SizedBox(height: 3),
                        Text(title,
                            style: TextStyle(
                                color: color,
                                fontWeight: FontWeight.w900,
                                fontSize: 13.5)),
                      ],
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(amount,
                          style: TextStyle(
                              color: color,
                              fontWeight: FontWeight.w900,
                              fontSize: 14)),
                      const SizedBox(height: 4),
                      Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                              color: color.withOpacity(.10),
                              borderRadius: BorderRadius.circular(99)),
                          child: Text(tag,
                              style: TextStyle(
                                  color: color,
                                  fontWeight: FontWeight.w900,
                                  fontSize: 10))),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _notesSection() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
            colors: [Color(0xfffffbeb), Color(0xfffff7ed)]),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0xffffe7a3)),
        boxShadow: const [
          BoxShadow(
              color: Color(0x0d000000), blurRadius: 14, offset: Offset(0, 7))
        ],
      ),
      child: Row(
        children: [
          const CircleAvatar(
              radius: 23,
              backgroundColor: Color(0xffffedd5),
              child: Icon(Icons.notes_rounded, color: Color(0xfff97316))),
          const SizedBox(width: 12),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Notes',
                    style: TextStyle(
                        color: Color(0xff0f172a),
                        fontWeight: FontWeight.w900,
                        fontSize: 14)),
                SizedBox(height: 3),
                Text('Good behavior. Regular in library.',
                    style: TextStyle(
                        color: Color(0xff334155),
                        fontWeight: FontWeight.w700,
                        fontSize: 12.5)),
                SizedBox(height: 2),
                Text('Added by Owner',
                    style: TextStyle(
                        color: Color(0xff64748b),
                        fontWeight: FontWeight.w600,
                        fontSize: 11)),
              ],
            ),
          ),
          _miniOutlineButton(
              title: 'Edit',
              icon: Icons.edit_rounded,
              color: const Color(0xff7c3aed),
              onTap: () => _comingSoon('Edit Note')),
        ],
      ),
    );
  }

  Widget _bottomAction(
      {required String title,
      required IconData icon,
      required Color color,
      required VoidCallback onTap}) {
    return SizedBox(
      height: 50,
      child: ElevatedButton.icon(
        onPressed: onTap,
        icon: Icon(icon, size: 19),
        label: FittedBox(
            child: Text(title,
                style: const TextStyle(fontWeight: FontWeight.w900))),
        style: ElevatedButton.styleFrom(
            elevation: 0,
            backgroundColor: color,
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(15))),
      ),
    );
  }

  Widget _bottomBar(StudentModel student) {
    return SafeArea(
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
        decoration: const BoxDecoration(
          color: Colors.white,
          boxShadow: [
            BoxShadow(
                color: Color(0x18000000), blurRadius: 18, offset: Offset(0, -7))
          ],
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final small = constraints.maxWidth < 390;
            if (small) {
              return SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    SizedBox(
                        width: 138,
                        child: _bottomAction(
                            title: 'Edit',
                            icon: Icons.edit_rounded,
                            color: const Color(0xff7c3aed),
                            onTap: () => _openEdit(student))),
                    const SizedBox(width: 9),
                    SizedBox(
                        width: 138,
                        child: _bottomAction(
                            title: 'Seat',
                            icon: Icons.swap_horiz_rounded,
                            color: const Color(0xff16a34a),
                            onTap: () => _openChangeSeat(student))),
                    const SizedBox(width: 9),
                    SizedBox(
                        width: 138,
                        child: _bottomAction(
                            title: 'Ledger',
                            icon: Icons.article_rounded,
                            color: const Color(0xff0f766e),
                            onTap: () =>
                                _sendCompleteLedgerToStudent(student))),
                    const SizedBox(width: 9),
                    SizedBox(
                        width: 138,
                        child: _bottomAction(
                            title: _isDeleting ? 'Deleting...' : 'Delete',
                            icon: Icons.delete_rounded,
                            color: const Color(0xffdc2626),
                            onTap: _isDeleting
                                ? () {}
                                : () => _deleteStudent(student))),
                  ],
                ),
              );
            }

            return Row(
              children: [
                Expanded(
                    child: _bottomAction(
                        title: 'Edit',
                        icon: Icons.edit_rounded,
                        color: const Color(0xff7c3aed),
                        onTap: () => _openEdit(student))),
                const SizedBox(width: 9),
                Expanded(
                    child: _bottomAction(
                        title: 'Seat',
                        icon: Icons.swap_horiz_rounded,
                        color: const Color(0xff16a34a),
                        onTap: () => _openChangeSeat(student))),
                const SizedBox(width: 9),
                Expanded(
                    child: _bottomAction(
                        title: 'Ledger',
                        icon: Icons.article_rounded,
                        color: const Color(0xff0f766e),
                        onTap: () => _sendCompleteLedgerToStudent(student))),
                const SizedBox(width: 9),
                Expanded(
                    child: _bottomAction(
                        title: _isDeleting ? 'Deleting...' : 'Delete',
                        icon: Icons.delete_rounded,
                        color: const Color(0xffdc2626),
                        onTap: _isDeleting
                            ? () {}
                            : () => _deleteStudent(student))),
              ],
            );
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final student = _student;
    final width = MediaQuery.of(context).size.width;
    final isWide = width > 720;
    final horizontalPadding = isWide ? 40.0 : 14.0;

    return Scaffold(
      backgroundColor: const Color(0xfff4f7fb),
      extendBody: true,
      appBar: AppBar(
        title: const Text('Student Profile',
            style: TextStyle(fontWeight: FontWeight.w900)),
        backgroundColor: const Color(0xff5b21b6),
        foregroundColor: Colors.white,
        elevation: 0,
        actions: [
          IconButton(
              tooltip: 'Share',
              onPressed: () => _whatsAppStudent(student),
              icon: const Icon(Icons.share_rounded)),
          IconButton(
              tooltip: 'Edit Student',
              onPressed: () => _openEdit(student),
              icon: const Icon(Icons.edit_rounded)),
          PopupMenuButton<String>(
            icon: const Icon(Icons.more_vert_rounded),
            color: Colors.white,
            onSelected: (value) {
              if (value == 'delete') _deleteStudent(student);
              if (value == 'receipt') _openReceipt(student);
              if (value == 'history') _openHistory();
              if (value == 'ledger') _sendCompleteLedgerToStudent(student);
            },
            itemBuilder: (context) => const [
              PopupMenuItem(value: 'receipt', child: Text('Open Receipt')),
              PopupMenuItem(value: 'history', child: Text('Fee History')),
              PopupMenuItem(
                  value: 'ledger', child: Text('Send Complete Ledger')),
              PopupMenuItem(value: 'delete', child: Text('Delete Student')),
            ],
          ),
        ],
        flexibleSpace: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(colors: [
              Color(0xff4c1d95),
              Color(0xff7c3aed),
              Color(0xff2563eb)
            ], begin: Alignment.centerLeft, end: Alignment.centerRight),
          ),
        ),
      ),
      body: Stack(
        children: [
          Container(
            height: 190,
            decoration: const BoxDecoration(
              gradient: LinearGradient(colors: [
                Color(0xff4c1d95),
                Color(0xff7c3aed),
                Color(0xff2563eb)
              ], begin: Alignment.topLeft, end: Alignment.bottomRight),
            ),
          ),
          ListView(
            padding: EdgeInsets.fromLTRB(
                horizontalPadding, 14, horizontalPadding, 98),
            children: [
              _topProfile(student, width < 360),
              const SizedBox(height: 14),
              _feeSummary(student),
              const SizedBox(height: 14),
              _quickActions(student),
              const SizedBox(height: 14),
              _studentDetails(student),
              const SizedBox(height: 14),
              StudentAttendanceCalendarCard(
                student: student,
                initialTodayIst: widget.trustedNowUtc != null
                    ? AttendanceDateUtils.istDateFromUtc(widget.trustedNowUtc!)
                    : null,
                autoLoad: widget.refreshOnOpen ||
                    widget.attendanceMonthLoader != null,
                loadMonthRecordsFn: widget.attendanceMonthLoader,
              ),
              const SizedBox(height: 14),
              StudentAppLinkCard(
                student: student,
                autoLoad: widget.refreshOnOpen,
                onOpenApprovalRequests: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const StudentRequestsScreen(),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              _timeline(student),
              const SizedBox(height: 14),
              _notesSection(),
            ],
          ),
        ],
      ),
      bottomNavigationBar: _bottomBar(student),
    );
  }
}

class _QuickActionData {
  final String title;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  const _QuickActionData(this.title, this.icon, this.color, this.onTap);
}
