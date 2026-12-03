import 'package:flutter/material.dart';

import '../models/seat_assignment_model.dart';
import '../models/student_model.dart';
import '../services/seat_assignment_service.dart';

typedef SeatStudentAction = void Function(
  String studentId,
  StudentModel student,
);
typedef SeatStudentLoader = Future<Map<String, dynamic>?> Function(
  String studentId,
);

class SeatDetailSheet extends StatefulWidget {
  const SeatDetailSheet({
    super.key,
    required this.ownerUid,
    required this.libraryId,
    required this.seatId,
    required this.seatNumber,
    required this.roomName,
    required this.legacyStudentId,
    required this.onViewStudent,
    required this.onPayFee,
    required this.onChangeSeat,
    required this.onChangeShift,
    this.assignmentsStream,
    this.studentLoader,
  });

  final String ownerUid;
  final String libraryId;
  final String seatId;
  final String seatNumber;
  final String roomName;
  final String legacyStudentId;
  final SeatStudentAction onViewStudent;
  final SeatStudentAction onPayFee;
  final SeatStudentAction onChangeSeat;
  final SeatStudentAction onChangeShift;
  final Stream<List<SeatAssignmentModel>>? assignmentsStream;
  final SeatStudentLoader? studentLoader;

  @override
  State<SeatDetailSheet> createState() => _SeatDetailSheetState();
}

class _SeatDetailSheetState extends State<SeatDetailSheet> {
  SeatAssignmentService? _service;
  String? _selectedAssignmentId;
  final Map<String, Future<Map<String, dynamic>?>> _studentLoads = {};

  @override
  void initState() {
    super.initState();
    if (widget.assignmentsStream == null || widget.studentLoader == null) {
      _service = SeatAssignmentService();
    }
  }

  @override
  Widget build(BuildContext context) {
    final maxHeight = MediaQuery.sizeOf(context).height * .88;
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: Material(
          color: const Color(0xfff8fbff),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          clipBehavior: Clip.antiAlias,
          child: StreamBuilder<List<SeatAssignmentModel>>(
            stream: widget.assignmentsStream ??
                _service!.watchSeatAssignments(
                  ownerUid: widget.ownerUid,
                  libraryId: widget.libraryId,
                  seatId: widget.seatId,
                ),
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const SizedBox(
                  height: 280,
                  child: Center(child: CircularProgressIndicator()),
                );
              }
              if (snapshot.hasError) {
                return _message(
                  icon: Icons.cloud_off_rounded,
                  title: 'Seat details could not be loaded',
                  body: 'Please check the connection and try again.',
                );
              }
              final assignments = snapshot.data ?? const [];
              if (assignments.isEmpty) {
                if (widget.legacyStudentId.trim().isNotEmpty) {
                  return _message(
                    icon: Icons.sync_problem_rounded,
                    title: 'Legacy assignment needs reconciliation',
                    body:
                        'This Seat is not shown as available until its previous assignment is safely reconciled.',
                  );
                }
                return _message(
                  icon: Icons.event_seat_rounded,
                  title: 'Seat available',
                  body: '${widget.roomName} · ${widget.seatNumber}',
                );
              }
              final selected = assignments.firstWhere(
                (item) => item.assignmentId == _selectedAssignmentId,
                orElse: () => assignments.first,
              );
              return _content(assignments, selected);
            },
          ),
        ),
      ),
    );
  }

  Widget _content(
    List<SeatAssignmentModel> assignments,
    SeatAssignmentModel selected,
  ) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 48,
              height: 5,
              decoration: BoxDecoration(
                color: const Color(0xffcbd5e1),
                borderRadius: BorderRadius.circular(20),
              ),
            ),
          ),
          const SizedBox(height: 14),
          Text(
            'Seat ${widget.seatNumber}',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900),
          ),
          Text(
            'Room ${widget.roomName}',
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Color(0xff64748b),
              fontWeight: FontWeight.w700,
            ),
          ),
          if (assignments.length > 1) ...[
            const SizedBox(height: 16),
            DropdownButtonFormField<String>(
              initialValue: selected.assignmentId,
              isExpanded: true,
              itemHeight: 64,
              decoration: InputDecoration(
                labelText: 'Student and Shift',
                prefixIcon: const Icon(Icons.schedule_rounded),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
              items: assignments
                  .map(
                    (assignment) => DropdownMenuItem<String>(
                      value: assignment.assignmentId,
                      child: Text(
                        '${assignment.studentName} · ${assignment.studentCode}\n'
                        '${assignment.shiftName} · ${assignment.shiftStartTime}–${assignment.shiftEndTime}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  )
                  .toList(growable: false),
              onChanged: (value) {
                if (value != null) {
                  setState(() => _selectedAssignmentId = value);
                }
              },
            ),
          ],
          const SizedBox(height: 16),
          FutureBuilder<Map<String, dynamic>?>(
            key: ValueKey(selected.studentId),
            future: _studentLoads.putIfAbsent(
              selected.studentId,
              () => widget.studentLoader?.call(selected.studentId) ??
                  _service!.loadStudent(
                    ownerUid: widget.ownerUid,
                    libraryId: widget.libraryId,
                    studentId: selected.studentId,
                  ),
            ),
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Padding(
                  padding: EdgeInsets.all(32),
                  child: Center(child: CircularProgressIndicator()),
                );
              }
              final data = snapshot.data;
              if (data == null) {
                return const _InfoCard(
                  icon: Icons.person_off_rounded,
                  title: 'Student unavailable',
                  value:
                      'The assignment is retained for review, but the Student record is missing or deleted.',
                );
              }
              final student = StudentModel.fromMap(selected.studentId, data);
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _InfoCard(
                    icon: Icons.person_rounded,
                    title: student.studentName,
                    value: student.studentCode.isEmpty
                        ? 'Legacy Student · code pending migration'
                        : student.studentCode,
                  ),
                  _InfoCard(
                    icon: Icons.schedule_rounded,
                    title: selected.shiftName,
                    value:
                        '${selected.shiftStartTime}–${selected.shiftEndTime}',
                  ),
                  _InfoCard(
                    icon: Icons.phone_rounded,
                    title: 'Mobile',
                    value: student.phoneNumber.isEmpty
                        ? 'Not available'
                        : student.phoneNumber,
                  ),
                  _InfoCard(
                    icon: Icons.event_seat_rounded,
                    title: 'Seat and Room',
                    value: '${selected.seatNumber} · ${selected.roomName}',
                  ),
                  _FinanceGrid(student: student),
                  _InfoCard(
                    icon: Icons.event_rounded,
                    title: 'Next Due Date',
                    value: student.nextDueDate == null
                        ? (student.dueDate.isEmpty
                            ? 'Not available'
                            : student.dueDate)
                        : _formatDate(student.nextDueDate!.toDate()),
                  ),
                  _InfoCard(
                    icon: student.pendingFee > 0
                        ? Icons.pending_actions_rounded
                        : Icons.verified_rounded,
                    title: 'Fee Status',
                    value: student.pendingFee > 0 ? 'Pending' : 'Paid',
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      _action(
                        label: 'View Student',
                        icon: Icons.visibility_rounded,
                        onPressed: () =>
                            widget.onViewStudent(selected.studentId, student),
                      ),
                      _action(
                        label: 'Pay Fee',
                        icon: Icons.payments_rounded,
                        onPressed: student.pendingFee <= 0
                            ? null
                            : () =>
                                widget.onPayFee(selected.studentId, student),
                      ),
                      _action(
                        label: 'Change Seat',
                        icon: Icons.swap_horiz_rounded,
                        onPressed: () =>
                            widget.onChangeSeat(selected.studentId, student),
                      ),
                      _action(
                        label: 'Change Shift',
                        icon: Icons.schedule_send_rounded,
                        onPressed: () =>
                            widget.onChangeShift(selected.studentId, student),
                      ),
                    ],
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _action({
    required String label,
    required IconData icon,
    required VoidCallback? onPressed,
  }) {
    return OutlinedButton.icon(
      onPressed: onPressed,
      icon: Icon(icon),
      label: Text(label),
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    );
  }

  Widget _message({
    required IconData icon,
    required String title,
    required String body,
  }) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: const Color(0xff5b35d5), size: 52),
          const SizedBox(height: 14),
          Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 8),
          Text(body, textAlign: TextAlign.center),
        ],
      ),
    );
  }
}

