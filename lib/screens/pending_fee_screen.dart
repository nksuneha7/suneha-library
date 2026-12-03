import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import '../widgets/global_search_button.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../models/student_model.dart';
import '../services/app_control_preferences.dart';
import '../services/fee_payment_submission_coordinator.dart';
import '../services/firestore_service.dart';
import '../services/friendly_error_message.dart';
import '../services/owner_data_change_notifier.dart';
import '../services/trusted_due_date_policy.dart';
import '../services/trusted_time_service.dart';
import '../widgets/fee_payment_dialog.dart';
import 'pending_fee_local_update.dart';

typedef PendingStudentsPageLoader = Future<FirestorePage<StudentModel>> Function({
  int limit,
  DocumentSnapshot<Map<String, dynamic>>? startAfter,
});

class PendingFeeScreen extends StatefulWidget {
  const PendingFeeScreen({
    super.key,
    this.refreshSignal,
    this.currentOwnerUidProvider,
    this.processDueStudentsFn,
    this.loadPendingPageFn,
    this.loadPendingCountFn,
    this.loadPendingAmountFn,
    this.loadStudentByIdFn,
    this.trustedTimeChangesStream,
    this.isTrustedTimeVerifiedProvider,
    this.trustedNowUtcProvider,
  });

  final ValueListenable<int>? refreshSignal;
  final String? Function()? currentOwnerUidProvider;
  final Future<int> Function()? processDueStudentsFn;
  final PendingStudentsPageLoader? loadPendingPageFn;
  final Future<int> Function()? loadPendingCountFn;
  final Future<double> Function()? loadPendingAmountFn;
  final Future<StudentModel?> Function(String studentId)? loadStudentByIdFn;
  final Stream<void>? trustedTimeChangesStream;
  final bool Function()? isTrustedTimeVerifiedProvider;
  final DateTime? Function()? trustedNowUtcProvider;

  @override
  State<PendingFeeScreen> createState() => _PendingFeeScreenState();
}

class _PendingFeeScreenState extends State<PendingFeeScreen> {
  static const int _pageSize = 25;

  final TextEditingController _searchController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final Set<String> _pendingStudentRefreshIds = <String>{};
  final Set<String> _locallySubmittedPaymentIds = <String>{};
  final Set<String> _appliedPaymentIds = <String>{};
  String _searchText = '';
  bool _isSubmitting = false;
  final List<StudentModel> _students = [];
  DocumentSnapshot<Map<String, dynamic>>? _lastDocument;
  bool _isLoading = true;
  bool _isRefreshing = false;
  bool _isLoadingMore = false;
  bool _hasMore = true;
  bool _initializing = false;
  bool _hasCompletedInitialLoad = false;
  bool _isManualRefreshInFlight = false;
  bool _queuedSilentRefresh = false;
  bool _dueProcessingNeedsRetry = false;
  String? _loadError;
  int? _totalPendingStudents;
  double? _totalPendingAmount;
  bool _headerTotalsLoadedOnly = false;
  int? _lastOwnerChangeSequence;
  StreamSubscription<void>? _trustedTimeSub;

  String? get _currentOwnerUid =>
      widget.currentOwnerUidProvider != null
          ? widget.currentOwnerUidProvider!()
          : FirebaseAuth.instance.currentUser?.uid;

  bool _isTrustedTimeVerified() =>
      widget.isTrustedTimeVerifiedProvider != null
          ? widget.isTrustedTimeVerifiedProvider!()
          : TrustedTimeService.instance.isVerified;

  DateTime? _trustedNowUtc() =>
      widget.trustedNowUtcProvider != null
          ? widget.trustedNowUtcProvider!()
          : TrustedTimeService.instance.nowUtc;

  Future<int> _callProcessDueStudents() =>
      widget.processDueStudentsFn != null
          ? widget.processDueStudentsFn!()
          : FirestoreService.instance.processDueStudents(limit: 40);

