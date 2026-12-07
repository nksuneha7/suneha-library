import 'dart:async';
import 'dart:math' as math;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';

import '../models/attendance_models.dart';
import '../models/student_model.dart';
import 'friendly_error_message.dart';
import 'owner_data_change_notifier.dart';
import 'safe_firestore_write_service.dart';
import 'trusted_time_service.dart';

class AttendanceService {
  AttendanceService({
    FirebaseFirestore? firestore,
    FirebaseAuth? auth,
    TrustedTimeService? trustedTimeService,
  })  : _injectedFirestore = firestore,
        _injectedAuth = auth,
        _injectedTrustedTime = trustedTimeService;

  static final AttendanceService instance = AttendanceService();

  static const Duration _timeout = Duration(seconds: 20);
  static const String defaultLibraryId = 'default_library';

  final FirebaseFirestore? _injectedFirestore;
  final FirebaseAuth? _injectedAuth;
  final TrustedTimeService? _injectedTrustedTime;

  FirebaseFirestore get _firestore =>
      _injectedFirestore ?? FirebaseFirestore.instance;

  FirebaseAuth get _auth => _injectedAuth ?? FirebaseAuth.instance;

  TrustedTimeService get _trustedTime =>
      _injectedTrustedTime ?? TrustedTimeService.instance;

  String? get currentOwnerUidOrNull {
    if (_injectedAuth == null && Firebase.apps.isEmpty) return null;
    return _auth.currentUser?.uid;
  }

  String _requireOwnerUid() {
    final uid = currentOwnerUidOrNull;
    if (uid == null || uid.trim().isEmpty) {
      throw Exception('Please log in to continue.');
    }
    return uid.trim();
  }

  DocumentReference<Map<String, dynamic>> _libraryDoc(String ownerUid) {
    return _firestore
        .collection('users')
        .doc(ownerUid)
        .collection('libraries')
        .doc(defaultLibraryId);
  }

  CollectionReference<Map<String, dynamic>> _studentsRef(String ownerUid) =>
      _libraryDoc(ownerUid).collection('students');

  CollectionReference<Map<String, dynamic>> _shiftsRef(String ownerUid) =>
      _libraryDoc(ownerUid).collection('shifts');

  CollectionReference<Map<String, dynamic>> _roomsRef(String ownerUid) =>
      _libraryDoc(ownerUid).collection('rooms');

  CollectionReference<Map<String, dynamic>> _recordsRef(String ownerUid) =>
      _libraryDoc(ownerUid).collection('attendance_records');

  DocumentReference<Map<String, dynamic>> _summaryDoc(
    String ownerUid,
    String dateKey,
  ) =>
      _libraryDoc(ownerUid).collection('attendance_daily_summary').doc(dateKey);

  DocumentReference<Map<String, dynamic>> _settingsDoc(String ownerUid) =>
      _libraryDoc(ownerUid).collection('attendance_settings').doc('config');

  Future<({DateTime istToday, DateTime nowUtc, bool isVerified})>
      resolveIstToday({bool requireFreshForWrite = false}) async {
    if (requireFreshForWrite) {
      final utc = await _trustedTime.requireFreshUtc();
      return (
        istToday: AttendanceDateUtils.istDateFromUtc(utc),
        nowUtc: utc,
        isVerified: true,
      );
    }

    final existing = _trustedTime.nowUtc;
    if (existing != null) {
      return (
        istToday: AttendanceDateUtils.istDateFromUtc(existing),
        nowUtc: existing,
        isVerified: true,
      );
    }

    try {
      final refreshed = await _trustedTime.ensureFreshUtc().timeout(
            const Duration(seconds: 6),
          );
      return (
        istToday: AttendanceDateUtils.istDateFromUtc(refreshed),
        nowUtc: refreshed,
        isVerified: true,
      );
    } catch (_) {
      final localUtc = DateTime.now().toUtc();
      return (
        istToday: AttendanceDateUtils.istDateFromUtc(localUtc),
        nowUtc: localUtc,
        isVerified: false,
      );
    }
  }

