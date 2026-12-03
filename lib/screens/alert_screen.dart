import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/student_model.dart';
import '../services/trusted_due_date_policy.dart';
import '../services/trusted_time_service.dart';
import '../services/firestore_service.dart';
import '../services/friendly_error_message.dart';
import '../services/library_branding_service.dart';
import '../services/library_message_formatter.dart';
import '../services/notification_service.dart';

class AlertScreen extends StatefulWidget {
  const AlertScreen({super.key});

  @override
  State<AlertScreen> createState() => _AlertScreenState();
}

class _AlertScreenState extends State<AlertScreen> {
  String selectedFilter = 'All';
  final TextEditingController searchController = TextEditingController();

  final List<String> filters = [
    'All',
    'Due Soon',
    'Due Today',
    'Overdue',
    'Pending',
  ];

  @override
  void dispose() {
    searchController.dispose();
    super.dispose();
  }

  DateTime? _parseDueDate(dynamic value) {
    if (value is DateTime) return value;

    final text = value?.toString().trim() ?? '';
    if (text.isEmpty) return null;

    if (text.contains('/')) {
      final parts = text.split('/');
      if (parts.length != 3) return null;

      final day = int.tryParse(parts[0].trim());
      final month = int.tryParse(parts[1].trim());
      final year = int.tryParse(parts[2].trim());

      if (day == null || month == null || year == null) return null;
      return DateTime(year, month, day);
    }

    final parsed = DateTime.tryParse(text);
    if (parsed == null) return null;

    return DateTime(parsed.year, parsed.month, parsed.day);
  }

  bool _isDemo(StudentModel student) {
    return student.isDemo ||
        student.studentType.trim().toLowerCase() == 'demo';
  }

  int _daysLeft(StudentModel student) {
    final dueDate = _parseDueDate(student.dueDate);
    if (dueDate == null) return 9999;

    final trustedNow = TrustedTimeService.instance.nowUtc;
    if (trustedNow == null) return 9999;
    return daysUntilDueAt(dueDate: dueDate, trustedNowUtc: trustedNow);
  }

  double _effectivePendingFee(StudentModel student) {
    if (_isDemo(student)) return 0;

    if (student.pendingFee > 0) {
      return student.pendingFee;
    }

    final days = _daysLeft(student);

    if (days <= 0) {
      return student.feeAmount;
    }

    return 0;
  }

  bool _hasAlert(StudentModel student) {
    if (_isDemo(student)) return false;

    final days = _daysLeft(student);
    final pending = _effectivePendingFee(student);

    return pending > 0 || days <= 3;
  }

  String _statusOf(StudentModel student) {
    if (_isDemo(student)) return 'Paid';

    final days = _daysLeft(student);
    final pending = _effectivePendingFee(student);

    if (days < 0) return 'Overdue';
    if (days == 0) return 'Due Today';
    if (days > 0 && days <= 3) return 'Due Soon';
    if (pending > 0) return 'Pending';

    return 'Paid';
  }

  String _statusMessage(StudentModel student) {
    final status = _statusOf(student);
    final days = _daysLeft(student);

    if (status == 'Due Soon') {
      return 'Fee will be due in $days day${days == 1 ? '' : 's'}.';
    }

    if (status == 'Due Today') {
      return 'Fee is due today. Send reminder now.';
    }

    if (status == 'Overdue') {
      final lateDays = days.abs();

      if (lateDays % 2 == 0) {
        return 'Overdue by $lateDays days. Follow-up reminder is due today.';
      }

      return 'Overdue by $lateDays days. Payment has not been received.';
    }

    if (status == 'Pending') {
      return 'Fee is pending. Follow up with student.';
    }

    return 'No alert.';
  }

  Color _statusColor(String status) {
    if (status == 'Overdue') return const Color(0xffdc2626);
    if (status == 'Due Today') return const Color(0xfff97316);
    if (status == 'Due Soon') return const Color(0xffd97706);
    if (status == 'Pending') return const Color(0xff7c3aed);

    return const Color(0xff16a34a);
  }

  IconData _statusIcon(String status) {
    if (status == 'Overdue') return Icons.warning_amber_rounded;
    if (status == 'Due Today') return Icons.alarm_rounded;
    if (status == 'Due Soon') return Icons.notifications_active_rounded;
    if (status == 'Pending') return Icons.currency_rupee_rounded;

    return Icons.check_circle_rounded;
  }

