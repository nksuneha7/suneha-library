import 'package:flutter/material.dart';

import '../models/attendance_models.dart';
import '../models/student_model.dart';
import '../screens/subscription_access_gate.dart';
import '../services/attendance_service.dart';
import '../services/friendly_error_message.dart';

typedef StudentMonthlyAttendanceLoader = Future<List<AttendanceRecordModel>>
    Function(String studentId, String monthKey);

typedef StudentDayStatusMarker = Future<AttendanceRecordModel> Function(
  DateTime targetDate,
  AttendanceStatus status,
);

typedef StudentDayRecordClearer = Future<void> Function(
  AttendanceRecordModel record,
  DateTime targetDate,
);

typedef StudentDayCheckInOutToggler = Future<AttendanceRecordModel> Function(
  DateTime targetDate,
);

class StudentAttendanceCalendarCard extends StatefulWidget {
  const StudentAttendanceCalendarCard({
    super.key,
    required this.student,
    this.initialTodayIst,
    this.autoLoad = true,
    this.isReadOnlyOverride,
    this.loadMonthRecordsFn,
    this.onMarkStatusFn,
    this.onClearRecordFn,
    this.onToggleCheckInOutFn,
  });

  final StudentModel student;
  final DateTime? initialTodayIst;
  final bool autoLoad;
  final bool? isReadOnlyOverride;
  final StudentMonthlyAttendanceLoader? loadMonthRecordsFn;
  final StudentDayStatusMarker? onMarkStatusFn;
  final StudentDayRecordClearer? onClearRecordFn;
  final StudentDayCheckInOutToggler? onToggleCheckInOutFn;

  @override
  State<StudentAttendanceCalendarCard> createState() =>
      _StudentAttendanceCalendarCardState();
}