  Future<DailyAttendanceSnapshot> loadDailyRegister({
    DateTime? targetIstDate,
  }) async {
    final ownerUid = _requireOwnerUid();
    final timeInfo = await resolveIstToday(requireFreshForWrite: false);
    final selectedDate = AttendanceDateUtils.dateOnly(
      targetIstDate ?? timeInfo.istToday,
    );
    final safeDate = AttendanceDateUtils.isFutureDate(
      selectedDate,
      timeInfo.istToday,
    )
        ? timeInfo.istToday
        : selectedDate;
    final dateKey = AttendanceDateUtils.formatDateKey(safeDate);

    try {
      final results = await Future.wait<dynamic>(<Future<dynamic>>[
        _studentsRef(ownerUid).get().timeout(_timeout),
        _shiftsRef(ownerUid).get().timeout(_timeout),
        _roomsRef(ownerUid).get().timeout(_timeout),
        _recordsRef(ownerUid)
            .where('dateKey', isEqualTo: dateKey)
            .get()
            .timeout(_timeout),
        _summaryDoc(ownerUid, dateKey).get().timeout(_timeout),
      ]);

      final studentSnap = results[0] as QuerySnapshot<Map<String, dynamic>>;
      final shiftSnap = results[1] as QuerySnapshot<Map<String, dynamic>>;
      final roomSnap = results[2] as QuerySnapshot<Map<String, dynamic>>;
      final recordSnap = results[3] as QuerySnapshot<Map<String, dynamic>>;
      final summarySnap = results[4] as DocumentSnapshot<Map<String, dynamic>>;

      final students = <StudentModel>[];
      final activeStudentIds = <String>{};
      for (final doc in studentSnap.docs) {
        final raw = doc.data();
        if (raw['isDeleted'] == true) continue;
        final student = StudentModel.fromMap(doc.id, raw);
        students.add(student);
        activeStudentIds.add(student.id);
      }
      students.sort((a, b) {
        final byName =
            a.studentName.toLowerCase().compareTo(b.studentName.toLowerCase());
        if (byName != 0) return byName;
        return a.studentCode.compareTo(b.studentCode);
      });

      final shiftList = <AttendanceShiftOption>[];
      final seenShiftKeys = <String>{};
      for (final doc in shiftSnap.docs) {
        final data = doc.data();
        if (data['isActive'] == false) continue;
        final name =
            (data['shiftName'] ?? data['name'] ?? '').toString().trim();
        if (name.isEmpty) continue;
        final start = (data['startTime'] ?? '').toString().trim();
        final end = (data['endTime'] ?? '').toString().trim();
        final sKey = AttendanceDateUtils.normalizeShiftKey(doc.id);
        if (!seenShiftKeys.add(sKey)) continue;
        shiftList.add(
          AttendanceShiftOption(
            id: doc.id,
            shiftKey: sKey,
            name: name,
            timeLabel:
                start.isNotEmpty && end.isNotEmpty ? '$start - $end' : '',
          ),
        );
      }

      // Include any shift present on active students if shift doc was inactive/legacy
      for (final st in students) {
        final sKey = AttendanceDateUtils.normalizeShiftKey(st.shiftId);
        if (seenShiftKeys.add(sKey)) {
          shiftList.add(
            AttendanceShiftOption(
              id: st.shiftId.trim(),
              shiftKey: sKey,
              name: st.shiftName.trim().isEmpty
                  ? 'General / Default'
                  : st.shiftName.trim(),
            ),
          );
        }
      }
      shiftList.sort(
        (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
      );

      final roomSet = <String>{};
      for (final doc in roomSnap.docs) {
        final name = (doc.data()['roomName'] ?? '').toString().trim();
        if (name.isNotEmpty) roomSet.add(name);
      }
      for (final st in students) {
        final room = st.roomName.trim();
        if (room.isNotEmpty) roomSet.add(room);
      }
      final rooms = roomSet.toList()
        ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));

      final recordsByKey = <String, AttendanceRecordModel>{};
      final historicalOrphans = <AttendanceRecordModel>[];
      final allRecords = <AttendanceRecordModel>[];
      for (final doc in recordSnap.docs) {
        final record = AttendanceRecordModel.fromMap(doc.id, doc.data());
        allRecords.add(record);
        final lookupKey = '${record.studentId}::${record.shiftKey}';
        recordsByKey[lookupKey] = record;
        if (!activeStudentIds.contains(record.studentId)) {
          historicalOrphans.add(record);
        }
      }

      final summary = summarySnap.exists && summarySnap.data() != null
          ? AttendanceDailySummaryModel.fromMap(
              dateKey,
              summarySnap.data()!,
              fallbackOwnerUid: ownerUid,
              fallbackLibraryId: defaultLibraryId,
            )
          : AttendanceDailySummaryModel.fromRecords(
              ownerUid: ownerUid,
              libraryId: defaultLibraryId,
              dateKey: dateKey,
              records: allRecords,
            );

      return DailyAttendanceSnapshot(
        dateKey: dateKey,
        istDate: safeDate,
        todayIst: timeInfo.istToday,
        isTimeVerified: timeInfo.isVerified,
        students: students,
        shifts: shiftList,
        rooms: rooms,
        recordsByStudentAndShift: recordsByKey,
        historicalOrphanRecords: historicalOrphans,
        summary: summary,
      );
    } on FirebaseException catch (e) {
      throw Exception(
        friendlyErrorMessage(e, fallback: 'Unable to load attendance.'),
      );
    } on TimeoutException {
      throw Exception('Attendance load timed out. Please try again.');
    }
  }

  Future<List<AttendanceRecordModel>> loadStudentMonthlyAttendance({
    required String studentId,
    required String monthKey,
  }) async {
    final cleanStudentId = studentId.trim();
    if (cleanStudentId.isEmpty) return const <AttendanceRecordModel>[];
    final ownerUid = _requireOwnerUid();

    try {
      final snap = await _recordsRef(ownerUid)
          .where('studentId', isEqualTo: cleanStudentId)
          .where('monthKey', isEqualTo: monthKey.trim())
          .get()
          .timeout(_timeout);

      final records = snap.docs
          .map((d) => AttendanceRecordModel.fromMap(d.id, d.data()))
          .toList();
      records.sort((a, b) => b.dateKey.compareTo(a.dateKey));
      return records;
    } on FirebaseException catch (e) {
      throw Exception(
        friendlyErrorMessage(e, fallback: 'Unable to load attendance history.'),
      );
    } on TimeoutException {
      throw Exception('Attendance history timed out. Please try again.');
    }
  }

  Future<AttendanceDailySummaryModel?> loadTodaySummaryForDashboard() async {
    final ownerUid = currentOwnerUidOrNull;
    if (ownerUid == null || ownerUid.trim().isEmpty) return null;
    final timeInfo = await resolveIstToday(requireFreshForWrite: false);
    final dateKey = AttendanceDateUtils.formatDateKey(timeInfo.istToday);
    try {
      final snap = await _summaryDoc(ownerUid.trim(), dateKey)
          .get()
          .timeout(const Duration(seconds: 8));
      if (!snap.exists || snap.data() == null) {
        return AttendanceDailySummaryModel.empty(
          ownerUid: ownerUid.trim(),
          libraryId: defaultLibraryId,
          dateKey: dateKey,
        );
      }
      return AttendanceDailySummaryModel.fromMap(
        dateKey,
        snap.data()!,
        fallbackOwnerUid: ownerUid.trim(),
      );
    } catch (_) {
      return null;
    }
  }

  Future<AttendanceRecordModel> markStudentStatus({
    required StudentModel student,
    required DateTime targetIstDate,
    required AttendanceStatus status,
    bool autoTrackCheckIn = true,
    AttendanceMarkedSource source = AttendanceMarkedSource.ownerManual,
    String note = '',
  }) async {
    final ownerUid = _requireOwnerUid();
    final timeInfo = await resolveIstToday(requireFreshForWrite: true);
    final normalizedDate = AttendanceDateUtils.dateOnly(targetIstDate);
    if (AttendanceDateUtils.isFutureDate(normalizedDate, timeInfo.istToday)) {
      throw Exception('Future date attendance cannot be marked.');
    }

    final dateKey = AttendanceDateUtils.formatDateKey(normalizedDate);
    final shiftKey = AttendanceDateUtils.normalizeShiftKey(student.shiftId);
    final recordId = AttendanceDateUtils.buildRecordId(
      dateKey: dateKey,
      shiftKey: shiftKey,
      studentId: student.id,
    );

    final recordRef = _recordsRef(ownerUid).doc(recordId);
    final summaryRef = _summaryDoc(ownerUid, dateKey);

    try {
      final saved = await SafeFirestoreWriteService.instance
          .runGuardedTransaction<AttendanceRecordModel>(
        _firestore,
        (transaction) async {
          final recordSnap = await transaction.get(recordRef);
          final summarySnap = await transaction.get(summaryRef);

          final previousRecord = recordSnap.exists && recordSnap.data() != null
              ? AttendanceRecordModel.fromMap(recordId, recordSnap.data()!)
              : null;

          final baseSummary = summarySnap.exists && summarySnap.data() != null
              ? AttendanceDailySummaryModel.fromMap(
                  dateKey,
                  summarySnap.data()!,
                  fallbackOwnerUid: ownerUid,
                )
              : AttendanceDailySummaryModel.empty(
                  ownerUid: ownerUid,
                  libraryId: defaultLibraryId,
                  dateKey: dateKey,
                );

          final nowUtc = timeInfo.nowUtc;
          final isToday =
              AttendanceDateUtils.isSameDate(normalizedDate, timeInfo.istToday);

          AttendanceCheckState nextCheckState = AttendanceCheckState.none;
          DateTime? nextCheckIn = previousRecord?.checkInAt;
          DateTime? nextCheckOut = previousRecord?.checkOutAt;
          int nextDuration = previousRecord?.totalDurationMinutes ?? 0;
          var nextSessions =
              List<AttendanceSessionEntry>.from(previousRecord?.sessions ?? []);

          if (status.isPresentLike) {
            if (previousRecord != null &&
                previousRecord.checkState != AttendanceCheckState.none) {
              nextCheckState = previousRecord.checkState;
            } else if (autoTrackCheckIn && isToday) {
              nextCheckState = AttendanceCheckState.inside;
              nextCheckIn ??= nowUtc;
              if (nextSessions.isEmpty) {
                nextSessions.add(
                  AttendanceSessionEntry(
                    checkInAt: nowUtc,
                    source: source,
                  ),
                );
              }
            }
          } else {
            // Moving to Absent / Leave closes active inside state cleanly.
            nextCheckState = AttendanceCheckState.none;
            nextCheckIn = null;
            nextCheckOut = null;
            nextDuration = 0;
            nextSessions = <AttendanceSessionEntry>[];
          }

          final nextRecord = previousRecord == null
              ? AttendanceRecordModel.fromStudent(
                  ownerUid: ownerUid,
                  libraryId: defaultLibraryId,
                  student: student,
                  dateKey: dateKey,
                  status: status,
                  checkState: nextCheckState,
                  markedSource: source,
                  checkInAt: nextCheckIn,
                  checkOutAt: nextCheckOut,
                  totalDurationMinutes: nextDuration,
                  sessions: nextSessions,
                  note: note,
                )
              : previousRecord.copyWith(
                  status: status,
                  checkState: nextCheckState,
                  markedSource: source,
                  checkInAt: nextCheckIn,
                  clearCheckInAt: nextCheckIn == null,
                  checkOutAt: nextCheckOut,
                  clearCheckOutAt: nextCheckOut == null,
                  totalDurationMinutes: nextDuration,
                  sessions: nextSessions,
                  note: note.isNotEmpty ? note.trim() : previousRecord.note,
                  previousStatus: previousRecord.status != status
                      ? previousRecord.status
                      : previousRecord.previousStatus,
                );

          if (!recordSnap.exists) {
            transaction.set(
              recordRef,
              nextRecord.toCreateMap(useServerTimestamps: true),
            );
          } else {
            transaction.update(
              recordRef,
              nextRecord.toUpdateMap(useServerTimestamps: true),
            );
          }

          final nextSummary = baseSummary.applyTransition(
            previous: previousRecord,
            next: nextRecord,
          );

          if (!summarySnap.exists) {
            transaction.set(
              summaryRef,
              nextSummary.toCreateMap(useServerTimestamps: true),
            );
          } else {
            transaction.update(
              summaryRef,
              nextSummary.toUpdateMap(useServerTimestamps: true),
            );
          }

          return nextRecord;
        },
      );

      OwnerDataChangeNotifier.instance.notifyStudentChanged(
        ownerUid: ownerUid,
        studentId: student.id,
      );
      return saved;
    } on FirebaseException catch (e) {
      throw Exception(
        friendlyErrorMessage(e, fallback: 'Could not save attendance.'),
      );
    }
  }

  Future<AttendanceRecordModel> toggleCheckInOut({
    required StudentModel student,
    required DateTime targetIstDate,
    bool allowMultipleSessions = true,
    AttendanceMarkedSource source = AttendanceMarkedSource.ownerManual,
  }) async {
    final ownerUid = _requireOwnerUid();
    final timeInfo = await resolveIstToday(requireFreshForWrite: true);
    final normalizedDate = AttendanceDateUtils.dateOnly(targetIstDate);
    if (AttendanceDateUtils.isFutureDate(normalizedDate, timeInfo.istToday)) {
      throw Exception('Future date check-in is not allowed.');
    }

    final dateKey = AttendanceDateUtils.formatDateKey(normalizedDate);
    final shiftKey = AttendanceDateUtils.normalizeShiftKey(student.shiftId);
    final recordId = AttendanceDateUtils.buildRecordId(
      dateKey: dateKey,
      shiftKey: shiftKey,
      studentId: student.id,
    );

    final recordRef = _recordsRef(ownerUid).doc(recordId);
    final summaryRef = _summaryDoc(ownerUid, dateKey);

    try {
      final saved = await SafeFirestoreWriteService.instance
          .runGuardedTransaction<AttendanceRecordModel>(
        _firestore,
        (transaction) async {
          final recordSnap = await transaction.get(recordRef);
          final summarySnap = await transaction.get(summaryRef);

          final previousRecord = recordSnap.exists && recordSnap.data() != null
              ? AttendanceRecordModel.fromMap(recordId, recordSnap.data()!)
              : null;

          final baseSummary = summarySnap.exists && summarySnap.data() != null
              ? AttendanceDailySummaryModel.fromMap(
                  dateKey,
                  summarySnap.data()!,
                  fallbackOwnerUid: ownerUid,
                )
              : AttendanceDailySummaryModel.empty(
                  ownerUid: ownerUid,
                  libraryId: defaultLibraryId,
                  dateKey: dateKey,
                );

          final nowUtc = timeInfo.nowUtc;
          late AttendanceRecordModel nextRecord;

          if (previousRecord == null ||
              !previousRecord.status.isPresentLike ||
              previousRecord.checkState == AttendanceCheckState.none) {
            final baseSessions = List<AttendanceSessionEntry>.from(
              previousRecord?.sessions ?? const <AttendanceSessionEntry>[],
            )..add(AttendanceSessionEntry(checkInAt: nowUtc, source: source));

            final targetStatus = previousRecord?.status == AttendanceStatus.late
                ? AttendanceStatus.late
                : AttendanceStatus.present;

            nextRecord = previousRecord == null
                ? AttendanceRecordModel.fromStudent(
                    ownerUid: ownerUid,
                    libraryId: defaultLibraryId,
                    student: student,
                    dateKey: dateKey,
                    status: targetStatus,
                    checkState: AttendanceCheckState.inside,
                    markedSource: source,
                    checkInAt: nowUtc,
                    sessions: baseSessions,
                  )
                : previousRecord.copyWith(
                    status: targetStatus,
                    checkState: AttendanceCheckState.inside,
                    markedSource: source,
                    checkInAt: previousRecord.checkInAt ?? nowUtc,
                    clearCheckOutAt: true,
                    sessions: baseSessions,
                    previousStatus: previousRecord.status != targetStatus
                        ? previousRecord.status
                        : previousRecord.previousStatus,
                  );
          } else if (previousRecord.checkState == AttendanceCheckState.inside) {
            // Check out active session cleanly.
            final sessions = List<AttendanceSessionEntry>.from(
              previousRecord.sessions,
            );
            if (sessions.isEmpty) {
              sessions.add(
                AttendanceSessionEntry(
                  checkInAt: previousRecord.checkInAt ?? nowUtc,
                  checkOutAt: nowUtc,
                  source: source,
                ),
              );
            } else {
              final lastIdx = sessions.length - 1;
              final last = sessions[lastIdx];
              sessions[lastIdx] = last.copyWith(checkOutAt: nowUtc);
            }
            final totalMins = sessions.fold<int>(
              0,
              (acc, entry) => acc + entry.durationMinutes(),
            );
            nextRecord = previousRecord.copyWith(
              checkState: AttendanceCheckState.checkedOut,
              checkOutAt: nowUtc,
              totalDurationMinutes: totalMins,
              sessions: sessions,
              markedSource: source,
            );
          } else {
            // Checked out -> either start a new session if allowed, or leave as checked out.
            if (!allowMultipleSessions) {
              throw Exception(
                'Student already checked out for today. Enable Multiple Sessions in Desk QR settings to allow re-entry.',
              );
            }
            final sessions = List<AttendanceSessionEntry>.from(
              previousRecord.sessions,
            )..add(AttendanceSessionEntry(checkInAt: nowUtc, source: source));
            nextRecord = previousRecord.copyWith(
              checkState: AttendanceCheckState.inside,
              clearCheckOutAt: true,
              sessions: sessions,
              markedSource: source,
            );
          }

          if (!recordSnap.exists) {
            transaction.set(
              recordRef,
              nextRecord.toCreateMap(useServerTimestamps: true),
            );
          } else {
            transaction.update(
              recordRef,
              nextRecord.toUpdateMap(useServerTimestamps: true),
            );
          }

          final nextSummary = baseSummary.applyTransition(
            previous: previousRecord,
            next: nextRecord,
          );
          if (!summarySnap.exists) {
            transaction.set(
              summaryRef,
              nextSummary.toCreateMap(useServerTimestamps: true),
            );
          } else {
            transaction.update(
              summaryRef,
              nextSummary.toUpdateMap(useServerTimestamps: true),
            );
          }

          return nextRecord;
        },
      );

      OwnerDataChangeNotifier.instance.notifyStudentChanged(
        ownerUid: ownerUid,
        studentId: student.id,
      );
      return saved;
    } on FirebaseException catch (e) {
      throw Exception(
        friendlyErrorMessage(e, fallback: 'Check-In/Out update failed.'),
      );
    }
  }

  Future<void> clearStudentAttendance({
    required AttendanceRecordModel record,
    required DateTime targetIstDate,
  }) async {
    final ownerUid = _requireOwnerUid();
    final timeInfo = await resolveIstToday(requireFreshForWrite: true);
    final normalizedDate = AttendanceDateUtils.dateOnly(targetIstDate);
    if (AttendanceDateUtils.isFutureDate(normalizedDate, timeInfo.istToday)) {
      throw Exception('Future date cannot be modified.');
    }

    final recordRef = _recordsRef(ownerUid).doc(record.id);
    final summaryRef = _summaryDoc(ownerUid, record.dateKey);

    try {
      await SafeFirestoreWriteService.instance.runGuardedTransaction<void>(
        _firestore,
        (transaction) async {
          final recordSnap = await transaction.get(recordRef);
          if (!recordSnap.exists || recordSnap.data() == null) return;
          final summarySnap = await transaction.get(summaryRef);
          final existing = AttendanceRecordModel.fromMap(
            record.id,
            recordSnap.data()!,
          );

          transaction.delete(recordRef);

          if (summarySnap.exists && summarySnap.data() != null) {
            final baseSummary = AttendanceDailySummaryModel.fromMap(
              record.dateKey,
              summarySnap.data()!,
              fallbackOwnerUid: ownerUid,
            );
            final nextSummary = baseSummary.applyTransition(
              previous: existing,
              next: null,
            );
            transaction.update(
              summaryRef,
              nextSummary.toUpdateMap(useServerTimestamps: true),
            );
          }
        },
      );

      OwnerDataChangeNotifier.instance.notifyStudentChanged(
        ownerUid: ownerUid,
        studentId: record.studentId,
      );
    } on FirebaseException catch (e) {
      throw Exception(
        friendlyErrorMessage(e, fallback: 'Failed to clear attendance.'),
      );
    }
  }

  /// Marks all unmarked [students] as Present in safe transaction chunks (<= 100
  /// per transaction so we stay far below Firestore 500-write limits).
  Future<int> markRemainingPresent({
    required List<StudentModel> students,
    required DateTime targetIstDate,
    bool autoTrackCheckIn = true,
  }) async {
    if (students.isEmpty) return 0;
    final ownerUid = _requireOwnerUid();
    final timeInfo = await resolveIstToday(requireFreshForWrite: true);
    final normalizedDate = AttendanceDateUtils.dateOnly(targetIstDate);
    if (AttendanceDateUtils.isFutureDate(normalizedDate, timeInfo.istToday)) {
      throw Exception('Future date attendance cannot be marked.');
    }

    final dateKey = AttendanceDateUtils.formatDateKey(normalizedDate);
    final isToday =
        AttendanceDateUtils.isSameDate(normalizedDate, timeInfo.istToday);
    final summaryRef = _summaryDoc(ownerUid, dateKey);

    var totalMarked = 0;
    const chunkSize = 100;

    try {
      for (var i = 0; i < students.length; i += chunkSize) {
        final end = math.min(i + chunkSize, students.length);
        final chunk = students.sublist(i, end);

        final markedInChunk =
            await SafeFirestoreWriteService.instance.runGuardedTransaction<int>(
          _firestore,
          (transaction) async {
            final recordRefs = chunk.map((st) {
              final id = AttendanceDateUtils.buildRecordId(
                dateKey: dateKey,
                shiftKey: st.shiftId,
                studentId: st.id,
              );
              return _recordsRef(ownerUid).doc(id);
            }).toList(growable: false);

            final snaps = await Future.wait(
              recordRefs.map(transaction.get),
            );
            final summarySnap = await transaction.get(summaryRef);

            var summary = summarySnap.exists && summarySnap.data() != null
                ? AttendanceDailySummaryModel.fromMap(
                    dateKey,
                    summarySnap.data()!,
                    fallbackOwnerUid: ownerUid,
                  )
                : AttendanceDailySummaryModel.empty(
                    ownerUid: ownerUid,
                    libraryId: defaultLibraryId,
                    dateKey: dateKey,
                  );

            var createdCount = 0;
            final nowUtc = timeInfo.nowUtc;

            for (var idx = 0; idx < chunk.length; idx++) {
              if (snaps[idx].exists) continue;
              final st = chunk[idx];
              final useCheckIn = autoTrackCheckIn && isToday;
              final record = AttendanceRecordModel.fromStudent(
                ownerUid: ownerUid,
                libraryId: defaultLibraryId,
                student: st,
                dateKey: dateKey,
                status: AttendanceStatus.present,
                checkState: useCheckIn
                    ? AttendanceCheckState.inside
                    : AttendanceCheckState.none,
                markedSource: AttendanceMarkedSource.ownerBulk,
                checkInAt: useCheckIn ? nowUtc : null,
                sessions: useCheckIn
                    ? <AttendanceSessionEntry>[
                        AttendanceSessionEntry(
                          checkInAt: nowUtc,
                          source: AttendanceMarkedSource.ownerBulk,
                        ),
                      ]
                    : const <AttendanceSessionEntry>[],
              );

              transaction.set(
                recordRefs[idx],
                record.toCreateMap(useServerTimestamps: true),
              );
              summary = summary.applyTransition(previous: null, next: record);
              createdCount++;
            }

            if (createdCount > 0) {
              if (!summarySnap.exists) {
                transaction.set(
                  summaryRef,
                  summary.toCreateMap(useServerTimestamps: true),
                );
              } else {
                transaction.update(
                  summaryRef,
                  summary.toUpdateMap(useServerTimestamps: true),
                );
              }
            }

            return createdCount;
          },
        );

        totalMarked += markedInChunk;
      }

      if (totalMarked > 0) {
        OwnerDataChangeNotifier.instance.notifyStudentChanged(
          ownerUid: ownerUid,
        );
      }
      return totalMarked;
    } on FirebaseException catch (e) {
      throw Exception(
        friendlyErrorMessage(e, fallback: 'Bulk attendance failed.'),
      );
    }
  }

  Future<AttendanceSettingsModel> loadOrCreateSettings() async {
    final ownerUid = _requireOwnerUid();
    final ref = _settingsDoc(ownerUid);
    try {
      final snap = await ref.get().timeout(_timeout);
      if (snap.exists && snap.data() != null) {
        return AttendanceSettingsModel.fromMap(
          snap.data()!,
          ownerUid: ownerUid,
          libraryId: defaultLibraryId,
        );
      }
      final defaults = AttendanceSettingsModel.defaultFor(ownerUid: ownerUid);
      try {
        await SafeFirestoreWriteService.instance.create(
          ref,
          defaults.toCreateMap(useServerTimestamps: true),
        );
      } catch (_) {
        // Ignore if subscription is read-only; return defaults cleanly.
      }
      return defaults;
    } on FirebaseException catch (e) {
      throw Exception(
        friendlyErrorMessage(e, fallback: 'Could not load QR settings.'),
      );
    }
  }

  Future<AttendanceSettingsModel> saveSettings(
    AttendanceSettingsModel settings, {
    bool regenerateSecret = false,
  }) async {
    final ownerUid = _requireOwnerUid();
    final ref = _settingsDoc(ownerUid);
    final target = regenerateSecret
        ? settings.copyWith(
            qrSecret: AttendanceSettingsModel.generateSecureSecret(),
            qrVersion: settings.qrVersion + 1,
          )
        : settings;

    try {
      await SafeFirestoreWriteService.instance.runGuardedTransaction<void>(
        _firestore,
        (transaction) async {
          final snap = await transaction.get(ref);
          if (!snap.exists) {
            transaction.set(ref, target.toCreateMap(useServerTimestamps: true));
          } else {
            transaction.update(
              ref,
              target.toUpdateMap(useServerTimestamps: true),
            );
          }
        },
      );
      return target;
    } on FirebaseException catch (e) {
      throw Exception(
        friendlyErrorMessage(e, fallback: 'Failed to save QR settings.'),
      );
    }
  }

  Future<StudentAppLinkStatus?> loadStudentAppLink(String studentId) async {
    final cleanId = studentId.trim();
    final ownerUid = currentOwnerUidOrNull;
    if (cleanId.isEmpty || ownerUid == null || ownerUid.trim().isEmpty) {
      return null;
    }
    try {
      final snap = await _libraryDoc(ownerUid.trim())
          .collection('student_app_links')
          .doc(cleanId)
          .get()
          .timeout(_timeout);
      if (!snap.exists || snap.data() == null) {
        return const StudentAppLinkStatus.unlinked();
      }
      return StudentAppLinkStatus.fromMap(snap.data()!);
    } on FirebaseException catch (e) {
      throw Exception(
        friendlyErrorMessage(
          e,
          fallback: 'Unable to check Student App link status.',
        ),
      );
    }
  }

  Future<StudentLinkCodeResult> createStudentLinkCode(String studentId) async {
    final cleanId = studentId.trim();
    if (cleanId.isEmpty) {
      throw Exception('Student ID is required.');
    }
    try {
      final callable = FirebaseFunctions.instance.httpsCallable(
        'createStudentLinkCode',
        options: HttpsCallableOptions(timeout: const Duration(seconds: 20)),
      );
      final response = await callable.call(<String, dynamic>{
        'studentId': cleanId,
      });
      final map = Map<String, dynamic>.from(response.data as Map);
      return StudentLinkCodeResult(
        code: (map['code'] ?? '').toString().trim(),
        expiresAtMs: AttendanceDateUtils.readInt(map['expiresAtMs']),
      );
    } on FirebaseFunctionsException catch (e) {
      throw Exception(
        e.message?.trim().isNotEmpty == true
            ? e.message!.trim()
            : 'Could not generate link code.',
      );
    } catch (e) {
      throw Exception(
        friendlyErrorMessage(e, fallback: 'Could not generate link code.'),
      );
    }
  }

  Future<void> unlinkStudentApp(String studentId) async {
    final cleanId = studentId.trim();
    if (cleanId.isEmpty) return;
    try {
      final callable = FirebaseFunctions.instance.httpsCallable(
        'unlinkStudentLibrary',
        options: HttpsCallableOptions(timeout: const Duration(seconds: 20)),
      );
      await callable.call(<String, dynamic>{'studentId': cleanId});
    } on FirebaseFunctionsException catch (e) {
      throw Exception(
        e.message?.trim().isNotEmpty == true
            ? e.message!.trim()
            : 'Could not unlink Student App.',
      );
    } catch (e) {
      throw Exception(
        friendlyErrorMessage(e, fallback: 'Could not unlink Student App.'),
      );
    }
  }

  Future<void> resetStudentDeviceLock(String studentId) async {
    final cleanId = studentId.trim();
    if (cleanId.isEmpty) return;
    try {
      final callable = FirebaseFunctions.instance.httpsCallable(
        'manageStudentAppDirectory',
        options: HttpsCallableOptions(timeout: const Duration(seconds: 20)),
      );
      await callable.call(<String, dynamic>{
        'action': 'resetStudentDevice',
        'studentId': cleanId,
      });
    } on FirebaseFunctionsException catch (e) {
      throw Exception(
        e.message?.trim().isNotEmpty == true
            ? e.message!.trim()
            : 'Could not reset student device lock.',
      );
    } catch (e) {
      throw Exception(
        friendlyErrorMessage(
          e,
          fallback: 'Could not reset student device lock.',
        ),
      );
    }
  }
}