  List<StudentModel> _alertStudents(List<StudentModel> students) {
    return students.where(_hasAlert).toList()
      ..sort((a, b) {
        final aDays = _daysLeft(a);
        final bDays = _daysLeft(b);
        return aDays.compareTo(bDays);
      });
  }

  List<StudentModel> _filteredStudents(List<StudentModel> students) {
    final query = searchController.text.trim().toLowerCase();

    return _alertStudents(students).where((student) {
      final status = _statusOf(student);

      final matchFilter =
      selectedFilter == 'All' ? true : status == selectedFilter;

      final matchSearch = query.isEmpty ||
          student.studentName.toLowerCase().contains(query) ||
          student.studentCode.toLowerCase().contains(query) ||
          student.fatherName.toLowerCase().contains(query) ||
          student.seatId.toLowerCase().contains(query) ||
          student.phoneNumber.toLowerCase().contains(query) ||
          student.shiftName.toLowerCase().contains(query) ||
          student.roomName.toLowerCase().contains(query);

      return matchFilter && matchSearch;
    }).toList();
  }

  Future<void> _callStudent(String phone) async {
    final cleanPhone = phone.replaceAll(RegExp(r'[^0-9+]'), '');
    if (cleanPhone.isEmpty) return;

    final uri = Uri.parse('tel:$cleanPhone');

    if (await canLaunchUrl(uri)) {
      await launchUrl(uri);
    }
  }

