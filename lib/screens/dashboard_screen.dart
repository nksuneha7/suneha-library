import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../models/student_model.dart';
import '../services/auth_service.dart';
import '../services/dashboard_load_coordinator.dart';
import '../services/trusted_due_date_policy.dart';
import '../services/trusted_time_service.dart';
import '../services/firestore_service.dart';
import '../services/owner_data_change_notifier.dart';
import '../services/owner_session_debug_log.dart';
import '../services/owner_session_lifecycle_service.dart';
import '../services/notification_service.dart';
import '../widgets/add_room_dialog.dart';
import '../widgets/library_setup_guide_card.dart';
import '../widgets/subscription_expiry_warning_banner.dart';
import '../widgets/startup_dashboard_skeleton.dart';
import 'app_control_gate.dart';
import 'add_student_screen.dart';
import 'alert_screen.dart';
import 'attendance/attendance_screen.dart';
import 'dashboard_reports_screen.dart';
import 'expenses_history_screen.dart';
import 'fee_history_screen.dart';
import 'sheets_screen.dart';
import 'student_list_screen.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'pending_fee_screen.dart';
import 'profile_screen.dart';
import 'login_screen.dart';
import 'package:my123/screens/shifts/add_shift_screen.dart';
import 'package:my123/screens/shifts/shift_screen.dart';
import 'subscription/subscription_plan_screen.dart';
import 'student_app_setup_screen.dart';
import 'student_requests_screen.dart';
import 'subscription_access_gate.dart';
import 'support/help_support_screen.dart';
import '../widgets/global_search_button.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:package_info_plus/package_info_plus.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key, this.onStartupStateChanged});

  final ValueChanged<bool?>? onStartupStateChanged;

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  final TextEditingController searchController = TextEditingController();
  late final Future<PackageInfo> _packageInfoFuture =
      PackageInfo.fromPlatform();

  bool isLoading = true;
  bool _startupSucceeded = false;
  bool? _reportedStartupState;
  String? _dashboardError;

  String libraryName = 'Suneha Library';
  String ownerName = 'Admin';

  int totalSeats = 0;
  int availableSeats = 0;
  int totalStudents = 0;
  int activeStudents = 0;
  int newStudents = 0;

  double totalPaid = 0;
  double totalPending = 0;
  double totalExpenses = 0;
  double earning = 0;

  int pendingStudentsCount = 0;
  bool? _hasActiveShift;
  bool _hasInitialStudentsSnapshot = false;
  bool _hasInitialStatsSnapshot = false;
  bool _isVerifyingTime = false;

  String financeFilter = 'Month';
  bool financeLoading = false;
  bool _financeInitialLoadStarted = false;
  int? _lastOwnerChangeSequence;

  double financeCollection = 0;
  double financePending = 0;
  double financeExpenses = 0;
  double financeProfit = 0;
  double financeExpected = 0;
  double financeRecoveryRate = 0;

  final List<String> financeFilters = [
    'Today',
    'Week',
    'Month',
    'Year',
    'All Time',
  ];

  String studentListFilter = 'All';

  final List<String> studentListFilters = [
    'All',
    'New Student',
    'Pending Fee',
    'Due Today',
    'Overdue',
    'Old Student',
    'Due in 3 Days',
  ];

  List<StudentModel> allStudents = [];
  List<StudentModel> filteredStudents = [];

  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _statsSub;
  StreamSubscription<List<StudentModel>>? _studentsSub;
  StreamSubscription<bool>? _shiftsSub;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _financeFeesSub;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _financeExpensesSub;

  String? _boundFinanceFilter;
  final DashboardLoadCoordinator<Map<String, dynamic>> _loadCoordinator =
      DashboardLoadCoordinator<Map<String, dynamic>>();
  OwnerSessionToken? _sessionToken;

  @override
  void initState() {
    super.initState();
    _sessionToken = OwnerSessionLifecycleService.instance.captureCurrent();
    OwnerDataChangeNotifier.instance.addListener(_handleOwnerDataChange);
    _initDashboard();
  }

  @override
  void dispose() {
    OwnerDataChangeNotifier.instance.removeListener(_handleOwnerDataChange);
    _loadCoordinator.dispose();
    searchController.dispose();
    _statsSub?.cancel();
    _studentsSub?.cancel();
    _shiftsSub?.cancel();
    _financeFeesSub?.cancel();
    _financeExpensesSub?.cancel();
    final session = _sessionToken;
    ownerSessionDebugLog(
      operation: 'dashboard.listeners',
      state: 'cancelled',
      uid: session?.uid,
      generation: session?.generation ?? -1,
      mounted: mounted,
    );
    super.dispose();
  }

  void _handleOwnerDataChange() {
    final session = _sessionToken;
    if (session == null || !_isCurrentSession(session)) return;
    final change = OwnerDataChangeNotifier.instance.lastChange;
    final ownerUid = FirebaseAuth.instance.currentUser?.uid;
    if (change == null || ownerUid == null || change.ownerUid != ownerUid) {
      return;
    }
    if (_lastOwnerChangeSequence == change.sequence) return;
    _lastOwnerChangeSequence = change.sequence;
    if (change.type == OwnerDataChangeType.feePaymentRecorded ||
        change.type == OwnerDataChangeType.studentChanged ||
        change.type == OwnerDataChangeType.dueCyclesProcessed) {
      _loadFinanceSummary();
    }
  }

  bool _isCurrentSession(OwnerSessionToken session) {
    return mounted && OwnerSessionLifecycleService.instance.isCurrent(session);
  }

  Future<void> _initDashboard() async {
    await _loadDashboard(runDueProcessing: true);
  }

  Future<void> _bindRealtimeListeners(OwnerSessionToken session) async {
    ownerSessionDebugLog(
      operation: 'dashboard.listeners',
      state: 'start',
      uid: session.uid,
      generation: session.generation,
      mounted: mounted,
    );
    final oldStatsSub = _statsSub;
    final oldStudentsSub = _studentsSub;
    final oldShiftsSub = _shiftsSub;
    _statsSub = null;
    _studentsSub = null;
    _shiftsSub = null;
    _hasInitialStudentsSnapshot = false;
    await oldStatsSub?.cancel();
    await oldStudentsSub?.cancel();
    await oldShiftsSub?.cancel();
    if (!_isCurrentSession(session)) {
      ownerSessionDebugLog(
        operation: 'dashboard.listeners',
        state: 'cancelled',
        uid: session.uid,
        generation: session.generation,
        mounted: mounted,
      );
      return;
    }

    _statsSub = FirestoreService.instance.dashboardStatsStream().listen(
      (snap) {
        if (!_isCurrentSession(session)) return;
        final data = snap.data() ?? {};
        if (data.isEmpty) {
          if (!_hasInitialStatsSnapshot) {
            setState(() => _hasInitialStatsSnapshot = true);
          }
          return;
        }

        setState(() {
          _hasInitialStatsSnapshot = true;
          libraryName = data['libraryName']?.toString() ?? libraryName;
          ownerName = data['ownerName']?.toString() ?? ownerName;

          totalSeats = _toInt(data['totalSeats']);
          availableSeats = _toInt(data['availableSeats']);

          totalExpenses = _toDouble(data['expenses']);
          earning = totalPaid - totalExpenses;

          if (financeFilter == 'All Time') {
            _setAllTimeFinanceValues();
          }
        });
        _cancelShiftListenerIfSetupComplete();
      },
      onError: (Object error, StackTrace stackTrace) {
        _handleRealtimeError(session, error, stackTrace);
      },
    );

    _studentsSub = FirestoreService.instance
        .dashboardStudentsPreviewStream(limit: 25)
        .listen(
      (students) {
        if (!_isCurrentSession(session)) return;
        _hasInitialStudentsSnapshot = true;
        allStudents = List<StudentModel>.from(students);
        _calculateStudentStats();
        _applySearch();
        _loadInitialFinanceSummary();
        _cancelShiftListenerIfSetupComplete();

        if (_isCurrentSession(session)) {
          setState(() => isLoading = false);
          ownerSessionDebugLog(
            operation: 'dashboard.loading',
            state: 'end',
            uid: session.uid,
            generation: session.generation,
            mounted: mounted,
          );
        }
      },
      onError: (Object error, StackTrace stackTrace) {
        _handleRealtimeError(session, error, stackTrace);
      },
    );

    _shiftsSub = FirestoreService.instance.hasActiveShiftStream().listen(
      (hasShift) {
        if (!_isCurrentSession(session)) return;
        if (_hasActiveShift != hasShift) {
          setState(() => _hasActiveShift = hasShift);
        }
        _cancelShiftListenerIfSetupComplete();
      },
      onError: (Object error, StackTrace stackTrace) {
        debugPrint('Dashboard shift check error: $error');
        if (_isCurrentSession(session) && _hasActiveShift == null) {
          setState(() => _hasActiveShift = false);
        }
      },
    );
    ownerSessionDebugLog(
      operation: 'dashboard.listeners',
      state: 'end',
      uid: session.uid,
      generation: session.generation,
      mounted: mounted,
    );
  }

  void _handleRealtimeError(
    OwnerSessionToken session,
    Object error,
    StackTrace stackTrace,
  ) {
    if (!_isCurrentSession(session)) return;
    debugPrint('Dashboard realtime error: $error');
    if (isLoading) {
      setState(() {
        isLoading = false;
        _dashboardError = 'Dashboard could not be loaded. Please try again.';
      });
    }
  }

  void _loadInitialFinanceSummary() {
    if (_financeInitialLoadStarted) return;
    _financeInitialLoadStarted = true;

    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      await _loadFinanceSummary();
    });
  }

  Future<void> loadDashboard({bool showLoader = true}) {
    return _loadDashboard(showLoader: showLoader, runDueProcessing: false);
  }

  Future<void> _loadDashboard({
    bool showLoader = true,
    required bool runDueProcessing,
  }) async {
    final session = OwnerSessionLifecycleService.instance.captureCurrent();
    _sessionToken = session;
    final uid = session.uid;
    if (uid == null || uid.isEmpty) {
      if (mounted) {
        setState(() {
          isLoading = false;
          _dashboardError = 'Please sign in again to open the Dashboard.';
        });
      }
      return;
    }

    if (showLoader && mounted) {
      setState(() {
        isLoading = true;
        _dashboardError = null;
      });
      ownerSessionDebugLog(
        operation: 'dashboard.loading',
        state: 'start',
        uid: uid,
        generation: session.generation,
        mounted: mounted,
      );
    }

    ownerSessionDebugLog(
      operation: 'dashboard_load',
      state: 'start',
      uid: uid,
      generation: session.generation,
      mounted: mounted,
    );

    final result = await _loadCoordinator.load(
      session: session,
      isCurrentSession: _isCurrentSession,
      loadData: FirestoreService.instance.getLibraryDashboardData,
      runMaintenance: runDueProcessing
          ? () async {
              ownerSessionDebugLog(
                operation: 'process_due_students',
                state: 'start',
                uid: uid,
                generation: session.generation,
                mounted: mounted,
              );
              try {
                await FirestoreService.instance.processDueStudents(
                  limit: 40,
                  expectedOwnerUid: uid,
                );
                ownerSessionDebugLog(
                  operation: 'process_due_students',
                  state: 'end',
                  uid: uid,
                  generation: session.generation,
                  mounted: mounted,
                );
              } catch (error) {
                ownerSessionDebugLog(
                  operation: 'process_due_students',
                  state: 'error',
                  uid: uid,
                  generation: session.generation,
                  mounted: mounted,
                  error: error,
                );
                rethrow;
              }
            }
          : null,
      onMaintenanceError: (error, stackTrace) {
        debugPrint('Due processing skipped: $error');
      },
    );

    if (!_isCurrentSession(session)) return;
    switch (result.status) {
      case DashboardLoadStatus.loaded:
        final data = result.data!;
        setState(() {
          _hasInitialStatsSnapshot = true;
          libraryName = data['libraryName']?.toString() ?? 'Suneha Library';
          ownerName = data['ownerName']?.toString() ??
              data['libraryOwnerName']?.toString() ??
              'Admin';
          totalSeats = _toInt(data['totalSeats']);
          availableSeats = _toInt(data['availableSeats']);
          if (!_hasInitialStudentsSnapshot) {
            totalStudents = _toInt(data['totalStudents']);
            activeStudents = _toInt(data['activeStudents']);
          }
          totalExpenses = _toDouble(data['expenses']);
          earning = totalPaid - totalExpenses;
          if (financeFilter == 'All Time') {
            _setAllTimeFinanceValues();
          }
          isLoading = false;
          _dashboardError = null;
        });
        ownerSessionDebugLog(
          operation: 'dashboard_load',
          state: 'end',
          uid: uid,
          generation: session.generation,
          mounted: mounted,
        );
        await _bindRealtimeListeners(session);
        return;
      case DashboardLoadStatus.failed:
        debugPrint('Dashboard error: ${result.error}');
        setState(() {
          isLoading = false;
          _dashboardError = 'Dashboard could not be loaded. Please try again.';
        });
        ownerSessionDebugLog(
          operation: 'dashboard_load',
          state: 'error',
          uid: uid,
          generation: session.generation,
          mounted: mounted,
          error: result.error,
          stackTrace: result.stackTrace,
        );
        return;
      case DashboardLoadStatus.stale:
        ownerSessionDebugLog(
          operation: 'dashboard_load',
          state: 'cancelled',
          uid: uid,
          generation: session.generation,
          mounted: mounted,
        );
        return;
    }
  }

  double _toDouble(dynamic value) {
    if (value is double) return value;
    if (value is num) return value.toDouble();
    return double.tryParse(value?.toString() ?? '') ?? 0;
  }

  int _toInt(dynamic value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '') ?? 0;
  }

  DateTime? _parseDate(String dateText) {
    try {
      final value = dateText.trim();
      if (value.isEmpty) return null;

      if (value.contains('/')) {
        final parts = value.split('/');
        if (parts.length != 3) return null;

        final day = int.tryParse(parts[0].trim());
        final month = int.tryParse(parts[1].trim());
        final year = int.tryParse(parts[2].trim());

        if (day == null || month == null || year == null) return null;
        return DateTime(year, month, day);
      }

      final parsed = DateTime.tryParse(value);
      if (parsed == null) return null;

      return DateTime(parsed.year, parsed.month, parsed.day);
    } catch (_) {
      return null;
    }
  }

  bool _isDue(StudentModel student) {
    if (student.isDemo) return false;

    final dueDate = _parseDate(student.dueDate);
    if (dueDate == null) return false;

    final trustedNow = TrustedTimeService.instance.nowUtc;
    if (trustedNow == null) return student.isPending && student.pendingFee > 0;
    return isDueAt(dueDate: dueDate, trustedNowUtc: trustedNow);
  }

  double _effectivePendingFee(StudentModel student) {
    if (student.isDemo) return 0;

    if (student.pendingFee > 0) return student.pendingFee;

    if (_isDue(student)) {
      return student.feeAmount;
    }

    return 0;
  }

  bool _isDueSoon(StudentModel student) {
    if (student.isDemo) return false;

    final dueDate = _parseDate(student.dueDate);
    if (dueDate == null) return false;

    final trustedNow = TrustedTimeService.instance.nowUtc;
    if (trustedNow == null) return false;
    final daysLeft = daysUntilDueAt(
      dueDate: dueDate,
      trustedNowUtc: trustedNow,
    );

    return daysLeft > 0 && daysLeft <= 3;
  }

  bool _isDueToday(StudentModel student) {
    if (student.isDemo) return false;

    final dueDate = _parseDate(student.dueDate);
    if (dueDate == null) return false;

    final trustedNow = TrustedTimeService.instance.nowUtc;
    if (trustedNow == null) return false;
    return daysUntilDueAt(dueDate: dueDate, trustedNowUtc: trustedNow) == 0;
  }

  bool _isOverdue(StudentModel student) {
    if (student.isDemo) return false;

    final dueDate = _parseDate(student.dueDate);
    if (dueDate == null) return false;

    final trustedNow = TrustedTimeService.instance.nowUtc;
    if (trustedNow == null) return false;
    return daysUntilDueAt(dueDate: dueDate, trustedNowUtc: trustedNow) < 0;
  }

  bool _isNewStudent(StudentModel student) {
    final diffDays = DateTime.now().difference(student.sortTime).inDays;
    return diffDays <= 7;
  }

  bool _isOldStudent(StudentModel student) {
    final diffDays = DateTime.now().difference(student.sortTime).inDays;
    return diffDays > 7;
  }

  List<StudentModel> _dashboardStudentList() {
    List<StudentModel> list = List<StudentModel>.from(filteredStudents);

    if (studentListFilter == 'New Student') {
      list = list.where(_isNewStudent).toList();
    } else if (studentListFilter == 'Pending Fee') {
      list = list.where((s) => _effectivePendingFee(s) > 0).toList();
    } else if (studentListFilter == 'Due Today') {
      list = list.where(_isDueToday).toList();
    } else if (studentListFilter == 'Overdue') {
      list = list.where(_isOverdue).toList();
    } else if (studentListFilter == 'Old Student') {
      list = list.where(_isOldStudent).toList();
    } else if (studentListFilter == 'Due in 3 Days') {
      list = list.where(_isDueSoon).toList();
    }

    return list.take(8).toList();
  }

  int _alertCount() {
    int count = 0;

    for (final student in allStudents) {
      if (student.isDemo) continue;

      final pending = _effectivePendingFee(student);

      final dueDate = _parseDate(student.dueDate);
      if (dueDate == null) {
        if (pending > 0) count++;
        continue;
      }

      final trustedNow = TrustedTimeService.instance.nowUtc;
      if (trustedNow == null) continue;
      final daysLeft = daysUntilDueAt(
        dueDate: dueDate,
        trustedNowUtc: trustedNow,
      );

      if (pending > 0 || daysLeft <= 3) {
        count++;
      }
    }

    return count;
  }

  bool _isBookedStudent(StudentModel student) {
    final type = student.studentType.trim().toLowerCase();
    return student.isBooked || type == 'booked' || type == 'seat booked';
  }

  void _calculateStudentStats() {
    totalStudents = allStudents.length;

    activeStudents = allStudents.where(_isBookedStudent).length;

    newStudents = allStudents.where((s) {
      final diffDays = DateTime.now().difference(s.sortTime).inDays;
      return diffDays <= 7;
    }).length;

    totalPaid = 0;
    totalPending = 0;
    pendingStudentsCount = 0;

    for (final s in allStudents) {
      final pending = _effectivePendingFee(s);

      totalPaid += s.totalPaid;
      totalPending += pending;

      if (pending > 0) {
        pendingStudentsCount++;
      }
    }

    earning = totalPaid - totalExpenses;

    if (financeFilter == 'All Time') {
      _setAllTimeFinanceValues();
    } else {
      financePending = totalPending;
      financeExpected = financeCollection + totalPending;

      financeRecoveryRate = financeExpected <= 0
          ? 0
          : (financeCollection / financeExpected) * 100;
    }

    final dueSoon = allStudents.where(_isDueSoon).length;
    final overdue = allStudents.where(_isOverdue).length;
    if (dueSoon > 0) {
      NotificationService.instance.showFeeDueSoon(count: dueSoon);
    }
    if (overdue > 0) {
      NotificationService.instance.showFeesOverdue(count: overdue);
    }
  }

  void _setAllTimeFinanceValues() {
    financeCollection = totalPaid;
    financePending = totalPending;
    financeExpenses = totalExpenses;
    financeProfit = earning;
    financeExpected = totalPaid + totalPending;
    financeRecoveryRate =
        financeExpected <= 0 ? 0 : (financeCollection / financeExpected) * 100;
  }

  DateTime? _financeStartDate([String? selectedFilter]) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final filter = selectedFilter ?? financeFilter;

    if (filter == 'Today') {
      return today;
    }

    if (filter == 'Week') {
      return today.subtract(Duration(days: today.weekday - 1));
    }

    if (filter == 'Month') {
      return DateTime(now.year, now.month, 1);
    }

    if (filter == 'Year') {
      return DateTime(now.year, 1, 1);
    }

    return null;
  }

  Future<void> _loadFinanceSummary() async {
    final selectedFilter = financeFilter;
    final session = _sessionToken;

    if (session == null || !_isCurrentSession(session)) {
      return;
    }

    // Same filter already live hai.
    // Dobara Firebase query/listener attach nahi karenge.
    if (_boundFinanceFilter == selectedFilter) {
      if (selectedFilter == 'All Time' && mounted) {
        setState(() {
          _setAllTimeFinanceValues();
          financeLoading = false;
        });
      }

      return;
    }

    final oldFeesSub = _financeFeesSub;
    final oldExpensesSub = _financeExpensesSub;

    _financeFeesSub = null;
    _financeExpensesSub = null;

    await oldFeesSub?.cancel();
    await oldExpensesSub?.cancel();

    if (!_isCurrentSession(session) || financeFilter != selectedFilter) {
      return;
    }

    _boundFinanceFilter = selectedFilter;

    if (selectedFilter == 'All Time') {
      if (mounted) {
        setState(() {
          _setAllTimeFinanceValues();
          financeLoading = false;
        });
      }

      return;
    }

    final startDate = _financeStartDate(selectedFilter);

    if (startDate == null) {
      return;
    }

    final startTimestamp = Timestamp.fromDate(startDate);

    if (mounted) {
      setState(() {
        financeLoading = true;
      });
    }

    double collection = 0;
    double expenses = 0;

    bool feesReady = false;
    bool expensesReady = false;

    void publishFinance() {
      if (!_isCurrentSession(session) || financeFilter != selectedFilter) {
        return;
      }

      final expected = collection + totalPending;

      setState(() {
        financeCollection = collection;

        financePending = totalPending;

        financeExpenses = expenses;

        financeProfit = collection - expenses;

        financeExpected = expected;

        financeRecoveryRate = expected <= 0 ? 0 : (collection / expected) * 100;

        financeLoading = !(feesReady && expensesReady);
      });
    }

    final feesQuery = FirestoreService.instance.feeTransactionsRef.where(
      'createdAt',
      isGreaterThanOrEqualTo: startTimestamp,
    );

    final expensesQuery = FirestoreService.instance.expensesRef.where(
      'createdAt',
      isGreaterThanOrEqualTo: startTimestamp,
    );

    _financeFeesSub = feesQuery.snapshots().listen(
      (snapshot) {
        if (!_isCurrentSession(session) || financeFilter != selectedFilter) {
          return;
        }

        double nextCollection = 0;

        for (final doc in snapshot.docs) {
          nextCollection += _toDouble(doc.data()['amount']);
        }

        collection = nextCollection;
        feesReady = true;

        publishFinance();
      },
      onError: (Object error, StackTrace stackTrace) {
        debugPrint('Finance fee stream error: $error');

        _boundFinanceFilter = null;

        if (mounted) {
          setState(() {
            financeLoading = false;
          });
        }
      },
    );

    _financeExpensesSub = expensesQuery.snapshots().listen(
      (snapshot) {
        if (!_isCurrentSession(session) || financeFilter != selectedFilter) {
          return;
        }

        double nextExpenses = 0;

        for (final doc in snapshot.docs) {
          nextExpenses += _toDouble(doc.data()['amount']);
        }

        expenses = nextExpenses;
        expensesReady = true;

        publishFinance();
      },
      onError: (Object error, StackTrace stackTrace) {
        debugPrint('Finance expense stream error: $error');

        _boundFinanceFilter = null;

        if (mounted) {
          setState(() {
            financeLoading = false;
          });
        }
      },
    );
  }

  void _applySearch() {
    final q = searchController.text.trim().toLowerCase();

    filteredStudents = allStudents.where((s) {
      return s.studentName.toLowerCase().contains(q) ||
          s.seatId.toLowerCase().contains(q) ||
          s.roomName.toLowerCase().contains(q) ||
          s.phoneNumber.toLowerCase().contains(q) ||
          s.fatherName.toLowerCase().contains(q);
    }).toList();
  }

  void _openPage(Widget page) {
    Navigator.pop(context);
    Navigator.push(context, MaterialPageRoute(builder: (_) => page));
  }

  Widget _drawerItem({
    required IconData icon,
    required String title,
    required Color color,
    required VoidCallback onTap,
  }) {
    return ListTile(
      onTap: onTap,
      leading: CircleAvatar(
        backgroundColor: color.withValues(alpha: .12),
        child: Icon(icon, color: color),
      ),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
    );
  }

  void _showComingSoon(String title) {
    Navigator.pop(context);

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('$title feature coming soon.'),
        behavior: SnackBarBehavior.floating,
        backgroundColor: const Color(0xff7c3aed),
      ),
    );
  }

  Future<void> _logout() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) {
        return AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          title: const Text(
            'Logout',
            style: TextStyle(fontWeight: FontWeight.w900),
          ),
          content: const Text('Are you sure you want to logout?'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(context, true),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xffef4444),
                foregroundColor: Colors.white,
              ),
              child: const Text('Logout'),
            ),
          ],
        );
      },
    );

    if (confirm != true) return;

    final session =
        _sessionToken ?? OwnerSessionLifecycleService.instance.captureCurrent();
    await AuthService.instance.signOut();

    if (!mounted) return;

    ownerSessionDebugLog(
      operation: 'navigation_route_replacement',
      state: 'start',
      uid: session.uid,
      generation: session.generation,
      mounted: mounted,
    );
    Navigator.pushAndRemoveUntil(
      context,
      MaterialPageRoute(builder: (_) => const LoginScreen()),
      (route) => false,
    );
    ownerSessionDebugLog(
      operation: 'navigation_route_replacement',
      state: 'end',
      uid: session.uid,
      generation: session.generation,
      mounted: mounted,
    );
  }

  Widget _buildDrawer() {
    return Drawer(
      width: MediaQuery.of(context).size.width < 360
          ? MediaQuery.of(context).size.width * .86
          : MediaQuery.of(context).size.width * .78,
      child: SafeArea(
        child: Column(
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(22),
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  colors: [Color(0xff312e81), Color(0xff7c3aed)],
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.local_library_rounded,
                    color: Colors.white,
                    size: 46,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    libraryName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 24,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  Text(
                    'Owner: $ownerName',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white70,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(vertical: 8),
                children: [
                  _drawerItem(
                    icon: Icons.dashboard_rounded,
                    title: 'Dashboard',
                    color: const Color(0xff7c3aed),
                    onTap: () => Navigator.pop(context),
                  ),
                  _drawerItem(
                    icon: Icons.access_time_filled_rounded,
                    title: 'Shifts',
                    color: const Color(0xff3b82f6),
                    onTap: () => _openPage(const ShiftScreen()),
                  ),
                  _drawerItem(
                    icon: Icons.chair_alt_rounded,
                    title: 'Add Room',
                    color: const Color(0xff2563eb),
                    onTap: () => _openPage(const SheetsScreen()),
                  ),
                  _drawerItem(
                    icon: Icons.how_to_reg_rounded,
                    title: 'Student Requests',
                    color: const Color(0xff2563eb),
                    onTap: () => _openPage(const StudentRequestsScreen()),
                  ),
                  _drawerItem(
                    icon: Icons.fact_check_rounded,
                    title: 'Attendance',
                    color: const Color(0xff7c3aed),
                    onTap: () => _openPage(const AttendanceScreen()),
                  ),
                  _drawerItem(
                    icon: Icons.person_add_alt_1_rounded,
                    title: 'Add Student',
                    color: const Color(0xff22c55e),
                    onTap: () => _openPage(const AddStudentScreen()),
                  ),
                  _drawerItem(
                    icon: Icons.groups_rounded,
                    title: 'Students',
                    color: Colors.blue,
                    onTap: () => _openPage(const StudentListScreen()),
                  ),
                  _drawerItem(
                    icon: Icons.currency_rupee_rounded,
                    title: 'Pay Fee',
                    color: const Color(0xff16a34a),
                    onTap: () => _openPage(const PendingFeeScreen()),
                  ),
                  _drawerItem(
                    icon: Icons.notifications_active_rounded,
                    title: 'Alerts',
                    color: const Color(0xffef4444),
                    onTap: () => _openPage(const AlertScreen()),
                  ),
                  const Divider(height: 24),
                  _drawerItem(
                    icon: Icons.receipt_long_rounded,
                    title: 'Fee History',
                    color: Colors.deepPurple,
                    onTap: () => _openPage(const FeeHistoryScreen()),
                  ),
                  _drawerItem(
                    icon: Icons.wallet_rounded,
                    title: 'Expenses',
                    color: Colors.orange,
                    onTap: () => _openPage(const ExpensesHistoryScreen()),
                  ),
                  _drawerItem(
                    icon: Icons.bar_chart_rounded,
                    title: 'Reports',
                    color: Colors.green,
                    onTap: () => _openPage(const DashboardReportsScreen()),
                  ),
                  const Divider(height: 24),
                  _drawerItem(
                    icon: Icons.phonelink_setup_rounded,
                    title: 'Set Student App',
                    color: const Color(0xff6d28d9),
                    onTap: () => _openPage(const StudentAppSetupScreen()),
                  ),
                  _drawerItem(
                    icon: Icons.manage_accounts_rounded,
                    title: 'Library Profile',
                    color: const Color(0xff0ea5e9),
                    onTap: () => _openPage(const ProfileScreen()),
                  ),
                  _drawerItem(
                    icon: Icons.workspace_premium_rounded,
                    title: 'Subscription',
                    color: const Color(0xff7c3aed),
                    onTap: () => _openPage(const SubscriptionPlanScreen()),
                  ),
                  _drawerItem(
                    icon: Icons.cloud_sync_rounded,
                    title: 'Backup & Sync',
                    color: const Color(0xff14b8a6),
                    onTap: () => _showComingSoon('Backup & Sync'),
                  ),
                  _drawerItem(
                    icon: Icons.support_agent_rounded,
                    title: 'Help & Support',
                    color: const Color(0xfff59e0b),
                    onTap: () {
                      Navigator.pop(context); // Drawer close

                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const HelpSupportScreen(),
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
              decoration: const BoxDecoration(
                border: Border(top: BorderSide(color: Color(0xffe5e7eb))),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ListTile(
                    dense: true,
                    visualDensity: VisualDensity.compact,
                    onTap: _logout,
                    leading: const CircleAvatar(
                      backgroundColor: Color(0xffffe4e6),
                      child:
                          Icon(Icons.logout_rounded, color: Color(0xffef4444)),
                    ),
                    title: const Text(
                      'Logout',
                      style: TextStyle(
                        color: Color(0xffef4444),
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                  FutureBuilder<PackageInfo>(
                    future: _packageInfoFuture,
                    builder: (context, snapshot) {
                      final info = snapshot.data;
                      final version = info?.version.trim() ?? '';
                      if (version.isEmpty) {
                        return const SizedBox.shrink();
                      }
                      return Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Container(
                          key: const ValueKey('drawer-app-version'),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xfff5f3ff),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: const Color(0xffe9d5ff),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.verified_outlined,
                                size: 13.5,
                                color: Color(0xff6d28d9),
                              ),
                              const SizedBox(width: 5),
                              Flexible(
                                child: Text(
                                  'Version $version',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 0.2,
                                    color: Color(0xff4c1d95),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _topHeader() {
    final width = MediaQuery.of(context).size.width;
    final isSmall = width < 360;

    return Padding(
      padding: EdgeInsets.fromLTRB(isSmall ? 10 : 14, 10, isSmall ? 10 : 14, 6),
      child: Row(
        children: [
          SizedBox(
            width: isSmall ? 42 : 48,
            height: isSmall ? 42 : 48,
            child: IconButton(
              padding: EdgeInsets.zero,
              onPressed: () => _scaffoldKey.currentState?.openDrawer(),
              icon: Icon(Icons.menu_rounded, size: isSmall ? 28 : 32),
              color: const Color(0xff0f1b52),
            ),
          ),
          SizedBox(width: isSmall ? 6 : 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    libraryName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: const Color(0xff0f1b52),
                      fontSize: isSmall ? 22 : 28,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
                const SizedBox(height: 2),
                Text.rich(
                  TextSpan(
                    text: 'Owner: ',
                    style: TextStyle(
                      color: const Color(0xff475569),
                      fontSize: isSmall ? 12 : 14,
                    ),
                    children: [
                      TextSpan(
                        text: ownerName,
                        style: const TextStyle(
                          color: Color(0xff7c3aed),
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          SizedBox(width: isSmall ? 6 : 10),
          Stack(
            clipBehavior: Clip.none,
            children: [
              SizedBox(
                width: isSmall ? 42 : 48,
                height: isSmall ? 42 : 48,
                child: IconButton(
                  padding: EdgeInsets.zero,
                  onPressed: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const AlertScreen()),
                    );
                  },
                  icon: Icon(
                    Icons.notifications_none_rounded,
                    size: isSmall ? 28 : 32,
                  ),
                  color: const Color(0xff0f1b52),
                ),
              ),
              if (_alertCount() > 0)
                Positioned(
                  right: 0,
                  top: 0,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xffef4444),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: Colors.white, width: 1.5),
                    ),
                    child: Text(
                      _alertCount() > 99 ? '99+' : '${_alertCount()}',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 9,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  void _cancelShiftListenerIfSetupComplete() {
    if (totalSeats > 0 && _hasActiveShift == true && totalStudents > 0) {
      final sub = _shiftsSub;
      if (sub != null) {
        _shiftsSub = null;
        unawaited(sub.cancel());
      }
    }
  }

  void _openReadOnlyPlanScreen() {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const SubscriptionPlanScreen()),
    );
  }

  Future<void> _retryTimeVerification() async {
    if (_isVerifyingTime) return;
    setState(() => _isVerifyingTime = true);
    try {
      await TrustedTimeService.instance.refresh();
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text('Subscription time verified.'),
            behavior: SnackBarBehavior.floating,
          ),
        );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text(
              'Could not verify server time. Please check your internet connection.',
            ),
            behavior: SnackBarBehavior.floating,
          ),
        );
    } finally {
      if (mounted) {
        setState(() => _isVerifyingTime = false);
      }
    }
  }

  Future<void> _openSetupAddRoom() async {
    final created = await showAddRoomDialog(context);
    if (!mounted || created == null) return;
    if (totalSeats == 0 && created.totalSeats > 0) {
      setState(() {
        totalSeats = created.totalSeats;
        availableSeats = created.totalSeats;
      });
    }
    _cancelShiftListenerIfSetupComplete();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(created.successMessage),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _openSetupAddShift() async {
    final created = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => const AddShiftScreen()),
    );
    if (!mounted) return;
    if (created == true && _hasActiveShift != true) {
      setState(() => _hasActiveShift = true);
      _cancelShiftListenerIfSetupComplete();
    }
  }

  Future<void> _openSetupAddStudent() async {
    await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => const AddStudentScreen()),
    );
  }

  Widget _trialCard() {
    if (LibrarySetupProgress.shouldShowSetupGuide(
      totalSeats: totalSeats,
      hasActiveShift: _hasActiveShift,
      totalStudents: totalStudents,
      hasInitialStudentsSnapshot: _hasInitialStudentsSnapshot,
      hasInitialStatsSnapshot: _hasInitialStatsSnapshot,
    )) {
      final access = SubscriptionAccessScope.of(context);
      final isReadOnly = access.isReadOnly;
      final isTimeVerificationPending = isReadOnly &&
          (!access.isLoaded ||
              (!access.isTimeVerified &&
                  (access.status == 'trial' || access.status == 'active')));
      return LibrarySetupGuideCard(
        progress: LibrarySetupProgress(
          hasRoomSeats: totalSeats > 0,
          hasActiveShift: _hasActiveShift ?? false,
          hasStudents: totalStudents > 0,
        ),
        onAddRoom: _openSetupAddRoom,
        onAddShift: _openSetupAddShift,
        onAddStudent: _openSetupAddStudent,
        isReadOnly: isReadOnly,
        isTimeVerificationPending: isTimeVerificationPending,
        isVerifyingTime: _isVerifyingTime,
        onReadOnlyTap: _openReadOnlyPlanScreen,
        onVerifyTimeTap: _retryTimeVerification,
      );
    }

    final width = MediaQuery.of(context).size.width;
    final isSmall = width < 360;
    final used = totalSeats - availableSeats;
    final total = totalSeats == 0 ? 1 : totalSeats;
    final progress = (used / total).clamp(0.0, 1.0);

    return Container(
      margin: EdgeInsets.fromLTRB(isSmall ? 12 : 18, 8, isSmall ? 12 : 18, 20),
      padding: EdgeInsets.all(isSmall ? 16 : 22),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        gradient: const LinearGradient(
          colors: [Color(0xff7c3aed), Color(0xff2563eb)],
        ),
      ),
      child: Row(
        children: [
          Container(
            height: isSmall ? 56 : 74,
            width: isSmall ? 56 : 74,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white.withValues(alpha: .15),
              border: Border.all(color: Colors.white30),
            ),
            child: Icon(
              Icons.workspace_premium_rounded,
              color: Colors.white,
              size: isSmall ? 30 : 38,
            ),
          ),
          SizedBox(width: isSmall ? 12 : 18),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Library Active',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: isSmall ? 20 : 24,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Seats Used: $used / $totalSeats',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: isSmall ? 14 : 17,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 12),
                ClipRRect(
                  borderRadius: BorderRadius.circular(20),
                  child: LinearProgressIndicator(
                    value: progress,
                    minHeight: isSmall ? 9 : 12,
                    backgroundColor: Colors.white30,
                    valueColor: const AlwaysStoppedAnimation(Color(0xff22d3ee)),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectionTitle(String title, {String? action}) {
    final width = MediaQuery.of(context).size.width;
    final isSmall = width < 360;

    return Padding(
      padding: EdgeInsets.fromLTRB(isSmall ? 12 : 18, 4, isSmall ? 12 : 18, 14),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: const Color(0xff0f1b52),
                fontSize: isSmall ? 18 : 21,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
          if (action != null) ...[
            const SizedBox(width: 10),
            InkWell(
              onTap: () {
                if (title == 'Quick Summary') {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => const DashboardReportsScreen(),
                    ),
                  );
                }
              },
              child: Text(
                action,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: const Color(0xff7c3aed),
                  fontSize: isSmall ? 14 : 16,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _summaryCard({
    required String title,
    required String value,
    required IconData icon,
    required Color color,
  }) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final small = constraints.maxWidth < 135;

        return Container(
          padding: EdgeInsets.all(small ? 9 : 11),
          decoration: BoxDecoration(
            color: color.withValues(alpha: .06),
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: color.withValues(alpha: .25)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                height: small ? 40 : 46,
                width: small ? 40 : 46,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [color.withValues(alpha: .78), color],
                  ),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(icon, color: Colors.white, size: small ? 19 : 23),
              ),
              const Spacer(),
              SizedBox(
                width: double.infinity,
                height: 22,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    title,
                    maxLines: 1,
                    softWrap: false,
                    style: TextStyle(
                      color: const Color(0xff334155),
                      fontSize: small ? 11 : 13,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 4),
              SizedBox(
                width: double.infinity,
                height: small ? 24 : 28,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    value,
                    maxLines: 1,
                    softWrap: false,
                    style: TextStyle(
                      color: const Color(0xff0f1b52),
                      fontSize: small ? 20 : 24,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _summaryGrid() {
    final width = MediaQuery.of(context).size.width;

    final horizontalPadding = width < 360 ? 10.0 : 14.0;
    final spacing = width < 360 ? 7.0 : 10.0;

    final cardHeight = width < 360
        ? 132.0
        : width < 390
            ? 138.0
            : width < 430
                ? 144.0
                : 150.0;

    final items = [
      {
        'title': 'Active Students',
        'value': '$activeStudents',
        'icon': Icons.person_rounded,
        'color': const Color(0xff14b8a6),
      },
      {
        'title': 'Available Seats',
        'value': '$availableSeats',
        'icon': Icons.event_seat_rounded,
        'color': const Color(0xfff59e0b),
      },
      {
        'title': 'Total Seats',
        'value': '$totalSeats',
        'icon': Icons.chair_alt_rounded,
        'color': const Color(0xff8b5cf6),
      },
      {
        'title': 'Total Students',
        'value': '$totalStudents',
        'icon': Icons.groups_rounded,
        'color': const Color(0xff3b82f6),
      },
      {
        'title': 'Pending Students',
        'value': '$pendingStudentsCount',
        'icon': Icons.notifications_active_rounded,
        'color': const Color(0xff7c3aed),
      },
      {
        'title': 'New Students',
        'value': '$newStudents',
        'icon': Icons.person_add_alt_1_rounded,
        'color': const Color(0xff22c55e),
      },
    ];

    return Padding(
      padding: EdgeInsets.symmetric(horizontal: horizontalPadding),
      child: GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: items.length,
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 3,
          crossAxisSpacing: spacing,
          mainAxisSpacing: spacing,
          mainAxisExtent: cardHeight,
        ),
        itemBuilder: (context, index) {
          final item = items[index];

          return _summaryCard(
            title: item['title'] as String,
            value: item['value'] as String,
            icon: item['icon'] as IconData,
            color: item['color'] as Color,
          );
        },
      ),
    );
  }

  Widget _financeHeader() {
    final width = MediaQuery.of(context).size.width;
    final isSmall = width < 360;

    return Padding(
      padding: EdgeInsets.fromLTRB(isSmall ? 12 : 18, 4, isSmall ? 12 : 18, 14),
      child: Row(
        children: [
          Expanded(
            child: Text(
              'Finance Summary',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: const Color(0xff0f1b52),
                fontSize: isSmall ? 18 : 21,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Flexible(
            flex: 0,
            child: Container(
              height: width < 360 ? 38 : 42,
              constraints: BoxConstraints(maxWidth: width * 0.32),
              padding: const EdgeInsets.symmetric(horizontal: 10),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: const Color(0xffe5e7eb)),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x0c000000),
                    blurRadius: 10,
                    offset: Offset(0, 4),
                  ),
                ],
              ),
              child: DropdownButtonHideUnderline(
                child: DropdownButton<String>(
                  isExpanded: true,
                  value: financeFilter,
                  borderRadius: BorderRadius.circular(18),
                  icon: const Icon(
                    Icons.keyboard_arrow_down_rounded,
                    color: Color(0xff7c3aed),
                  ),
                  style: TextStyle(
                    color: const Color(0xff334155),
                    fontWeight: FontWeight.w800,
                    fontSize: isSmall ? 12 : 13,
                  ),
                  items: financeFilters.map((item) {
                    return DropdownMenuItem<String>(
                      value: item,
                      child: Text(item, overflow: TextOverflow.ellipsis),
                    );
                  }).toList(),
                  onChanged: (value) async {
                    if (value == null) return;

                    setState(() => financeFilter = value);
                    await _loadFinanceSummary();
                  },
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _financeGrid() {
    if (financeLoading) {
      return const Padding(
        padding: EdgeInsets.all(22),
        child: Center(child: CircularProgressIndicator()),
      );
    }

    final width = MediaQuery.of(context).size.width;

    final horizontalPadding = width < 360 ? 10.0 : 14.0;
    final spacing = width < 360 ? 7.0 : 10.0;

    final cardHeight = width < 360
        ? 132.0
        : width < 390
            ? 138.0
            : width < 430
                ? 144.0
                : 150.0;

    final items = [
      {
        'title': 'Collection',
        'value': '₹${financeCollection.toStringAsFixed(0)}',
        'icon': Icons.account_balance_wallet_rounded,
        'color': const Color(0xfffb923c),
      },
      {
        'title': 'Profit',
        'value': '₹${financeProfit.toStringAsFixed(0)}',
        'icon': Icons.trending_up_rounded,
        'color': const Color(0xff16a34a),
      },
      {
        'title': 'Pending Fee',
        'value': '₹${financePending.toStringAsFixed(0)}',
        'icon': Icons.currency_rupee_rounded,
        'color': const Color(0xff7c3aed),
      },
      {
        'title': 'Expected',
        'value': '₹${financeExpected.toStringAsFixed(0)}',
        'icon': Icons.savings_rounded,
        'color': const Color(0xff2563eb),
      },
      {
        'title': 'Expenses',
        'value': '₹${financeExpenses.toStringAsFixed(0)}',
        'icon': Icons.pie_chart_rounded,
        'color': const Color(0xffef4444),
      },
      {
        'title': 'Recovery Rate',
        'value': '${financeRecoveryRate.toStringAsFixed(0)}%',
        'icon': Icons.percent_rounded,
        'color': const Color(0xff14b8a6),
      },
    ];

    return Padding(
      padding: EdgeInsets.symmetric(horizontal: horizontalPadding),
      child: GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: items.length,
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 3,
          crossAxisSpacing: spacing,
          mainAxisSpacing: spacing,
          mainAxisExtent: cardHeight,
        ),
        itemBuilder: (context, index) {
          final item = items[index];

          return _summaryCard(
            title: item['title'] as String,
            value: item['value'] as String,
            icon: item['icon'] as IconData,
            color: item['color'] as Color,
          );
        },
      ),
    );
  }

  Widget _operationCard({
    required String title,
    required String subTitle,
    required IconData icon,
    required Color color,
    required VoidCallback onTap,
  }) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final cardWidth = constraints.maxWidth;

        const baseCardWidth = 170.0;

        // Card width ke according complete UI proportionally scale hoga.
        final scale = (cardWidth / baseCardWidth).clamp(0.82, 1.18);

        final padding = 12.0 * scale;
        final iconSize = 30.0 * scale;
        final titleSize = 20.0 * scale;
        final subtitleSize = 13.0 * scale;
        final arrowSize = 26.0 * scale;
        final contentSpacing = 8.0 * scale;

        return InkWell(
          borderRadius: BorderRadius.circular(22),
          onTap: onTap,
          child: Container(
            padding: EdgeInsets.symmetric(
              horizontal: padding,
              vertical: 10.0 * scale,
            ),
            decoration: BoxDecoration(
              color: color.withValues(alpha: .06),
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: color.withValues(alpha: .25)),
            ),
            child: Row(
              children: [
                Icon(icon, color: color, size: iconSize),
                SizedBox(width: contentSpacing),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          title,
                          maxLines: 1,
                          softWrap: false,
                          style: TextStyle(
                            color: color,
                            fontSize: titleSize,
                            fontWeight: FontWeight.w900,
                            height: 1.0,
                          ),
                        ),
                      ),
                      SizedBox(height: 3.0 * scale),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          subTitle,
                          maxLines: 1,
                          softWrap: false,
                          style: TextStyle(
                            color: const Color(0xff64748b),
                            fontSize: subtitleSize,
                            fontWeight: FontWeight.w700,
                            height: 1.0,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(width: 4.0 * scale),
                Icon(
                  Icons.arrow_forward_rounded,
                  color: color,
                  size: arrowSize,
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _operations() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final availableWidth = constraints.maxWidth;

        // Normal mobile phones par 2 columns.
        // Sirf extremely narrow available space par 1 column.
        final crossAxisCount = availableWidth < 300 ? 1 : 2;

        // Responsive outer padding.
        final horizontalPadding = (availableWidth * 0.045).clamp(12.0, 20.0);

        // Responsive gap.
        final spacing = (availableWidth * 0.03).clamp(8.0, 14.0);

        return Padding(
          padding: EdgeInsets.symmetric(horizontal: horizontalPadding),
          child: GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: 4,
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: crossAxisCount,
              crossAxisSpacing: spacing,
              mainAxisSpacing: spacing,

              // Width ke according height automatically calculate hogi.
              childAspectRatio: 1.55,
            ),
            itemBuilder: (context, index) {
              final items = [
                {
                  'title': 'Rooms',
                  'subTitle': 'Manage Seats',
                  'icon': Icons.chair_alt_rounded,
                  'color': const Color(0xff3b82f6),
                  'page': const SheetsScreen(),
                },
                {
                  'title': 'Reports',
                  'subTitle': 'Insights',
                  'icon': Icons.bar_chart_rounded,
                  'color': const Color(0xff14b8a6),
                  'page': const DashboardReportsScreen(),
                },
                {
                  'title': 'Payments',
                  'subTitle': 'Collect',
                  'icon': Icons.payment_rounded,
                  'color': const Color(0xff7c3aed),
                  'page': const FeeHistoryScreen(),
                },
                {
                  'title': 'Expenses',
                  'subTitle': 'Manage',
                  'icon': Icons.pie_chart_rounded,
                  'color': const Color(0xfff59e0b),
                  'page': const ExpensesHistoryScreen(),
                },
              ];

              final item = items[index];

              return _operationCard(
                title: item['title'] as String,
                subTitle: item['subTitle'] as String,
                icon: item['icon'] as IconData,
                color: item['color'] as Color,
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => item['page'] as Widget),
                ),
              );
            },
          ),
        );
      },
    );
  }

  Widget _reportCard({
    required String title,
    String? value,
    String? subtitle,
    required List<Color> colors,
  }) {
    final screenWidth = MediaQuery.sizeOf(context).width;

    final titleSize = (screenWidth * 0.045).clamp(16.0, 20.0).toDouble();

    final valueSize = (screenWidth * 0.060).clamp(20.0, 26.0).toDouble();

    final subtitleSize = (screenWidth * 0.032).clamp(11.0, 13.0).toDouble();

    final horizontalPadding =
        (screenWidth * 0.035).clamp(12.0, 17.0).toDouble();

    final verticalPadding = (screenWidth * 0.040).clamp(14.0, 18.0).toDouble();

    return Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(
        horizontal: horizontalPadding,
        vertical: verticalPadding,
      ),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: colors,
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: colors.first.withValues(alpha: 0.14),
            blurRadius: 14,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            maxLines: 2,
            softWrap: true,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: Colors.white,
              fontSize: titleSize,
              fontWeight: FontWeight.w900,
              height: 1.08,
            ),
          ),
          if (value != null && value.trim().isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: Colors.white,
                fontSize: valueSize,
                fontWeight: FontWeight.w900,
                height: 1.05,
              ),
            ),
          ],
          if (subtitle != null && subtitle.trim().isNotEmpty) ...[
            const SizedBox(height: 5),
            Text(
              subtitle,
              maxLines: 2,
              softWrap: true,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.92),
                fontSize: subtitleSize,
                fontWeight: FontWeight.w700,
                height: 1.2,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _reports() {
    final screenWidth = MediaQuery.sizeOf(context).width;
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);

    final outerPadding = (screenWidth * 0.04).clamp(12.0, 18.0).toDouble();

    final gap = (screenWidth * 0.025).clamp(8.0, 12.0).toDouble();

    final usableWidth = (screenWidth - (outerPadding * 2)).clamp(
      0.0,
      double.infinity,
    );

    // Normal phones: 2 cards side by side.
    // Very narrow screen / very large accessibility text: stack safely.
    final twoColumns = usableWidth >= 280 && textScale <= 1.35;

    final profitCard = _reportCard(
      title: 'Net Profit',
      value: '₹ ${earning.toStringAsFixed(0)}',
      colors: const [Color(0xff10b981), Color(0xff2dd4bf)],
    );

    final monthlyCard = _reportCard(
      title: 'Monthly Report',
      subtitle: 'View summary',
      colors: const [Color(0xff2563eb), Color(0xff60a5fa)],
    );

    return Padding(
      padding: EdgeInsets.symmetric(horizontal: outerPadding),
      child: twoColumns
          ? IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: profitCard),
                  SizedBox(width: gap),
                  Expanded(child: monthlyCard),
                ],
              ),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                profitCard,
                SizedBox(height: gap),
                monthlyCard,
              ],
            ),
    );
  }

  Widget _studentListHeader() {
    final width = MediaQuery.of(context).size.width;
    final isSmall = width < 360;

    return Padding(
      padding: EdgeInsets.fromLTRB(isSmall ? 12 : 18, 4, isSmall ? 12 : 18, 14),
      child: Row(
        children: [
          Expanded(
            child: Text(
              'Student List',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: const Color(0xff0f1b52),
                fontSize: isSmall ? 18 : 21,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Flexible(
            flex: 0,
            child: Container(
              height: width < 360 ? 38 : 42,
              constraints: BoxConstraints(maxWidth: width * 0.32),
              padding: const EdgeInsets.symmetric(horizontal: 10),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: const Color(0xffe5e7eb)),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x0c000000),
                    blurRadius: 10,
                    offset: Offset(0, 4),
                  ),
                ],
              ),
              child: DropdownButtonHideUnderline(
                child: DropdownButton<String>(
                  isExpanded: true,
                  value: studentListFilter,
                  borderRadius: BorderRadius.circular(18),
                  icon: const Icon(
                    Icons.keyboard_arrow_down_rounded,
                    color: Color(0xff7c3aed),
                  ),
                  style: TextStyle(
                    color: const Color(0xff334155),
                    fontWeight: FontWeight.w800,
                    fontSize: isSmall ? 12 : 13,
                  ),
                  items: studentListFilters.map((item) {
                    return DropdownMenuItem<String>(
                      value: item,
                      child: Text(item, overflow: TextOverflow.ellipsis),
                    );
                  }).toList(),
                  onChanged: (value) {
                    if (value == null) return;
                    setState(() => studentListFilter = value);
                  },
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _studentListSmall() {
    final width = MediaQuery.of(context).size.width;
    final isSmall = width < 360;
    final students = _dashboardStudentList();

    return Padding(
      padding: EdgeInsets.symmetric(horizontal: isSmall ? 12 : 18),
      child: Container(
        width: double.infinity,
        padding: EdgeInsets.all(isSmall ? 10 : 14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(24),
          boxShadow: const [
            BoxShadow(
              color: Color(0x0c000000),
              blurRadius: 14,
              offset: Offset(0, 6),
            ),
          ],
        ),
        child: students.isEmpty
            ? Padding(
                padding: const EdgeInsets.all(22),
                child: Center(
                  child: Column(
                    children: [
                      Icon(
                        Icons.groups_rounded,
                        size: 42,
                        color: Colors.grey.shade400,
                      ),
                      const SizedBox(height: 10),
                      Text(
                        'No students found',
                        style: TextStyle(
                          fontWeight: FontWeight.w900,
                          color: Colors.grey.shade700,
                        ),
                      ),
                    ],
                  ),
                ),
              )
            : Column(
                children: students.map((s) {
                  final pendingAmount = _effectivePendingFee(s);
                  final hasPending = pendingAmount > 0;
                  final due = _isDue(s);
                  final dueSoon = _isDueSoon(s);

                  Color statusColor = const Color(0xff16a34a);
                  String statusText = 'Paid';

                  if (due) {
                    statusColor = const Color(0xffef4444);
                    statusText = 'Due ₹${pendingAmount.toStringAsFixed(0)}';
                  } else if (dueSoon) {
                    statusColor = const Color(0xfff59e0b);
                    statusText = 'Due Soon';
                  } else if (hasPending) {
                    statusColor = const Color(0xfff97316);
                    statusText = '₹${pendingAmount.toStringAsFixed(0)}';
                  }

                  return Container(
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: EdgeInsets.all(isSmall ? 10 : 12),
                    decoration: BoxDecoration(
                      color: const Color(0xfff8fbff),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: const Color(0xffe5e7eb)),
                    ),
                    child: Row(
                      children: [
                        SizedBox(
                          width: isSmall ? 54 : 60,
                          height: isSmall ? 54 : 60,
                          child: ClipOval(
                            child: s.photoUrl.trim().isNotEmpty
                                ? CachedNetworkImage(
                                    imageUrl: s.photoUrl.trim(),
                                    fit: BoxFit.cover,
                                    memCacheWidth: 180,
                                    memCacheHeight: 180,
                                    placeholder: (context, url) {
                                      return Container(
                                        color: const Color(0xffede9fe),
                                        alignment: Alignment.center,
                                        child: const SizedBox(
                                          width: 18,
                                          height: 18,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                            color: Color(0xff7c3aed),
                                          ),
                                        ),
                                      );
                                    },
                                    errorWidget: (context, url, error) {
                                      return Container(
                                        color: const Color(0xffede9fe),
                                        alignment: Alignment.center,
                                        child: Text(
                                          s.studentName.trim().isEmpty
                                              ? 'S'
                                              : s.studentName
                                                  .trim()[0]
                                                  .toUpperCase(),
                                          style: const TextStyle(
                                            color: Color(0xff7c3aed),
                                            fontSize: 20,
                                            fontWeight: FontWeight.w900,
                                          ),
                                        ),
                                      );
                                    },
                                  )
                                : Container(
                                    color: const Color(0xffede9fe),
                                    alignment: Alignment.center,
                                    child: Text(
                                      s.studentName.trim().isEmpty
                                          ? 'S'
                                          : s.studentName
                                              .trim()[0]
                                              .toUpperCase(),
                                      style: const TextStyle(
                                        color: Color(0xff7c3aed),
                                        fontSize: 20,
                                        fontWeight: FontWeight.w900,
                                      ),
                                    ),
                                  ),
                          ),
                        ),
                        SizedBox(width: isSmall ? 8 : 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                s.studentName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: const Color(0xff0f1b52),
                                  fontSize: isSmall ? 14 : 16,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                'Father: ${s.fatherName.isEmpty ? '-' : s.fatherName}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: const Color(0xff475569),
                                  fontSize: isSmall ? 12 : 13,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                'Seat: ${s.seatId.isEmpty ? '-' : s.seatId}${s.roomName.isEmpty ? '' : ' • ${s.roomName}'}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: const Color(0xff64748b),
                                  fontSize: isSmall ? 12 : 13,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                        SizedBox(width: isSmall ? 6 : 8),
                        Flexible(
                          flex: 0,
                          child: ConstrainedBox(
                            constraints: BoxConstraints(
                              maxWidth: isSmall ? 76 : 98,
                            ),
                            child: Container(
                              padding: EdgeInsets.symmetric(
                                horizontal: isSmall ? 7 : 10,
                                vertical: isSmall ? 6 : 7,
                              ),
                              decoration: BoxDecoration(
                                color: statusColor.withValues(alpha: .10),
                                borderRadius: BorderRadius.circular(16),
                              ),
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  statusText,
                                  maxLines: 1,
                                  style: TextStyle(
                                    color: statusColor,
                                    fontWeight: FontWeight.w900,
                                    fontSize: isSmall ? 11 : 13,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                }).toList(),
              ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_startupSucceeded) {
      final bool? startupState = isLoading ? null : _dashboardError == null;
      if (startupState != _reportedStartupState) {
        _reportedStartupState = startupState;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          if (startupState == true) _startupSucceeded = true;
          widget.onStartupStateChanged?.call(startupState);
        });
      }
      if (isLoading) return const StartupDashboardSkeleton();
    }
    return Scaffold(
      key: _scaffoldKey,
      drawer: _buildDrawer(),
      backgroundColor: const Color(0xfff8fbff),
      body: SafeArea(
        child: isLoading
            ? const Center(child: CircularProgressIndicator())
            : _dashboardError != null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.cloud_off_rounded,
                            size: 44,
                            color: Color(0xff6d28d9),
                          ),
                          const SizedBox(height: 14),
                          Text(
                            _dashboardError!,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 16),
                          FilledButton.icon(
                            onPressed: _initDashboard,
                            icon: const Icon(Icons.refresh_rounded),
                            label: const Text('Retry'),
                          ),
                        ],
                      ),
                    ),
                  )
                : RefreshIndicator(
                    onRefresh: loadDashboard,
                    child: SingleChildScrollView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: EdgeInsets.only(
                        bottom: MediaQuery.of(context).padding.bottom + 130,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _topHeader(),
                          const GlobalSearchButton(),
                          SubscriptionExpiryWarningBanner(
                            access: SubscriptionAccessScope.of(context),
                            warningDays: UserAppControlScope.of(
                              context,
                            ).subscriptionExpiryWarningDays,
                          ),
                          _trialCard(),
                          _sectionTitle('Quick Summary', action: 'View All'),
                          _summaryGrid(),
                          const SizedBox(height: 22),
                          _financeHeader(),
                          _financeGrid(),
                          const SizedBox(height: 22),
                          _sectionTitle('Operations'),
                          _operations(),
                          const SizedBox(height: 22),
                          _sectionTitle('Reports & Insights'),
                          _reports(),
                          const SizedBox(height: 22),
                          _studentListHeader(),
                          _studentListSmall(),
                        ],
                      ),
                    ),
                  ),
      ),
    );
  }
}
