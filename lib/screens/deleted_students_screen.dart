import 'package:flutter/material.dart';

import '../models/deleted_student_record.dart';
import '../models/student_model.dart';
import '../services/deleted_student_restore_service.dart';
import '../services/friendly_error_message.dart';
import '../services/seat_assignment_service.dart';
import 'deleted_student_reassignment_screen.dart';
import 'student_view_screen.dart';

class DeletedStudentsScreen extends StatefulWidget {
  const DeletedStudentsScreen({super.key, this.dataSource});

  final DeletedStudentRestoreDataSource? dataSource;

  @override
  State<DeletedStudentsScreen> createState() => _DeletedStudentsScreenState();
}

class _DeletedStudentsScreenState extends State<DeletedStudentsScreen> {
  static const _pageSize = 25;

  late final DeletedStudentRestoreDataSource _source;
  final List<DeletedStudentRecord> _records = [];
  final Set<String> _confirmingIds = <String>{};
  final Set<String> _restoringIds = <String>{};
  Object? _cursor;
  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _source = widget.dataSource ?? FirebaseDeletedStudentRestoreDataSource();
    _load(refresh: true);
  }

  Future<void> _load({required bool refresh}) async {
    if (_loadingMore || (!refresh && !_hasMore)) return;
    setState(() {
      if (refresh) {
        _loading = true;
        _error = null;
      } else {
        _loadingMore = true;
      }
    });
    try {
      final page = await _source.loadDeletedStudents(
        limit: _pageSize,
        startAfter: refresh ? null : _cursor,
      );
      if (!mounted) return;
      setState(() {
        final studentRecords =
            page.items.where((record) => record.isStudentRecord);
        if (refresh) {
          _records
            ..clear()
            ..addAll(studentRecords);
        } else {
          final existing = _records.map((record) => record.id).toSet();
          _records.addAll(
            studentRecords.where((record) => !existing.contains(record.id)),
          );
        }
        _cursor = page.nextCursor;
        _hasMore = page.hasMore;
        _loading = false;
        _loadingMore = false;
      });
    } catch (error) {
      if (!mounted) return;
      final message = friendlyErrorMessage(
        error,
        fallback: 'Deleted Students could not be loaded.',
      );
      setState(() {
        _loading = false;
        _loadingMore = false;
        _error = message;
      });
      if (_records.isNotEmpty) _showMessage(message, error: true);
    }
  }

  Future<void> _confirmRestore(DeletedStudentRecord record) async {
    if (_confirmingIds.contains(record.id) ||
        _restoringIds.contains(record.id)) {
      return;
    }
    setState(() => _confirmingIds.add(record.id));
    final confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Restore Student?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Restore ${record.studentName} (${record.studentCode})? Student Code, fee history and financial data will be preserved.',
            ),
            const SizedBox(height: 16),
            _dialogAssignment('Room', record.roomName),
            _dialogAssignment('Seat', record.seatLabel),
            _dialogAssignment('Shift', record.shiftName),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const Key('confirm-restore-student'),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Restore Student'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (confirmed != true) {
      setState(() => _confirmingIds.remove(record.id));
      return;
    }
    setState(() {
      _confirmingIds.remove(record.id);
      _restoringIds.add(record.id);
    });
    await _restore(record);
  }

  Widget _dialogAssignment(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 48,
            child: Text(
              label,
              style: const TextStyle(color: Color(0xff64748b)),
            ),
          ),
          Expanded(
            child: Text(value,
                style: const TextStyle(fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
  }

  Future<void> _restore(DeletedStudentRecord record) async {
    try {
      final result = await _source.restoreStudent(record.id);
      if (!mounted) return;
      setState(() {
        _records.removeWhere((item) => item.id == record.id);
        _restoringIds.remove(record.id);
      });

      final student = await _source.loadStudent(result.studentId);
      if (!mounted) return;
      switch (result.status) {
        case StudentRestoreStatus.restoredWithAssignment:
          _showRestoredWithAssignment(student);
        case StudentRestoreStatus.reassignmentRequired:
          _showMessage(result.ownerMessage);
          if (student != null) await _openReassignment(student);
        case StudentRestoreStatus.alreadyRestored:
          _showMessage('Student was already restored.');
          if (student != null) _showViewAction(student);
      }
    } catch (error) {
      if (!mounted) return;
      setState(() => _restoringIds.remove(record.id));
      _showMessage(
        friendlyErrorMessage(
          error,
          fallback: 'Student restore failed. Please try again.',
        ),
        error: true,
      );
    }
  }

  void _showRestoredWithAssignment(StudentModel? student) {
    if (student == null) {
      _showMessage(
        'Student restored successfully with the original Seat and Shift.',
      );
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: const Text(
          'Student restored successfully with the original Seat and Shift.',
        ),
        backgroundColor: const Color(0xff15803d),
        action: SnackBarAction(
          label: 'View Student',
          textColor: Colors.white,
          onPressed: () => _openStudent(student),
        ),
      ),
    );
  }

  void _showViewAction(StudentModel student) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: const Text('The active Student record is available.'),
        action: SnackBarAction(
          label: 'View Student',
          onPressed: () => _openStudent(student),
        ),
      ),
    );
  }

  Future<void> _openReassignment(StudentModel student) async {
    final assigned = await Navigator.push<StudentModel>(
      context,
      MaterialPageRoute(
        builder: (_) => DeletedStudentReassignmentScreen(
          student: student,
          dataSource: _source,
        ),
      ),
    );
    if (!mounted || assigned == null) return;
    _openStudent(assigned);
  }

  void _openStudent(StudentModel student) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => StudentViewScreen(
          student: student,
          refreshOnOpen: false,
        ),
      ),
    );
  }

  void _showMessage(String message, {bool error = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: error ? Colors.red : const Color(0xff15803d),
      ),
    );
  }

  void _showDetails(DeletedStudentRecord record) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => SafeArea(
        child: Container(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(sheetContext).height * .82,
          ),
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
          ),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 42,
                    height: 4,
                    decoration: BoxDecoration(
                      color: const Color(0xffcbd5e1),
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                Text(
                  record.studentName,
                  style: const TextStyle(
                      fontSize: 22, fontWeight: FontWeight.w900),
                ),
                const SizedBox(height: 4),
                Text(
                  record.studentTypeLabel,
                  style: const TextStyle(color: Color(0xff6d28d9)),
                ),
                const Divider(height: 28),
                _detailLine(
                    Icons.badge_outlined, 'Student Code', record.studentCode),
                _detailLine(Icons.phone_outlined, 'Mobile', record.phoneNumber),
                _detailLine(Icons.calendar_today_outlined, 'Deleted',
                    record.deletedDateLabel),
                _detailLine(Icons.meeting_room_outlined, 'Previous Room',
                    record.roomName),
                _detailLine(Icons.event_seat_outlined, 'Previous Seat',
                    record.seatLabel),
                _detailLine(Icons.schedule_outlined, 'Previous Shift',
                    record.shiftName),
                _detailLine(
                  Icons.account_balance_wallet_outlined,
                  'Pending Fee',
                  record.pendingFee == null
                      ? 'Unavailable'
                      : '₹${record.pendingFee!.toStringAsFixed(0)}',
                ),
                const SizedBox(height: 20),
                SizedBox(
                  width: double.infinity,
                  height: 50,
                  child: FilledButton.icon(
                    onPressed: _restoringIds.contains(record.id) ||
                            _confirmingIds.contains(record.id)
                        ? null
                        : () {
                            Navigator.pop(sheetContext);
                            _confirmRestore(record);
                          },
                    icon: const Icon(Icons.restore_rounded),
                    label: const Text('Restore Student'),
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xff5b35f5),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _detailLine(IconData icon, String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: const Color(0xff7c3aed), size: 20),
          const SizedBox(width: 12),
          SizedBox(
            width: 112,
            child:
                Text(label, style: const TextStyle(color: Color(0xff64748b))),
          ),
          Expanded(
            child: Text(value,
                style: const TextStyle(fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xfff8fafc),
      appBar: AppBar(
        title: const Text('Deleted Students'),
        backgroundColor: const Color(0xff5b35f5),
        foregroundColor: Colors.white,
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: _body(),
          ),
        ),
      ),
    );
  }

  Widget _body() {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null && _records.isEmpty) {
      return _state(
        icon: Icons.cloud_off_rounded,
        title: 'Deleted Students could not be loaded',
        message: _error!,
        action: OutlinedButton(
          onPressed: () => _load(refresh: true),
          child: const Text('Retry'),
        ),
      );
    }
    if (_records.isEmpty) {
      return _state(
        icon: Icons.restore_from_trash_outlined,
        title: 'No deleted Students',
        message: 'Deleted Student records will appear here.',
      );
    }
    return RefreshIndicator(
      onRefresh: () => _load(refresh: true),
      child: ListView.builder(
        padding: const EdgeInsets.all(14),
        itemCount: _records.length + (_hasMore ? 1 : 0),
        itemBuilder: (context, index) {
          if (index == _records.length) {
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: OutlinedButton(
                onPressed: _loadingMore ? null : () => _load(refresh: false),
                child: _loadingMore
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('Load More'),
              ),
            );
          }
          return _studentCard(_records[index]);
        },
      ),
    );
  }

  Widget _studentCard(DeletedStudentRecord record) {
    final busy =
        _restoringIds.contains(record.id) || _confirmingIds.contains(record.id);
    return Card(
      key: Key('deleted-student-${record.id}'),
      margin: const EdgeInsets.only(bottom: 12),
      elevation: 0,
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: const BorderSide(color: Color(0xffe2e8f0)),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () => _showDetails(record),
        child: Padding(
          padding: const EdgeInsets.all(15),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  CircleAvatar(
                    backgroundColor: const Color(0xffede9fe),
                    child: Text(
                      record.studentName.characters.first.toUpperCase(),
                      style: const TextStyle(
                        color: Color(0xff5b35f5),
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          record.studentName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        Text(
                          '${record.studentCode} • ${record.studentTypeLabel}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Color(0xff64748b)),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    key: Key('restore-${record.id}'),
                    tooltip: 'Restore Student',
                    onPressed: busy ? null : () => _confirmRestore(record),
                    icon: busy
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.restore_rounded),
                    color: const Color(0xff5b35f5),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _chip(Icons.phone_outlined, record.phoneNumber),
                  _chip(Icons.meeting_room_outlined, record.roomName),
                  _chip(Icons.event_seat_outlined, record.seatLabel),
                  _chip(Icons.schedule_outlined, record.shiftName),
                  _chip(Icons.calendar_today_outlined, record.deletedDateLabel),
                  if (record.pendingFee != null)
                    _chip(
                      Icons.account_balance_wallet_outlined,
                      'Pending ₹${record.pendingFee!.toStringAsFixed(0)}',
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _chip(IconData icon, String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: const Color(0xfff8fafc),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: const Color(0xff7c3aed)),
          const SizedBox(width: 5),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 170),
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }

  Widget _state({
    required IconData icon,
    required String title,
    required String message,
    Widget? action,
  }) {
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(28),
      children: [
        const SizedBox(height: 100),
        Icon(icon, size: 58, color: const Color(0xff7c3aed)),
        const SizedBox(height: 14),
        Text(
          title,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900),
        ),
        const SizedBox(height: 8),
        Text(
          message,
          textAlign: TextAlign.center,
          style: const TextStyle(color: Color(0xff64748b)),
        ),
        if (action != null) ...[
          const SizedBox(height: 18),
          Center(child: action),
        ],
      ],
    );
  }
}
