import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../models/attendance_models.dart';
import '../../models/student_model.dart';
import '../../services/attendance_service.dart';
import '../../services/friendly_error_message.dart';
import '../../services/library_branding_service.dart';
import '../../services/library_message_formatter.dart';
import '../../widgets/student_attendance_calendar_card.dart';
import '../student_view_screen.dart';
import '../subscription_access_gate.dart';
import 'library_desk_qr_screen.dart';

typedef DailyRegisterLoader = Future<DailyAttendanceSnapshot> Function({
  DateTime? targetIstDate,
});

typedef AttendanceStatusSaver = Future<AttendanceRecordModel> Function({
  required StudentModel student,
  required DateTime targetIstDate,
  required AttendanceStatus status,
});

typedef AttendanceCheckInOutSaver = Future<AttendanceRecordModel> Function({
  required StudentModel student,
  required DateTime targetIstDate,
});

typedef AttendanceRecordClearer = Future<void> Function({
  required AttendanceRecordModel record,
  required DateTime targetIstDate,
});

typedef AttendanceBulkPresentSaver = Future<int> Function({
  required List<StudentModel> students,
  required DateTime targetIstDate,
});

class AttendanceScreen extends StatefulWidget {
  const AttendanceScreen({
    super.key,
    this.initialSnapshot,
    this.isReadOnlyOverride,
    this.loadRegisterFn,
    this.markStatusFn,
    this.toggleCheckInOutFn,
    this.clearRecordFn,
    this.markRemainingPresentFn,
    this.loadStudentMonthFn,
    this.loadDeskQrSettingsFn,
    this.saveDeskQrSettingsFn,
  });

  final DailyAttendanceSnapshot? initialSnapshot;
  final bool? isReadOnlyOverride;
  final DailyRegisterLoader? loadRegisterFn;
  final AttendanceStatusSaver? markStatusFn;
  final AttendanceCheckInOutSaver? toggleCheckInOutFn;
  final AttendanceRecordClearer? clearRecordFn;
  final AttendanceBulkPresentSaver? markRemainingPresentFn;
  final StudentMonthlyAttendanceLoader? loadStudentMonthFn;
  final Future<AttendanceSettingsModel> Function()? loadDeskQrSettingsFn;
  final Future<AttendanceSettingsModel> Function(
    AttendanceSettingsModel settings, {
    bool regenerateSecret,
  })? saveDeskQrSettingsFn;

  @override
  State<AttendanceScreen> createState() => _AttendanceScreenState();
}

enum _QuickFilter {
  all('All'),
  present('Present'),
  absent('Absent'),
  inside('Inside'),
  unmarked('Unmarked');

  const _QuickFilter(this.label);
  final String label;
}

class _AttendanceRowItem {
  const _AttendanceRowItem({
    required this.lookupKey,
    required this.student,
    required this.record,
    this.isHistoricalRemoved = false,
  });

  final String lookupKey;
  final StudentModel student;
  final AttendanceRecordModel? record;
  final bool isHistoricalRemoved;
}

class _AttendanceScreenState extends State<AttendanceScreen> {
  final TextEditingController _searchController = TextEditingController();
  final Set<String> _busyKeys = <String>{};

  DailyAttendanceSnapshot? _snapshot;
  late DateTime _selectedIstDate;
  late DateTime _todayIst;
  String _selectedShiftKey = 'all';
  String _selectedRoomFilter = 'all';
  _QuickFilter _quickFilter = _QuickFilter.all;
  String _searchText = '';
  bool _isInitialLoading = true;
  bool _isRefreshing = false;
  bool _isBulkSaving = false;
  String? _loadError;

