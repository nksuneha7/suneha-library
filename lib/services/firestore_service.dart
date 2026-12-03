import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/student_model.dart';
import '../models/shift_fee_models.dart';
import 'expense_idempotency.dart';
import 'expense_entitlement_service.dart';
import 'fee_payment_calculation.dart';
import 'fee_payment_idempotency.dart';
import 'friendly_error_message.dart';
import 'library_branding_service.dart';
import 'library_message_formatter.dart';
import 'owner_data_change_notifier.dart';
import 'safe_firestore_write_service.dart';
import 'seat_assignment_service.dart';
import 'trusted_due_date_policy.dart';
import 'trusted_time_service.dart';

class MonthlyIncomePoint {
  final String month;
  final double amount;

  MonthlyIncomePoint({
    required this.month,
    required this.amount,
  });
}

class FirestorePage<T> {
  final List<T> items;
  final DocumentSnapshot<Map<String, dynamic>>? lastDocument;
  final bool hasMore;

  const FirestorePage({
    required this.items,
    required this.lastDocument,
    required this.hasMore,
  });
}

class FeePaymentResult {
  final String studentId;
  final StudentModel updatedStudent;
  final String feeTransactionId;
  final double cashAmount;
  final double walletUsed;
  final double remainingPending;

  const FeePaymentResult({
    required this.studentId,
    required this.updatedStudent,
    required this.feeTransactionId,
    required this.cashAmount,
    required this.walletUsed,
    required this.remainingPending,
  });

  double get amountPaid => cashAmount + walletUsed;

  double get updatedPendingFee => updatedStudent.pendingFee;

  double get updatedTotalPaid => updatedStudent.totalPaid;

  double get updatedAdvanceBalance => updatedStudent.advanceBalance;

  bool get updatedIsPending =>
      updatedStudent.isPending && updatedStudent.pendingFee > 0;

  String get updatedFeeStatus => updatedIsPending ? 'pending' : 'paid';

  Timestamp? get updatedNextDueDate => updatedStudent.nextDueDate;

  String get updatedDueDate => updatedStudent.dueDate;

  String get updatedDueDateKey {
    final date = updatedStudent.nextDueDate?.toDate();
    if (date == null) return '';
    return '${date.year.toString().padLeft(4, '0')}-'
        '${date.month.toString().padLeft(2, '0')}-'
        '${date.day.toString().padLeft(2, '0')}';
  }

  Map<String, dynamic> get updatedDueDateValues => {
        'dueDate': updatedDueDate,
        'dueDateKey': updatedDueDateKey,
        'nextDueDate': updatedNextDueDate,
      };
}

class FeePaymentCreateResult extends FeePaymentResult {
  const FeePaymentCreateResult({
    required super.studentId,
    required super.updatedStudent,
    required super.feeTransactionId,
    required super.cashAmount,
    required super.walletUsed,
    required super.remainingPending,
    required this.outcome,
  });

  final FeePaymentCreateOutcome outcome;

  bool get created => outcome == FeePaymentCreateOutcome.created;
}

class ExpenseCreateResult {
  final String expenseId;
  final ExpenseCreateOutcome outcome;

  const ExpenseCreateResult({
    required this.expenseId,
    required this.outcome,
  });

  bool get created => outcome == ExpenseCreateOutcome.created;
}

class DueCyclePendingResult {
  const DueCyclePendingResult({
    required this.currentCycleFee,
    required this.pendingFee,
    required this.advanceApplied,
    required this.remainingAdvance,
    required this.dashboardPendingDelta,
  });

  final double currentCycleFee;
  final double pendingFee;
  final double advanceApplied;
  final double remainingAdvance;
  final double dashboardPendingDelta;

  bool get isFullyCovered => pendingFee <= 0;

  bool get shouldAdvanceDueDate => isFullyCovered;

  Map<String, double> get studentPendingMirrors => {
        'pendingFee': pendingFee,
        'pendingAmount': pendingFee,
        'totalPending': pendingFee,
      };

  Map<String, double> get studentCycleFields => {
        'currentCycleFee': currentCycleFee,
        ...studentPendingMirrors,
      };

  Map<String, double> get seatPendingMirrors => {
        'pendingFee': pendingFee,
        'totalPending': pendingFee,
      };
}

DueCyclePendingResult calculateDueCyclePending({
  required double oldPending,
  required double feeAmount,
  required double advanceBalance,
  bool walletAutoPayEnabled = false,
}) {
  double money(double value) {
    if (value.isNaN || value.isInfinite || value < 0) return 0;
    return double.parse(value.toStringAsFixed(2));
  }

  final normalizedOldPending = money(oldPending);
  final normalizedFeeAmount = money(feeAmount);
  final normalizedAdvance = money(advanceBalance);
  final automaticAdvance = walletAutoPayEnabled ? normalizedAdvance : 0.0;
  final totalDue = money(normalizedOldPending + normalizedFeeAmount);
  final advanceApplied = money(
    automaticAdvance.clamp(0.0, totalDue).toDouble(),
  );
  final pendingFee = money(totalDue - advanceApplied);
  final remainingAdvance = money(normalizedAdvance - advanceApplied);
  final dashboardPendingDelta = double.parse(
    (pendingFee - normalizedOldPending).toStringAsFixed(2),
  );

  return DueCyclePendingResult(
    currentCycleFee: normalizedFeeAmount,
    pendingFee: pendingFee,
    advanceApplied: advanceApplied,
    remainingAdvance: remainingAdvance,
    dashboardPendingDelta: dashboardPendingDelta,
  );
}

bool walletAutoPayEnabledFromLibrary(Map<String, dynamic>? libraryData) {
  return libraryData?['walletAutoPayEnabled'] == true;
}

bool isBillingCycleAlreadyProcessed({
  required String lastBillingCycleKey,
  required String cycleKey,
}) {
  return lastBillingCycleKey == cycleKey;
}

class FirestoreService {
  FirestoreService._();

  static final FirestoreService instance = FirestoreService._();

  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;

  Future<int>? _inFlightDueProcess;
  String? _inFlightDueProcessOwnerUid;

  static const String defaultLibraryId = 'default_library';
  static const Duration _timeout = Duration(seconds: 90);
  static const int maxSeatLimit = 200;

  User get _currentUser {
    final user = _auth.currentUser;
    if (user == null) {
      throw Exception('Please log in to continue.');
    }
    return user;
  }

  String get ownerId => _currentUser.uid;

  String get libraryId => defaultLibraryId;

  DocumentReference<Map<String, dynamic>> get ownerDoc =>
      _firestore.collection('users').doc(ownerId);

  DocumentReference<Map<String, dynamic>> get profileDoc =>
      ownerDoc.collection('profile').doc('main');

  DocumentReference<Map<String, dynamic>> get subscriptionDoc =>
      ownerDoc.collection('subscription').doc('current');

  DocumentReference<Map<String, dynamic>> get libraryDoc =>
      ownerDoc.collection('libraries').doc(libraryId);

  DocumentReference<Map<String, dynamic>> get dashboardStatsDoc =>
      libraryDoc.collection('dashboard_stats').doc('current');

  CollectionReference<Map<String, dynamic>> get studentsRef =>
      libraryDoc.collection('students');

  CollectionReference<Map<String, dynamic>> get seatsRef =>
      libraryDoc.collection('seats');

  CollectionReference<Map<String, dynamic>> get shiftsRef =>
      libraryDoc.collection('shifts');

  CollectionReference<Map<String, dynamic>> get roomsRef =>
      libraryDoc.collection('rooms');

  CollectionReference<Map<String, dynamic>> get feeTransactionsRef =>
      libraryDoc.collection('fee_transactions');
  DocumentReference<Map<String, dynamic>> get receiptCounterRef =>
      libraryDoc.collection('counters').doc('receipt');

  Future<Map<String, dynamic>?> getFeeTransactionById(
    String paymentId,
  ) async {
    validateFeePaymentId(paymentId);
    final snapshot = await feeTransactionsRef.doc(paymentId).get(
          const GetOptions(source: Source.server),
        );
    return snapshot.exists ? snapshot.data() : null;
  }

  CollectionReference<Map<String, dynamic>> get expensesRef =>
      libraryDoc.collection('expenses');

  CollectionReference<Map<String, dynamic>> get alertsRef =>
      libraryDoc.collection('alerts');

  CollectionReference<Map<String, dynamic>> get activityLogsRef =>
      libraryDoc.collection('activity_logs');

  CollectionReference<Map<String, dynamic>> get deletedRecordsRef =>
      libraryDoc.collection('deleted_records');

  CollectionReference<Map<String, dynamic>> get usersRef =>
      _firestore.collection('users');

  Stream<DocumentSnapshot<Map<String, dynamic>>> userProfileStream() {
    return profileDoc.snapshots();
  }

  Stream<DocumentSnapshot<Map<String, dynamic>>> dashboardStatsStream() {
    return dashboardStatsDoc.snapshots();
  }

  /// Watches whether the active owner library has at least one active shift.
  Stream<bool> hasActiveShiftStream() {
    return shiftsRef
        .where('isActive', isEqualTo: true)
        .limit(1)
        .snapshots()
        .map((snapshot) => snapshot.docs.isNotEmpty);
  }

  DateTime? _parseDisplayDate(String value) {
    try {
      final parts = value.split('/');
      if (parts.length != 3) return null;

      final day = int.tryParse(parts[0]) ?? 0;
      final month = int.tryParse(parts[1]) ?? 0;
      final year = int.tryParse(parts[2]) ?? 0;

      if (day <= 0 || month <= 0 || year <= 0) return null;
      return DateTime(year, month, day);
    } catch (_) {
      return null;
    }
  }

  String _formatDisplayDate(DateTime date) {
    return '${date.day.toString().padLeft(2, '0')}/'
        '${date.month.toString().padLeft(2, '0')}/'
        '${date.year}';
  }

  String _dateKey(DateTime date) {
    return '${date.year.toString().padLeft(4, '0')}'
        '${date.month.toString().padLeft(2, '0')}'
        '${date.day.toString().padLeft(2, '0')}';
  }

  DateTime _safeDueDateFromStudent(
    StudentModel student,
    DateTime trustedNowUtc,
  ) {
    return _parseDisplayDate(student.dueDate) ?? trustedUtcDate(trustedNowUtc);
  }

  double _money(dynamic value) {
    final n = _numToDouble(value);
    if (n.isNaN || n.isInfinite || n < 0) return 0;
    return double.parse(n.toStringAsFixed(2));
  }

// 👇 Iske baad tumhara existing function

  bool _isDateExpired(String dateText) {
    final due = _parseDisplayDate(dateText);
    if (due == null) return false;

    final trustedNow = TrustedTimeService.instance.nowUtc;
    if (trustedNow == null) return false;
    return isDueAt(dueDate: due, trustedNowUtc: trustedNow);
  }

  StudentModel _normalizeStudent(StudentModel student) {
    final type = student.studentType.trim().toLowerCase();

    if (type == 'demo') {
      return student.copyWith(isPending: false);
    }

    final expired = _isDateExpired(student.dueDate);
    return student.copyWith(isPending: expired || student.isPending);
  }