  Future<void> _sendReminder(StudentModel student) async {
    final cleanPhone = student.phoneNumber.replaceAll(RegExp(r'[^0-9]'), '');

    if (cleanPhone.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Mobile number not available.'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    final pending = _effectivePendingFee(student);
    final status = _statusOf(student);
    final libraryName = await LibraryBrandingService().loadCurrentLibraryName();

    final message = LibraryMessageFormatter.alertFeeReminder(
      libraryName: libraryName,
      studentName: student.studentName,
      status: status,
      pendingAmount: pending,
      dueDate: student.dueDate,
    );

    final uri = Uri.parse(
      'https://wa.me/91$cleanPhone?text=${Uri.encodeComponent(message)}',
    );

    try {
      final launched = await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
      );

      if (!launched && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Unable to open WhatsApp. Please check if WhatsApp or browser is installed.'),
            backgroundColor: Colors.red,
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            friendlyErrorMessage(e, fallback: 'Unable to open WhatsApp.'),
          ),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  Widget _topHeader(int alertCount) {
    return Row(
      children: [
        const Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Alert Center',
                style: TextStyle(
                  color: Color(0xff0f1b52),
                  fontSize: 34,
                  fontWeight: FontWeight.w900,
                ),
              ),
              SizedBox(height: 4),
              Text(
                'Fee reminders, pending dues & follow-ups',
                style: TextStyle(
                  color: Color(0xff64748b),
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
        Stack(
          children: [
            Container(
              height: 62,
              width: 62,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(22),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x14000000),
                    blurRadius: 18,
                    offset: Offset(0, 8),
                  ),
                ],
              ),
              child: const Icon(
                Icons.notifications_none_rounded,
                size: 34,
                color: Color(0xff0f1b52),
              ),
            ),
            if (alertCount > 0)
              Positioned(
                right: 7,
                top: 7,
                child: Container(
                  padding: const EdgeInsets.all(5),
                  decoration: const BoxDecoration(
                    color: Color(0xffef4444),
                    shape: BoxShape.circle,
                  ),
                  child: Text(
                    alertCount > 9 ? '9+' : '$alertCount',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 10,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }

  Widget _overviewCard({
    required int alertCount,
    required int dueSoonCount,
    required int dueTodayCount,
    required int overdueCount,
    required double pendingAmount,
  }) {
    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        gradient: const LinearGradient(
          colors: [
            Color(0xffec4899),
            Color(0xff7c3aed),
            Color(0xff2563eb),
          ],
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x332563eb),
            blurRadius: 20,
            offset: Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        children: [
          Row(
            children: [
              const CircleAvatar(
                radius: 42,
                backgroundColor: Color(0xffff4fa3),
                child: Icon(
                  Icons.notifications_active_rounded,
                  color: Colors.white,
                  size: 40,
                ),
              ),
              const SizedBox(width: 18),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: const [
                    Text(
                      'Alert Overview',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 26,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    SizedBox(height: 8),
                    Text(
                      'Track dues and send reminders quickly',
                      style: TextStyle(
                        color: Colors.white70,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 26),
          Row(
            children: [
              _overviewItem(
                Icons.groups_rounded,
                'Alerts',
                '$alertCount',
              ),
              _divider(),
              _overviewItem(
                Icons.currency_rupee_rounded,
                'Pending',
                '₹${pendingAmount.toStringAsFixed(0)}',
              ),
              _divider(),
              _overviewItem(
                Icons.calendar_today_rounded,
                'Today',
                '$dueTodayCount',
              ),
              _divider(),
              _overviewItem(
                Icons.warning_amber_rounded,
                'Overdue',
                '$overdueCount',
              ),
            ],
          ),
          if (dueSoonCount > 0) ...[
            const SizedBox(height: 18),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(13),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: .16),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: Colors.white24),
              ),
              child: Text(
                '$dueSoonCount student${dueSoonCount == 1 ? '' : 's'} will be due within 3 days.',
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _overviewItem(IconData icon, String title, String value) {
    return Expanded(
      child: Column(
        children: [
          CircleAvatar(
            radius: 25,
            backgroundColor: Colors.white.withValues(alpha: .18),
            child: Icon(icon, color: Colors.white, size: 25),
          ),
          const SizedBox(height: 12),
          Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white70, fontSize: 12),
          ),
          const SizedBox(height: 6),
          FittedBox(
            child: Text(
              value,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 21,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _divider() {
    return Container(
      height: 70,
      width: 1,
      color: Colors.white.withValues(alpha: .35),
    );
  }

  Widget _searchBox() {
    return Container(
      height: 58,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(26),
        boxShadow: const [
          BoxShadow(
            color: Color(0x10000000),
            blurRadius: 16,
            offset: Offset(0, 7),
          ),
        ],
      ),
      child: TextField(
        controller: searchController,
        onChanged: (_) => setState(() {}),
        decoration: const InputDecoration(
          border: InputBorder.none,
          icon: Icon(
            Icons.search_rounded,
            size: 32,
            color: Color(0xff475569),
          ),
          hintText: 'Search by name, seat, or mobile',
        ),
      ),
    );
  }

  Widget _filters() {
    return SizedBox(
      height: 46,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: filters.length,
        separatorBuilder: (_, __) => const SizedBox(width: 12),
        itemBuilder: (context, index) {
          final item = filters[index];
          final selected = selectedFilter == item;

          return InkWell(
            borderRadius: BorderRadius.circular(24),
            onTap: () => setState(() => selectedFilter = item),
            child: Container(
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 24),
              decoration: BoxDecoration(
                color: selected ? const Color(0xff7c3aed) : Colors.white,
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: const Color(0xffddd6fe)),
              ),
              child: Text(
                item,
                style: TextStyle(
                  color: selected ? Colors.white : const Color(0xff334155),
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _alertCard(StudentModel student) {
    final status = _statusOf(student);
    final color = _statusColor(status);
    final pending = _effectivePendingFee(student);

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0c000000),
            blurRadius: 12,
            offset: Offset(0, 6),
          ),
        ],
        border: Border.all(color: color.withValues(alpha: .20)),
      ),
      child: Column(
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 34,
                backgroundColor: color.withValues(alpha: .12),
                child: Icon(
                  _statusIcon(status),
                  color: color,
                  size: 34,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      student.studentCode.isEmpty
                          ? student.studentName
                          : '${student.studentName} · ${student.studentCode}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Color(0xff111827),
                        fontSize: 18,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Seat ${student.seatId}  •  ${student.phoneNumber}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Color(0xff64748b),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Pending ₹${pending.toStringAsFixed(0)}',
                      style: TextStyle(
                        color: color,
                        fontSize: 16,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: .12),
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Text(
                  status,
                  style: TextStyle(
                    color: color,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: color.withValues(alpha: .08),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Text(
              _statusMessage(student),
              style: TextStyle(
                color: color,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _smallAction(
                  Icons.chat_rounded,
                  'WhatsApp',
                  Colors.green,
                      () => _sendReminder(student),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _smallAction(
                  Icons.call_rounded,
                  'Call',
                  const Color(0xff7c3aed),
                      () => _callStudent(student.phoneNumber),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _smallAction(
      IconData icon,
      String label,
      Color color,
      VoidCallback onTap,
      ) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(
          border: Border.all(color: color.withValues(alpha: .35)),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: color, size: 22),
            const SizedBox(width: 7),
            Flexible(
              child: Text(
                label,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: color,
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _sendAllCard(List<StudentModel> alerts) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xfff5f3ff),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0xffede9fe)),
      ),
      child: Row(
        children: [
          const CircleAvatar(
            radius: 30,
            backgroundColor: Color(0xff7c3aed),
            child: Icon(Icons.chat_rounded, color: Colors.white),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Text(
              '${alerts.length} reminder${alerts.length == 1 ? '' : 's'} pending • Send fee follow-up',
              style: const TextStyle(
                color: Color(0xff334155),
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
          ElevatedButton(
            onPressed: () async {
              if (alerts.isNotEmpty) {
                await _sendReminder(alerts.first);
              }
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xff7c3aed),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
              ),
            ),
            child: const Text('Send'),
          ),
        ],
      ),
    );
  }

  Widget _emptyAlert() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(28),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
      ),
      child: const Column(
        children: [
          Icon(
            Icons.notifications_off_rounded,
            size: 56,
            color: Color(0xff94a3b8),
          ),
          SizedBox(height: 12),
          Text(
            'No alerts available',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900),
          ),
          SizedBox(height: 6),
          Text(
            'Pending fee, due soon, due today and overdue alerts will appear here automatically.',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Color(0xff64748b),
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<StudentModel>>(
      stream: FirestoreService.instance.studentsStream(),
      builder: (context, snapshot) {
        final students = snapshot.data ?? [];

        final allAlerts = _alertStudents(students);
        final alerts = _filteredStudents(students);

        final pendingAmount = allAlerts.fold<double>(
          0,
              (sum, student) => sum + _effectivePendingFee(student),
        );

        final dueSoonCount =
            allAlerts.where((s) => _statusOf(s) == 'Due Soon').length;
        final dueTodayCount =
            allAlerts.where((s) => _statusOf(s) == 'Due Today').length;
        final overdueCount =
            allAlerts.where((s) => _statusOf(s) == 'Overdue').length;

        if (dueSoonCount > 0) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            NotificationService.instance.showFeeDueSoon(count: dueSoonCount);
          });
        }
        if (overdueCount > 0) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            NotificationService.instance.showFeesOverdue(count: overdueCount);
          });
        }

        return Scaffold(
          backgroundColor: const Color(0xfff6f7fb),
          body: SafeArea(
            child: snapshot.connectionState == ConnectionState.waiting
                ? const Center(child: CircularProgressIndicator())
                : SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(18, 18, 18, 105),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _topHeader(allAlerts.length),
                  const SizedBox(height: 20),
                  _overviewCard(
                    alertCount: allAlerts.length,
                    dueSoonCount: dueSoonCount,
                    dueTodayCount: dueTodayCount,
                    overdueCount: overdueCount,
                    pendingAmount: pendingAmount,
                  ),
                  const SizedBox(height: 20),
                  _searchBox(),
                  const SizedBox(height: 16),
                  _filters(),
                  const SizedBox(height: 20),
                  Row(
                    children: [
                      const Text(
                        'Fee Alerts',
                        style: TextStyle(
                          color: Color(0xff111827),
                          fontSize: 21,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const SizedBox(width: 8),
                      CircleAvatar(
                        radius: 13,
                        backgroundColor: const Color(0xffede9fe),
                        child: Text(
                          '${alerts.length}',
                          style: const TextStyle(
                            color: Color(0xff7c3aed),
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                      const Spacer(),
                      const Text(
                        'Sort: Due Date',
                        style: TextStyle(
                          color: Color(0xff64748b),
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const Icon(
                        Icons.keyboard_arrow_down_rounded,
                        color: Color(0xff7c3aed),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (alerts.isEmpty)
                    _emptyAlert()
                  else
                    ...alerts.map(_alertCard),
                  if (alerts.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    _sendAllCard(alerts),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