  @override
  void initState() {
    super.initState();
    if (widget.initialSnapshot != null) {
      _snapshot = widget.initialSnapshot;
      _selectedIstDate = widget.initialSnapshot!.istDate;
      _todayIst = widget.initialSnapshot!.todayIst;
      _isInitialLoading = false;
    } else {
      final nowIst = AttendanceDateUtils.istDateFromUtc(DateTime.now().toUtc());
      _selectedIstDate = nowIst;
      _todayIst = nowIst;
      _loadRegister(isInitial: true);
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  bool _effectiveReadOnly(BuildContext context) {
    if (widget.isReadOnlyOverride != null) return widget.isReadOnlyOverride!;
    return context
            .dependOnInheritedWidgetOfExactType<SubscriptionAccessScope>()
            ?.access
            .isReadOnly ??
        false;
  }

  Future<void> _loadRegister({
    DateTime? targetDate,
    bool isInitial = false,
  }) async {
    final desiredDate = targetDate ?? _selectedIstDate;
    if (mounted) {
      setState(() {
        if (_snapshot == null && isInitial) {
          _isInitialLoading = true;
        } else {
          _isRefreshing = true;
        }
        _loadError = null;
      });
    }

    try {
      final snap = await (widget.loadRegisterFn != null
          ? widget.loadRegisterFn!(targetIstDate: desiredDate)
          : AttendanceService.instance.loadDailyRegister(
              targetIstDate: desiredDate,
            ));
      if (!mounted) return;
      setState(() {
        _snapshot = snap;
        _selectedIstDate = snap.istDate;
        _todayIst = snap.todayIst;
        _isInitialLoading = false;
        _isRefreshing = false;
        _loadError = null;
        if (_selectedShiftKey != 'all' &&
            !snap.shifts.any((s) => s.shiftKey == _selectedShiftKey)) {
          _selectedShiftKey = 'all';
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isInitialLoading = false;
        _isRefreshing = false;
        _loadError = friendlyErrorMessage(
          e,
          fallback: 'Unable to load attendance register.',
        );
      });
    }
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedIstDate.isAfter(_todayIst)
          ? _todayIst
          : _selectedIstDate,
      firstDate: DateTime(2023, 1, 1),
      lastDate: _todayIst,
    );
    if (picked == null || !mounted) return;
    final clean = AttendanceDateUtils.dateOnly(picked);
    if (AttendanceDateUtils.isSameDate(clean, _selectedIstDate)) return;
    setState(() => _selectedIstDate = clean);
    await _loadRegister(targetDate: clean);
  }

  Future<void> _stepDate(int daysDelta) async {
    final next = _selectedIstDate.add(Duration(days: daysDelta));
    if (AttendanceDateUtils.isFutureDate(next, _todayIst)) {
      _showSnack('Future date attendance cannot be marked.');
      return;
    }
    setState(() => _selectedIstDate = next);
    await _loadRegister(targetDate: next);
  }

  List<_AttendanceRowItem> _buildAllRows(DailyAttendanceSnapshot snap) {
    final items = <_AttendanceRowItem>[];
    for (final student in snap.students) {
      final sKey = AttendanceDateUtils.normalizeShiftKey(student.shiftId);
      final lookup = '${student.id}::$sKey';
      items.add(
        _AttendanceRowItem(
          lookupKey: lookup,
          student: student,
          record: snap.recordsByStudentAndShift[lookup],
        ),
      );
    }

    for (final orphan in snap.historicalOrphanRecords) {
      final synthetic = StudentModel.empty().copyWith(
        id: orphan.studentId,
        studentCode: orphan.studentCode,
        studentName: orphan.studentName.isEmpty
            ? 'Past Student'
            : orphan.studentName,
        shiftId: orphan.shiftId,
        shiftName: orphan.shiftName,
        roomId: orphan.roomId,
        roomName: orphan.roomName,
        seatId: orphan.seatId,
        seatDocId: orphan.seatDocId,
        studentType: orphan.studentType,
      );
      items.add(
        _AttendanceRowItem(
          lookupKey: '${orphan.studentId}::${orphan.shiftKey}',
          student: synthetic,
          record: orphan,
          isHistoricalRemoved: true,
        ),
      );
    }
    return items;
  }

  List<_AttendanceRowItem> _applyBaseFilters(List<_AttendanceRowItem> rows) {
    final query = _searchText.trim().toLowerCase();
    return rows.where((item) {
      final st = item.student;
      final shiftKey = AttendanceDateUtils.normalizeShiftKey(st.shiftId);
      if (_selectedShiftKey != 'all' && shiftKey != _selectedShiftKey) {
        return false;
      }
      if (_selectedRoomFilter == 'demo_only' && !st.isDemo) {
        return false;
      }
      if (_selectedRoomFilter != 'all' &&
          _selectedRoomFilter != 'demo_only' &&
          st.roomName.trim() != _selectedRoomFilter) {
        return false;
      }
      if (query.isNotEmpty) {
        final haystack = [
          st.studentName,
          st.studentCode,
          st.seatId,
          st.roomName,
          st.phoneNumber,
          st.shiftName,
        ].join(' ').toLowerCase();
        if (!haystack.contains(query)) return false;
      }
      return true;
    }).toList(growable: false);
  }

  List<_AttendanceRowItem> _applyQuickFilter(List<_AttendanceRowItem> rows) {
    switch (_quickFilter) {
      case _QuickFilter.all:
        return rows;
      case _QuickFilter.present:
        return rows
            .where((r) => r.record?.status.isPresentLike == true)
            .toList(growable: false);
      case _QuickFilter.absent:
        return rows
            .where((r) => r.record?.status == AttendanceStatus.absent)
            .toList(growable: false);
      case _QuickFilter.inside:
        return rows
            .where((r) => r.record?.isInside == true)
            .toList(growable: false);
      case _QuickFilter.unmarked:
        return rows.where((r) => r.record == null).toList(growable: false);
    }
  }

  void _showSnack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _handleStatusTap(
    _AttendanceRowItem item,
    AttendanceStatus tappedStatus,
  ) async {
    if (_effectiveReadOnly(context)) {
      _showSnack('Subscription expired — Renew plan to edit attendance.');
      return;
    }
    final snap = _snapshot;
    if (snap == null || _busyKeys.contains(item.lookupKey)) return;

    final existing = item.record;
    // Tapping an already selected status unmarks (clears) the record.
    final isClearing = existing != null && existing.status == tappedStatus;

    if (item.isHistoricalRemoved && !isClearing) {
      _showSnack('Deleted student historical record can only be viewed or cleared.');
      return;
    }

    setState(() => _busyKeys.add(item.lookupKey));
    try {
      if (isClearing) {
        if (widget.clearRecordFn != null) {
          await widget.clearRecordFn!(
            record: existing,
            targetIstDate: _selectedIstDate,
          );
        } else {
          await AttendanceService.instance.clearStudentAttendance(
            record: existing,
            targetIstDate: _selectedIstDate,
          );
        }
        if (!mounted) return;
        _updateSnapshotRecord(
          lookupKey: item.lookupKey,
          previous: existing,
          next: null,
          removeHistoricalRow: item.isHistoricalRemoved,
        );
      } else {
        final saved = await (widget.markStatusFn != null
            ? widget.markStatusFn!(
                student: item.student,
                targetIstDate: _selectedIstDate,
                status: tappedStatus,
              )
            : AttendanceService.instance.markStudentStatus(
                student: item.student,
                targetIstDate: _selectedIstDate,
                status: tappedStatus,
              ));
        if (!mounted) return;
        _updateSnapshotRecord(
          lookupKey: item.lookupKey,
          previous: existing,
          next: saved,
        );
      }
    } catch (e) {
      _showSnack(
        friendlyErrorMessage(e, fallback: 'Unable to update attendance.'),
      );
    } finally {
      if (mounted) {
        setState(() => _busyKeys.remove(item.lookupKey));
      }
    }
  }

  Future<void> _handleCheckInOutTap(_AttendanceRowItem item) async {
    if (_effectiveReadOnly(context)) {
      _showSnack('Subscription expired — Renew plan to edit attendance.');
      return;
    }
    if (item.isHistoricalRemoved) return;
    if (_busyKeys.contains(item.lookupKey)) return;

    setState(() => _busyKeys.add(item.lookupKey));
    try {
      final saved = await (widget.toggleCheckInOutFn != null
          ? widget.toggleCheckInOutFn!(
              student: item.student,
              targetIstDate: _selectedIstDate,
            )
          : AttendanceService.instance.toggleCheckInOut(
              student: item.student,
              targetIstDate: _selectedIstDate,
            ));
      if (!mounted) return;
      _updateSnapshotRecord(
        lookupKey: item.lookupKey,
        previous: item.record,
        next: saved,
      );
    } catch (e) {
      _showSnack(
        friendlyErrorMessage(e, fallback: 'Could not update Check-In/Out.'),
      );
    } finally {
      if (mounted) {
        setState(() => _busyKeys.remove(item.lookupKey));
      }
    }
  }

  void _updateSnapshotRecord({
    required String lookupKey,
    required AttendanceRecordModel? previous,
    required AttendanceRecordModel? next,
    bool removeHistoricalRow = false,
  }) {
    final snap = _snapshot;
    if (snap == null) return;
    final nextMap =
        Map<String, AttendanceRecordModel>.from(snap.recordsByStudentAndShift);
    final nextOrphans =
        List<AttendanceRecordModel>.from(snap.historicalOrphanRecords);

    if (next == null) {
      nextMap.remove(lookupKey);
      if (removeHistoricalRow && previous != null) {
        nextOrphans.removeWhere((r) => r.id == previous.id);
      }
    } else {
      nextMap[lookupKey] = next;
    }

    final nextSummary = snap.summary.applyTransition(
      previous: previous,
      next: next,
    );

    setState(() {
      _snapshot = DailyAttendanceSnapshot(
        dateKey: snap.dateKey,
        istDate: snap.istDate,
        todayIst: snap.todayIst,
        isTimeVerified: snap.isTimeVerified,
        students: snap.students,
        shifts: snap.shifts,
        rooms: snap.rooms,
        recordsByStudentAndShift: nextMap,
        historicalOrphanRecords: nextOrphans,
        summary: nextSummary,
      );
    });
  }

  Future<void> _markRemainingPresent(
    List<_AttendanceRowItem> baseFilteredRows,
  ) async {
    if (_effectiveReadOnly(context)) {
      _showSnack('Subscription expired — Renew plan to edit attendance.');
      return;
    }
    final unmarkedStudents = baseFilteredRows
        .where((r) => !r.isHistoricalRemoved && r.record == null)
        .map((r) => r.student)
        .toList(growable: false);

    if (unmarkedStudents.isEmpty) {
      _showSnack('All visible students are already marked.');
      return;
    }

    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Mark Remaining Present?'),
        content: Text(
          'Mark ${unmarkedStudents.length} unmarked student(s) as Present for ${AttendanceDateUtils.formatShortDate(_selectedIstDate)}?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xff16a34a),
              foregroundColor: Colors.white,
            ),
            child: Text('Mark ${unmarkedStudents.length} Present'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;

    setState(() => _isBulkSaving = true);
    try {
      final count = await (widget.markRemainingPresentFn != null
          ? widget.markRemainingPresentFn!(
              students: unmarkedStudents,
              targetIstDate: _selectedIstDate,
            )
          : AttendanceService.instance.markRemainingPresent(
              students: unmarkedStudents,
              targetIstDate: _selectedIstDate,
            ));
      if (!mounted) return;
      await _loadRegister(targetDate: _selectedIstDate);
      _showSnack('$count student(s) marked Present.');
    } catch (e) {
      _showSnack(
        friendlyErrorMessage(e, fallback: 'Bulk attendance failed.'),
      );
    } finally {
      if (mounted) {
        setState(() => _isBulkSaving = false);
      }
    }
  }

  Future<void> _sendAbsentWhatsApp(StudentModel student) async {
    final digits = student.phoneNumber.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isEmpty) {
      _showSnack('Student phone number is missing.');
      return;
    }
    final normalizedPhone =
        digits.length == 10 ? '91$digits' : digits;
    String libraryName = 'Library';
    try {
      if (AttendanceService.instance.currentOwnerUidOrNull != null) {
        libraryName = await LibraryBrandingService().loadCurrentLibraryName();
      }
    } catch (_) {}

    final message = LibraryMessageFormatter.attendanceAbsentReminder(
      libraryName: libraryName,
      studentName: student.studentName,
      dateLabel: AttendanceDateUtils.formatShortDate(_selectedIstDate),
      shiftName: student.shiftName,
    );
    final uri = Uri.parse(
      'https://wa.me/$normalizedPhone?text=${Uri.encodeComponent(message)}',
    );
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } else {
      _showSnack('WhatsApp is not available on this device.');
    }
  }

  Future<void> _openStudentCalendarSheet(_AttendanceRowItem item) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xfff8fafc),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetCtx) {
        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.78,
          minChildSize: 0.5,
          maxChildSize: 0.94,
          builder: (_, scrollController) {
            return ListView(
              controller: scrollController,
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.student.studentName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w900,
                              color: Color(0xff0f172a),
                            ),
                          ),
                          Text(
                            [
                              if (item.student.studentCode.isNotEmpty)
                                item.student.studentCode,
                              if (item.student.seatId.isNotEmpty)
                                'Seat ${item.student.seatId}',
                              if (item.student.shiftName.isNotEmpty)
                                item.student.shiftName,
                            ].join(' • '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: Color(0xff64748b),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (!item.isHistoricalRemoved)
                      TextButton.icon(
                        onPressed: () {
                          Navigator.pop(sheetCtx);
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => StudentViewScreen(
                                student: item.student,
                              ),
                            ),
                          );
                        },
                        icon: const Icon(Icons.open_in_new_rounded, size: 16),
                        label: const Text('Profile'),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                StudentAttendanceCalendarCard(
                  student: item.student,
                  initialTodayIst: _todayIst,
                  isReadOnlyOverride: widget.isReadOnlyOverride,
                  loadMonthRecordsFn: widget.loadStudentMonthFn,
                  onMarkStatusFn: widget.markStatusFn != null
                      ? (date, status) async {
                          final saved = await widget.markStatusFn!(
                            student: item.student,
                            targetIstDate: date,
                            status: status,
                          );
                          if (AttendanceDateUtils.isSameDate(
                            date,
                            _selectedIstDate,
                          )) {
                            _updateSnapshotRecord(
                              lookupKey: item.lookupKey,
                              previous: item.record,
                              next: saved,
                            );
                          }
                          return saved;
                        }
                      : null,
                  onClearRecordFn: widget.clearRecordFn != null
                      ? (record, date) async {
                          await widget.clearRecordFn!(
                            record: record,
                            targetIstDate: date,
                          );
                          if (AttendanceDateUtils.isSameDate(
                            date,
                            _selectedIstDate,
                          )) {
                            _updateSnapshotRecord(
                              lookupKey: item.lookupKey,
                              previous: record,
                              next: null,
                            );
                          }
                        }
                      : null,
                ),
              ],
            );
          },
        );
      },
    );
    if (mounted && widget.loadRegisterFn == null && _snapshot != null) {
      // Silently sync register if edits happened in calendar card via default service
      _loadRegister(targetDate: _selectedIstDate);
    }
  }

  void _openDeskQrScreen() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => LibraryDeskQrScreen(
          loadSettingsFn: widget.loadDeskQrSettingsFn,
          saveSettingsFn: widget.saveDeskQrSettingsFn,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isReadOnly = _effectiveReadOnly(context);
    final snap = _snapshot;
    final allRows = snap == null ? <_AttendanceRowItem>[] : _buildAllRows(snap);
    final baseFiltered = _applyBaseFilters(allRows);
    final visibleRows = _applyQuickFilter(baseFiltered);

    final presentCount = baseFiltered
        .where((r) => r.record?.status.isPresentLike == true)
        .length;
    final absentCount = baseFiltered
        .where((r) => r.record?.status == AttendanceStatus.absent)
        .length;
    final insideCount =
        baseFiltered.where((r) => r.record?.isInside == true).length;
    final unmarkedCount = baseFiltered
        .where((r) => !r.isHistoricalRemoved && r.record == null)
        .length;

    return Scaffold(
      backgroundColor: const Color(0xfff4f7fb),
      appBar: AppBar(
        title: const Text(
          'Attendance',
          style: TextStyle(fontWeight: FontWeight.w900),
        ),
        foregroundColor: Colors.white,
        elevation: 0,
        flexibleSpace: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              colors: [
                Color(0xff4c1d95),
                Color(0xff7c3aed),
                Color(0xff2563eb),
              ],
            ),
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'Library Desk QR',
            onPressed: _openDeskQrScreen,
            icon: const Icon(Icons.qr_code_2_rounded),
          ),
          IconButton(
            tooltip: 'Refresh',
            onPressed: _isRefreshing ? null : () => _loadRegister(),
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          final horizontalPadding = (width * 0.038).clamp(12.0, 24.0);
          final isNarrow = width < 350;

          if (_isInitialLoading && snap == null) {
            return const Center(child: CircularProgressIndicator());
          }

          if (_loadError != null && snap == null) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.error_outline_rounded,
                      size: 46,
                      color: Color(0xffef4444),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      _loadError!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        color: Color(0xff334155),
                      ),
                    ),
                    const SizedBox(height: 14),
                    ElevatedButton.icon(
                      onPressed: () => _loadRegister(isInitial: true),
                      icon: const Icon(Icons.refresh_rounded),
                      label: const Text('Retry'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xff7c3aed),
                        foregroundColor: Colors.white,
                      ),
                    ),
                  ],
                ),
              ),
            );
          }

          return RefreshIndicator(
            onRefresh: () => _loadRegister(),
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: EdgeInsets.fromLTRB(
                horizontalPadding,
                12,
                horizontalPadding,
                28,
              ),
              children: [
                if (_isRefreshing || _isBulkSaving)
                  const Padding(
                    padding: EdgeInsets.only(bottom: 8),
                    child: LinearProgressIndicator(minHeight: 3),
                  ),

                if (isReadOnly)
                  _bannerCard(
                    bg: const Color(0xfffffbeb),
                    border: const Color(0xfffde68a),
                    fg: const Color(0xff92400e),
                    icon: Icons.lock_outline_rounded,
                    text:
                        'Subscription expired — View only mode. Renew plan to mark or edit attendance.',
                  ),

                if (snap != null && !snap.isTimeVerified)
                  _bannerCard(
                    bg: const Color(0xffeff6ff),
                    border: const Color(0xffbfdbfe),
                    fg: const Color(0xff1e40af),
                    icon: Icons.schedule_rounded,
                    text:
                        'Internet connection required to verify server clock before saving attendance.',
                  ),

                // Date Navigator
                _buildDateBar(),
                const SizedBox(height: 10),

                // Responsive Summary Cards
                _buildSummaryGrid(
                  isNarrow: isNarrow,
                  total: baseFiltered.length,
                  present: presentCount,
                  absent: absentCount,
                  inside: insideCount,
                ),
                const SizedBox(height: 10),

                // Shift Chips
                if (snap != null) _buildShiftChips(snap.shifts),
                const SizedBox(height: 10),

                // Search + Room Filter
                _buildSearchAndRoomRow(snap),
                const SizedBox(height: 10),

                // Bulk Action Strip
                _buildBulkStrip(
                  baseFiltered: baseFiltered,
                  unmarkedCount: unmarkedCount,
                  isReadOnly: isReadOnly,
                ),
                const SizedBox(height: 10),

                if (_loadError != null)
                  _bannerCard(
                    bg: const Color(0xfffef2f2),
                    border: const Color(0xfffecaca),
                    fg: const Color(0xffb91c1c),
                    icon: Icons.warning_amber_rounded,
                    text: _loadError!,
                  ),

                if (visibleRows.isEmpty)
                  _buildEmptyState(allEmpty: allRows.isEmpty)
                else
                  ...visibleRows.map(
                    (item) => Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: _buildStudentCard(
                        item: item,
                        isReadOnly: isReadOnly,
                        isNarrow: isNarrow,
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _bannerCard({
    required Color bg,
    required Color border,
    required Color fg,
    required IconData icon,
    required String text,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: border),
      ),
      child: Row(
        children: [
          Icon(icon, color: fg, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                color: fg,
                fontWeight: FontWeight.w700,
                fontSize: 12,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDateBar() {
    final canStepForward =
        !AttendanceDateUtils.isSameDate(_selectedIstDate, _todayIst) &&
            !AttendanceDateUtils.isFutureDate(_selectedIstDate, _todayIst);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xffe2e8f0)),
      ),
      child: Row(
        children: [
          IconButton(
            tooltip: 'Previous Day',
            onPressed: () => _stepDate(-1),
            icon: const Icon(Icons.chevron_left_rounded),
          ),
          Expanded(
            child: InkWell(
              onTap: _pickDate,
              borderRadius: BorderRadius.circular(12),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(
                      Icons.calendar_today_rounded,
                      size: 16,
                      color: Color(0xff7c3aed),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        AttendanceDateUtils.formatDisplayDate(
                          _selectedIstDate,
                          todayIst: _todayIst,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.w900,
                          fontSize: 13.5,
                          color: Color(0xff0f172a),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: 'Next Day',
            onPressed: canStepForward ? () => _stepDate(1) : null,
            icon: Icon(
              Icons.chevron_right_rounded,
              color: canStepForward
                  ? const Color(0xff334155)
                  : const Color(0xffcbd5e1),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSummaryGrid({
    required bool isNarrow,
    required int total,
    required int present,
    required int absent,
    required int inside,
  }) {
    final cards = [
      _summaryTile(
        label: 'Total',
        value: '$total',
        bg: Colors.white,
        fg: const Color(0xff0f172a),
        selected: _quickFilter == _QuickFilter.all,
        onTap: () => setState(() => _quickFilter = _QuickFilter.all),
      ),
      _summaryTile(
        label: 'Present',
        value: '$present',
        bg: const Color(0xffecfdf5),
        fg: const Color(0xff15803d),
        selected: _quickFilter == _QuickFilter.present,
        onTap: () => setState(
          () => _quickFilter = _quickFilter == _QuickFilter.present
              ? _QuickFilter.all
              : _QuickFilter.present,
        ),
      ),
      _summaryTile(
        label: 'Absent',
        value: '$absent',
        bg: const Color(0xfffef2f2),
        fg: const Color(0xffb91c1c),
        selected: _quickFilter == _QuickFilter.absent,
        onTap: () => setState(
          () => _quickFilter = _quickFilter == _QuickFilter.absent
              ? _QuickFilter.all
              : _QuickFilter.absent,
        ),
      ),
      _summaryTile(
        label: 'Inside',
        value: '$inside',
        bg: const Color(0xfff5f3ff),
        fg: const Color(0xff6d28d9),
        selected: _quickFilter == _QuickFilter.inside,
        onTap: () => setState(
          () => _quickFilter = _quickFilter == _QuickFilter.inside
              ? _QuickFilter.all
              : _QuickFilter.inside,
        ),
      ),
    ];

    if (isNarrow) {
      return Column(
        children: [
          Row(
            children: [
              Expanded(child: cards[0]),
              const SizedBox(width: 8),
              Expanded(child: cards[1]),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(child: cards[2]),
              const SizedBox(width: 8),
              Expanded(child: cards[3]),
            ],
          ),
        ],
      );
    }

    return Row(
      children: [
        for (var i = 0; i < cards.length; i++) ...[
          if (i > 0) const SizedBox(width: 8),
          Expanded(child: cards[i]),
        ],
      ],
    );
  }

  Widget _summaryTile({
    required String label,
    required String value,
    required Color bg,
    required Color fg,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected
                ? const Color(0xff7c3aed)
                : const Color(0xffe2e8f0),
            width: selected ? 1.8 : 1,
          ),
        ),
        child: Column(
          children: [
            Text(
              value,
              style: TextStyle(
                color: fg,
                fontWeight: FontWeight.w900,
                fontSize: 17,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: fg.withValues(alpha: 0.85),
                fontWeight: FontWeight.w700,
                fontSize: 11.5,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildShiftChips(List<AttendanceShiftOption> shifts) {
    return SizedBox(
      height: 38,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          _shiftChip(key: 'all', label: 'All Shifts'),
          for (final shift in shifts) ...[
            const SizedBox(width: 8),
            _shiftChip(key: shift.shiftKey, label: shift.name),
          ],
        ],
      ),
    );
  }

  Widget _shiftChip({required String key, required String label}) {
    final selected = _selectedShiftKey == key;
    return ChoiceChip(
      label: Text(
        label,
        style: TextStyle(
          color: selected ? Colors.white : const Color(0xff334155),
          fontWeight: FontWeight.w800,
          fontSize: 12.5,
        ),
      ),
      selected: selected,
      selectedColor: const Color(0xff7c3aed),
      backgroundColor: Colors.white,
      side: BorderSide(
        color: selected ? const Color(0xff7c3aed) : const Color(0xffe2e8f0),
      ),
      onSelected: (_) => setState(() => _selectedShiftKey = key),
    );
  }

  Widget _buildSearchAndRoomRow(DailyAttendanceSnapshot? snap) {
    final rooms = snap?.rooms ?? const <String>[];
    final validRooms = <String>{'all', 'demo_only', ...rooms};
    final effectiveRoom =
        validRooms.contains(_selectedRoomFilter) ? _selectedRoomFilter : 'all';

    return Row(
      children: [
        Expanded(
          flex: 3,
          child: TextField(
            controller: _searchController,
            onChanged: (v) => setState(() => _searchText = v),
            decoration: InputDecoration(
              hintText: 'Search student, ID, seat...',
              hintStyle: const TextStyle(fontSize: 13),
              prefixIcon: const Icon(Icons.search_rounded, size: 20),
              suffixIcon: _searchText.isNotEmpty
                  ? IconButton(
                      onPressed: () {
                        _searchController.clear();
                        setState(() => _searchText = '');
                      },
                      icon: const Icon(Icons.close_rounded, size: 18),
                    )
                  : null,
              filled: true,
              fillColor: Colors.white,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 10,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(color: Color(0xffe2e8f0)),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(color: Color(0xffe2e8f0)),
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          flex: 2,
          child: DropdownButtonFormField<String>(
            key: ValueKey<String>(effectiveRoom),
            initialValue: effectiveRoom,
            isExpanded: true,
            decoration: InputDecoration(
              filled: true,
              fillColor: Colors.white,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 10,
                vertical: 10,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(color: Color(0xffe2e8f0)),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(color: Color(0xffe2e8f0)),
              ),
            ),
            items: [
              const DropdownMenuItem(value: 'all', child: Text('All Rooms')),
              const DropdownMenuItem(
                value: 'demo_only',
                child: Text('Demo Only'),
              ),
              for (final room in rooms)
                DropdownMenuItem(
                  value: room,
                  child: Text(room, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (val) {
              if (val != null) setState(() => _selectedRoomFilter = val);
            },
          ),
        ),
      ],
    );
  }

  Widget _buildBulkStrip({
    required List<_AttendanceRowItem> baseFiltered,
    required int unmarkedCount,
    required bool isReadOnly,
  }) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '$unmarkedCount unmarked',
              style: const TextStyle(
                color: Color(0xff475569),
                fontWeight: FontWeight.w800,
                fontSize: 12.5,
              ),
            ),
            if (_quickFilter != _QuickFilter.all) ...[
              const SizedBox(width: 6),
              ActionChip(
                label: Text(
                  'Filter: ${_quickFilter.label} ×',
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                onPressed: () =>
                    setState(() => _quickFilter = _QuickFilter.all),
              ),
            ] else if (unmarkedCount > 0) ...[
              const SizedBox(width: 6),
              InkWell(
                onTap: () =>
                    setState(() => _quickFilter = _QuickFilter.unmarked),
                child: const Text(
                  'Show unmarked',
                  style: TextStyle(
                    color: Color(0xff7c3aed),
                    fontWeight: FontWeight.w800,
                    fontSize: 12,
                  ),
                ),
              ),
            ],
          ],
        ),
        ElevatedButton.icon(
          onPressed: (isReadOnly || _isBulkSaving || unmarkedCount == 0)
              ? null
              : () => _markRemainingPresent(baseFiltered),
          icon: const Icon(Icons.done_all_rounded, size: 17),
          label: const Text(
            'Mark Remaining Present',
            style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5),
          ),
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xff7c3aed),
            foregroundColor: Colors.white,
            disabledBackgroundColor: const Color(0xffe2e8f0),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          ),
        ),
      ],
    );
  }

  Widget _buildEmptyState({required bool allEmpty}) {
    return Container(
      padding: const EdgeInsets.all(28),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xffe2e8f0)),
      ),
      child: Column(
        children: [
          const Icon(
            Icons.event_note_rounded,
            size: 46,
            color: Color(0xff94a3b8),
          ),
          const SizedBox(height: 10),
          Text(
            allEmpty
                ? 'No active students found in library.'
                : 'No students match the selected shift, room, or search filter.',
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Color(0xff475569),
              fontWeight: FontWeight.w700,
              fontSize: 13.5,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStudentCard({
    required _AttendanceRowItem item,
    required bool isReadOnly,
    required bool isNarrow,
  }) {
    final st = item.student;
    final rec = item.record;
    final busy = _busyKeys.contains(item.lookupKey);

    Color borderColor = const Color(0xffe2e8f0);
    Color cardBg = Colors.white;
    if (rec?.status == AttendanceStatus.present) {
      borderColor = const Color(0xffbbf7d0);
    } else if (rec?.status == AttendanceStatus.absent) {
      borderColor = const Color(0xfffecaca);
      cardBg = const Color(0xfffffafa);
    } else if (rec?.status == AttendanceStatus.late) {
      borderColor = const Color(0xfffde68a);
    } else if (rec?.status == AttendanceStatus.leave) {
      borderColor = const Color(0xffbfdbfe);
    }

    final checkInStr = AttendanceDateUtils.formatTime12hFromUtc(rec?.checkInAt);
    final checkOutStr =
        AttendanceDateUtils.formatTime12hFromUtc(rec?.checkOutAt);
    final durStr = rec != null
        ? AttendanceDateUtils.formatDurationMinutes(
            rec.effectiveDurationMinutes(),
          )
        : '';

    String? timeLine;
    if (rec != null && rec.isInside) {
      timeLine = checkInStr.isNotEmpty
          ? 'Inside • In $checkInStr'
          : 'Inside Library';
    } else if (rec != null && rec.isCheckedOut) {
      final parts = <String>[
        if (checkInStr.isNotEmpty) 'In $checkInStr',
        if (checkOutStr.isNotEmpty) 'Out $checkOutStr',
        if (durStr.isNotEmpty) durStr,
      ];
      timeLine = parts.isNotEmpty ? parts.join(' • ') : 'Checked Out';
    }

    final subtitleParts = <String>[
      if (st.studentCode.isNotEmpty) st.studentCode,
      if (st.isDemo)
        'Demo'
      else if (st.seatId.isNotEmpty)
        'Seat ${st.seatId}',
      if (st.shiftName.isNotEmpty) st.shiftName,
    ];

    final actionButtons = Wrap(
      spacing: 5,
      runSpacing: 5,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (!item.isHistoricalRemoved &&
            rec?.status == AttendanceStatus.absent &&
            st.phoneNumber.trim().isNotEmpty)
          InkWell(
            onTap: () => _sendAbsentWhatsApp(st),
            borderRadius: BorderRadius.circular(10),
            child: Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: const Color(0xff16a34a),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(
                Icons.chat_rounded,
                size: 17,
                color: Colors.white,
              ),
            ),
          ),
        _statusPill(
          code: 'P',
          selected: rec?.status == AttendanceStatus.present,
          activeColor: const Color(0xff16a34a),
          enabled: !isReadOnly && !busy,
          onTap: () => _handleStatusTap(item, AttendanceStatus.present),
        ),
        _statusPill(
          code: 'A',
          selected: rec?.status == AttendanceStatus.absent,
          activeColor: const Color(0xffef4444),
          enabled: !isReadOnly && !busy,
          onTap: () => _handleStatusTap(item, AttendanceStatus.absent),
        ),
        _statusPill(
          code: 'L',
          selected: rec?.status == AttendanceStatus.late,
          activeColor: const Color(0xfff59e0b),
          enabled: !isReadOnly && !busy,
          onTap: () => _handleStatusTap(item, AttendanceStatus.late),
        ),
        if (!item.isHistoricalRemoved &&
            rec != null &&
            rec.status.isPresentLike &&
            AttendanceDateUtils.isSameDate(_selectedIstDate, _todayIst))
          InkWell(
            onTap: (isReadOnly || busy)
                ? null
                : () => _handleCheckInOutTap(item),
            borderRadius: BorderRadius.circular(10),
            child: Container(
              height: 34,
              padding: const EdgeInsets.symmetric(horizontal: 9),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: rec.isInside
                    ? const Color(0xff7c3aed)
                    : const Color(0xfff1f5f9),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                rec.isInside ? 'Out' : 'In',
                style: TextStyle(
                  color: rec.isInside
                      ? Colors.white
                      : const Color(0xff475569),
                  fontWeight: FontWeight.w900,
                  fontSize: 12,
                ),
              ),
            ),
          ),
      ],
    );

    final infoColumn = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Flexible(
              child: Text(
                st.studentName.isEmpty ? 'Unknown Student' : st.studentName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Color(0xff0f172a),
                  fontWeight: FontWeight.w900,
                  fontSize: 14,
                ),
              ),
            ),
            if (st.isDemo) ...[
              const SizedBox(width: 6),
              _badgePill('Demo', const Color(0xfffef3c7), const Color(0xff92400e)),
            ],
            if (item.isHistoricalRemoved) ...[
              const SizedBox(width: 6),
              _badgePill('Past', const Color(0xffe2e8f0), const Color(0xff475569)),
            ],
            if (rec?.status == AttendanceStatus.leave) ...[
              const SizedBox(width: 6),
              _badgePill('Leave', const Color(0xffdbeafe), const Color(0xff1d4ed8)),
            ],
          ],
        ),
        const SizedBox(height: 2),
        Text(
          subtitleParts.isEmpty ? '-' : subtitleParts.join(' • '),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            color: Color(0xff64748b),
            fontWeight: FontWeight.w600,
            fontSize: 11.5,
          ),
        ),
        if (timeLine != null) ...[
          const SizedBox(height: 3),
          Text(
            timeLine,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: rec!.isInside
                  ? const Color(0xff15803d)
                  : const Color(0xff475569),
              fontWeight: FontWeight.w700,
              fontSize: 11.5,
            ),
          ),
        ],
      ],
    );

    return Container(
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: borderColor),
        boxShadow: const [
          BoxShadow(
            color: Color(0x08000000),
            blurRadius: 8,
            offset: Offset(0, 3),
          ),
        ],
      ),
      child: isNarrow
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                InkWell(
                  onTap: () => _openStudentCalendarSheet(item),
                  child: Row(
                    children: [
                      _avatar(st),
                      const SizedBox(width: 10),
                      Expanded(child: infoColumn),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Align(alignment: Alignment.centerRight, child: actionButtons),
              ],
            )
          : Row(
              children: [
                Expanded(
                  child: InkWell(
                    onTap: () => _openStudentCalendarSheet(item),
                    borderRadius: BorderRadius.circular(12),
                    child: Row(
                      children: [
                        _avatar(st),
                        const SizedBox(width: 10),
                        Expanded(child: infoColumn),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                actionButtons,
              ],
            ),
    );
  }

  Widget _badgePill(String text, Color bg, Color fg) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: fg,
          fontWeight: FontWeight.w800,
          fontSize: 10,
        ),
      ),
    );
  }

  Widget _avatar(StudentModel student) {
    final name = student.studentName.trim();
    final initials = name.isEmpty
        ? '?'
        : name
            .split(RegExp(r'\s+'))
            .where((part) => part.isNotEmpty)
            .take(2)
            .map((part) => part[0].toUpperCase())
            .join();
    final photo = student.photoUrl.trim();
    if (photo.isNotEmpty) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: CachedNetworkImage(
          imageUrl: photo,
          width: 40,
          height: 40,
          fit: BoxFit.cover,
          errorWidget: (_, __, ___) => _initialsBox(initials),
          placeholder: (_, __) => _initialsBox(initials),
        ),
      );
    }
    return _initialsBox(initials);
  }

  Widget _initialsBox(String initials) {
    return Container(
      width: 40,
      height: 40,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: const Color(0xfff3e8ff),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        initials,
        style: const TextStyle(
          color: Color(0xff6d28d9),
          fontWeight: FontWeight.w900,
          fontSize: 13.5,
        ),
      ),
    );
  }

  Widget _statusPill({
    required String code,
    required bool selected,
    required Color activeColor,
    required bool enabled,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: enabled ? onTap : null,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        width: 34,
        height: 34,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? activeColor : const Color(0xfff1f5f9),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text(
          code,
          style: TextStyle(
            color: selected ? Colors.white : const Color(0xff475569),
            fontWeight: FontWeight.w900,
            fontSize: 13,
          ),
        ),
      ),
    );
  }
}