  double _numToDouble(dynamic value) {
    if (value is double) return value;
    if (value is num) return value.toDouble();
    return double.tryParse(value?.toString() ?? '') ?? 0;
  }

  int _numToInt(dynamic value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '') ?? 0;
  }

  bool _isBookedType(String type) {
    final t = type.trim().toLowerCase();
    return t == 'booked' || t == 'seat booked';
  }

  String _receiptPaymentMethod({
    required double cashAmount,
    required double walletUsed,
    required double advanceAdded,
  }) {
    final hasCash = cashAmount > 0;
    final hasWallet = walletUsed > 0;

    if (advanceAdded > 0 && !hasCash && !hasWallet) {
      return 'Advance';
    }

    if (hasCash && hasWallet) {
      return 'Cash + Wallet';
    }

    if (hasWallet) {
      return 'Wallet';
    }

    return 'Cash';
  }

  bool _usesAuthoritativeSeatAssignment(Map<String, dynamic> studentData) {
    return studentData['isSeatAssigned'] == true &&
        (studentData['assignmentId'] ?? '').toString().trim().isNotEmpty;
  }

  Future<void> addShift({
    required String shiftName,
    required String startTime,
    required String endTime,
    required double defaultMonthlyFee,
    required int defaultBillingCycleDays,
  }) async {
    final doc = shiftsRef.doc();

    await SafeFirestoreWriteService.instance.create(
      doc,
      buildShiftCreateData(
        shiftId: doc.id,
        ownerUid: ownerId,
        libraryId: libraryId,
        shiftName: shiftName,
        startTime: startTime,
        endTime: endTime,
        defaultMonthlyFee: defaultMonthlyFee,
        defaultBillingCycleDays: defaultBillingCycleDays,
        createdAt: FieldValue.serverTimestamp(),
        updatedAt: FieldValue.serverTimestamp(),
      ),
    );
  }

  bool _isOccupiedStatus(String status) {
    final s = status.trim().toLowerCase();
    return s == 'paid' || s == 'pending' || s == 'booked' || s == 'occupied';
  }

  bool _isPendingStatus(String status) {
    return status.trim().toLowerCase() == 'pending';
  }

  String _seatDocIdFromData(Map<String, dynamic> data) {
    final explicit = (data['seatDocId'] ?? '').toString().trim();
    if (explicit.isNotEmpty) return explicit;

    final roomId = (data['roomId'] ?? '').toString().trim();
    final sheetNo = _numToInt(data['sheetNo'] ?? data['seatNo']);
    if (roomId.isNotEmpty && sheetNo > 0) return '${roomId}_$sheetNo';

    final seatId = (data['seatId'] ?? '').toString().trim();
    return seatId.toLowerCase();
  }

  int _statusOccupiedDelta(String oldStatus, String newStatus) {
    final oldOccupied = _isOccupiedStatus(oldStatus);
    final newOccupied = _isOccupiedStatus(newStatus);
    if (oldOccupied == newOccupied) return 0;
    return newOccupied ? 1 : -1;
  }

  int _statusVacantDelta(String oldStatus, String newStatus) {
    final oldVacant = !_isOccupiedStatus(oldStatus);
    final newVacant = !_isOccupiedStatus(newStatus);
    if (oldVacant == newVacant) return 0;
    return newVacant ? 1 : -1;
  }

  int _statusPendingDelta(String oldStatus, String newStatus) {
    final oldPending = _isPendingStatus(oldStatus);
    final newPending = _isPendingStatus(newStatus);
    if (oldPending == newPending) return 0;
    return newPending ? 1 : -1;
  }

  Map<String, dynamic> _roomStatsUpdate({
    required String oldStatus,
    required String newStatus,
  }) {
    return {
      'occupiedSeats':
          FieldValue.increment(_statusOccupiedDelta(oldStatus, newStatus)),
      'vacantSeats':
          FieldValue.increment(_statusVacantDelta(oldStatus, newStatus)),
      'pendingSeats':
          FieldValue.increment(_statusPendingDelta(oldStatus, newStatus)),
      'updatedAt': FieldValue.serverTimestamp(),
    };
  }

  Future<int> getTotalSeatCount() async {
    final snapshot = await seatsRef.count().get().timeout(_timeout);
    return snapshot.count ?? 0;
  }

  // ignore: unused_element
  Future<void> _checkSeatLimitForNewSeat() async {
    final totalSeats = await getTotalSeatCount();

    if (totalSeats >= maxSeatLimit) {
      throw Exception('Maximum 200 seats allowed in one library.');
    }
  }

  Future<void> _logActivity({
    required String action,
    required String module,
    String? recordId,
    Map<String, dynamic>? data,
  }) async {
    try {
      final logRef = activityLogsRef.doc();
      await SafeFirestoreWriteService.instance.create(logRef, {
        'id': logRef.id,
        'action': action,
        'module': module,
        'recordId': recordId,
        'data': data ?? {},
        'ownerUid': ownerId,
        'libraryId': libraryId,
        'createdAt': FieldValue.serverTimestamp(),
      }).timeout(_timeout);
    } catch (_) {}
  }

  Future<void> _ensureBaseDocuments({
    String? libraryName,
    String? ownerName,
    String? phone,
    String? email,
  }) async {
    final batch = _firestore.batch();

    batch.set(
      ownerDoc,
      {
        'uid': ownerId,
        'updatedAt': FieldValue.serverTimestamp(),
      },
      SetOptions(merge: true),
    );

    batch.set(
      profileDoc,
      {
        'uid': ownerId,
        if (libraryName != null) 'libraryName': libraryName,
        if (ownerName != null) 'ownerName': ownerName,
        if (phone != null) 'phone': phone,
        if (email != null) 'email': email,
        'updatedAt': FieldValue.serverTimestamp(),
      },
      SetOptions(merge: true),
    );

    batch.set(
      libraryDoc,
      {
        'libraryId': libraryId,
        'ownerUid': ownerId,
        if (libraryName != null) 'libraryName': libraryName,
        'createdOrUpdatedAt': FieldValue.serverTimestamp(),
      },
      SetOptions(merge: true),
    );

    batch.set(
      dashboardStatsDoc,
      {
        if (libraryName != null) 'libraryName': libraryName,
        if (ownerName != null) 'ownerName': ownerName,
        'studentCount': FieldValue.increment(0),
        'totalStudents': FieldValue.increment(0),
        'activeStudents': FieldValue.increment(0),
        'newStudents': FieldValue.increment(0),
        'totalSeats': FieldValue.increment(0),
        'availableSeats': FieldValue.increment(0),
        'totalFee': FieldValue.increment(0),
        'revenue': FieldValue.increment(0),
        'pending': FieldValue.increment(0),
        'expenses': FieldValue.increment(0),
        'earning': FieldValue.increment(0),
        'updatedAt': FieldValue.serverTimestamp(),
      },
      SetOptions(merge: true),
    );

    await SafeFirestoreWriteService.instance.commitGuardedBatch(batch);
  }

  Stream<List<StudentModel>> studentsStream() {
    return studentsRef
        .orderBy('createdAt', descending: true)
        .snapshots()
        .map((snapshot) {
      final students = snapshot.docs
          .map((doc) => StudentModel.fromMap(doc.id, doc.data()))
          .map(_normalizeStudent)
          .toList();

      students.sort((a, b) => b.sortTime.compareTo(a.sortTime));
      return students;
    });
  }

  Future<FirestorePage<StudentModel>> getStudentsPage({
    int limit = 25,
    DocumentSnapshot<Map<String, dynamic>>? startAfter,
  }) async {
    Query<Map<String, dynamic>> query =
        studentsRef.orderBy('createdAt', descending: true).limit(limit);

    if (startAfter != null) {
      query = query.startAfterDocument(startAfter);
    }

    final snapshot = await query.get().timeout(_timeout);
    final students = snapshot.docs
        .map((doc) => StudentModel.fromMap(doc.id, doc.data()))
        .map(_normalizeStudent)
        .toList(growable: false);

    return FirestorePage(
      items: students,
      lastDocument: snapshot.docs.isEmpty ? startAfter : snapshot.docs.last,
      hasMore: snapshot.docs.length == limit,
    );
  }

  Future<FirestorePage<StudentModel>> getPendingFeeStudentsPage({
    int limit = 25,
    DocumentSnapshot<Map<String, dynamic>>? startAfter,
  }) async {
    Query<Map<String, dynamic>> query = studentsRef
        .where('isDeleted', isEqualTo: false)
        .where('pendingFee', isGreaterThan: 0)
        .orderBy('pendingFee', descending: true)
        .orderBy('nextDueDate')
        .limit(limit);

    if (startAfter != null) {
      query = query.startAfterDocument(startAfter);
    }

    final snapshot = await query.get().timeout(_timeout);
    final students = snapshot.docs
        .map((doc) => StudentModel.fromMap(doc.id, doc.data()))
        .map(_normalizeStudent)
        .toList(growable: false);

    return FirestorePage(
      items: students,
      lastDocument: snapshot.docs.isEmpty ? startAfter : snapshot.docs.last,
      hasMore: snapshot.docs.length == limit,
    );
  }

  Future<StudentModel?> getStudentById(String studentId) async {
    if (studentId.trim().isEmpty) return null;

    final doc = await studentsRef.doc(studentId).get().timeout(_timeout);
    if (!doc.exists) return null;

    return _normalizeStudent(StudentModel.fromMap(doc.id, doc.data() ?? {}));
  }

  Stream<QuerySnapshot<Map<String, dynamic>>> feesStream() {
    return feeTransactionsRef.snapshots();
  }

  Stream<QuerySnapshot<Map<String, dynamic>>> expensesStream() {
    return expensesRef.snapshots();
  }

  Stream<List<StudentModel>> dashboardStudentsPreviewStream({int limit = 25}) {
    return studentsRef
        .where('isDeleted', isEqualTo: false)
        .orderBy('nextDueDate')
        .limit(limit)
        .snapshots()
        .map((snapshot) {
      return snapshot.docs
          .map((doc) => StudentModel.fromMap(doc.id, doc.data()))
          .map(_normalizeStudent)
          .toList();
    });
  }

  Stream<List<Map<String, dynamic>>> feeHistoryStream() {
    return feeTransactionsRef
        .orderBy('createdAt', descending: true)
        .snapshots()
        .map((snapshot) {
      return snapshot.docs.map((doc) {
        final data = Map<String, dynamic>.from(doc.data());
        data['id'] = doc.id;
        return data;
      }).toList();
    });
  }

  Future<FirestorePage<Map<String, dynamic>>> getFeeHistoryPage({
    int limit = 25,
    DocumentSnapshot<Map<String, dynamic>>? startAfter,
  }) async {
    Query<Map<String, dynamic>> query =
        feeTransactionsRef.orderBy('createdAt', descending: true).limit(limit);

    if (startAfter != null) {
      query = query.startAfterDocument(startAfter);
    }

    final snapshot = await query.get().timeout(_timeout);
    final items = snapshot.docs.map((doc) {
      final data = Map<String, dynamic>.from(doc.data());
      data['id'] = doc.id;
      return data;
    }).toList(growable: false);

    return FirestorePage(
      items: items,
      lastDocument: snapshot.docs.isEmpty ? startAfter : snapshot.docs.last,
      hasMore: snapshot.docs.length == limit,
    );
  }

  Stream<List<Map<String, dynamic>>> expenseHistoryStream() {
    return expensesRef
        .orderBy('createdAt', descending: true)
        .snapshots()
        .map((snapshot) {
      return snapshot.docs.map((doc) {
        final data = Map<String, dynamic>.from(doc.data());
        data['id'] = doc.id;
        return data;
      }).toList();
    });
  }

  Future<FirestorePage<Map<String, dynamic>>> getStudentFeeHistoryPage({
    required String studentId,
    int limit = 20,
    DocumentSnapshot<Map<String, dynamic>>? startAfter,
    String? receiptStatus,
    DateTime? month,
  }) async {
    final cleanStudentId = studentId.trim();

    if (cleanStudentId.isEmpty) {
      throw ArgumentError.value(
        studentId,
        'studentId',
        'Cannot be empty',
      );
    }

    Query<Map<String, dynamic>> query = feeTransactionsRef.where(
      'studentId',
      isEqualTo: cleanStudentId,
    );

    final cleanStatus = receiptStatus?.trim().toLowerCase();

    if (cleanStatus != null && cleanStatus.isNotEmpty && cleanStatus != 'all') {
      query = query.where(
        'receiptStatus',
        isEqualTo: cleanStatus,
      );
    }

    if (month != null) {
      final start = DateTime.utc(
        month.year,
        month.month,
        1,
      );

      final end = DateTime.utc(
        month.year,
        month.month + 1,
        1,
      );

      query = query
          .where(
            'paymentDate',
            isGreaterThanOrEqualTo: start.toIso8601String(),
          )
          .where(
            'paymentDate',
            isLessThan: end.toIso8601String(),
          )
          .orderBy(
            'paymentDate',
            descending: true,
          );
    } else {
      query = query.orderBy(
        'createdAt',
        descending: true,
      );
    }

    query = query.limit(limit);

    if (startAfter != null) {
      query = query.startAfterDocument(startAfter);
    }

    final snapshot = await query.get().timeout(_timeout);

    final items = snapshot.docs.map((doc) {
      final data = Map<String, dynamic>.from(doc.data());
      data['id'] = doc.id;
      return data;
    }).toList(growable: false);

    return FirestorePage(
      items: items,
      lastDocument: snapshot.docs.isEmpty ? startAfter : snapshot.docs.last,
      hasMore: snapshot.docs.length == limit,
    );
  }

  Future<FirestorePage<Map<String, dynamic>>> getExpenseHistoryPage({
    int limit = 25,
    DocumentSnapshot<Map<String, dynamic>>? startAfter,
  }) async {
    Query<Map<String, dynamic>> query =
        expensesRef.orderBy('createdAt', descending: true).limit(limit);

    if (startAfter != null) {
      query = query.startAfterDocument(startAfter);
    }

    final snapshot = await query.get().timeout(_timeout);
    final items = snapshot.docs.map((doc) {
      final data = Map<String, dynamic>.from(doc.data());
      data['id'] = doc.id;
      return data;
    }).toList(growable: false);

    return FirestorePage(
      items: items,
      lastDocument: snapshot.docs.isEmpty ? startAfter : snapshot.docs.last,
      hasMore: snapshot.docs.length == limit,
    );
  }

  Future<List<Map<String, dynamic>>> getExpenseHistoryList() async {
    final snapshot = await expensesRef
        .orderBy('createdAt', descending: true)
        .get()
        .timeout(_timeout);

    return snapshot.docs.map((doc) {
      final data = Map<String, dynamic>.from(doc.data());
      data['id'] = doc.id;
      return data;
    }).toList();
  }

  Future<void> saveUserProfile({
    String? libraryName,
    String? libraryOwnerName,
    String? ownerName,
    String? phone,
    String? userId,
    String? country,
    String? state,
    String? district,
    String? town,
  }) async {
    try {
      final user = _auth.currentUser;
      if (user == null) return;

      await _ensureBaseDocuments(
        libraryName: libraryName,
        ownerName: ownerName ?? libraryOwnerName ?? user.displayName ?? '',
        phone: phone ?? user.phoneNumber ?? '',
        email: user.email ?? '',
      );

      final batch = _firestore.batch();

      batch.set(
        ownerDoc,
        {
          'uid': user.uid,
          'updatedAt': FieldValue.serverTimestamp(),
        },
        SetOptions(merge: true),
      );

      batch.set(
        profileDoc,
        {
          'uid': user.uid,
          'libraryName': libraryName ?? '',
          'libraryOwnerName': libraryOwnerName ?? '',
          'ownerName': ownerName ?? user.displayName ?? '',
          'email': user.email ?? '',
          'emailLower': (user.email ?? '').toLowerCase(),
          'phone': phone ?? user.phoneNumber ?? '',
          'userId': userId ?? '',
          'userIdLower': (userId ?? '').toLowerCase(),
          'address': {
            'country': country ?? '',
            'state': state ?? '',
            'district': district ?? '',
            'town': town ?? '',
          },
          'updatedAt': FieldValue.serverTimestamp(),
        },
        SetOptions(merge: true),
      );

      batch.set(
        libraryDoc,
        {
          'libraryId': libraryId,
          'ownerUid': user.uid,
          'libraryName': libraryName ?? '',
          'libraryOwnerName': libraryOwnerName ?? '',
          'ownerName': ownerName ?? user.displayName ?? '',
          'updatedAt': FieldValue.serverTimestamp(),
        },
        SetOptions(merge: true),
      );

      batch.set(
        dashboardStatsDoc,
        {
          'libraryName': libraryName ?? 'My Library',
          'ownerName': ownerName ?? libraryOwnerName ?? user.displayName ?? '',
          'updatedAt': FieldValue.serverTimestamp(),
        },
        SetOptions(merge: true),
      );

      await SafeFirestoreWriteService.instance
          .commitGuardedBatch(batch)
          .timeout(_timeout);
    } on FirebaseException catch (e) {
      throw Exception(friendlyErrorMessage(e));
    } on TimeoutException {
      throw Exception('Profile save timeout');
    } catch (e) {
      throw Exception(
          friendlyErrorMessage(e, fallback: 'Failed to save profile.'));
    }
  }

  Future<void> updateLibraryVerificationStatus({
    bool? emailVerified,
    bool? phoneVerified,
    bool? isLibrarySetupComplete,
  }) async {
    try {
      final data = {
        if (emailVerified != null) 'emailVerified': emailVerified,
        if (phoneVerified != null) 'phoneVerified': phoneVerified,
        if (isLibrarySetupComplete != null)
          'isLibrarySetupComplete': isLibrarySetupComplete,
        'updatedAt': FieldValue.serverTimestamp(),
      };

      final batch = _firestore.batch();
      batch.set(profileDoc, data, SetOptions(merge: true));
      batch.set(libraryDoc, data, SetOptions(merge: true));

      await SafeFirestoreWriteService.instance
          .commitGuardedBatch(batch)
          .timeout(_timeout);
    } catch (e) {
      throw Exception(friendlyErrorMessage(e,
          fallback: 'Verification status update failed.'));
    }
  }

  Future<bool> isSeatIdAvailable(String seatId, {String? excludeId}) async {
    final normalized = seatId.trim().toLowerCase();
    if (normalized.isEmpty) return false;

    final snapshot = await studentsRef
        .where('seatIdLower', isEqualTo: normalized)
        .limit(2)
        .get()
        .timeout(_timeout);

    if (snapshot.docs.isEmpty) return true;

    if (excludeId != null &&
        snapshot.docs.length == 1 &&
        snapshot.docs.first.id == excludeId) {
      return true;
    }

    return false;
  }

  Future<void> addStudent(StudentModel student) async {
    try {
      final trustedNow = await TrustedTimeService.instance.requireFreshUtc();
      final docRef = studentsRef.doc();
      final data = student.toMapForCreate();

      final seatId = (data['seatId'] ?? student.seatId).toString().trim();
      final roomId = (data['roomId'] ?? '').toString().trim();
      final seatDocId = _seatDocIdFromData(data);

      final isBooked = _isBookedType(student.studentType);
      final cycleFee = _money(student.feeAmount);
      final paidAtAdd = _money(student.totalPaid);
      final firstCyclePaid = paidAtAdd > cycleFee ? cycleFee : paidAtAdd;
      final initialAdvance =
          paidAtAdd > cycleFee ? _money(paidAtAdd - cycleFee) : 0.0;
      final pendingAmount = isBooked ? _money(cycleFee - firstCyclePaid) : 0.0;
      final newSeatStatus = pendingAmount > 0 ? 'pending' : 'paid';

      final joinDate =
          _parseDisplayDate(student.joinDate) ?? trustedUtcDate(trustedNow);
      final validity = student.validityDays <= 0 ? 30 : student.validityDays;
      final dueDate = joinDate.add(Duration(days: validity));

      if (isBooked && seatDocId.isEmpty) {
        throw Exception('Please select a seat.');
      }

      data['id'] = docRef.id;
      data['ownerUid'] = ownerId;
      data['libraryId'] = libraryId;
      data['seatIdLower'] = seatId.toLowerCase();
      data['studentNameLower'] = student.studentName.trim().toLowerCase();
      data['phoneNumberSearch'] = student.phoneNumber.trim();

      data['feeAmount'] = cycleFee;
      data['currentCycleFee'] = cycleFee;
      data['validityDays'] = validity;
      data['dueDate'] = _formatDisplayDate(dueDate);
      data['dueDateKey'] = _dateKey(dueDate);
      data['nextDueDate'] = Timestamp.fromDate(dueDate);

      data['totalPaid'] = paidAtAdd;
      data['paidFee'] = paidAtAdd;
      data['advanceBalance'] = initialAdvance;

      data['pendingFee'] = pendingAmount;
      data['pendingAmount'] = pendingAmount;
      data['totalPending'] = pendingAmount;

      data['overdueDays'] = 0;
      data['feeStatus'] = pendingAmount > 0 ? 'pending' : 'paid';
      data['isPending'] = pendingAmount > 0;

      data['createdAt'] = FieldValue.serverTimestamp();
      data['updatedAt'] = FieldValue.serverTimestamp();
      data['isDeleted'] = false;

      final shiftId = (data['shiftId'] ?? student.shiftId).toString().trim();
      if (isBooked && shiftId.isEmpty) {
        throw Exception('Please assign a shift.');
      }
      final creationResult = await SeatAssignmentService(firestore: _firestore)
          .createStudentWithEntitlement(
            ownerUid: ownerId,
            libraryId: libraryId,
            studentRef: docRef,
            studentData: data,
            assignment: isBooked
                ? SeatAssignmentDraft(seatId: seatDocId, shiftId: shiftId)
                : null,
            writeExistingBusinessData: (transaction, context) {
              final finalRoomId =
                  (context.studentData['roomId'] ?? roomId).toString().trim();
              if (context.physicalSeatBecameOccupied &&
                  finalRoomId.isNotEmpty) {
                transaction.set(
                  roomsRef.doc(finalRoomId),
                  _roomStatsUpdate(
                      oldStatus: 'empty', newStatus: newSeatStatus),
                  SetOptions(merge: true),
                );
              }
              transaction.set(
                dashboardStatsDoc,
                {
                  'studentCount': FieldValue.increment(1),
                  'totalStudents': FieldValue.increment(1),
                  'activeStudents': FieldValue.increment(isBooked ? 1 : 0),
                  'availableSeats': FieldValue.increment(
                    context.physicalSeatBecameOccupied ? -1 : 0,
                  ),
                  'pending': FieldValue.increment(pendingAmount),
                  'totalFee': FieldValue.increment(isBooked ? cycleFee : 0),
                  'updatedAt': FieldValue.serverTimestamp(),
                },
                SetOptions(merge: true),
              );
            },
          )
          .timeout(_timeout);

      await _logActivity(
        action: 'create',
        module: 'students',
        recordId: docRef.id,
        data: {
          'studentName': student.studentName,
          'seatDocId': seatDocId,
        },
      );

      if (creationResult.assignmentId.isNotEmpty) {
        OwnerDataChangeNotifier.instance.notifySeatAssignmentChanged(
          ownerUid: ownerId,
          studentId: docRef.id,
          seatId: seatDocId,
          shiftId: shiftId,
          changeId: 'student-create:${docRef.id}',
        );
      } else {
        OwnerDataChangeNotifier.instance.notifyStudentChanged(
          ownerUid: ownerId,
          studentId: docRef.id,
        );
      }
    } on FirebaseException catch (e) {
      throw Exception(friendlyErrorMessage(e));
    } on TimeoutException {
      throw Exception(
          'Student save timed out. Please check your internet connection and try again.');
    } catch (e) {
      throw Exception(friendlyErrorMessage(e, fallback: 'Save failed.'));
    }
  }

  Future<List<StudentModel>> getStudentsOnce() async {
    try {
      final snapshot = await studentsRef
          .orderBy('createdAt', descending: true)
          .get()
          .timeout(_timeout);

      final students = snapshot.docs
          .map((doc) => StudentModel.fromMap(doc.id, doc.data()))
          .map(_normalizeStudent)
          .toList();

      students.sort((a, b) => b.sortTime.compareTo(a.sortTime));
      return students;
    } on FirebaseException catch (e) {
      throw Exception(friendlyErrorMessage(e));
    } on TimeoutException {
      throw Exception('Students load timeout');
    } catch (e) {
      throw Exception(
          friendlyErrorMessage(e, fallback: 'Failed to load students.'));
    }
  }

  Future<List<StudentModel>> getStudentsList() async {
    return getStudentsOnce();
  }

  Future<void> updateStudent(StudentModel student) async {
    try {
      final newData = student.toMapForUpdate();
      final newSeatId = (newData['seatId'] ?? student.seatId).toString().trim();
      final newSeatDocId = _seatDocIdFromData(newData);
      final newType = student.studentType.trim().toLowerCase();
      final isBooked = _isBookedType(student.studentType);

      final studentRef = studentsRef.doc(student.id);
      final oldDoc = await studentRef.get().timeout(_timeout);
      if (!oldDoc.exists) {
        throw Exception('Student not found');
      }

      final oldData = oldDoc.data() ?? {};
      final oldPending = _numToDouble(oldData['pendingFee']);
      final oldIsPending = oldData['isPending'] == true || oldPending > 0;
      final newPending = oldPending;
      final newStatus = oldIsPending ? 'pending' : 'paid';
      final oldFee = _numToDouble(oldData['feeAmount']);
      final oldType = (oldData['studentType'] ?? '').toString().toLowerCase();
      final oldRoomId = (oldData['roomId'] ?? '').toString();

      newData['seatIdLower'] = newSeatId.toLowerCase();
      newData['studentNameLower'] = student.studentName.trim().toLowerCase();
      newData['phoneNumberSearch'] = student.phoneNumber.trim();
      final shiftId =
          (newData['shiftId'] ?? oldData['shiftId'] ?? '').toString().trim();
      if (shiftId.isNotEmpty) {
        final shiftSnapshot =
            await shiftsRef.doc(shiftId).get().timeout(_timeout);
        final shiftDefault =
            ShiftFeeDefaults.fromMap(shiftSnapshot.data() ?? {}).monthlyFee;
        newData['feeMode'] = resolveStudentFeeMode(
          studentFeeAmount: student.feeAmount,
          shiftDefaultMonthlyFee: shiftDefault,
        );
      }
      const protectedCurrentCycleFields = <String>[
        'currentCycleFee',
        'pendingAmount',
        'totalPending',
        'nextDueDate',
        'dueDate',
        'dueDateKey',
        'validityDays',
        'paidFee',
        'totalPaid',
        'initialPaid',
        'advanceBalance',
        'walletBalance',
        'lastBillingCycleKey',
        'lastCycleFeeAdded',
        'lastWalletAdjusted',
        'lastBillingProcessedAt',
      ];
      for (final field in protectedCurrentCycleFields) {
        if (oldData.containsKey(field)) {
          newData[field] = oldData[field];
        } else {
          newData.remove(field);
        }
      }
      newData['pendingFee'] = newPending;
      newData['overdueDays'] = 0;
      newData['feeStatus'] =
          (oldData['feeStatus'] ?? (oldIsPending ? 'pending' : 'paid'))
              .toString();
      newData['isPending'] = oldIsPending;
      newData['updatedAt'] = FieldValue.serverTimestamp();

      if (isBooked && (newSeatDocId.isEmpty || shiftId.isEmpty)) {
        throw Exception('Please select a Seat and active Shift.');
      }
      await SeatAssignmentService(firestore: _firestore)
          .changeStudentAssignment(
            ownerUid: ownerId,
            libraryId: libraryId,
            studentId: student.id,
            newAssignment: isBooked
                ? SeatAssignmentDraft(seatId: newSeatDocId, shiftId: shiftId)
                : null,
            studentAssignmentPatch: newData,
            writeExistingBusinessData: (transaction, context) {
              if (context.oldSeatBecameVacant && oldRoomId.isNotEmpty) {
                transaction.set(
                  roomsRef.doc(oldRoomId),
                  _roomStatsUpdate(oldStatus: 'occupied', newStatus: 'empty'),
                  SetOptions(merge: true),
                );
              }
              if (context.newSeatBecameOccupied &&
                  context.newRoomId.isNotEmpty) {
                transaction.set(
                  roomsRef.doc(context.newRoomId),
                  _roomStatsUpdate(oldStatus: 'empty', newStatus: newStatus),
                  SetOptions(merge: true),
                );
              }
              transaction.set(
                dashboardStatsDoc,
                {
                  'pending': FieldValue.increment(0),
                  'totalFee': FieldValue.increment(student.feeAmount - oldFee),
                  'activeStudents': FieldValue.increment(
                    (newType == oldType)
                        ? 0
                        : _isBookedType(newType)
                            ? 1
                            : -1,
                  ),
                  'availableSeats': FieldValue.increment(
                    (context.oldSeatBecameVacant ? 1 : 0) -
                        (context.newSeatBecameOccupied ? 1 : 0),
                  ),
                  'updatedAt': FieldValue.serverTimestamp(),
                },
                SetOptions(merge: true),
              );
            },
          )
          .timeout(_timeout);

      await _logActivity(
        action: 'update',
        module: 'students',
        recordId: student.id,
        data: {'studentName': student.studentName},
      );
      OwnerDataChangeNotifier.instance.notifySeatAssignmentChanged(
        ownerUid: ownerId,
        studentId: student.id,
        seatId: newSeatDocId,
        shiftId: shiftId,
        changeId:
            'student-update:${student.id}:${DateTime.now().microsecondsSinceEpoch}',
      );
    } on FirebaseException catch (e) {
      throw Exception(friendlyErrorMessage(e));
    } on TimeoutException {
      throw Exception('Update timeout');
    } catch (e) {
      throw Exception(friendlyErrorMessage(e, fallback: 'Update failed.'));
    }
  }

  Future<void> deleteStudent(String id) async {
    try {
      final doc = await studentsRef.doc(id).get().timeout(_timeout);
      if (!doc.exists) return;

      final data = doc.data() ?? {};
      final pending = _numToDouble(data['pendingFee']);
      final feeAmount = _numToDouble(data['feeAmount']);
      final type = (data['studentType'] ?? '').toString();
      final isBooked = _isBookedType(type);
      final roomId = (data['roomId'] ?? '').toString();
      await SeatAssignmentService(firestore: _firestore)
          .changeStudentAssignment(
            ownerUid: ownerId,
            libraryId: libraryId,
            studentId: id,
            newAssignment: null,
            studentAssignmentPatch: const <String, dynamic>{},
            releaseReason: 'student_deleted',
            deleteStudentDocument: true,
            writeExistingBusinessData: (transaction, context) {
              transaction.set(deletedRecordsRef.doc(id), {
                ...context.studentData,
                'originalId': id,
                'module': 'students',
                'deletedAt': FieldValue.serverTimestamp(),
              });
              if (context.oldSeatBecameVacant && roomId.isNotEmpty) {
                transaction.set(
                  roomsRef.doc(roomId),
                  _roomStatsUpdate(oldStatus: 'occupied', newStatus: 'empty'),
                  SetOptions(merge: true),
                );
              }
              transaction.set(
                dashboardStatsDoc,
                {
                  'studentCount': FieldValue.increment(-1),
                  'totalStudents': FieldValue.increment(-1),
                  'activeStudents': FieldValue.increment(isBooked ? -1 : 0),
                  'availableSeats':
                      FieldValue.increment(context.oldSeatBecameVacant ? 1 : 0),
                  'pending': FieldValue.increment(-pending),
                  'totalFee': FieldValue.increment(isBooked ? -feeAmount : 0),
                  'updatedAt': FieldValue.serverTimestamp(),
                },
                SetOptions(merge: true),
              );
            },
          )
          .timeout(_timeout);

      await _logActivity(
        action: 'delete',
        module: 'students',
        recordId: id,
        data: {'studentName': data['studentName'] ?? ''},
      );
      OwnerDataChangeNotifier.instance.notifySeatAssignmentChanged(
        ownerUid: ownerId,
        studentId: id,
        seatId: (data['seatDocId'] ?? '').toString(),
        shiftId: (data['shiftId'] ?? '').toString(),
        changeId: 'student-delete:$id',
      );
    } on FirebaseException catch (e) {
      throw Exception(friendlyErrorMessage(e));
    } on TimeoutException {
      throw Exception('Delete timeout');
    } catch (e) {
      throw Exception(friendlyErrorMessage(e, fallback: 'Delete failed.'));
    }
  }

  Future<StudentRestoreResult> restoreStudent(String id) async {
    try {
      final result = await SeatAssignmentService(firestore: _firestore)
          .restoreStudentWithEntitlement(
            ownerUid: ownerId,
            libraryId: libraryId,
            studentId: id,
            writeExistingBusinessData: (transaction, context) {
              final data = context.studentData;
              final pending = _numToDouble(data['pendingFee']);
              final feeAmount = _numToDouble(data['feeAmount']);
              final isBooked = _isBookedType(
                (data['studentType'] ?? '').toString(),
              );
              if (context.physicalSeatBecameOccupied &&
                  context.roomId.isNotEmpty) {
                transaction.set(
                  roomsRef.doc(context.roomId),
                  _roomStatsUpdate(oldStatus: 'empty', newStatus: 'occupied'),
                  SetOptions(merge: true),
                );
              }
              transaction.set(
                dashboardStatsDoc,
                {
                  'studentCount': FieldValue.increment(1),
                  'totalStudents': FieldValue.increment(1),
                  'activeStudents': FieldValue.increment(isBooked ? 1 : 0),
                  'availableSeats': FieldValue.increment(
                    context.physicalSeatBecameOccupied ? -1 : 0,
                  ),
                  'pending': FieldValue.increment(pending),
                  'totalFee': FieldValue.increment(isBooked ? feeAmount : 0),
                  'updatedAt': FieldValue.serverTimestamp(),
                },
                SetOptions(merge: true),
              );
            },
          )
          .timeout(_timeout);
      if (result.status == StudentRestoreStatus.alreadyRestored) {
        return result;
      }
      await _logActivity(
        action: 'restore',
        module: 'students',
        recordId: id,
        data: {
          'assignmentRestored':
              result.status == StudentRestoreStatus.restoredWithAssignment,
          'reassignmentRequired': result.reassignmentRequired,
        },
      );
      OwnerDataChangeNotifier.instance.notifySeatAssignmentChanged(
        ownerUid: ownerId,
        studentId: id,
        seatId: '',
        shiftId: '',
        changeId: 'student-restore:$id:${result.status.name}',
      );
      return result;
    } on FirebaseException catch (error) {
      throw Exception(friendlyErrorMessage(error));
    } on TimeoutException {
      throw Exception('Student restore timeout');
    } catch (error) {
      throw Exception(
        friendlyErrorMessage(error, fallback: 'Student restore failed.'),
      );
    }
  }

  FeePaymentCreateResult _reconstructFeePaymentResult(
    String paymentId,
    Map<String, dynamic> stored,
  ) {
    final committed = FeePaymentStoredResultData.fromMap(stored);
    return FeePaymentCreateResult(
      studentId: committed.studentId,
      updatedStudent: _normalizeStudent(
        StudentModel.fromMap(
          committed.studentId,
          committed.resultStudentData,
        ),
      ),
      feeTransactionId: paymentId,
      cashAmount: committed.cashAmount,
      walletUsed: committed.walletUsed,
      remainingPending: committed.remainingPending,
      outcome: FeePaymentCreateOutcome.alreadyCommitted,
    );
  }

  Future<FeePaymentCreateResult> addFee({
    required String paymentId,
    required StudentModel student,
    required double amount,
    bool allowAdvance = false,
    double walletAmountToUse = 0,
  }) async {
    try {
      validateFeePaymentId(paymentId);

      if (student.studentType.trim().toLowerCase() == 'demo') {
        throw Exception('Fee payment is not allowed for demo students.');
      }

      final cashAmount = _money(amount);
      final requestedWalletUse = _money(walletAmountToUse);

      if (cashAmount <= 0 && requestedWalletUse <= 0) {
        throw Exception('Amount or wallet amount must be greater than 0.');
      }

      final immutableIdentity = FeePaymentImmutableIdentity.fromRequest(
        paymentId: paymentId,
        ownerUid: ownerId,
        libraryId: libraryId,
        studentId: student.id,
        requestedCashAmount: cashAmount,
        requestedWalletAmount: requestedWalletUse,
        allowAdvance: allowAdvance,
      );
      final studentRef = studentsRef.doc(student.id);
      final feeRef = feeTransactionsRef.doc(paymentId);
      final libraryRef = _firestore
          .collection('users')
          .doc(ownerId)
          .collection('libraries')
          .doc(libraryId);
      final trustedNow = await TrustedTimeService.instance.requireFreshUtc();
      final receiptYear = trustedNow.year;

      final result = await SafeFirestoreWriteService.instance
          .runGuardedTransaction(_firestore, (transaction) async {
        final existingFeeSnap = await transaction.get(feeRef);
        if (existingFeeSnap.exists) {
          final stored = existingFeeSnap.data() ?? <String, dynamic>{};
          immutableIdentity.validateReplay(stored);
          return _reconstructFeePaymentResult(paymentId, stored);
        }

        final freshSnap = await transaction.get(studentRef);
        if (!freshSnap.exists) throw Exception('Student not found');

        final data = freshSnap.data() ?? {};
        final librarySnap = await transaction.get(libraryRef);

        if (!librarySnap.exists) {
          throw Exception('Library profile not found');
        }

        final libraryData = librarySnap.data() ?? <String, dynamic>{};

        final libraryName =
            (libraryData['libraryName'] ?? '').toString().trim();

        if (libraryName.isEmpty) {
          throw Exception('Library name is not configured');
        }

        if ((data['ownerUid'] ?? '') != ownerId ||
            (data['libraryId'] ?? '') != libraryId) {
          throw Exception('Invalid student ownership');
        }

        final freshStudent = StudentModel.fromMap(freshSnap.id, data);
        final receiptCounterSnap = await transaction.get(receiptCounterRef);

        final previousReceiptNumber = receiptCounterSnap.exists
            ? ((receiptCounterSnap.data()?['lastNumber'] as num?)?.toInt() ?? 0)
            : 0;

        final receiptSequence = previousReceiptNumber + 1;

        final receiptNumber =
            'RCPT-$receiptYear-${receiptSequence.toString().padLeft(6, '0')}';
        transaction.set(
          receiptCounterRef,
          {
            'ownerUid': ownerId,
            'libraryId': libraryId,
            'lastNumber': receiptSequence,
            'updatedAt': FieldValue.serverTimestamp(),
          },
          SetOptions(merge: true),
        );

        final oldAdvance = _money(freshStudent.advanceBalance);
        final feeAmount = _money(freshStudent.feeAmount);
        final validity =
            freshStudent.validityDays <= 0 ? 30 : freshStudent.validityDays;
        final oldDueDate = _safeDueDateFromStudent(freshStudent, trustedNow);

        double oldPending = _money(freshStudent.pendingFee);
        var currentCycleFee = _money(freshStudent.currentCycleFee);
        var generatedDueCycle = false;

        if (oldPending <= 0) {
          if (isDueAt(
            dueDate: oldDueDate,
            trustedNowUtc: trustedNow,
          )) {
            oldPending = feeAmount;
            currentCycleFee = feeAmount;
            generatedDueCycle = true;
          }
        }

        final payment = calculateFeePayment(
          pendingFee: oldPending,
          advanceBalance: oldAdvance,
          cashAmount: cashAmount,
          requestedWalletAmount: requestedWalletUse,
          allowAdvance: allowAdvance,
        );
        final walletUsed = payment.walletUsed;
        final newPending = payment.remainingFee;
        final newAdvance = payment.walletBalanceAfter;
        final newTotalPaid =
            _money(freshStudent.totalPaid + payment.totalPaidIncrement);
        final paymentStatus = payment.paymentStatus;
        final transactionFinancialFields = buildFeePaymentFinancialRecord(
          calculation: payment,
          totalPaidAfter: newTotalPaid,
        );

        final fullyPaid = newPending <= 0;

        final isDueNow = isDueAt(
          dueDate: oldDueDate,
          trustedNowUtc: trustedNow,
        );

// Due date sirf tab aage jayegi jab student actually due ho
        final newDueDate = fullyPaid && isDueNow
            ? oldDueDate.add(Duration(days: validity))
            : oldDueDate;

        final studentUpdateData = <String, dynamic>{
          'totalPaid': newTotalPaid,
          'paidFee': newTotalPaid,
          'advanceBalance': newAdvance,
          'pendingFee': newPending,
          'beforePending': oldPending,
          'beforeDueDate': _formatDisplayDate(oldDueDate),
          'cashAmount': cashAmount,
          'walletUsed': walletUsed,
          'remainingPending': newPending,
          'pendingAmount': newPending,
          'totalPending': newPending,
          'feeStatus': fullyPaid ? 'paid' : 'pending',
          'isPending': !fullyPaid,

          // Payment time par due date aage nahi badhegi.
          'dueDate': _formatDisplayDate(newDueDate),
          'dueDateKey': _dateKey(newDueDate),
          'nextDueDate': Timestamp.fromDate(newDueDate),
          'lastFeeTransactionId': paymentId,
          if (generatedDueCycle) 'currentCycleFee': currentCycleFee,
        };
        final resultStudentData = <String, dynamic>{
          ...data,
          ...studentUpdateData,
        };

        transaction.update(studentRef, {
          ...studentUpdateData,
          'updatedAt': FieldValue.serverTimestamp(),
        });

        if (freshStudent.seatDocId.trim().isNotEmpty &&
            !_usesAuthoritativeSeatAssignment(data)) {
          transaction.set(
            seatsRef.doc(freshStudent.seatDocId.trim()),
            {
              'pendingFee': newPending,
              'totalPending': newPending,
              'paidFee': newTotalPaid,
              'status': fullyPaid ? 'paid' : 'pending',
              'feeStatus': fullyPaid ? 'Paid' : 'Pending',
              'updatedAt': FieldValue.serverTimestamp(),
            },
            SetOptions(merge: true),
          );
        }

        transaction.set(feeRef, {
          ...immutableIdentity.toMap(),
          'id': paymentId,
          'studentName': freshStudent.studentName,
          'studentCode': freshStudent.studentCode,
          'fatherName': freshStudent.fatherName,
          'phoneNumber': freshStudent.phoneNumber,
          'seatId': freshStudent.seatId,
          'studentType': freshStudent.studentType,
          ...transactionFinancialFields,
          'feeAmount': currentCycleFee,
          'validityDays': validity,
          'beforeDueDate': _formatDisplayDate(oldDueDate),
          'nextDueDate': _formatDisplayDate(newDueDate),
          'dueDate': _formatDisplayDate(newDueDate),
          'paymentDate': trustedNow.toIso8601String(),
          'paymentStatus': paymentStatus,
          'feeStatusAfter': fullyPaid ? 'paid' : 'pending',
          'isPendingAfter': !fullyPaid,
          'seatDocId': freshStudent.seatDocId,
          'seatStatusAfter': fullyPaid ? 'paid' : 'pending',
          'resultStudentData': resultStudentData,
          'createdAt': FieldValue.serverTimestamp(),
          'receiptStatus': payment.addedToWallet > 0
              ? 'advance'
              : newPending > 0
                  ? 'partial'
                  : 'paid',
          'receiptNumber': receiptNumber,
          'receiptSnapshot': {
            'studentId': freshStudent.id,
            'studentCode': freshStudent.studentCode,
            'studentName': freshStudent.studentName,
            'fatherName': freshStudent.fatherName,
            'phoneNumber': freshStudent.phoneNumber,
            'receiptNumber': receiptNumber,
            'paymentId': paymentId,
            'paymentDate': trustedNow.toIso8601String(),
            'paymentTime': trustedNow.toIso8601String(),
            'paymentMethod': _receiptPaymentMethod(
              cashAmount: cashAmount,
              walletUsed: walletUsed,
              advanceAdded: payment.addedToWallet,
            ),
            'shiftName': freshStudent.shiftName,
            'shiftStartTime': freshStudent.shiftStartTime,
            'shiftEndTime': freshStudent.shiftEndTime,
            'roomName': freshStudent.roomName,
            'seatId': freshStudent.seatId,
            'cycleFee': currentCycleFee,
            'pendingBefore': oldPending,
            'cashReceived': payment.cashReceived,
            'walletUsed': walletUsed,
            'amountApplied': payment.totalAppliedToFee,
            'advanceAdded': payment.addedToWallet,
            'pendingAfter': newPending,
            'walletBalanceAfter': newAdvance,
            'totalPaidAfter': newTotalPaid,
            'nextDueDate': _formatDisplayDate(newDueDate),
            'paymentStatus': paymentStatus,
            'libraryId': libraryId,
            'ownerUid': ownerId,
            'libraryName': libraryName,
            'collectedBy': (data['collectedBy'] ?? '').toString(),
          },
        });

        transaction.set(
          dashboardStatsDoc,
          {
            'revenue': FieldValue.increment(cashAmount),
            'earning': FieldValue.increment(cashAmount),
            'pending': FieldValue.increment(newPending - oldPending),
            'updatedAt': FieldValue.serverTimestamp(),
          },
          SetOptions(merge: true),
        );

        return FeePaymentCreateResult(
          studentId: freshStudent.id,
          updatedStudent: _normalizeStudent(
            StudentModel.fromMap(
              freshSnap.id,
              resultStudentData,
            ),
          ),
          feeTransactionId: paymentId,
          cashAmount: cashAmount,
          walletUsed: walletUsed,
          remainingPending: newPending,
          outcome: FeePaymentCreateOutcome.created,
        );
      }).timeout(_timeout);

      await runFeePaymentCreatedSideEffects(
        outcome: result.outcome,
        logActivity: () => _logActivity(
          action: 'create',
          module: 'fee_transactions',
          recordId: paymentId,
          data: {
            'studentName': student.studentName,
            'amount': amount,
            'walletAmountToUse': walletAmountToUse,
          },
        ),
        notifyOwnerDataChanged: () =>
            OwnerDataChangeNotifier.instance.notifyFeePaymentRecorded(
          ownerUid: ownerId,
          studentId: result.studentId,
          feeTransactionId: result.feeTransactionId,
          updatedStudent: result.updatedStudent,
        ),
      );

      return result;
    } on InvalidFeePaymentIdException {
      rethrow;
    } on FeePaymentIdempotencyConflictException {
      rethrow;
    } on FeePaymentStoredResultException {
      rethrow;
    } on FirebaseException catch (e) {
      throw Exception(friendlyErrorMessage(e));
    } on TimeoutException {
      throw Exception('Fee payment timeout');
    } catch (e) {
      throw Exception(
          friendlyErrorMessage(e, fallback: 'Failed to record fee payment.'));
    }
  }

  Future<int> processDueStudents({
    int limit = 40,
    String? expectedOwnerUid,
  }) async {
    final scopedOwnerUid = ownerId;
    if (expectedOwnerUid != null && expectedOwnerUid != scopedOwnerUid) {
      throw StateError('Owner session changed before due processing started.');
    }

    final inFlight = _inFlightDueProcess;
    if (inFlight != null && _inFlightDueProcessOwnerUid == scopedOwnerUid) {
      return inFlight;
    }

    late final Future<int> tracked;
    tracked = _processDueStudentsInternal(
      scopedOwnerUid: scopedOwnerUid,
      limit: limit,
    ).whenComplete(() {
      if (identical(_inFlightDueProcess, tracked)) {
        _inFlightDueProcess = null;
        _inFlightDueProcessOwnerUid = null;
      }
    });
    _inFlightDueProcess = tracked;
    _inFlightDueProcessOwnerUid = scopedOwnerUid;
    return tracked;
  }

  Future<int> _processDueStudentsInternal({
    required String scopedOwnerUid,
    required int limit,
  }) async {
    const int maxPages = 25;
    final int pageLimit = limit.clamp(1, 100);

    final scopedLibraryDoc = _firestore
        .collection('users')
        .doc(scopedOwnerUid)
        .collection('libraries')
        .doc(libraryId);
    final scopedStudentsRef = scopedLibraryDoc.collection('students');
    final scopedSeatsRef = scopedLibraryDoc.collection('seats');
    final scopedDashboardStatsDoc =
        scopedLibraryDoc.collection('dashboard_stats').doc('current');

    void ensureOwnerSessionIsCurrent() {
      if (_auth.currentUser?.uid != scopedOwnerUid) {
        throw StateError('Owner session changed during due processing.');
      }
    }

    final trustedNow = await TrustedTimeService.instance.requireFreshUtc();
    ensureOwnerSessionIsCurrent();
    final today = trustedUtcDate(trustedNow);
    final todayKey = _dateKey(today);
    final cutoffTimestamp = Timestamp.fromDate(trustedNow);

    var walletAutoPayEnabled = false;
    try {
      final librarySnapshot =
          await scopedLibraryDoc.get().timeout(_timeout);
      walletAutoPayEnabled =
          walletAutoPayEnabledFromLibrary(librarySnapshot.data());
    } on FirebaseException {
      walletAutoPayEnabled = false;
    } on TimeoutException {
      walletAutoPayEnabled = false;
    }
    ensureOwnerSessionIsCurrent();

    DocumentSnapshot<Map<String, dynamic>>? cursor;
    int totalProcessed = 0;

    for (var page = 0; page < maxPages; page++) {
      ensureOwnerSessionIsCurrent();
      Query<Map<String, dynamic>> query = scopedStudentsRef
          .where('isDeleted', isEqualTo: false)
          .where('nextDueDate', isLessThanOrEqualTo: cutoffTimestamp)
          .orderBy('nextDueDate')
          .limit(pageLimit);
      if (cursor != null) {
        query = query.startAfterDocument(cursor);
      }

      final snapshot = await query.get().timeout(_timeout);
      ensureOwnerSessionIsCurrent();

      if (snapshot.docs.isEmpty) break;

      final batch = _firestore.batch();
      double pendingDelta = 0;
      int processedInBatch = 0;

      for (final doc in snapshot.docs) {
        final data = doc.data();
        final student = StudentModel.fromMap(doc.id, data);

        if (student.isDemo) continue;
        if (!_isBookedType(student.studentType)) continue;

        final dueDate = _parseDisplayDate(student.dueDate);
        if (dueDate == null) continue;

        final cleanDue = dueDateAsUtcDate(dueDate);
        if (cleanDue.isAfter(today)) continue;

        final oldPending = _money(student.pendingFee);
        final cycleKey = _dateKey(cleanDue);
        final lastBillingCycleKey =
            (data['lastBillingCycleKey'] ?? '').toString();

        if (isBillingCycleAlreadyProcessed(
          lastBillingCycleKey: lastBillingCycleKey,
          cycleKey: cycleKey,
        )) {
          continue;
        }

        final feeAmount = _money(student.feeAmount);
        final oldAdvance = _money(student.advanceBalance);
        final validity = student.validityDays <= 0 ? 30 : student.validityDays;

        if (feeAmount <= 0) continue;

        final dueCycle = calculateDueCyclePending(
          oldPending: oldPending,
          feeAmount: feeAmount,
          advanceBalance: oldAdvance,
          walletAutoPayEnabled: walletAutoPayEnabled,
        );
        final walletApplied = dueCycle.advanceApplied;
        final newAdvance = dueCycle.remainingAdvance;
        pendingDelta += dueCycle.dashboardPendingDelta;

        if (dueCycle.shouldAdvanceDueDate) {
          final newDueDate = cleanDue.add(Duration(days: validity));

          batch.update(doc.reference, {
            'advanceBalance': newAdvance,
            ...dueCycle.studentCycleFields,
            'feeStatus': 'paid',
            'isPending': false,
            'lastCycleFeeAdded': feeAmount,
            'lastWalletAdjusted': walletApplied,
            'lastBillingCycleKey': cycleKey,
            'dueDate': _formatDisplayDate(newDueDate),
            'dueDateKey': _dateKey(newDueDate),
            'nextDueDate': Timestamp.fromDate(newDueDate),
            'lastBillingProcessedAt': FieldValue.serverTimestamp(),
            'updatedAt': FieldValue.serverTimestamp(),
          });

          if (student.seatDocId.trim().isNotEmpty &&
              !_usesAuthoritativeSeatAssignment(data)) {
            batch.set(
              scopedSeatsRef.doc(student.seatDocId.trim()),
              {
                ...dueCycle.seatPendingMirrors,
                'status': 'paid',
                'feeStatus': 'Paid',
                'updatedAt': FieldValue.serverTimestamp(),
              },
              SetOptions(merge: true),
            );
          }
        } else {
          batch.update(doc.reference, {
            'advanceBalance': newAdvance,
            ...dueCycle.studentCycleFields,
            'feeStatus': 'pending',
            'isPending': true,
            'lastCycleFeeAdded': feeAmount,
            'lastWalletAdjusted': walletApplied,
            'lastBillingCycleKey': cycleKey,
            'dueDate': _formatDisplayDate(cleanDue),
            'dueDateKey': _dateKey(cleanDue),
            'nextDueDate': Timestamp.fromDate(cleanDue),
            'lastBillingProcessedAt': FieldValue.serverTimestamp(),
            'updatedAt': FieldValue.serverTimestamp(),
          });

          if (student.seatDocId.trim().isNotEmpty &&
              !_usesAuthoritativeSeatAssignment(data)) {
            batch.set(
              scopedSeatsRef.doc(student.seatDocId.trim()),
              {
                ...dueCycle.seatPendingMirrors,
                'status': 'pending',
                'feeStatus': 'Pending',
                'updatedAt': FieldValue.serverTimestamp(),
              },
              SetOptions(merge: true),
            );
          }
        }

        processedInBatch++;
      }

      if (processedInBatch > 0) {
        batch.set(
          scopedDashboardStatsDoc,
          {
            'pending': FieldValue.increment(pendingDelta),
            'lastDueProcessDateKey': todayKey,
            'lastDueProcessAt': FieldValue.serverTimestamp(),
            'updatedAt': FieldValue.serverTimestamp(),
          },
          SetOptions(merge: true),
        );

        ensureOwnerSessionIsCurrent();
        await SafeFirestoreWriteService.instance
            .commitGuardedBatch(batch)
            .timeout(_timeout);
        totalProcessed += processedInBatch;
      }

      if (snapshot.docs.length < pageLimit) break;
      cursor = snapshot.docs.last;
    }

    if (totalProcessed > 0 && _auth.currentUser?.uid == scopedOwnerUid) {
      OwnerDataChangeNotifier.instance.notifyDueCyclesProcessed(
        ownerUid: scopedOwnerUid,
        processedCount: totalProcessed,
      );
    }
    return totalProcessed;
  }

  Future<ExpenseCreateResult> addExpense({
    required String expenseId,
    required String title,
    required double amount,
  }) async {
    try {
      final normalizedExpenseId = expenseId.trim();

      if (normalizedExpenseId.isEmpty || normalizedExpenseId.contains('/')) {
        throw Exception(
          'Invalid expense submission ID.',
        );
      }

      final outcome = await ExpenseEntitlementService.instance
          .createExpense(
            expenseId: normalizedExpenseId,
            title: title,
            amount: amount,
          )
          .timeout(_timeout);

      await logExpenseActivityIfCreated(
        outcome,
        () => _logActivity(
          action: 'create',
          module: 'expenses',
          recordId: normalizedExpenseId,
          data: {
            'title': title,
            'amount': amount,
          },
        ),
      );

      return ExpenseCreateResult(
        expenseId: normalizedExpenseId,
        outcome: outcome,
      );
    } catch (e) {
      throw Exception(
        friendlyErrorMessage(
          e,
          fallback: 'Expense add failed.',
        ),
      );
    }
  }

  Future<void> updateExpense({
    required String id,
    required String title,
    required double amount,
  }) async {
    try {
      final oldDoc = await expensesRef.doc(id).get().timeout(_timeout);
      final oldAmount = _numToDouble(oldDoc.data()?['amount']);
      final diff = amount - oldAmount;

      final batch = _firestore.batch();

      batch.update(expensesRef.doc(id), {
        'title': title,
        'amount': amount,
        'updatedAt': FieldValue.serverTimestamp(),
      });

      batch.set(
        dashboardStatsDoc,
        {
          'expenses': FieldValue.increment(diff),
          'earning': FieldValue.increment(-diff),
          'updatedAt': FieldValue.serverTimestamp(),
        },
        SetOptions(merge: true),
      );

      await SafeFirestoreWriteService.instance
          .commitGuardedBatch(batch)
          .timeout(_timeout);

      await _logActivity(
        action: 'update',
        module: 'expenses',
        recordId: id,
        data: {'title': title, 'amount': amount},
      );
    } catch (e) {
      throw Exception(
          friendlyErrorMessage(e, fallback: 'Expense update failed.'));
    }
  }

  Future<void> deleteExpense(String id) async {
    try {
      final doc = await expensesRef.doc(id).get().timeout(_timeout);
      if (!doc.exists) return;

      final data = doc.data() ?? {};
      final amount = _numToDouble(data['amount']);

      final batch = _firestore.batch();

      batch.set(deletedRecordsRef.doc(id), {
        ...data,
        'originalId': id,
        'module': 'expenses',
        'deletedAt': FieldValue.serverTimestamp(),
      });

      batch.delete(expensesRef.doc(id));

      batch.set(
        dashboardStatsDoc,
        {
          'expenses': FieldValue.increment(-amount),
          'earning': FieldValue.increment(amount),
          'updatedAt': FieldValue.serverTimestamp(),
        },
        SetOptions(merge: true),
      );

      await SafeFirestoreWriteService.instance
          .commitGuardedBatch(batch)
          .timeout(_timeout);

      await _logActivity(
        action: 'delete',
        module: 'expenses',
        recordId: id,
        data: {'title': data['title'] ?? '', 'amount': amount},
      );
    } catch (e) {
      throw Exception(
          friendlyErrorMessage(e, fallback: 'Expense delete failed.'));
    }
  }

  Future<int> getStudentCount() async {
    final snapshot = await studentsRef.count().get().timeout(_timeout);
    return snapshot.count ?? 0;
  }

  Future<double> getTotalFee() async {
    final stats = await dashboardStatsDoc.get().timeout(_timeout);
    return _numToDouble(stats.data()?['totalFee']);
  }

  Future<double> getTotalPaidFee() async {
    final stats = await dashboardStatsDoc.get().timeout(_timeout);
    return _numToDouble(stats.data()?['revenue']);
  }

  Future<double> getTotalPendingFee() async {
    final stats = await dashboardStatsDoc.get().timeout(_timeout);
    return _numToDouble(stats.data()?['pending']);
  }

  Future<int> getPendingFeeStudentCount() async {
    final snapshot = await studentsRef
        .where('isDeleted', isEqualTo: false)
        .where('pendingFee', isGreaterThan: 0)
        .count()
        .get()
        .timeout(_timeout);
    return snapshot.count ?? 0;
  }

  Future<double> getTotalExpenses() async {
    final stats = await dashboardStatsDoc.get().timeout(_timeout);
    return _numToDouble(stats.data()?['expenses']);
  }

  Future<Map<String, dynamic>> getLibraryDashboardData() async {
    try {
      List<DocumentSnapshot<Map<String, dynamic>>> snapshots;

      try {
        snapshots = await Future.wait<DocumentSnapshot<Map<String, dynamic>>>([
          profileDoc.get(
            const GetOptions(source: Source.cache),
          ),
          libraryDoc.get(
            const GetOptions(source: Source.cache),
          ),
          dashboardStatsDoc.get(
            const GetOptions(source: Source.cache),
          ),
        ]);

        final hasCachedData =
            snapshots[0].exists || snapshots[1].exists || snapshots[2].exists;

        if (!hasCachedData) {
          throw StateError(
            'Dashboard cache is empty',
          );
        }
      } catch (_) {
        snapshots = await Future.wait<DocumentSnapshot<Map<String, dynamic>>>([
          profileDoc.get().timeout(_timeout),
          libraryDoc.get().timeout(_timeout),
          dashboardStatsDoc.get().timeout(_timeout),
        ]);
      }

      final profileSnapshot = snapshots[0];
      final librarySnapshot = snapshots[1];
      final statsSnapshot = snapshots[2];

      final profileData = profileSnapshot.data() ?? {};
      final libraryData = librarySnapshot.data() ?? {};
      final statsData = statsSnapshot.data() ?? {};
      final profileLibraryName =
          (profileData['libraryName'] ?? '').toString().trim();
      final libraryDocName =
          (libraryData['libraryName'] ?? '').toString().trim();
      final statsLibraryName =
          (statsData['libraryName'] ?? '').toString().trim();

      final profileOwnerName =
          (profileData['ownerName'] ?? profileData['libraryOwnerName'] ?? '')
              .toString()
              .trim();
      final libraryOwnerName =
          (libraryData['ownerName'] ?? libraryData['libraryOwnerName'] ?? '')
              .toString()
              .trim();
      final statsOwnerName = (statsData['ownerName'] ?? '').toString().trim();

      return {
        'libraryName': profileLibraryName.isNotEmpty
            ? profileLibraryName
            : libraryDocName.isNotEmpty
                ? libraryDocName
                : statsLibraryName.isNotEmpty
                    ? statsLibraryName
                    : 'Suneha Library',
        'ownerName': profileOwnerName.isNotEmpty
            ? profileOwnerName
            : libraryOwnerName.isNotEmpty
                ? libraryOwnerName
                : statsOwnerName.isNotEmpty
                    ? statsOwnerName
                    : 'Admin',
        'totalSeats': _numToInt(statsData['totalSeats']),
        'availableSeats': _numToInt(statsData['availableSeats']),
        'studentCount':
            _numToInt(statsData['studentCount'] ?? statsData['totalStudents']),
        'totalStudents':
            _numToInt(statsData['totalStudents'] ?? statsData['studentCount']),
        'activeStudents': _numToInt(statsData['activeStudents']),
        'newStudents': _numToInt(statsData['newStudents']),
        'totalFee': _numToDouble(statsData['totalFee']),
        'revenue': _numToDouble(statsData['revenue']),
        'pending': _numToDouble(statsData['pending']),
        'expenses': _numToDouble(statsData['expenses']),
        'earning': _numToDouble(statsData['earning']),
      };
    } catch (e) {
      throw Exception(
          friendlyErrorMessage(e, fallback: 'Dashboard data load failed.'));
    }
  }

  // ignore: unused_element
  Future<double> _calculateTotalExpenses() async {
    try {
      final snapshot = await expensesRef.get().timeout(_timeout);
      double total = 0;

      for (final doc in snapshot.docs) {
        total += _numToDouble(doc.data()['amount']);
      }

      return total;
    } catch (_) {
      return 0;
    }
  }

  Future<List<MonthlyIncomePoint>> getMonthlyIncomeData({int? year}) async {
    final int selectedYear = year ?? DateTime.now().year;
    final List<String> monthNames = const [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];

    final Map<int, double> monthMap = {
      for (int i = 1; i <= 12; i++) i: 0,
    };

    try {
      final snapshot = await feeTransactionsRef.get().timeout(_timeout);

      for (final doc in snapshot.docs) {
        final data = doc.data();
        final amount = _numToDouble(data['amount']);
        if (amount <= 0) continue;

        DateTime? paymentDate;

        final dynamic rawPaymentDate = data['paymentDate'];
        final dynamic rawCreatedAt = data['createdAt'];

        if (rawPaymentDate is String) {
          paymentDate = DateTime.tryParse(rawPaymentDate);
        } else if (rawPaymentDate is Timestamp) {
          paymentDate = rawPaymentDate.toDate();
        }

        if (paymentDate == null) {
          if (rawCreatedAt is Timestamp) {
            paymentDate = rawCreatedAt.toDate();
          } else if (rawCreatedAt is String) {
            paymentDate = DateTime.tryParse(rawCreatedAt);
          }
        }

        if (paymentDate == null) continue;
        if (paymentDate.year != selectedYear) continue;

        monthMap[paymentDate.month] =
            (monthMap[paymentDate.month] ?? 0) + amount;
      }

      return List.generate(
        12,
        (index) => MonthlyIncomePoint(
          month: monthNames[index],
          amount: monthMap[index + 1] ?? 0,
        ),
      );
    } catch (_) {
      return List.generate(
        12,
        (index) => MonthlyIncomePoint(
          month: monthNames[index],
          amount: 0,
        ),
      );
    }
  }

  Future<List<StudentModel>> getPendingFeeStudents() async {
    final students = await getStudentsOnce();

    return students.where((student) {
      return student.studentType.trim().toLowerCase() != 'demo' &&
          student.pendingFee > 0;
    }).toList();
  }

  Future<void> saveLibraryProfile({
    required String libraryName,
    required int totalSeats,
  }) async {
    final batch = _firestore.batch();

    batch.set(
      profileDoc,
      {
        'libraryName': libraryName,
        'totalSeats': totalSeats,
        'updatedAt': FieldValue.serverTimestamp(),
      },
      SetOptions(merge: true),
    );

    batch.set(
      libraryDoc,
      {
        'libraryName': libraryName,
        'totalSeats': totalSeats,
        'updatedAt': FieldValue.serverTimestamp(),
      },
      SetOptions(merge: true),
    );

    batch.set(
      dashboardStatsDoc,
      {
        'libraryName': libraryName,
        'totalSeats': totalSeats,
        'updatedAt': FieldValue.serverTimestamp(),
      },
      SetOptions(merge: true),
    );

    await SafeFirestoreWriteService.instance
        .commitGuardedBatch(batch)
        .timeout(_timeout);
  }

  Future<void> shareReceiptOnWhatsApp({
    required Map<String, dynamic> feeData,
  }) async {
    final studentName = (feeData['studentName'] ?? '-').toString();
    final fatherName = (feeData['fatherName'] ?? '-').toString();
    final phone = (feeData['phoneNumber'] ?? '').toString();
    final seatId = (feeData['seatId'] ?? '-').toString();
    final studentType = (feeData['studentType'] ?? '-').toString();
    final amount = _numToDouble(feeData['amount']);
    final feeAmount = _numToDouble(feeData['feeAmount']);
    final validityDays = (feeData['validityDays'] ?? '-').toString();
    final nextDueDate = (feeData['nextDueDate'] ?? '-').toString();
    final beforeDueDate = (feeData['beforeDueDate'] ?? '-').toString();

    String paymentDate = '-';
    final rawPaymentDate = feeData['paymentDate'];

    if (rawPaymentDate is String && rawPaymentDate.isNotEmpty) {
      try {
        final d = DateTime.parse(rawPaymentDate);
        paymentDate =
            '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
      } catch (_) {
        paymentDate = rawPaymentDate;
      }
    }

    final receiptNo =
        (feeData['id'] ?? feeData['receiptNo'] ?? '').toString().isEmpty
            ? 'RCPT-${DateTime.now().millisecondsSinceEpoch}'
            : (feeData['id'] ?? feeData['receiptNo']).toString();

    final snapshot = feeData['receiptSnapshot'];
    final snapshotName = snapshot is Map
        ? (snapshot['libraryName'] ?? '').toString().trim()
        : '';
    final directName = (feeData['libraryName'] ?? '').toString().trim();
    final resolvedLibraryName = snapshotName.isNotEmpty && snapshotName != '-'
        ? snapshotName
        : (directName.isNotEmpty && directName != '-'
            ? directName
            : await LibraryBrandingService().loadCurrentLibraryName());

    final message = LibraryMessageFormatter.feeReceiptWhatsApp(
      libraryName: resolvedLibraryName,
      receiptNo: receiptNo,
      studentName: studentName,
      fatherName: fatherName,
      phone: phone,
      seatId: seatId,
      studentType: studentType,
      amount: amount,
      feeAmount: feeAmount,
      paymentDate: paymentDate,
      beforeDueDate: beforeDueDate,
      nextDueDate: nextDueDate,
      validityDays: validityDays,
    );

    final encoded = Uri.encodeComponent(message);
    final cleanedPhone = phone.replaceAll(RegExp(r'[^0-9]'), '');

    Uri uri;
    if (cleanedPhone.isNotEmpty) {
      uri = Uri.parse('https://wa.me/91$cleanedPhone?text=$encoded');
    } else {
      uri = Uri.parse('https://wa.me/?text=$encoded');
    }

    final launched = await launchUrl(
      uri,
      mode: LaunchMode.externalApplication,
    );

    if (!launched) {
      throw Exception('WhatsApp could not be opened.');
    }
  }

  Future<void> addSeat({
    required String roomId,
    required String roomName,
    required String seatNo,
  }) async {
    try {
      final cleanRoomId = roomId.trim();
      final cleanRoomName = roomName.trim().isEmpty ? 'Room' : roomName.trim();
      final cleanSeatNo = seatNo.trim();

      if (cleanRoomId.isEmpty) {
        throw Exception('Room ID required');
      }

      if (cleanSeatNo.isEmpty) {
        throw Exception('Seat number required');
      }

      final seatNumber = int.tryParse(cleanSeatNo) ?? 0;
      if (seatNumber <= 0) {
        throw Exception('Valid seat number required');
      }

      final roomRef = roomsRef.doc(cleanRoomId);
      final roomSnap = await roomRef.get().timeout(_timeout);

      if (!roomSnap.exists) {
        throw Exception('Room not found');
      }

      final roomData = roomSnap.data() ?? {};
      final currentTotalSeats = _numToInt(roomData['totalSeats']);
      if (currentTotalSeats >= maxSeatLimit) {
        throw Exception('Maximum 200 seats are allowed in one room.');
      }

      final seatRef = seatsRef.doc('${cleanRoomId}_$seatNumber');
      final seatDoc = await seatRef.get().timeout(_timeout);

      if (seatDoc.exists) {
        throw Exception('This seat already exists.');
      }

      final batch = _firestore.batch();

      batch.set(seatRef, {
        'id': seatRef.id,
        'roomId': cleanRoomId,
        'roomName': cleanRoomName,
        'roomNameLower': cleanRoomName.toLowerCase(),
        'seatNo': seatNumber,
        'sheetNo': seatNumber,
        'seatLabel': 'S-${seatNumber.toString().padLeft(2, '0')}',
        'status': 'empty',
        'studentId': '',
        'studentName': '',
        'fatherName': '',
        'mobile': '',
        'pendingFee': 0,
        'ownerUid': ownerId,
        'libraryId': libraryId,
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });

      batch.set(
          roomRef,
          {
            'totalSeats': FieldValue.increment(1),
            'vacantSeats': FieldValue.increment(1),
            'updatedAt': FieldValue.serverTimestamp(),
          },
          SetOptions(merge: true));

      batch.set(
        dashboardStatsDoc,
        {
          'totalSeats': FieldValue.increment(1),
          'availableSeats': FieldValue.increment(1),
          'updatedAt': FieldValue.serverTimestamp(),
        },
        SetOptions(merge: true),
      );

      await SafeFirestoreWriteService.instance
          .commitGuardedBatch(batch)
          .timeout(_timeout);

      await _logActivity(
        action: 'create',
        module: 'seats',
        recordId: seatRef.id,
        data: {
          'seatNo': cleanSeatNo,
          'roomName': cleanRoomName,
        },
      );
    } on FirebaseException catch (e) {
      throw Exception(friendlyErrorMessage(e));
    } on TimeoutException {
      throw Exception('Seat add timeout');
    } catch (e) {
      throw Exception(friendlyErrorMessage(e, fallback: 'Seat add failed.'));
    }
  }

  Stream<List<Map<String, dynamic>>> activeRoomsStream() {
    return roomsRef
        .orderBy('createdAt', descending: false)
        .snapshots()
        .map((snapshot) {
      final rooms = snapshot.docs.map((doc) {
        final data = Map<String, dynamic>.from(doc.data());
        return {
          'id': doc.id,
          'roomId': doc.id,
          'roomName': (data['roomName'] ?? 'Room').toString(),
          'totalSeats': _numToInt(data['totalSeats']),
          'occupiedSeats': _numToInt(data['occupiedSeats']),
          'vacantSeats': _numToInt(data['vacantSeats']),
          'pendingSeats': _numToInt(data['pendingSeats']),
        };
      }).toList();

      rooms.sort((a, b) {
        return a['roomName'].toString().compareTo(b['roomName'].toString());
      });

      return rooms;
    });
  }

  Stream<List<Map<String, dynamic>>> vacantSeatsStream(String roomId) {
    return seatsRef
        .where('roomId', isEqualTo: roomId)
        .where('status', isEqualTo: 'empty')
        .snapshots()
        .map((snapshot) {
      final seats = snapshot.docs.map((doc) {
        final data = Map<String, dynamic>.from(doc.data());
        data['id'] = doc.id;
        data['seatDocId'] = doc.id;
        data['seatId'] = (data['seatLabel'] ?? doc.id).toString();
        data['seatNo'] = (data['seatNo'] ?? data['sheetNo'] ?? 0).toString();
        return data;
      }).toList();

      seats.sort((a, b) {
        return _numToInt(a['seatNo']).compareTo(_numToInt(b['seatNo']));
      });

      return seats;
    });
  }

  Future<List<Map<String, dynamic>>> availableSeatsForShift({
    required String roomId,
    required String shiftId,
    String excludeAssignmentId = '',
  }) async {
    final seats = await SeatAssignmentService(firestore: _firestore)
        .availableSeatsForShift(
      ownerUid: ownerId,
      libraryId: libraryId,
      shiftId: shiftId,
      excludeAssignmentId: excludeAssignmentId,
    );
    return seats
        .where((seat) => (seat['roomId'] ?? '').toString() == roomId)
        .toList(growable: false);
  }

  Future<void> changeStudentSeat({
    required String studentId,
    required String studentName,
    required String studentMobile,
    required String oldRoomId,
    required String oldSeatId,
    required String oldSeatNo,
    required String oldRoomName,
    required String newRoomId,
    required String newRoomName,
    required String newSeatId,
    required String newSeatNo,
    required String shiftId,
  }) async {
    try {
      if (studentId.trim().isEmpty) {
        throw Exception('Student ID missing');
      }

      if (newSeatId.trim().isEmpty || newSeatNo.trim().isEmpty) {
        throw Exception('Please select a new seat.');
      }

      final oldSeatDocId = oldSeatId.trim();
      final newSeatDocId = newSeatId.trim();
      final sameSeat = oldSeatDocId == newSeatDocId;
      if (sameSeat) {
        throw Exception('Please select a different Seat.');
      }
      final seatChangeRecord = {
        'oldSeatDocId': oldSeatDocId,
        'oldSeatId': oldSeatNo.trim(),
        'oldSeatCode': oldSeatNo.trim(),
        'oldRoomId': oldRoomId.trim(),
        'oldRoomName': oldRoomName.trim(),
        'newSeatDocId': newSeatDocId,
        'newSeatId': newSeatNo.trim(),
        'newSeatCode': newSeatNo.trim(),
        'newRoomId': newRoomId.trim(),
        'newRoomName': newRoomName.trim(),
        'changedAt': Timestamp.now(),
      };

      await SeatAssignmentService(firestore: _firestore)
          .changeStudentAssignment(
            ownerUid: ownerId,
            libraryId: libraryId,
            studentId: studentId,
            newAssignment: SeatAssignmentDraft(
              seatId: newSeatDocId,
              shiftId: shiftId,
            ),
            studentAssignmentPatch: {
              'lastSeatChange': {
                ...seatChangeRecord,
                'changedAt': FieldValue.serverTimestamp(),
              },
              'seatChangeHistory': FieldValue.arrayUnion([seatChangeRecord]),
              'sheetNo':
                  int.tryParse(newSeatNo.replaceAll(RegExp(r'[^0-9]'), '')) ??
                      0,
            },
            preserveFinancialFields: true,
            writeExistingBusinessData: (transaction, context) {
              if (context.oldSeatBecameVacant && context.oldRoomId.isNotEmpty) {
                transaction.set(
                  roomsRef.doc(context.oldRoomId),
                  _roomStatsUpdate(oldStatus: 'occupied', newStatus: 'empty'),
                  SetOptions(merge: true),
                );
              }
              if (context.newSeatBecameOccupied &&
                  context.newRoomId.isNotEmpty) {
                transaction.set(
                  roomsRef.doc(context.newRoomId),
                  _roomStatsUpdate(oldStatus: 'empty', newStatus: 'occupied'),
                  SetOptions(merge: true),
                );
              }
              transaction.set(
                dashboardStatsDoc,
                {
                  'availableSeats': FieldValue.increment(
                    (context.oldSeatBecameVacant ? 1 : 0) -
                        (context.newSeatBecameOccupied ? 1 : 0),
                  ),
                  'updatedAt': FieldValue.serverTimestamp(),
                },
                SetOptions(merge: true),
              );
            },
          )
          .timeout(_timeout);
      OwnerDataChangeNotifier.instance.notifySeatAssignmentChanged(
        ownerUid: ownerId,
        studentId: studentId,
        seatId: newSeatDocId,
        shiftId: shiftId,
        changeId:
            'seat-change:$studentId:${DateTime.now().microsecondsSinceEpoch}',
      );
    } on FirebaseException catch (e) {
      throw Exception(friendlyErrorMessage(e));
    } on TimeoutException {
      throw Exception('Seat change timeout');
    } catch (e) {
      throw Exception(friendlyErrorMessage(e, fallback: 'Seat change failed.'));
    }
  }
}