  Future<FirestorePage<StudentModel>> _callLoadPendingPage({
    required int limit,
    DocumentSnapshot<Map<String, dynamic>>? startAfter,
  }) =>
      widget.loadPendingPageFn != null
          ? widget.loadPendingPageFn!(limit: limit, startAfter: startAfter)
          : FirestoreService.instance.getPendingFeeStudentsPage(
              limit: limit,
              startAfter: startAfter,
            );

  Future<int> _callLoadPendingCount() =>
      widget.loadPendingCountFn != null
          ? widget.loadPendingCountFn!()
          : FirestoreService.instance.getPendingFeeStudentCount();

  Future<double> _callLoadPendingAmount() =>
      widget.loadPendingAmountFn != null
          ? widget.loadPendingAmountFn!()
          : FirestoreService.instance.getTotalPendingFee();

  Future<StudentModel?> _callLoadStudentById(String studentId) =>
      widget.loadStudentByIdFn != null
          ? widget.loadStudentByIdFn!(studentId)
          : FirestoreService.instance.getStudentById(studentId);

  @override
  void initState() {
    super.initState();
    OwnerDataChangeNotifier.instance.addListener(_handleOwnerDataChange);
    widget.refreshSignal?.addListener(_handleTabActivated);
    _scrollController.addListener(_handleScroll);
    final trustedTimeStream =
        widget.trustedTimeChangesStream ?? TrustedTimeService.instance.changes;
    _trustedTimeSub = trustedTimeStream.listen((_) {
      _handleTrustedTimeChanged();
    });
    unawaited(_initializeScreen());
  }