class StudentAppLinkStatus {
  const StudentAppLinkStatus({
    required this.isLinked,
    this.studentAuthUid = '',
    this.globalStudentCode = '',
    this.studentEmail = '',
    this.linkedAt,
    this.hasBoundDevice = false,
    this.boundDeviceLabel = '',
    this.deviceBoundAt,
  });

  const StudentAppLinkStatus.unlinked()
      : isLinked = false,
        studentAuthUid = '',
        globalStudentCode = '',
        studentEmail = '',
        linkedAt = null,
        hasBoundDevice = false,
        boundDeviceLabel = '',
        deviceBoundAt = null;

  final bool isLinked;
  final String studentAuthUid;
  final String globalStudentCode;
  final String studentEmail;
  final DateTime? linkedAt;
  final bool hasBoundDevice;
  final String boundDeviceLabel;
  final DateTime? deviceBoundAt;

  factory StudentAppLinkStatus.fromMap(Map<String, dynamic> map) {
    final authUid = (map['studentAuthUid'] ?? '').toString().trim();
    final deviceHash = (map['boundDeviceIdHash'] ?? '').toString().trim();
    final deviceLabel = (map['boundDeviceLabel'] ?? '').toString().trim();
    return StudentAppLinkStatus(
      isLinked: authUid.isNotEmpty,
      studentAuthUid: authUid,
      globalStudentCode: (map['globalStudentCode'] ?? '').toString().trim(),
      studentEmail: (map['studentEmail'] ?? '').toString().trim(),
      linkedAt: AttendanceDateUtils.parseTimestamp(map['linkedAt']),
      hasBoundDevice: deviceHash.isNotEmpty || deviceLabel.isNotEmpty,
      boundDeviceLabel: deviceLabel,
      deviceBoundAt: AttendanceDateUtils.parseTimestamp(map['deviceBoundAt']),
    );
  }
}

class StudentLinkCodeResult {
  const StudentLinkCodeResult({
    required this.code,
    required this.expiresAtMs,
  });

  final String code;
  final int expiresAtMs;
}