class _StudentAttendanceCalendarCardState
    extends State<StudentAttendanceCalendarCard> {
  final Map<String, List<AttendanceRecordModel>> _monthCache =
      <String, List<AttendanceRecordModel>>{};

  late DateTime _todayIst;
  late DateTime _displayMonth;
  late int _selectedDay;
  bool _isCalendarView = true;
  bool _isLoading = false;
  bool _isSavingDay = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _initDates();
    if (widget.autoLoad && widget.student.id.trim().isNotEmpty) {
      _loadMonth(forceRefresh: false);
    }
  }

  @override
  void didUpdateWidget(covariant StudentAttendanceCalendarCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.student.id != widget.student.id) {
      _monthCache.clear();
      _error = null;
      _initDates();
      if (widget.autoLoad && widget.student.id.trim().isNotEmpty) {
        _loadMonth(forceRefresh: false);
      }
    }
  }

  void _initDates() {
    final nowUtc = widget.initialTodayIst ?? DateTime.now().toUtc();
    _todayIst = widget.initialTodayIst != null
        ? AttendanceDateUtils.dateOnly(widget.initialTodayIst!)
        : AttendanceDateUtils.istDateFromUtc(nowUtc);
    _displayMonth = DateTime(_todayIst.year, _todayIst.month, 1);
    _selectedDay = _todayIst.day;
  }

  bool _effectiveReadOnly(BuildContext context) {
    if (widget.isReadOnlyOverride != null) return widget.isReadOnlyOverride!;
    final scope = context
        .dependOnInheritedWidgetOfExactType<SubscriptionAccessScope>();
    return scope?.access.isReadOnly ?? false;
  }

  String get _currentMonthKey =>
      AttendanceDateUtils.formatMonthKey(_displayMonth);

  List<AttendanceRecordModel> get _currentMonthRecords =>
      _monthCache[_currentMonthKey] ?? const <AttendanceRecordModel>[];

  Future<void> _loadMonth({bool forceRefresh = true}) async {
    final studentId = widget.student.id.trim();
    if (studentId.isEmpty) return;
    final key = _currentMonthKey;
    if (!forceRefresh && _monthCache.containsKey(key)) return;

    if (widget.loadMonthRecordsFn == null &&
        AttendanceService.instance.currentOwnerUidOrNull == null) {
      return;
    }

    if (mounted) {
      setState(() {
        _isLoading = true;
        _error = null;
      });
    }

    try {
      final records = await (widget.loadMonthRecordsFn != null
          ? widget.loadMonthRecordsFn!(studentId, key)
          : AttendanceService.instance.loadStudentMonthlyAttendance(
              studentId: studentId,
              monthKey: key,
            ));
      if (!mounted) return;
      setState(() {
        _monthCache[key] = records;
        _isLoading = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _error = friendlyErrorMessage(
          e,
          fallback: 'Unable to load monthly attendance.',
        );
      });
    }
  }

  void _changeMonth(int delta) {
    final nextMonth = DateTime(_displayMonth.year, _displayMonth.month + delta, 1);
    final currentMonthStart = DateTime(_todayIst.year, _todayIst.month, 1);
    if (nextMonth.isAfter(currentMonthStart)) return;

    final isCurrentMonth = nextMonth.year == _todayIst.year &&
        nextMonth.month == _todayIst.month;
    final daysInNextMonth =
        DateTime(nextMonth.year, nextMonth.month + 1, 0).day;

    setState(() {
      _displayMonth = nextMonth;
      _selectedDay = isCurrentMonth
          ? _todayIst.day
          : _selectedDay.clamp(1, daysInNextMonth);
    });
    if (widget.autoLoad || widget.loadMonthRecordsFn != null) {
      _loadMonth(forceRefresh: false);
    }
  }

  Map<int, AttendanceRecordModel> _recordsByDayMap() {
    final map = <int, AttendanceRecordModel>{};
    for (final rec in _currentMonthRecords) {
      final parsed = AttendanceDateUtils.parseDateKey(rec.dateKey);
      if (parsed == null) continue;
      if (parsed.year == _displayMonth.year &&
          parsed.month == _displayMonth.month) {
        map[parsed.day] = rec;
      }
    }
    return map;
  }

  Future<void> _openEditDaySheet({
    required DateTime dayDate,
    required AttendanceRecordModel? existing,
  }) async {
    if (_effectiveReadOnly(context)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Subscription expired — Renew plan to edit attendance.'),
        ),
      );
      return;
    }
    if (AttendanceDateUtils.isFutureDate(dayDate, _todayIst)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Future date attendance cannot be edited.'),
        ),
      );
      return;
    }

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetCtx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            AttendanceDateUtils.formatDisplayDate(
                              dayDate,
                              todayIst: _todayIst,
                            ),
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w900,
                              color: Color(0xff0f172a),
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            widget.student.studentName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: Color(0xff64748b),
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(sheetCtx),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _statusSheetButton(
                      sheetCtx: sheetCtx,
                      label: 'Present',
                      color: const Color(0xff16a34a),
                      selected: existing?.status == AttendanceStatus.present,
                      onTap: () => _applyStatus(
                        sheetCtx: sheetCtx,
                        dayDate: dayDate,
                        status: AttendanceStatus.present,
                      ),
                    ),
                    _statusSheetButton(
                      sheetCtx: sheetCtx,
                      label: 'Absent',
                      color: const Color(0xffef4444),
                      selected: existing?.status == AttendanceStatus.absent,
                      onTap: () => _applyStatus(
                        sheetCtx: sheetCtx,
                        dayDate: dayDate,
                        status: AttendanceStatus.absent,
                      ),
                    ),
                    _statusSheetButton(
                      sheetCtx: sheetCtx,
                      label: 'Late',
                      color: const Color(0xfff59e0b),
                      selected: existing?.status == AttendanceStatus.late,
                      onTap: () => _applyStatus(
                        sheetCtx: sheetCtx,
                        dayDate: dayDate,
                        status: AttendanceStatus.late,
                      ),
                    ),
                    _statusSheetButton(
                      sheetCtx: sheetCtx,
                      label: 'Leave',
                      color: const Color(0xff2563eb),
                      selected: existing?.status == AttendanceStatus.leave,
                      onTap: () => _applyStatus(
                        sheetCtx: sheetCtx,
                        dayDate: dayDate,
                        status: AttendanceStatus.leave,
                      ),
                    ),
                  ],
                ),
                if (AttendanceDateUtils.isSameDate(dayDate, _todayIst) &&
                    existing != null &&
                    existing.status.isPresentLike) ...[
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: () => _applyCheckInOut(
                        sheetCtx: sheetCtx,
                        dayDate: dayDate,
                      ),
                      icon: Icon(
                        existing.isInside
                            ? Icons.logout_rounded
                            : Icons.login_rounded,
                        size: 18,
                      ),
                      label: Text(
                        existing.isInside
                            ? 'Mark Check-Out Now'
                            : 'Mark Check-In Now',
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xff7c3aed),
                        side: const BorderSide(color: Color(0xffc4b5fd)),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                    ),
                  ),
                ],
                if (existing != null) ...[
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: TextButton.icon(
                      onPressed: () => _clearDay(
                        sheetCtx: sheetCtx,
                        existing: existing,
                        dayDate: dayDate,
                      ),
                      icon: const Icon(Icons.delete_outline_rounded, size: 18),
                      label: const Text(
                        'Clear Attendance for This Day',
                        style: TextStyle(fontWeight: FontWeight.w800),
                      ),
                      style: TextButton.styleFrom(
                        foregroundColor: const Color(0xffdc2626),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _statusSheetButton({
    required BuildContext sheetCtx,
    required String label,
    required Color color,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return ChoiceChip(
      label: Text(
        label,
        style: TextStyle(
          color: selected ? Colors.white : color,
          fontWeight: FontWeight.w800,
        ),
      ),
      selected: selected,
      selectedColor: color,
      backgroundColor: color.withValues(alpha: 0.10),
      side: BorderSide(color: color.withValues(alpha: 0.30)),
      onSelected: (_) => onTap(),
    );
  }

  Future<void> _applyStatus({
    required BuildContext sheetCtx,
    required DateTime dayDate,
    required AttendanceStatus status,
  }) async {
    Navigator.pop(sheetCtx);
    setState(() => _isSavingDay = true);
    try {
      final updated = await (widget.onMarkStatusFn != null
          ? widget.onMarkStatusFn!(dayDate, status)
          : AttendanceService.instance.markStudentStatus(
              student: widget.student,
              targetIstDate: dayDate,
              status: status,
            ));
      if (!mounted) return;
      _upsertLocalRecord(updated);
      setState(() => _isSavingDay = false);
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSavingDay = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            friendlyErrorMessage(e, fallback: 'Unable to update attendance.'),
          ),
        ),
      );
    }
  }

  Future<void> _applyCheckInOut({
    required BuildContext sheetCtx,
    required DateTime dayDate,
  }) async {
    Navigator.pop(sheetCtx);
    setState(() => _isSavingDay = true);
    try {
      final updated = await (widget.onToggleCheckInOutFn != null
          ? widget.onToggleCheckInOutFn!(dayDate)
          : AttendanceService.instance.toggleCheckInOut(
              student: widget.student,
              targetIstDate: dayDate,
            ));
      if (!mounted) return;
      _upsertLocalRecord(updated);
      setState(() => _isSavingDay = false);
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSavingDay = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            friendlyErrorMessage(e, fallback: 'Unable to update check-in/out.'),
          ),
        ),
      );
    }
  }

  Future<void> _clearDay({
    required BuildContext sheetCtx,
    required AttendanceRecordModel existing,
    required DateTime dayDate,
  }) async {
    Navigator.pop(sheetCtx);
    setState(() => _isSavingDay = true);
    try {
      if (widget.onClearRecordFn != null) {
        await widget.onClearRecordFn!(existing, dayDate);
      } else {
        await AttendanceService.instance.clearStudentAttendance(
          record: existing,
          targetIstDate: dayDate,
        );
      }
      if (!mounted) return;
      final list = List<AttendanceRecordModel>.from(_currentMonthRecords)
        ..removeWhere((r) => r.id == existing.id);
      setState(() {
        _monthCache[_currentMonthKey] = list;
        _isSavingDay = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSavingDay = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            friendlyErrorMessage(e, fallback: 'Unable to clear entry.'),
          ),
        ),
      );
    }
  }

  void _upsertLocalRecord(AttendanceRecordModel updated) {
    final key = updated.monthKey.isNotEmpty ? updated.monthKey : _currentMonthKey;
    final list = List<AttendanceRecordModel>.from(
      _monthCache[key] ?? const <AttendanceRecordModel>[],
    );
    final idx = list.indexWhere((r) => r.id == updated.id);
    if (idx >= 0) {
      list[idx] = updated;
    } else {
      list.insert(0, updated);
    }
    list.sort((a, b) => b.dateKey.compareTo(a.dateKey));
    _monthCache[key] = list;
  }

  Color _statusColor(AttendanceStatus status) {
    switch (status) {
      case AttendanceStatus.present:
        return const Color(0xff16a34a);
      case AttendanceStatus.absent:
        return const Color(0xffef4444);
      case AttendanceStatus.late:
        return const Color(0xfff59e0b);
      case AttendanceStatus.leave:
        return const Color(0xff2563eb);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isReadOnly = _effectiveReadOnly(context);
    final byDay = _recordsByDayMap();
    final daysInMonth =
        DateTime(_displayMonth.year, _displayMonth.month + 1, 0).day;
    final currentMonthStart = DateTime(_todayIst.year, _todayIst.month, 1);
    final canGoNext = _displayMonth.isBefore(currentMonthStart);

    var presentCount = 0;
    var absentCount = 0;
    var lateLeaveCount = 0;
    var totalMinutes = 0;
    for (final rec in byDay.values) {
      if (rec.status == AttendanceStatus.present) {
        presentCount++;
      } else if (rec.status == AttendanceStatus.absent) {
        absentCount++;
      } else {
        lateLeaveCount++;
      }
      totalMinutes += rec.effectiveDurationMinutes();
    }

    final totalMarked = presentCount + absentCount + lateLeaveCount;
    final pct = totalMarked > 0
        ? (((presentCount + lateLeaveCount) / totalMarked) * 100).round()
        : 0;
    final durationLabel = AttendanceDateUtils.formatDurationMinutes(totalMinutes);

    final safeSelectedDay = _selectedDay.clamp(1, daysInMonth);
    final selectedDate = DateTime(
      _displayMonth.year,
      _displayMonth.month,
      safeSelectedDay,
    );
    final selectedRecord = byDay[safeSelectedDay];
    final isFutureSelected =
        AttendanceDateUtils.isFutureDate(selectedDate, _todayIst);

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
          // Header with month controls & Calendar/List toggle
          Row(
            children: [
              const CircleAvatar(
                radius: 17,
                backgroundColor: Color(0xfff3e8ff),
                child: Icon(
                  Icons.calendar_month_rounded,
                  color: Color(0xff7c3aed),
                  size: 19,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Attendance Calendar',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Color(0xff0f172a),
                        fontWeight: FontWeight.w900,
                        fontSize: 15,
                      ),
                    ),
                    Text(
                      totalMarked == 0
                          ? 'No entries yet'
                          : '$totalMarked day${totalMarked == 1 ? '' : 's'} recorded',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Color(0xff7c3aed),
                        fontWeight: FontWeight.w800,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                decoration: BoxDecoration(
                  color: const Color(0xfff3e8ff),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  '$pct%',
                  style: const TextStyle(
                    color: Color(0xff6d28d9),
                    fontWeight: FontWeight.w900,
                    fontSize: 12,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Container(
                decoration: BoxDecoration(
                  color: const Color(0xfff1f5f9),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _viewModeIconButton(
                      icon: Icons.calendar_view_month_rounded,
                      active: _isCalendarView,
                      tooltip: 'Calendar View',
                      onTap: () => setState(() => _isCalendarView = true),
                    ),
                    _viewModeIconButton(
                      icon: Icons.view_list_rounded,
                      active: !_isCalendarView,
                      tooltip: 'List View',
                      onTap: () => setState(() => _isCalendarView = false),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),

          // Month navigation bar
          Row(
            children: [
              _navArrowButton(
                icon: Icons.chevron_left_rounded,
                enabled: true,
                onTap: () => _changeMonth(-1),
              ),
              Expanded(
                child: Center(
                  child: Text(
                    durationLabel.isNotEmpty
                        ? '${AttendanceDateUtils.formatMonthTitle(_displayMonth.year, _displayMonth.month)} • $durationLabel'
                        : AttendanceDateUtils.formatMonthTitle(
                            _displayMonth.year,
                            _displayMonth.month,
                          ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Color(0xff334155),
                      fontWeight: FontWeight.w800,
                      fontSize: 12.5,
                    ),
                  ),
                ),
              ),
              _navArrowButton(
                icon: Icons.chevron_right_rounded,
                enabled: canGoNext,
                onTap: canGoNext ? () => _changeMonth(1) : null,
              ),
            ],
          ),
          const SizedBox(height: 8),

          // Progress bar
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(
              value: totalMarked == 0 ? 0 : (pct / 100).clamp(0.0, 1.0),
              minHeight: 7,
              backgroundColor: const Color(0xfff1f5f9),
              valueColor: const AlwaysStoppedAnimation<Color>(
                Color(0xff16a34a),
              ),
            ),
          ),
          const SizedBox(height: 10),

          // 3 Stat boxes
          Row(
            children: [
              Expanded(
                child: _statBox(
                  value: '$presentCount',
                  label: 'Present',
                  bg: const Color(0xffecfdf5),
                  fg: const Color(0xff15803d),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _statBox(
                  value: '$absentCount',
                  label: 'Absent',
                  bg: const Color(0xfffef2f2),
                  fg: const Color(0xffb91c1c),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _statBox(
                  value: '$lateLeaveCount',
                  label: 'Late/Leave',
                  bg: const Color(0xfffffbeb),
                  fg: const Color(0xffb45309),
                ),
              ),
            ],
          ),

          if (_isLoading || _isSavingDay) ...[
            const SizedBox(height: 10),
            const LinearProgressIndicator(minHeight: 2.5),
          ],

          if (_error != null) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: const Color(0xfffef2f2),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xfffecaca)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      _error!,
                      style: const TextStyle(
                        color: Color(0xffb91c1c),
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () => _loadMonth(forceRefresh: true),
                    child: const Text('Retry'),
                  ),
                ],
              ),
            ),
          ],

          const SizedBox(height: 12),
          if (_isCalendarView) ...[
            _buildCalendarGrid(
              daysInMonth: daysInMonth,
              byDay: byDay,
              selectedDay: safeSelectedDay,
            ),
            const SizedBox(height: 10),
            _buildLegend(),
            const SizedBox(height: 10),
            _buildSelectedDayBox(
              selectedDate: selectedDate,
              record: selectedRecord,
              isFuture: isFutureSelected,
              isReadOnly: isReadOnly,
            ),
          ] else
            _buildListView(
              byDay: byDay,
              isReadOnly: isReadOnly,
            ),
        ],
      ),
    );
  }

  Widget _viewModeIconButton({
    required IconData icon,
    required bool active,
    required String tooltip,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(
          color: active ? Colors.white : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          boxShadow: active
              ? const [
                  BoxShadow(
                    color: Color(0x12000000),
                    blurRadius: 4,
                    offset: Offset(0, 1),
                  ),
                ]
              : null,
        ),
        child: Tooltip(
          message: tooltip,
          child: Icon(
            icon,
            size: 17,
            color: active ? const Color(0xff7c3aed) : const Color(0xff64748b),
          ),
        ),
      ),
    );
  }

  Widget _navArrowButton({
    required IconData icon,
    required bool enabled,
    required VoidCallback? onTap,
  }) {
    return InkWell(
      onTap: enabled ? onTap : null,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        width: 30,
        height: 30,
        decoration: BoxDecoration(
          color: enabled ? const Color(0xfff1f5f9) : const Color(0xfff8fafc),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Icon(
          icon,
          size: 20,
          color: enabled ? const Color(0xff334155) : const Color(0xffcbd5e1),
        ),
      ),
    );
  }

  Widget _statBox({
    required String value,
    required String label,
    required Color bg,
    required Color fg,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        children: [
          Text(
            value,
            style: TextStyle(
              color: fg,
              fontWeight: FontWeight.w900,
              fontSize: 16,
            ),
          ),
          const SizedBox(height: 1),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: fg,
              fontWeight: FontWeight.w700,
              fontSize: 11,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCalendarGrid({
    required int daysInMonth,
    required Map<int, AttendanceRecordModel> byDay,
    required int selectedDay,
  }) {
    const weekdayLabels = ['S', 'M', 'T', 'W', 'T', 'F', 'S'];
    final firstDay = DateTime(_displayMonth.year, _displayMonth.month, 1);
    // DateTime.weekday: Mon=1..Sun=7 -> convert so Sun=0..Sat=6
    final leadingBlanks = firstDay.weekday % 7;
    final totalCells = leadingBlanks + daysInMonth;

    return Column(
      children: [
        Row(
          children: weekdayLabels
              .map(
                (label) => Expanded(
                  child: Center(
                    child: Text(
                      label,
                      style: const TextStyle(
                        color: Color(0xff94a3b8),
                        fontWeight: FontWeight.w800,
                        fontSize: 11,
                      ),
                    ),
                  ),
                ),
              )
              .toList(growable: false),
        ),
        const SizedBox(height: 6),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: totalCells,
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 7,
            crossAxisSpacing: 5,
            mainAxisSpacing: 5,
            childAspectRatio: 1.05,
          ),
          itemBuilder: (context, index) {
            if (index < leadingBlanks) {
              return const SizedBox.shrink();
            }
            final day = index - leadingBlanks + 1;
            final cellDate = DateTime(
              _displayMonth.year,
              _displayMonth.month,
              day,
            );
            final rec = byDay[day];
            final isToday = AttendanceDateUtils.isSameDate(cellDate, _todayIst);
            final isSelected = day == selectedDay;
            final isFuture =
                AttendanceDateUtils.isFutureDate(cellDate, _todayIst);

            Color fill = const Color(0xfff1f5f9);
            Color textColor = isFuture
                ? const Color(0xffcbd5e1)
                : const Color(0xff475569);
            if (rec != null) {
              fill = _statusColor(rec.status);
              textColor = Colors.white;
            }

            return InkWell(
              onTap: () => setState(() => _selectedDay = day),
              borderRadius: BorderRadius.circular(10),
              child: Container(
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: fill,
                  borderRadius: BorderRadius.circular(10),
                  border: isSelected
                      ? Border.all(color: const Color(0xff4c1d95), width: 2.2)
                      : isToday
                          ? Border.all(
                              color: const Color(0xff7c3aed),
                              width: 1.5,
                            )
                          : null,
                ),
                child: Text(
                  '$day',
                  style: TextStyle(
                    color: textColor,
                    fontWeight:
                        rec != null || isToday ? FontWeight.w900 : FontWeight.w700,
                    fontSize: 12,
                  ),
                ),
              ),
            );
          },
        ),
      ],
    );
  }

  Widget _buildLegend() {
    Widget dot(Color c, String label) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 9,
            height: 9,
            decoration: BoxDecoration(color: c, shape: BoxShape.circle),
          ),
          const SizedBox(width: 4),
          Text(
            label,
            style: const TextStyle(
              color: Color(0xff64748b),
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      );
    }

    return Wrap(
      spacing: 12,
      runSpacing: 6,
      children: [
        dot(const Color(0xff16a34a), 'Present'),
        dot(const Color(0xffef4444), 'Absent'),
        dot(const Color(0xfff59e0b), 'Late'),
        dot(const Color(0xff2563eb), 'Leave'),
        dot(const Color(0xffe2e8f0), 'No Entry'),
      ],
    );
  }

  Widget _buildSelectedDayBox({
    required DateTime selectedDate,
    required AttendanceRecordModel? record,
    required bool isFuture,
    required bool isReadOnly,
  }) {
    final dateText = AttendanceDateUtils.formatDisplayDate(
      selectedDate,
      todayIst: _todayIst,
    );
    String subtitle;
    if (record == null) {
      subtitle = isFuture
          ? 'Upcoming date'
          : 'No attendance marked for this day';
    } else {
      final parts = <String>[
        record.shiftName.isEmpty ? 'Library' : record.shiftName,
      ];
      final checkIn = AttendanceDateUtils.formatTime12hFromUtc(record.checkInAt);
      final checkOut =
          AttendanceDateUtils.formatTime12hFromUtc(record.checkOutAt);
      if (checkIn.isNotEmpty) parts.add('In $checkIn');
      if (checkOut.isNotEmpty) parts.add('Out $checkOut');
      final dur = AttendanceDateUtils.formatDurationMinutes(
        record.effectiveDurationMinutes(),
      );
      if (dur.isNotEmpty) parts.add(dur);
      subtitle = parts.join(' • ');
    }

    final statusColor =
        record != null ? _statusColor(record.status) : const Color(0xff64748b);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xfff8fafc),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xffe2e8f0)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  dateText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xff0f172a),
                    fontWeight: FontWeight.w900,
                    fontSize: 12.5,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xff64748b),
                    fontWeight: FontWeight.w600,
                    fontSize: 11.5,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
            decoration: BoxDecoration(
              color: statusColor.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              record?.status.label ?? (isFuture ? 'Future' : 'Unmarked'),
              style: TextStyle(
                color: statusColor,
                fontWeight: FontWeight.w900,
                fontSize: 11.5,
              ),
            ),
          ),
          if (!isFuture && !isReadOnly) ...[
            const SizedBox(width: 6),
            InkWell(
              onTap: () => _openEditDaySheet(
                dayDate: selectedDate,
                existing: record,
              ),
              borderRadius: BorderRadius.circular(10),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                decoration: BoxDecoration(
                  color: const Color(0xff7c3aed),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  record == null ? 'Mark' : 'Edit',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                    fontSize: 11.5,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildListView({
    required Map<int, AttendanceRecordModel> byDay,
    required bool isReadOnly,
  }) {
    if (byDay.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 16),
        child: Center(
          child: Text(
            'No attendance entries for this month yet.',
            style: TextStyle(
              color: Color(0xff64748b),
              fontWeight: FontWeight.w700,
              fontSize: 12.5,
            ),
          ),
        ),
      );
    }

    final daysDesc = byDay.keys.toList()..sort((a, b) => b.compareTo(a));
    return Column(
      children: daysDesc.map((day) {
        final rec = byDay[day]!;
        final date = DateTime(_displayMonth.year, _displayMonth.month, day);
        final color = _statusColor(rec.status);
        final inTime = AttendanceDateUtils.formatTime12hFromUtc(rec.checkInAt);
        final outTime =
            AttendanceDateUtils.formatTime12hFromUtc(rec.checkOutAt);
        final timeSummary = inTime.isEmpty
            ? '—'
            : (outTime.isEmpty ? 'In $inTime' : '$inTime - $outTime');

        return InkWell(
          onTap: isReadOnly
              ? null
              : () => _openEditDaySheet(dayDate: date, existing: rec),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 4),
            decoration: const BoxDecoration(
              border: Border(
                bottom: BorderSide(color: Color(0xfff1f5f9)),
              ),
            ),
            child: Row(
              children: [
                Expanded(
                  flex: 3,
                  child: Text(
                    AttendanceDateUtils.formatShortDate(date),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Color(0xff0f172a),
                      fontWeight: FontWeight.w800,
                      fontSize: 12.5,
                    ),
                  ),
                ),
                Expanded(
                  flex: 3,
                  child: Text(
                    timeSummary,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Color(0xff64748b),
                      fontWeight: FontWeight.w600,
                      fontSize: 11.5,
                    ),
                  ),
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    rec.status.label,
                    style: TextStyle(
                      color: color,
                      fontWeight: FontWeight.w900,
                      fontSize: 11,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      }).toList(growable: false),
    );
  }
}