  @override
  void didUpdateWidget(covariant PendingFeeScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.refreshSignal != widget.refreshSignal) {
      oldWidget.refreshSignal?.removeListener(_handleTabActivated);
      widget.refreshSignal?.addListener(_handleTabActivated);
    }
  }

  Future<void> _initializeScreen() async {
    _initializing = true;
    try {
      await _runDueProcessor();
      if (!mounted) return;
      await _loadPendingStudents(refresh: true);
    } finally {
      _initializing = false;
      _hasCompletedInitialLoad = true;
    }
  }

  void _handleTabActivated() {
    if (!mounted || _isSubmitting) return;
    unawaited(_syncDueAndRefreshSilently());
  }

  void _handleTrustedTimeChanged() {
    if (!mounted || _isSubmitting) return;
    if (_dueProcessingNeedsRetry && _isTrustedTimeVerified()) {
      unawaited(_syncDueAndRefreshSilently());
    }
  }

  void _handleScroll() {
    if (!_scrollController.hasClients) return;
    if (_isLoading || _isRefreshing || _isLoadingMore || !_hasMore) return;
    if (_searchText.trim().isNotEmpty) return;
    final position = _scrollController.position;
    if (position.pixels >= position.maxScrollExtent - 200) {
      unawaited(_loadPendingStudents(refresh: false));
    }
  }

  Future<void> _syncDueAndRefreshSilently() async {
    if (!mounted || _isSubmitting) return;
    final sequenceBeforeDueRun = _lastOwnerChangeSequence;
    await _runDueProcessor();
    if (!mounted || _isSubmitting) return;
    final dueChangeHandled = _lastOwnerChangeSequence != sequenceBeforeDueRun;
    if (!dueChangeHandled || _students.isEmpty) {
      await _loadPendingStudents(refresh: true, silent: true);
    }
  }

  Future<void> _handleManualRefresh() async {
    if (!mounted || _isSubmitting || _isManualRefreshInFlight) return;
    _isManualRefreshInFlight = true;
    try {
      await _runDueProcessor(rethrowOnError: true);
      if (!mounted || _isSubmitting) return;
      await _loadPendingStudents(
        refresh: true,
        silent: true,
        rethrowOnError: true,
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              friendlyErrorMessage(
                e,
                fallback: 'Refresh failed. Please check your connection.',
              ),
            ),
            backgroundColor: Colors.red,
            behavior: SnackBarBehavior.floating,
          ),
        );
    } finally {
      _isManualRefreshInFlight = false;
    }
  }

  void _handleOwnerDataChange() {
    final change = OwnerDataChangeNotifier.instance.lastChange;
    if (change == null) return;
    final ownerUid = _currentOwnerUid;
    if (ownerUid == null || ownerUid.isEmpty || change.ownerUid != ownerUid) {
      return;
    }
    if (_lastOwnerChangeSequence == change.sequence) return;
    _lastOwnerChangeSequence = change.sequence;
    if (change.type == OwnerDataChangeType.feePaymentRecorded) {
      final paymentId = change.changeId;
      final updatedStudent = change.updatedStudent;
      final studentId = change.studentId;
      if (paymentId == null ||
          paymentId.isEmpty ||
          studentId == null ||
          studentId.isEmpty ||
          updatedStudent == null ||
          _locallySubmittedPaymentIds.contains(paymentId)) {
        return;
      }
      _applyAuthoritativePaymentUpdate(
        paymentId: paymentId,
        studentId: studentId,
        updatedStudent: updatedStudent,
      );
      return;
    }
    if (change.type == OwnerDataChangeType.dueCyclesProcessed) {
      if ((_initializing && !_hasCompletedInitialLoad) ||
          _isManualRefreshInFlight) {
        return;
      }
      unawaited(_loadPendingStudents(refresh: true, silent: true));
      return;
    }
    if (change.type == OwnerDataChangeType.studentChanged ||
        change.type == OwnerDataChangeType.seatAssignmentChanged) {
      _refreshAffectedFeeStudent(change.studentId);
      return;
    }
    if (change.type == OwnerDataChangeType.shiftFeeUpdated) {
      _applyShiftFeeUpdates(change.updatedStudents);
    }
  }

  void _applyShiftFeeUpdates(List<StudentModel> updatedStudents) {
    if (!mounted || updatedStudents.isEmpty) return;
    final updates = <String, StudentModel>{
      for (final student in updatedStudents) student.id: student,
    };
    var changed = false;
    for (var index = 0; index < _students.length; index++) {
      final replacement = updates[_students[index].id];
      if (replacement == null) continue;
      _students[index] = replacement;
      changed = true;
    }
    if (changed) setState(() {});
  }

  Future<void> _runDueProcessor({bool rethrowOnError = false}) async {
    try {
      await _callProcessDueStudents();
      _dueProcessingNeedsRetry = false;
    } catch (e) {
      _dueProcessingNeedsRetry = true;
      debugPrint('Due Processor Error: $e');
      if (rethrowOnError) rethrow;
    }
  }

  Future<void> _loadPendingStudents({
    bool refresh = false,
    bool silent = false,
    bool rethrowOnError = false,
  }) async {
    final requestOwnerUid = _currentOwnerUid;
    if (requestOwnerUid == null || requestOwnerUid.isEmpty) {
      return;
    }

    if (refresh) {
      if (_isRefreshing || _isLoadingMore) {
        _queuedSilentRefresh = true;
        return;
      }
    } else {
      if (_isLoading || _isRefreshing || _isLoadingMore) return;
    }

    final showFullScreenLoader = refresh && !silent;
    setState(() {
      if (refresh) {
        _isRefreshing = true;
        if (showFullScreenLoader) {
          _isLoading = true;
          _loadError = null;
        }
        _hasMore = true;
      } else {
        _isLoadingMore = true;
      }
    });

    try {
      final page = await _callLoadPendingPage(
        limit: _pageSize,
        startAfter: refresh ? null : _lastDocument,
      );
      if (!mounted || _currentOwnerUid != requestOwnerUid) return;

      int? totalPendingStudents = _totalPendingStudents;
      double? totalPendingAmount = _totalPendingAmount;
      var headerTotalsLoadedOnly = _headerTotalsLoadedOnly;

      if (refresh) {
        try {
          totalPendingStudents = await _callLoadPendingCount();
          if (!mounted || _currentOwnerUid != requestOwnerUid) return;
          totalPendingAmount = await _callLoadPendingAmount();
          if (!mounted || _currentOwnerUid != requestOwnerUid) return;
          headerTotalsLoadedOnly = false;
        } catch (e) {
          debugPrint('Pending fee header aggregate error: $e');
          headerTotalsLoadedOnly = true;
        }
      }

      if (!mounted || _currentOwnerUid != requestOwnerUid) return;
      setState(() {
        if (refresh) {
          _students
            ..clear()
            ..addAll(page.items);
        } else {
          final existingIds = _students.map((student) => student.id).toSet();
          _students.addAll(
            page.items.where((student) => !existingIds.contains(student.id)),
          );
        }
        _lastDocument = page.lastDocument;
        _hasMore = page.hasMore;
        _totalPendingStudents = totalPendingStudents;
        _totalPendingAmount = totalPendingAmount;
        _headerTotalsLoadedOnly = headerTotalsLoadedOnly;
        _loadError = null;
      });
    } catch (e) {
      if (!mounted || _currentOwnerUid != requestOwnerUid) return;
      if (rethrowOnError) rethrow;
      if (!silent || !_hasCompletedInitialLoad) {
        setState(() {
          _loadError = friendlyErrorMessage(
            e,
            fallback: 'Students load failed.',
          );
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _isRefreshing = false;
          _isLoadingMore = false;
        });

        if (_queuedSilentRefresh) {
          _queuedSilentRefresh = false;
          unawaited(_loadPendingStudents(refresh: true, silent: true));
        } else if (_pendingStudentRefreshIds.isNotEmpty) {
          final pendingIds = List<String>.from(_pendingStudentRefreshIds);

          _pendingStudentRefreshIds.clear();

          for (final studentId in pendingIds) {
            await _refreshAffectedFeeStudent(studentId);
          }
        }
      }
    }
  }

  Future<void> _refreshAffectedFeeStudent(String? studentId) async {
    final requestOwnerUid = _currentOwnerUid;
    if (studentId == null ||
        studentId.isEmpty ||
        requestOwnerUid == null ||
        requestOwnerUid.isEmpty) {
      return;
    }

    if (_isLoading || _isRefreshing || _isLoadingMore) {
      _pendingStudentRefreshIds.add(studentId);
      return;
    }

    try {
      // Sabse pehle sirf affected student ko refresh karo.
      final updatedStudent = await _callLoadStudentById(studentId);

      if (!mounted || _currentOwnerUid != requestOwnerUid) return;

      setState(() {
        final index =
            _students.indexWhere((student) => student.id == studentId);

        final isStillPending = updatedStudent != null &&
            !_isDemo(updatedStudent) &&
            _effectivePendingFee(updatedStudent) > 0;

        if (index >= 0) {
          if (isStillPending) {
            _students[index] = updatedStudent;
          } else {
            _students.removeAt(index);
          }
        } else if (updatedStudent != null && isStillPending) {
          _students
            ..removeWhere((student) => student.id == studentId)
            ..insert(0, updatedStudent);
        }

        // Jab tak aggregate totals fresh nahi aate,
        // loaded students se header calculate hoga.
        _headerTotalsLoadedOnly = true;
      });

      // Header totals alag se refresh honge.
      // Inke fail hone se student list update block nahi hogi.
      try {
        final totals = await Future.wait<dynamic>([
          _callLoadPendingCount(),
          _callLoadPendingAmount(),
        ]);

        if (!mounted || _currentOwnerUid != requestOwnerUid) return;

        setState(() {
          _totalPendingStudents = totals[0] as int;
          _totalPendingAmount = totals[1] as double;
          _headerTotalsLoadedOnly = false;
        });
      } catch (e) {
        debugPrint(
          'Pending fee header aggregate refresh failed: $e',
        );

        if (!mounted || _currentOwnerUid != requestOwnerUid) return;

        setState(() {
          _headerTotalsLoadedOnly = true;
        });
      }
    } catch (e) {
      debugPrint(
        'Pending fee focused student refresh failed: $e',
      );
    }
  }

  PendingFeeLocalUpdateKind _applyAuthoritativePaymentUpdate({
    required String paymentId,
    required String studentId,
    required StudentModel updatedStudent,
  }) {
    final plan = planPendingFeeLocalUpdate(
      students: _students,
      appliedPaymentIds: _appliedPaymentIds,
      paymentId: paymentId,
      studentId: studentId,
      updatedStudent: updatedStudent,
      totalPendingStudents: _totalPendingStudents,
      totalPendingAmount: _totalPendingAmount,
    );

    if (plan.kind == PendingFeeLocalUpdateKind.duplicate) {
      return plan.kind;
    }

    _rememberAppliedPayment(paymentId);
    if (!mounted || !plan.changesList) {
      return plan.kind;
    }

    setState(() {
      plan.applyTo(_students);
      _totalPendingStudents = plan.updatedTotalPendingStudents;
      _totalPendingAmount = plan.updatedTotalPendingAmount;
    });
    return plan.kind;
  }

  void _rememberAppliedPayment(String paymentId) {
    _appliedPaymentIds.add(paymentId);
    if (_appliedPaymentIds.length > 100) {
      _appliedPaymentIds.remove(_appliedPaymentIds.first);
    }
  }

  @override
  void dispose() {
    OwnerDataChangeNotifier.instance.removeListener(_handleOwnerDataChange);
    widget.refreshSignal?.removeListener(_handleTabActivated);
    _scrollController.removeListener(_handleScroll);
    unawaited(_trustedTimeSub?.cancel());
    _searchController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  bool _isDemo(StudentModel student) {
    return student.studentType.trim().toLowerCase() == 'demo';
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

      if (value.contains('-')) {
        final parsed = DateTime.tryParse(value);
        if (parsed == null) return null;
        return DateTime(parsed.year, parsed.month, parsed.day);
      }

      return null;
    } catch (_) {
      return null;
    }
  }

  bool _isDue(StudentModel student) {
    if (_isDemo(student)) return false;

    final dueDate = _parseDate(student.dueDate);
    if (dueDate == null) return false;

    final trustedNow = _trustedNowUtc();
    if (trustedNow == null) return false;
    return isDueAt(dueDate: dueDate, trustedNowUtc: trustedNow);
  }

  double _effectivePendingFee(StudentModel student) {
    if (_isDemo(student)) return 0;
    return student.pendingFee > 0 ? student.pendingFee : 0;
  }

  String _dueStatusText(StudentModel student) {
    if (!_isDue(student)) return '';

    final dueDate = _parseDate(student.dueDate);
    if (dueDate == null) return 'Fee Due';

    final trustedNow = _trustedNowUtc();
    if (trustedNow == null) return 'Time verification required';
    final days = overdueDaysAt(dueDate: dueDate, trustedNowUtc: trustedNow);

    if (days <= 0) return 'Fee Due Today';
    return 'Fee Due - $days day late';
  }

  List<StudentModel> _filterStudents(List<StudentModel> students) {
    final pendingStudents = students.where((student) {
      if (_isDemo(student)) return false;

      return _effectivePendingFee(student) > 0;
    }).toList();

    pendingStudents.sort((a, b) => b.sortTime.compareTo(a.sortTime));

    final query = _searchText.trim().toLowerCase();
    if (query.isEmpty) return pendingStudents;

    return pendingStudents.where((student) {
      return student.studentName.toLowerCase().contains(query) ||
          student.studentCode.toLowerCase().contains(query) ||
          student.fatherName.toLowerCase().contains(query) ||
          student.phoneNumber.toLowerCase().contains(query) ||
          student.seatId.toLowerCase().contains(query) ||
          student.studentType.toLowerCase().contains(query);
    }).toList();
  }

  List<StudentModel> _loadedPendingStudents() {
    return _students.where((student) {
      if (_isDemo(student)) return false;
      return _effectivePendingFee(student) > 0;
    }).toList();
  }

  Widget _summaryCard({
    required String title,
    required String value,
    required IconData icon,
    required List<Color> colors,
  }) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(22),
          gradient: LinearGradient(
            colors: colors,
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          boxShadow: [
            BoxShadow(
              color: colors.first.withValues(alpha: 0.22),
              blurRadius: 14,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Column(
          children: [
            CircleAvatar(
              radius: 22,
              backgroundColor: Colors.white.withValues(alpha: 0.18),
              child: Icon(icon, color: Colors.white),
            ),
            const SizedBox(height: 10),
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.white70,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              value,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 22,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader(
    int count,
    double amount, {
    bool loadedOnly = false,
  }) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(26),
        gradient: const LinearGradient(
          colors: [
            Color(0xfff97316),
            Color(0xffef4444),
            Color(0xffec4899),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x33ef4444),
            blurRadius: 18,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        children: [
          const Row(
            children: [
              CircleAvatar(
                radius: 24,
                backgroundColor: Colors.white24,
                child: Icon(
                  Icons.currency_rupee_rounded,
                  color: Colors.white,
                  size: 28,
                ),
              ),
              SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Pay Pending Fee',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 24,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              _summaryCard(
                title: loadedOnly
                    ? 'Pending Students (Loaded)'
                    : 'Pending Students',
                value: '$count',
                icon: Icons.groups_rounded,
                colors: const [Color(0xfff97316), Color(0xffef4444)],
              ),
              const SizedBox(width: 12),
              _summaryCard(
                title:
                    loadedOnly ? 'Pending Amount (Loaded)' : 'Pending Amount',
                value: '₹ ${amount.toStringAsFixed(0)}',
                icon: Icons.account_balance_wallet_rounded,
                colors: const [Color(0xffec4899), Color(0xff7c3aed)],
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSearchBox() {
    return const GlobalSearchButton(
      margin: EdgeInsets.zero,
    );
  }

  Widget _infoChip({
    required String label,
    required String value,
    required Color bgColor,
    required Color textColor,
  }) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
        decoration: BoxDecoration(
          color: bgColor,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: textColor.withValues(alpha: 0.18)),
        ),
        child: Column(
          children: [
            Text(
              label,
              style: TextStyle(
                color: textColor,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 5),
            Text(
              value,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Color(0xff111827),
                fontSize: 15,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showPayFeeDialog(StudentModel student) async {
    final showReceiptAfterPayment = await AppControlPreferences.instance
        .loadShowFeeReceiptAfterPayment();
    if (!mounted) return;

    var paymentCompleted = false;
    var paidCashAmount = 0.0;
    await showFeePaymentDialog(
      context,
      student: student,
      showReceiptAfterPayment: showReceiptAfterPayment,
      onPaymentConfirmed: (request) async {
        String? localPaymentId;
        setState(() => _isSubmitting = true);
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
            submitPayment: (paymentId) {
              localPaymentId = paymentId;
              _locallySubmittedPaymentIds.add(paymentId);
              return FirestoreService.instance.addFee(
                paymentId: paymentId,
                student: student,
                amount: request.cashAmount,
                walletAmountToUse: request.walletAmountToUse,
                allowAdvance: request.allowAdvance,
              );
            },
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
            throw StateError('Pending fee screen is no longer available.');
          }

          _applyAuthoritativePaymentUpdate(
            paymentId: result.feeTransactionId,
            studentId: result.studentId,
            updatedStudent: result.updatedStudent,
          );
          paymentCompleted = true;
          paidCashAmount = request.cashAmount;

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
          if (localPaymentId != null) {
            _locallySubmittedPaymentIds.remove(localPaymentId);
          }
          if (mounted) setState(() => _isSubmitting = false);
        }
      },
    );

    if (paymentCompleted && !showReceiptAfterPayment && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: const Color(0xff059669),
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          content: Text(
            '${student.studentName} fee of Rs. ${paidCashAmount.toStringAsFixed(0)} saved successfully.',
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
      );
    }
  }

  Widget _studentCard(StudentModel item) {
    final pending = _effectivePendingFee(item);
    final due = _isDue(item);

    final currentCycleFee =
    item.currentCycleFee > 0 ? item.currentCycleFee : item.feeAmount;

    final currentCyclePending =
    pending.clamp(0, currentCycleFee).toDouble();

    final currentCyclePaid =
    (currentCycleFee - currentCyclePending)
        .clamp(0, currentCycleFee)
        .toDouble();

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        boxShadow: const [
          BoxShadow(
            color: Color(0x14000000),
            blurRadius: 12,
            offset: Offset(0, 6),
          ),
        ],
        border: Border.all(color: const Color(0xffeceff5)),
      ),
      child: Column(
        children: [
          Row(
            children: [
              SizedBox(
                width: 84,
                height: 84,
                child: ClipOval(
                  child: item.photoUrl.trim().isNotEmpty
                      ? CachedNetworkImage(
                    imageUrl: item.photoUrl.trim(),
                    fit: BoxFit.cover,
                    memCacheWidth: 180,
                    memCacheHeight: 180,
                    placeholder: (context, url) {
                      return Container(
                        color: const Color(0xfff3e8ff),
                        alignment: Alignment.center,
                        child: const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Color(0xff7c3aed),
                          ),
                        ),
                      );
                    },
                    errorWidget: (context, url, error) {
                      return Container(
                        color: const Color(0xfff3e8ff),
                        alignment: Alignment.center,
                        child: Text(
                          item.studentName.trim().isEmpty
                              ? 'S'
                              : item.studentName.trim()[0].toUpperCase(),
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
                    color: const Color(0xfff3e8ff),
                    alignment: Alignment.center,
                    child: Text(
                      item.studentName.trim().isEmpty
                          ? 'S'
                          : item.studentName.trim()[0].toUpperCase(),
                      style: const TextStyle(
                        color: Color(0xff7c3aed),
                        fontSize: 20,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.studentCode.isEmpty
                          ? item.studentName
                          : '${item.studentName} · ${item.studentCode}',
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 18,
                        color: Color(0xff111827),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Seat: ${item.seatId}   |   Booked',
                      style: const TextStyle(
                        fontSize: 13,
                        color: Color(0xff6b7280),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                decoration: BoxDecoration(
                  color: Colors.red.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(30),
                ),
                child: Text(
                  due ? 'Due' : 'Pending',
                  style: const TextStyle(
                    color: Colors.red,
                    fontWeight: FontWeight.w800,
                    fontSize: 12,
                  ),
                ),
              ),
            ],
          ),
          if (due) ...[
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: const Color(0xfffff1f2),
                borderRadius: BorderRadius.circular(15),
                border: Border.all(color: const Color(0xffffcdd2)),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.notifications_active_rounded,
                    color: Color(0xffdc2626),
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _dueStatusText(item),
                      style: const TextStyle(
                        color: Color(0xffdc2626),
                        fontWeight: FontWeight.w800,
                        fontSize: 13,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 14),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xfff8fafc),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xffe5e7eb)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Father: ${item.fatherName}',
                  style: const TextStyle(
                    fontSize: 13,
                    color: Color(0xff475569),
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Phone: ${item.phoneNumber}',
                  style: const TextStyle(
                    fontSize: 13,
                    color: Color(0xff475569),
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (item.homePhone.trim().isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    'Home Phone: ${item.homePhone}',
                    style: const TextStyle(
                      fontSize: 13,
                      color: Color(0xff475569),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
                const SizedBox(height: 6),
                Text(
                  'Join Date: ${item.joinDate}',
                  style: const TextStyle(
                    fontSize: 13,
                    color: Color(0xff475569),
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Due Date: ${item.dueDate}',
                  style: const TextStyle(
                    fontSize: 13,
                    color: Color(0xffdc2626),
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              _infoChip(
                label: 'Fee',
                value: '₹ ${currentCycleFee.toStringAsFixed(0)}',
                bgColor: const Color(0xffeef2ff),
                textColor: const Color(0xff4f46e5),
              ),
              const SizedBox(width: 10),
              _infoChip(
                label: 'Paid',
                value: '₹ ${currentCyclePaid.toStringAsFixed(0)}',
                bgColor: const Color(0xffecfdf5),
                textColor: const Color(0xff059669),
              ),
              const SizedBox(width: 10),
              _infoChip(
                label: 'Pending',
                value: '₹ ${currentCyclePending.toStringAsFixed(0)}',
                bgColor: const Color(0xfffff1f2),
                textColor: const Color(0xffe11d48),
              ),
            ],
          ),
          if (item.advanceBalance > 0) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xffecfdf5),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: const Color(0xff86efac),
                ),
              ),
              child: Row(
                children: [
                  const CircleAvatar(
                    radius: 20,
                    backgroundColor: Color(0xff16a34a),
                    child: Icon(
                      Icons.account_balance_wallet_rounded,
                      color: Colors.white,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Advance Wallet',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 13,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Balance : ₹${item.advanceBalance.toStringAsFixed(0)}',
                          style: const TextStyle(
                            color: Color(0xff16a34a),
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          'Usable : ₹${(item.advanceBalance > pending ? pending : item.advanceBalance).toStringAsFixed(0)}',
                          style: const TextStyle(
                            color: Color(0xff0f766e),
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
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: _isSubmitting ? null : () => _showPayFeeDialog(item),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xff16a34a),
                foregroundColor: Colors.white,
                elevation: 0,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
              icon: const Icon(Icons.currency_rupee_rounded),
              label: const Text(
                'Pay Fee',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xfff4f7fb),
      appBar: AppBar(
        title: const Text(
          'Pay Fee',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        elevation: 0,
        flexibleSpace: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              colors: [
                Color(0xfff97316),
                Color(0xffef4444),
              ],
            ),
          ),
        ),
      ),
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [
              Color(0xffeef2ff),
              Color(0xfff8fafc),
              Color(0xffecfeff),
            ],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
        ),
        child: Builder(
          builder: (context) {
            if (_isLoading) {
              return const Center(child: CircularProgressIndicator());
            }

            if (_loadError != null) {
              return RefreshIndicator(
                onRefresh: _handleManualRefresh,
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.all(24),
                  children: [
                    const SizedBox(height: 80),
                    const Icon(
                      Icons.cloud_off_rounded,
                      size: 46,
                      color: Color(0xffea580c),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      _loadError!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 15,
                        color: Color(0xffb91c1c),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Center(
                      child: FilledButton.icon(
                        onPressed: _initializeScreen,
                        icon: const Icon(Icons.refresh_rounded),
                        label: const Text('Retry'),
                      ),
                    ),
                  ],
                ),
              );
            }

            final students = _filterStudents(_students);
            final loadedPendingStudents = _loadedPendingStudents();

            final loadedPendingAmount = loadedPendingStudents.fold<double>(
              0,
              (sum, student) => sum + _effectivePendingFee(student),
            );
            final headerCount = _headerTotalsLoadedOnly
                ? loadedPendingStudents.length
                : (_totalPendingStudents ?? loadedPendingStudents.length);
            final headerAmount = _headerTotalsLoadedOnly
                ? loadedPendingAmount
                : (_totalPendingAmount ?? loadedPendingAmount);

            return RefreshIndicator(
              onRefresh: _handleManualRefresh,
              child: ListView(
                controller: _scrollController,
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(16),
                children: [
                  _buildHeader(
                    headerCount,
                    headerAmount,
                    loadedOnly: _headerTotalsLoadedOnly,
                  ),
                  const SizedBox(height: 16),
                  _buildSearchBox(),
                  const SizedBox(height: 16),
                  if (students.isEmpty)
                    Container(
                      padding: const EdgeInsets.all(28),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(22),
                        boxShadow: const [
                          BoxShadow(
                            color: Color(0x12000000),
                            blurRadius: 10,
                            offset: Offset(0, 5),
                          ),
                        ],
                      ),
                      child: const Column(
                        children: [
                          Icon(
                            Icons.verified_rounded,
                            size: 46,
                            color: Color(0xff10b981),
                          ),
                          SizedBox(height: 12),
                          Text(
                            'No pending fee students',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              color: Color(0xff374151),
                            ),
                          ),
                        ],
                      ),
                    )
                  else
                    ...students.map(_studentCard),
                  if (_hasMore && _searchText.trim().isEmpty) ...[
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton(
                        onPressed: _isLoadingMore
                            ? null
                            : () => _loadPendingStudents(refresh: false),
                        child: _isLoadingMore
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Text('Load More'),
                      ),
                    ),
                  ],
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