class _FinanceGrid extends StatelessWidget {
  const _FinanceGrid({required this.student});

  final StudentModel student;

  @override
  Widget build(BuildContext context) {
    final cycleFee = student.currentCycleFee > 0
        ? student.currentCycleFee
        : student.feeAmount;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxWidth < 420;
          final width = compact
              ? constraints.maxWidth
              : (constraints.maxWidth - 10) / 2;
          return Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              _FinanceTile(
                width: width,
                label: 'Current Cycle Fee',
                value: _money(cycleFee),
              ),
              _FinanceTile(
                width: width,
                label: 'Current Pending',
                value: _money(student.pendingFee),
              ),
              _FinanceTile(
                width: width,
                label: 'Wallet Balance',
                value: _money(student.advanceBalance),
              ),
              _FinanceTile(
                width: width,
                label: 'Total Paid',
                value: _money(student.totalPaid),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _FinanceTile extends StatelessWidget {
  const _FinanceTile({
    required this.width,
    required this.label,
    required this.value,
  });

  final double width;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: const TextStyle(
                  color: Color(0xff64748b),
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 5),
              Text(value, style: const TextStyle(fontWeight: FontWeight.w900)),
            ],
          ),
        ),
      ),
    );
  }
}

class _InfoCard extends StatelessWidget {
  const _InfoCard({
    required this.icon,
    required this.title,
    required this.value,
  });

  final IconData icon;
  final String title;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: const Color(0xff5b35d5)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: const TextStyle(fontWeight: FontWeight.w900)),
                const SizedBox(height: 3),
                Text(value, style: const TextStyle(color: Color(0xff64748b))),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

String _money(double value) => '₹${value.toStringAsFixed(0)}';

String _formatDate(DateTime value) {
  final local = value.toLocal();
  return '${local.day.toString().padLeft(2, '0')}/'
      '${local.month.toString().padLeft(2, '0')}/${local.year}';
}
