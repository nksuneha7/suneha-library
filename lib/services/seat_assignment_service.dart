import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/seat_assignment_model.dart';
import 'safe_firestore_write_service.dart';
import 'student_code_service.dart';
import 'student_entitlement_service.dart';
import 'student_save_timing.dart';

typedef StudentCreationTransactionWriter = void Function(
  Transaction transaction,
  StudentCreationTransactionContext context,
);

typedef AssignmentChangeTransactionWriter = void Function(
  Transaction transaction,
  AssignmentChangeTransactionContext context,
);

typedef StudentRestoreTransactionWriter = void Function(
  Transaction transaction,
  StudentRestoreTransactionContext context,
);

class SeatAssignmentDraft {
  const SeatAssignmentDraft({
    required this.seatId,
    required this.shiftId,
  });

  final String seatId;
  final String shiftId;
}

class StudentCreationTransactionContext {
  StudentCreationTransactionContext({
    required this.studentRef,
    required this.studentData,
    required this.code,
    required this.assignmentId,
    required this.seatData,
    required this.shiftData,
    required this.physicalSeatBecameOccupied,
  });

  final DocumentReference<Map<String, dynamic>> studentRef;
  final Map<String, dynamic> studentData;
  final StudentCodeAllocation code;
  final String assignmentId;
  final Map<String, dynamic>? seatData;
  final Map<String, dynamic>? shiftData;
  final bool physicalSeatBecameOccupied;
}

class AssignmentChangeTransactionContext {
  const AssignmentChangeTransactionContext({
    required this.studentRef,
    required this.studentData,
    required this.oldAssignmentId,
    required this.newAssignmentId,
    required this.oldSeatBecameVacant,
    required this.newSeatBecameOccupied,
    required this.oldSeatId,
    required this.newSeatId,
    required this.oldRoomId,
    required this.newRoomId,
    required this.oldShiftId,
    required this.newShiftId,
  });

  final DocumentReference<Map<String, dynamic>> studentRef;
  final Map<String, dynamic> studentData;
  final String oldAssignmentId;
  final String newAssignmentId;
  final bool oldSeatBecameVacant;
  final bool newSeatBecameOccupied;
  final String oldSeatId;
  final String newSeatId;
  final String oldRoomId;
  final String newRoomId;
  final String oldShiftId;
  final String newShiftId;
}

enum StudentRestoreStatus {
  restoredWithAssignment,
  reassignmentRequired,
  alreadyRestored,
}

class StudentRestoreResult {
  const StudentRestoreResult({
    required this.studentId,
    required this.status,
    required this.assignmentId,
  });

  final String studentId;
  final StudentRestoreStatus status;
  final String assignmentId;

  bool get reassignmentRequired =>
      status == StudentRestoreStatus.reassignmentRequired;

  String get ownerMessage => reassignmentRequired
      ? 'Student restored. Select a new Room, Seat or Shift to complete the assignment.'
      : status == StudentRestoreStatus.alreadyRestored
          ? 'Student was already restored.'
          : 'Student and the original Seat assignment were restored.';
}

class StudentRestoreTransactionContext {
  const StudentRestoreTransactionContext({
    required this.studentRef,
    required this.studentData,
    required this.assignmentRestored,
    required this.physicalSeatBecameOccupied,
    required this.roomId,
  });

  final DocumentReference<Map<String, dynamic>> studentRef;
  final Map<String, dynamic> studentData;
  final bool assignmentRestored;
  final bool physicalSeatBecameOccupied;
  final String roomId;
}

class StudentCreationResult {
  const StudentCreationResult({
    required this.studentId,
    required this.studentCode,
    required this.studentCodeNumber,
    required this.assignmentId,
  });

  final String studentId;
  final String studentCode;
  final int studentCodeNumber;
  final String assignmentId;
}

class SeatAssignmentService {
  SeatAssignmentService({
    FirebaseFirestore? firestore,
  }) : _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _firestore;

  CollectionReference<Map<String, dynamic>> _collection(
    String ownerUid,
    String libraryId,
    String name,
  ) {
    return _firestore
        .collection('users')
        .doc(ownerUid)
        .collection('libraries')
        .doc(libraryId)
        .collection(name);
  }

  Stream<List<SeatAssignmentModel>> watchSeatAssignments({
    required String ownerUid,
    required String libraryId,
    required String seatId,
  }) {
    return _collection(ownerUid, libraryId, 'seat_assignments')
        .where('seatId', isEqualTo: seatId.trim())
        .where('isActive', isEqualTo: true)
        .orderBy('startMinutes')
        .snapshots()
        .map(
          (snapshot) => snapshot.docs
              .map(
                (doc) => SeatAssignmentModel.fromFirestore(doc.id, doc.data()),
              )
              .toList(growable: false),
        );
  }

  Future<Map<String, dynamic>?> loadStudent({
    required String ownerUid,
    required String libraryId,
    required String studentId,
  }) async {
    final snapshot = await _collection(ownerUid, libraryId, 'students')
        .doc(studentId)
        .get(const GetOptions(source: Source.server));

    if (!snapshot.exists || snapshot.data()?['isDeleted'] == true) {
      return null;
    }

    return snapshot.data();
  }

  Future<List<Map<String, dynamic>>> availableSeatsForShift({
    required String ownerUid,
    required String libraryId,
    required String shiftId,
    String excludeAssignmentId = '',
  }) async {
    final shiftSnapshot = await _collection(ownerUid, libraryId, 'shifts')
        .doc(shiftId.trim())
        .get(const GetOptions(source: Source.server));

    if (!shiftSnapshot.exists || shiftSnapshot.data()?['isActive'] != true) {
      throw const SeatAssignmentException(
        'Select an active manually-created Shift first.',
      );
    }

    final shiftData = shiftSnapshot.data()!;

    final requestedRange = ShiftTimeRange.parse(
      start: (shiftData['startTime'] ?? '').toString(),
      end: (shiftData['endTime'] ?? '').toString(),
    );

    final results = await Future.wait([
      _collection(ownerUid, libraryId, 'seats')
          .get(const GetOptions(source: Source.server)),
      _collection(ownerUid, libraryId, 'seat_assignments')
          .where('isActive', isEqualTo: true)
          .get(const GetOptions(source: Source.server)),
    ]);

    final seatSnapshot = results[0];
    final assignmentSnapshot = results[1];

    final bySeat = <String, List<SeatAssignmentModel>>{};

    for (final document in assignmentSnapshot.docs) {
      if (document.id == excludeAssignmentId) {
        continue;
      }

      final assignment =
          SeatAssignmentModel.fromFirestore(document.id, document.data());

      bySeat.putIfAbsent(assignment.seatId, () => []).add(assignment);
    }

    final available = <Map<String, dynamic>>[];

    for (final document in seatSnapshot.docs) {
      final data = document.data();

      if (data['isActive'] == false) {
        continue;
      }

      final assignmentsForSeat = bySeat[document.id] ?? const [];

      final unresolvedLegacy =
          assignmentsForSeat.isEmpty && _hasUnresolvedLegacyOccupancy(data);

      final conflicts = assignmentsForSeat.any(
        (assignment) =>
            assignment.shiftId == shiftId.trim() ||
            assignment.range.overlaps(requestedRange),
      );

      if (unresolvedLegacy || conflicts) {
        continue;
      }

      available.add(<String, dynamic>{
        ...data,
        'id': document.id,
        'seatDocId': document.id,
      });
    }

    available.sort((left, right) {
      final byRoom = (left['roomName'] ?? '')
          .toString()
          .compareTo((right['roomName'] ?? '').toString());

      return byRoom != 0
          ? byRoom
          : _seatNumber('', left).compareTo(_seatNumber('', right));
    });

    return available;
  }

  Future<StudentCreationResult> createStudent({
    required String ownerUid,
    required String libraryId,
    required DocumentReference<Map<String, dynamic>> studentRef,
    required Map<String, dynamic> studentData,
    SeatAssignmentDraft? assignment,
    StudentCreationTransactionWriter? writeExistingBusinessData,
  }) async {
    final normalizedOwner = ownerUid.trim();
    final normalizedLibrary = libraryId.trim();

    if (normalizedOwner.isEmpty || normalizedLibrary.isEmpty) {
      throw ArgumentError(
        'Authenticated owner and library are required.',
      );
    }

    if (studentRef.id.trim().isEmpty) {
      throw ArgumentError(
        'A preallocated Student document ID is required.',
      );
    }

    final counterRef =
        _collection(normalizedOwner, normalizedLibrary, 'counters')
            .doc('student_code');

    final timing = StudentSaveTiming();
    final transactionTimer = Stopwatch()..start();

    try {
      return await SafeFirestoreWriteService.instance.runGuardedTransaction(
        _firestore,
        (transaction) async {
          Map<String, dynamic>? seatData;
          Map<String, dynamic>? shiftData;

          var assignmentId = '';
          var seatBecameOccupied = false;

          DocumentReference<Map<String, dynamic>>? shiftRef;
          DocumentReference<Map<String, dynamic>>? shiftOperationRef;
          DocumentReference<Map<String, dynamic>>? assignmentRef;
          DocumentReference<Map<String, dynamic>>? scheduleRef;
          DocumentReference<Map<String, dynamic>>? seatRef;

          if (assignment != null) {
            final seatId = assignment.seatId.trim();
            final shiftId = assignment.shiftId.trim();

            assignmentId = seatAssignmentId(shiftId, seatId);

            seatRef = _collection(
              normalizedOwner,
              normalizedLibrary,
              'seats',
            ).doc(seatId);

            shiftRef = _collection(
              normalizedOwner,
              normalizedLibrary,
              'shifts',
            ).doc(shiftId);

            shiftOperationRef = _collection(
              normalizedOwner,
              normalizedLibrary,
              'shift_schedule_operations',
            ).doc(shiftId);

            assignmentRef = _collection(
              normalizedOwner,
              normalizedLibrary,
              'seat_assignments',
            ).doc(assignmentId);

            scheduleRef = _collection(
              normalizedOwner,
              normalizedLibrary,
              'seat_schedules',
            ).doc(seatId);
          }

          // Issue all independent transaction reads in one batch before validation.
          final snapshots =
              await Future.wait<DocumentSnapshot<Map<String, dynamic>>>([
            transaction.get(counterRef),
            if (assignment != null) ...[
              transaction.get(seatRef!),
              transaction.get(shiftRef!),
              transaction.get(shiftOperationRef!),
              transaction.get(assignmentRef!),
              transaction.get(scheduleRef!),
            ],
          ]);

          final counterSnapshot = snapshots[0];
          final code = await timing.measure('code_generation', () {
            return StudentCodeService.nextFromCounter(
              lastNumber: counterSnapshot.exists
                  ? _positiveInt(counterSnapshot.data()?['lastNumber'])
                  : null,
              resolveInitialCounter: () => _resolveSafeInitialCounter(
                ownerUid: normalizedOwner,
                libraryId: normalizedLibrary,
              ),
            );
          });

          Map<String, dynamic> activeAssignments = <String, dynamic>{};

          ShiftTimeRange? range;

          if (assignment != null) {
            final shiftId = assignment.shiftId.trim();
            final seatSnapshot = snapshots[1];
            final shiftSnapshot = snapshots[2];
            final shiftOperationSnapshot = snapshots[3];
            final assignmentSnapshot = snapshots[4];
            final scheduleSnapshot = snapshots[5];

            if (!seatSnapshot.exists ||
                seatSnapshot.data()?['isActive'] == false) {
              throw const SeatAssignmentException(
                'Selected Seat is unavailable.',
              );
            }

            if (!shiftSnapshot.exists ||
                shiftSnapshot.data()?['isActive'] != true) {
              throw const SeatAssignmentException(
                'Select an active manually-created Shift.',
              );
            }

            _assertShiftScheduleIdle(
              shiftOperationSnapshot.data(),
            );

            if (assignmentSnapshot.data()?['isActive'] == true) {
              throw const SeatAssignmentConflictException(
                'This Seat is already assigned in the selected Shift.',
              );
            }

            seatData = Map<String, dynamic>.from(
              seatSnapshot.data()!,
            );

            shiftData = Map<String, dynamic>.from(
              shiftSnapshot.data()!,
            );

            range = ShiftTimeRange.parse(
              start: (shiftData['startTime'] ?? '').toString(),
              end: (shiftData['endTime'] ?? '').toString(),
            );

            activeAssignments = _activeAssignmentMap(scheduleSnapshot.data());

            _assertNoLegacyOrScheduleConflict(
              seatData: seatData,
              activeAssignments: activeAssignments,
              requestedShiftId: shiftId,
              requestedRange: range,
            );

            seatBecameOccupied = activeAssignments.isEmpty;
          }

          final finalStudentData = Map<String, dynamic>.from(studentData)
            ..['id'] = studentRef.id
            ..['ownerUid'] = normalizedOwner
            ..['libraryId'] = normalizedLibrary
            ..addAll(code.studentFields)
            ..['assignmentId'] = assignmentId
            ..['isSeatAssigned'] = assignment != null;

          if (assignment != null &&
              seatData != null &&
              shiftData != null &&
              range != null &&
              assignmentRef != null &&
              scheduleRef != null &&
              seatRef != null) {
            final seatNumber = _seatNumber(
              seatRef.id,
              seatData,
            );

            final roomId = (seatData['roomId'] ?? '').toString().trim();

            final roomName = (seatData['roomName'] ?? '').toString().trim();

            final shiftName = (shiftData['shiftName'] ?? '').toString().trim();

            final startTime = (shiftData['startTime'] ?? '').toString().trim();

            final endTime = (shiftData['endTime'] ?? '').toString().trim();

            finalStudentData
              ..['seatDocId'] = seatRef.id
              ..['seatId'] = seatNumber
              ..['seatIdLower'] = seatNumber.toLowerCase()
              ..['roomId'] = roomId
              ..['roomName'] = roomName
              ..['shiftId'] = assignment.shiftId.trim()
              ..['shiftName'] = shiftName
              ..['shiftStartTime'] = startTime
              ..['shiftEndTime'] = endTime;

            final scheduleEntry = SeatScheduleEntry(
              assignmentId: assignmentId,
              studentId: studentRef.id,
              shiftId: assignment.shiftId.trim(),
              range: range,
            );

            activeAssignments[assignmentId] = scheduleEntry.toMap();

            transaction.set(
              assignmentRef,
              <String, dynamic>{
                'assignmentId': assignmentId,
                'ownerUid': normalizedOwner,
                'libraryId': normalizedLibrary,
                'studentId': studentRef.id,
                'studentCode': code.code,
                'studentName':
                    (finalStudentData['studentName'] ?? '').toString(),
                'seatId': seatRef.id,
                'seatNumber': seatNumber,
                'roomId': roomId,
                'roomName': roomName,
                'shiftId': assignment.shiftId.trim(),
                'shiftName': shiftName,
                'shiftStartTime': startTime,
                'shiftEndTime': endTime,
                'startMinutes': range.startMinutes,
                'endMinutes': range.endMinutes,
                'crossesMidnight': range.crossesMidnight,
                'isActive': true,
                'createdAt': FieldValue.serverTimestamp(),
                'updatedAt': FieldValue.serverTimestamp(),
                'releasedAt': null,
                'releaseReason': '',
              },
            );

            transaction.set(
              scheduleRef,
              <String, dynamic>{
                'ownerUid': normalizedOwner,
                'libraryId': normalizedLibrary,
                'seatId': seatRef.id,
                'activeAssignments': activeAssignments,
                'updatedAt': FieldValue.serverTimestamp(),
              },
            );

            transaction.set(
              seatRef,
              <String, dynamic>{
                'activeAssignmentCount': activeAssignments.length,
                'status': 'occupied',
                if (seatBecameOccupied) 'studentId': studentRef.id,
                if (seatBecameOccupied)
                  'studentName':
                      (finalStudentData['studentName'] ?? '').toString(),
                'updatedAt': FieldValue.serverTimestamp(),
              },
              SetOptions(merge: true),
            );
          }

          final context = StudentCreationTransactionContext(
            studentRef: studentRef,
            studentData: finalStudentData,
            code: code,
            assignmentId: assignmentId,
            seatData: seatData,
            shiftData: shiftData,
            physicalSeatBecameOccupied: seatBecameOccupied,
          );

          writeExistingBusinessData?.call(
            transaction,
            context,
          );

          transaction.set(
            studentRef,
            finalStudentData,
          );

          transaction.set(
            counterRef,
            <String, dynamic>{
              'ownerUid': normalizedOwner,
              'libraryId': normalizedLibrary,
              'lastNumber': code.number,
              'lastStudentId': studentRef.id,
              'updatedAt': FieldValue.serverTimestamp(),
            },
          );

          return StudentCreationResult(
            studentId: studentRef.id,
            studentCode: code.code,
            studentCodeNumber: code.number,
            assignmentId: assignmentId,
          );
        },
      );
    } on FirebaseException catch (error) {
      if (_isOfflineError(error)) {
        throw const StudentCodeOnlineRequiredException();
      }

      rethrow;
    } on TimeoutException {
      throw const StudentCodeOnlineRequiredException();
    } finally {
      timing.report('transaction', transactionTimer);
    }
  }

  Future<void> changeStudentAssignment({
    required String ownerUid,
    required String libraryId,
    required String studentId,
    required SeatAssignmentDraft? newAssignment,
    required Map<String, dynamic> studentAssignmentPatch,
    String releaseReason = 'assignment_changed',
    bool deleteStudentDocument = false,
    bool preserveFinancialFields = false,
    AssignmentChangeTransactionWriter? writeExistingBusinessData,
  }) async {
    final students = _collection(ownerUid, libraryId, 'students');

    final assignments = _collection(ownerUid, libraryId, 'seat_assignments');

    final schedules = _collection(ownerUid, libraryId, 'seat_schedules');

    final seats = _collection(ownerUid, libraryId, 'seats');

    final shifts = _collection(ownerUid, libraryId, 'shifts');

    final studentRef = students.doc(studentId.trim());

    await SafeFirestoreWriteService.instance.runGuardedTransaction(
      _firestore,
      (transaction) async {
        final studentSnapshot = await transaction.get(studentRef);

        if (!studentSnapshot.exists) {
          throw const SeatAssignmentException(
            'Student was not found.',
          );
        }

        final studentData = Map<String, dynamic>.from(studentSnapshot.data()!);

        final studentCode =
            (studentData['studentCode'] ?? '').toString().trim();

        final studentCodeNumber =
            _positiveInt(studentData['studentCodeNumber']);

        if (!StudentCodeService.isCanonical(studentCode) ||
            studentCodeNumber <= 0 ||
            studentCode != StudentCodeService.format(studentCodeNumber)) {
          throw const StudentCodeMigrationRequiredException();
        }

        final oldSeatId = (studentData['seatDocId'] ?? '').toString().trim();

        final oldShiftId = (studentData['shiftId'] ?? '').toString().trim();

        final oldAssignmentId =
            (studentData['assignmentId'] ?? '').toString().trim().isNotEmpty
                ? studentData['assignmentId'].toString().trim()
                : oldSeatId.isNotEmpty && oldShiftId.isNotEmpty
                    ? seatAssignmentId(
                        oldShiftId,
                        oldSeatId,
                      )
                    : '';

        final newSeatId = newAssignment?.seatId.trim() ?? '';

        final newShiftId = newAssignment?.shiftId.trim() ?? '';

        final newAssignmentId = newAssignment == null
            ? ''
            : seatAssignmentId(
                newShiftId,
                newSeatId,
              );

        final unchangedAssignment =
            oldAssignmentId.isNotEmpty && oldAssignmentId == newAssignmentId;

        // Deduplicate by document path and execute all remaining reads in parallel.
        final pendingReads =
            <String, Future<DocumentSnapshot<Map<String, dynamic>>>>{};

        Future<DocumentSnapshot<Map<String, dynamic>>> queueRead(
          DocumentReference<Map<String, dynamic>> ref,
        ) {
          return pendingReads.putIfAbsent(
            ref.path,
            () => transaction.get(ref),
          );
        }

        final shiftOperations = _collection(
          ownerUid,
          libraryId,
          'shift_schedule_operations',
        );

        final oldAssignmentFuture = oldAssignmentId.isNotEmpty
            ? queueRead(assignments.doc(oldAssignmentId))
            : null;
        final oldScheduleFuture = oldAssignmentId.isNotEmpty
            ? queueRead(schedules.doc(oldSeatId))
            : null;
        if (oldAssignmentId.isNotEmpty) {
          // Read old seat inside the transaction so concurrent edits contend safely.
          queueRead(seats.doc(oldSeatId));
        }
        final oldShiftOperationFuture = oldShiftId.isNotEmpty
            ? queueRead(shiftOperations.doc(oldShiftId))
            : null;

        final needsNewReads = newAssignment != null && !unchangedAssignment;
        final newAssignmentFuture =
            needsNewReads ? queueRead(assignments.doc(newAssignmentId)) : null;
        final newScheduleFuture =
            needsNewReads ? queueRead(schedules.doc(newSeatId)) : null;
        final newSeatFuture =
            needsNewReads ? queueRead(seats.doc(newSeatId)) : null;
        final newShiftFuture =
            needsNewReads ? queueRead(shifts.doc(newShiftId)) : null;
        final newShiftOperationFuture =
            needsNewReads ? queueRead(shiftOperations.doc(newShiftId)) : null;

        if (pendingReads.isNotEmpty) {
          await Future.wait(pendingReads.values);
        }

        final oldAssignmentSnapshot =
            oldAssignmentFuture != null ? await oldAssignmentFuture : null;
        final oldScheduleSnapshot =
            oldScheduleFuture != null ? await oldScheduleFuture : null;

        if (oldAssignmentId.isNotEmpty &&
            oldAssignmentSnapshot?.data()?['isActive'] != true) {
          throw const SeatAssignmentMigrationRequiredException();
        }

        final oldShiftOperationSnapshot = oldShiftOperationFuture != null
            ? await oldShiftOperationFuture
            : null;
        if (oldShiftOperationSnapshot != null) {
          _assertShiftScheduleIdle(
            oldShiftOperationSnapshot.data(),
          );
        }

        final newAssignmentSnapshot =
            newAssignmentFuture != null ? await newAssignmentFuture : null;
        final newScheduleSnapshot =
            newScheduleFuture != null ? await newScheduleFuture : null;
        final newSeatSnapshot =
            newSeatFuture != null ? await newSeatFuture : null;
        final newShiftSnapshot =
            newShiftFuture != null ? await newShiftFuture : null;
        final newShiftOperationSnapshot = newShiftOperationFuture != null
            ? await newShiftOperationFuture
            : null;

        if (needsNewReads) {
          _assertShiftScheduleIdle(
            newShiftOperationSnapshot?.data(),
          );

          if (!newSeatSnapshot!.exists ||
              newSeatSnapshot.data()?['isActive'] == false) {
            throw const SeatAssignmentException(
              'Selected Seat is unavailable.',
            );
          }

          if (!newShiftSnapshot!.exists ||
              newShiftSnapshot.data()?['isActive'] != true) {
            throw const SeatAssignmentException(
              'Select an active manually-created Shift.',
            );
          }

          if (newAssignmentSnapshot!.data()?['isActive'] == true) {
            throw const SeatAssignmentConflictException(
              'This Seat is already assigned in the selected Shift.',
            );
          }
        }

        var oldActive = _activeAssignmentMap(oldScheduleSnapshot?.data());

        if (oldAssignmentId.isNotEmpty &&
            !oldActive.containsKey(oldAssignmentId)) {
          throw const SeatAssignmentMigrationRequiredException();
        }

        if (!unchangedAssignment && oldAssignmentId.isNotEmpty) {
          oldActive.remove(oldAssignmentId);
        }

        var newActive = oldSeatId == newSeatId
            ? oldActive
            : _activeAssignmentMap(
                newScheduleSnapshot?.data(),
              );

        Map<String, dynamic>? newSeatData;
        Map<String, dynamic>? newShiftData;
        ShiftTimeRange? newRange;

        if (newAssignment != null && !unchangedAssignment) {
          newSeatData = Map<String, dynamic>.from(
            newSeatSnapshot!.data()!,
          );

          newShiftData = Map<String, dynamic>.from(
            newShiftSnapshot!.data()!,
          );

          newRange = ShiftTimeRange.parse(
            start: (newShiftData['startTime'] ?? '').toString(),
            end: (newShiftData['endTime'] ?? '').toString(),
          );

          _assertNoLegacyOrScheduleConflict(
            seatData: newSeatData,
            activeAssignments: newActive,
            requestedShiftId: newShiftId,
            requestedRange: newRange,
          );
        }

        if (unchangedAssignment) {
          transaction.update(
            assignments.doc(oldAssignmentId),
            <String, dynamic>{
              'studentName': (studentAssignmentPatch['studentName'] ??
                      studentData['studentName'] ??
                      '')
                  .toString(),
              'updatedAt': FieldValue.serverTimestamp(),
            },
          );
        }

        final oldSeatBecameVacant = oldAssignmentId.isNotEmpty &&
            !unchangedAssignment &&
            oldSeatId != newSeatId &&
            oldActive.isEmpty;

        final newSeatBecameOccupied = newAssignment != null &&
            !unchangedAssignment &&
            oldSeatId != newSeatId &&
            newActive.isEmpty;

        if (!unchangedAssignment && oldAssignmentId.isNotEmpty) {
          transaction.update(
            assignments.doc(oldAssignmentId),
            <String, dynamic>{
              'isActive': false,
              'releasedAt': FieldValue.serverTimestamp(),
              'releaseReason': releaseReason,
              'updatedAt': FieldValue.serverTimestamp(),
            },
          );

          transaction.set(
            schedules.doc(oldSeatId),
            <String, dynamic>{
              'ownerUid': ownerUid,
              'libraryId': libraryId,
              'seatId': oldSeatId,
              'activeAssignments': oldActive,
              'updatedAt': FieldValue.serverTimestamp(),
            },
          );

          transaction.set(
            seats.doc(oldSeatId),
            _legacySeatOccupancyPatch(oldActive),
            SetOptions(merge: true),
          );
        }

        final finalStudentPatch = sanitizeAssignmentMovePatch(
          studentAssignmentPatch,
          preserveFinancialFields: preserveFinancialFields,
        )..['updatedAt'] = FieldValue.serverTimestamp();

        if (newAssignment == null) {
          finalStudentPatch
            ..['assignmentId'] = ''
            ..['isSeatAssigned'] = false
            ..['seatDocId'] = ''
            ..['seatId'] = ''
            ..['seatIdLower'] = ''
            ..['roomId'] = ''
            ..['roomName'] = ''
            ..['shiftId'] = ''
            ..['shiftName'] = ''
            ..['shiftStartTime'] = ''
            ..['shiftEndTime'] = '';
        } else if (!unchangedAssignment &&
            newSeatData != null &&
            newShiftData != null &&
            newRange != null) {
          final seatNumber = _seatNumber(newSeatId, newSeatData);

          final roomId = (newSeatData['roomId'] ?? '').toString().trim();

          final roomName = (newSeatData['roomName'] ?? '').toString().trim();

          final shiftName = (newShiftData['shiftName'] ?? '').toString().trim();

          final startTime = (newShiftData['startTime'] ?? '').toString().trim();

          final endTime = (newShiftData['endTime'] ?? '').toString().trim();

          newActive[newAssignmentId] = SeatScheduleEntry(
            assignmentId: newAssignmentId,
            studentId: studentId,
            shiftId: newShiftId,
            range: newRange,
          ).toMap();

          transaction.set(
            assignments.doc(newAssignmentId),
            <String, dynamic>{
              'assignmentId': newAssignmentId,
              'ownerUid': ownerUid,
              'libraryId': libraryId,
              'studentId': studentId,
              'studentCode': studentCode,
              'studentName': (studentData['studentName'] ?? '').toString(),
              'seatId': newSeatId,
              'seatNumber': seatNumber,
              'roomId': roomId,
              'roomName': roomName,
              'shiftId': newShiftId,
              'shiftName': shiftName,
              'shiftStartTime': startTime,
              'shiftEndTime': endTime,
              'startMinutes': newRange.startMinutes,
              'endMinutes': newRange.endMinutes,
              'crossesMidnight': newRange.crossesMidnight,
              'isActive': true,
              'createdAt': FieldValue.serverTimestamp(),
              'updatedAt': FieldValue.serverTimestamp(),
              'releasedAt': null,
              'releaseReason': '',
            },
          );

          transaction.set(
            schedules.doc(newSeatId),
            <String, dynamic>{
              'ownerUid': ownerUid,
              'libraryId': libraryId,
              'seatId': newSeatId,
              'activeAssignments': newActive,
              'updatedAt': FieldValue.serverTimestamp(),
            },
          );

          transaction.set(
            seats.doc(newSeatId),
            _legacySeatOccupancyPatch(newActive),
            SetOptions(merge: true),
          );

          finalStudentPatch
            ..['assignmentId'] = newAssignmentId
            ..['isSeatAssigned'] = true
            ..['seatDocId'] = newSeatId
            ..['seatId'] = seatNumber
            ..['seatIdLower'] = seatNumber.toLowerCase()
            ..['roomId'] = roomId
            ..['roomName'] = roomName
            ..['shiftId'] = newShiftId
            ..['shiftName'] = shiftName
            ..['shiftStartTime'] = startTime
            ..['shiftEndTime'] = endTime;
        }

        final context = AssignmentChangeTransactionContext(
          studentRef: studentRef,
          studentData: studentData,
          oldAssignmentId: oldAssignmentId,
          newAssignmentId: newAssignmentId,
          oldSeatBecameVacant: oldSeatBecameVacant,
          newSeatBecameOccupied: newSeatBecameOccupied,
          oldSeatId: oldSeatId,
          newSeatId: newSeatId,
          oldRoomId: (studentData['roomId'] ?? '').toString().trim(),
          newRoomId: (finalStudentPatch['roomId'] ?? '').toString().trim(),
          oldShiftId: oldShiftId,
          newShiftId: newShiftId,
        );

        writeExistingBusinessData?.call(
          transaction,
          context,
        );

        if (deleteStudentDocument) {
          transaction.delete(studentRef);
        } else {
          transaction.update(
            studentRef,
            finalStudentPatch,
          );
        }
      },
    );
  }

  Future<StudentCreationResult> createStudentWithEntitlement({
    required String ownerUid,
    required String libraryId,
    required DocumentReference<Map<String, dynamic>> studentRef,
    required Map<String, dynamic> studentData,
    SeatAssignmentDraft? assignment,
    StudentCreationTransactionWriter? writeExistingBusinessData,
  }) {
    return StudentEntitlementService.instance
        .runWithReservedCreationSlot<StudentCreationResult>(
      studentId: studentRef.id,
      operation: () => createStudent(
        ownerUid: ownerUid,
        libraryId: libraryId,
        studentRef: studentRef,
        studentData: studentData,
        assignment: assignment,
        writeExistingBusinessData: writeExistingBusinessData,
      ),
    );
  }



  Future<StudentRestoreResult> restoreStudentWithEntitlement({
    required String ownerUid,
    required String libraryId,
    required String studentId,
    StudentRestoreTransactionWriter? writeExistingBusinessData,
  }) async {
    try {
      return await StudentEntitlementService.instance
          .runWithReservedCreationSlot<StudentRestoreResult>(
        studentId: studentId,
        operation: () => restoreStudent(
          ownerUid: ownerUid,
          libraryId: libraryId,
          studentId: studentId,
          writeExistingBusinessData: writeExistingBusinessData,
        ),
      );
    } on StudentEntitlementException catch (error) {
      /*
       * Preserve the existing "already restored" behavior.
       * If another request already restored this Student,
       * let the existing restoreStudent() logic determine
       * whether the state is valid/already restored.
       */
      if (error.code == 'already-exists') {
        return restoreStudent(
          ownerUid: ownerUid,
          libraryId: libraryId,
          studentId: studentId,
          writeExistingBusinessData: writeExistingBusinessData,
        );
      }

      rethrow;
    }
  }

  Future<StudentRestoreResult> restoreStudent({
    required String ownerUid,
    required String libraryId,
    required String studentId,
    StudentRestoreTransactionWriter? writeExistingBusinessData,
  }) async {
    final normalizedOwner = ownerUid.trim();
    final normalizedLibrary = libraryId.trim();
    final normalizedStudent = studentId.trim();

    if (normalizedOwner.isEmpty ||
        normalizedLibrary.isEmpty ||
        normalizedStudent.isEmpty) {
      throw ArgumentError(
        'Owner, library and Student ID are required.',
      );
    }

    final students =
        _collection(normalizedOwner, normalizedLibrary, 'students');

    final deleted = _collection(
      normalizedOwner,
      normalizedLibrary,
      'deleted_records',
    );

    final assignments = _collection(
      normalizedOwner,
      normalizedLibrary,
      'seat_assignments',
    );

    final schedules = _collection(
      normalizedOwner,
      normalizedLibrary,
      'seat_schedules',
    );

    final seats = _collection(normalizedOwner, normalizedLibrary, 'seats');

    final shifts = _collection(normalizedOwner, normalizedLibrary, 'shifts');

    final studentRef = students.doc(normalizedStudent);

    final deletedRef = deleted.doc(normalizedStudent);

    return SafeFirestoreWriteService.instance.runGuardedTransaction(
      _firestore,
      (transaction) async {
        final initialSnapshots =
            await Future.wait<DocumentSnapshot<Map<String, dynamic>>>([
          transaction.get(studentRef),
          transaction.get(deletedRef),
        ]);
        final studentSnapshot = initialSnapshots[0];
        final deletedSnapshot = initialSnapshots[1];

        if (studentSnapshot.exists) {
          if (deletedSnapshot.exists) {
            throw const SeatAssignmentException(
              'Student restore state is inconsistent. Please contact support.',
            );
          }

          final data = studentSnapshot.data()!;

          return StudentRestoreResult(
            studentId: normalizedStudent,
            status: data['reassignmentRequired'] == true
                ? StudentRestoreStatus.reassignmentRequired
                : StudentRestoreStatus.alreadyRestored,
            assignmentId: (data['assignmentId'] ?? '').toString(),
          );
        }

        if (!deletedSnapshot.exists ||
            deletedSnapshot.data()?['module'] != 'students') {
          throw const SeatAssignmentException(
            'The deleted Student record was not found.',
          );
        }

        final archived = Map<String, dynamic>.from(
          deletedSnapshot.data()!,
        );

        final code = (archived['studentCode'] ?? '').toString().trim();

        final codeNumber = _positiveInt(
          archived['studentCodeNumber'],
        );

        if (!StudentCodeService.isCanonical(code) ||
            codeNumber <= 0 ||
            code != StudentCodeService.format(codeNumber)) {
          throw const StudentCodeMigrationRequiredException();
        }

        final originalSeatId = (archived['seatDocId'] ?? '').toString().trim();

        final originalShiftId = (archived['shiftId'] ?? '').toString().trim();

        final originalAssignmentId =
            (archived['assignmentId'] ?? '').toString().trim().isNotEmpty
                ? archived['assignmentId'].toString().trim()
                : originalSeatId.isNotEmpty && originalShiftId.isNotEmpty
                    ? seatAssignmentId(
                        originalShiftId,
                        originalSeatId,
                      )
                    : '';

        DocumentSnapshot<Map<String, dynamic>>? seatSnapshot;

        DocumentSnapshot<Map<String, dynamic>>? shiftSnapshot;

        DocumentSnapshot<Map<String, dynamic>>? assignmentSnapshot;

        DocumentSnapshot<Map<String, dynamic>>? scheduleSnapshot;

        if (originalAssignmentId.isNotEmpty) {
          final restoreSnapshots =
              await Future.wait<DocumentSnapshot<Map<String, dynamic>>>([
            transaction.get(seats.doc(originalSeatId)),
            transaction.get(shifts.doc(originalShiftId)),
            transaction.get(assignments.doc(originalAssignmentId)),
            transaction.get(schedules.doc(originalSeatId)),
            transaction.get(
              _collection(
                normalizedOwner,
                normalizedLibrary,
                'shift_schedule_operations',
              ).doc(originalShiftId),
            ),
          ]);
          seatSnapshot = restoreSnapshots[0];
          shiftSnapshot = restoreSnapshots[1];
          assignmentSnapshot = restoreSnapshots[2];
          scheduleSnapshot = restoreSnapshots[3];
          final operation = restoreSnapshots[4];

          _assertShiftScheduleIdle(
            operation.data(),
          );
        }

        final restored = Map<String, dynamic>.from(archived)
          ..remove('originalId')
          ..remove('module')
          ..remove('deletedAt')
          ..['id'] = normalizedStudent
          ..['ownerUid'] = normalizedOwner
          ..['libraryId'] = normalizedLibrary
          ..['isDeleted'] = false
          ..['updatedAt'] = FieldValue.serverTimestamp();

        final previousAssignment = <String, dynamic>{
          'assignmentId': originalAssignmentId,
          'seatDocId': originalSeatId,
          'seatId': (archived['seatId'] ?? '').toString(),
          'roomId': (archived['roomId'] ?? '').toString(),
          'roomName': (archived['roomName'] ?? '').toString(),
          'shiftId': originalShiftId,
          'shiftName': (archived['shiftName'] ?? '').toString(),
          'shiftStartTime': (archived['shiftStartTime'] ?? '').toString(),
          'shiftEndTime': (archived['shiftEndTime'] ?? '').toString(),
        };

        var assignmentAvailable = originalAssignmentId.isNotEmpty &&
            seatSnapshot?.exists == true &&
            seatSnapshot?.data()?['isActive'] != false &&
            shiftSnapshot?.exists == true &&
            shiftSnapshot?.data()?['isActive'] == true &&
            assignmentSnapshot?.data()?['isActive'] != true;

        var activeAssignments = <String, dynamic>{};

        ShiftTimeRange? range;

        if (assignmentAvailable) {
          activeAssignments = _activeAssignmentMap(
            scheduleSnapshot?.data(),
          );

          range = ShiftTimeRange.parse(
            start: (shiftSnapshot!.data()?['startTime'] ?? '').toString(),
            end: (shiftSnapshot.data()?['endTime'] ?? '').toString(),
          );

          try {
            _assertNoLegacyOrScheduleConflict(
              seatData: seatSnapshot!.data()!,
              activeAssignments: activeAssignments,
              requestedShiftId: originalShiftId,
              requestedRange: range,
            );
          } on SeatAssignmentException {
            assignmentAvailable = false;
          }
        }

        var physicalSeatBecameOccupied = false;
        var restoredRoomId = '';

        if (assignmentAvailable && range != null) {
          final seatData = seatSnapshot!.data()!;

          final shiftData = shiftSnapshot!.data()!;

          final seatNumber = _seatNumber(
            originalSeatId,
            seatData,
          );

          final roomId = (seatData['roomId'] ?? '').toString().trim();

          final roomName = (seatData['roomName'] ?? '').toString().trim();

          final shiftName = (shiftData['shiftName'] ?? '').toString().trim();

          final startTime = (shiftData['startTime'] ?? '').toString().trim();

          final endTime = (shiftData['endTime'] ?? '').toString().trim();

          physicalSeatBecameOccupied = activeAssignments.isEmpty;

          restoredRoomId = roomId;

          activeAssignments[originalAssignmentId] = SeatScheduleEntry(
            assignmentId: originalAssignmentId,
            studentId: normalizedStudent,
            shiftId: originalShiftId,
            range: range,
          ).toMap();

          restored
            ..['assignmentId'] = originalAssignmentId
            ..['isSeatAssigned'] = true
            ..['reassignmentRequired'] = false
            ..remove(
              'previousAssignmentSnapshot',
            )
            ..['seatDocId'] = originalSeatId
            ..['seatId'] = seatNumber
            ..['seatIdLower'] = seatNumber.toLowerCase()
            ..['roomId'] = roomId
            ..['roomName'] = roomName
            ..['shiftId'] = originalShiftId
            ..['shiftName'] = shiftName
            ..['shiftStartTime'] = startTime
            ..['shiftEndTime'] = endTime;

          transaction.set(
            assignments.doc(
              originalAssignmentId,
            ),
            <String, dynamic>{
              'assignmentId': originalAssignmentId,
              'ownerUid': normalizedOwner,
              'libraryId': normalizedLibrary,
              'studentId': normalizedStudent,
              'studentCode': code,
              'studentName': (restored['studentName'] ?? '').toString(),
              'seatId': originalSeatId,
              'seatNumber': seatNumber,
              'roomId': roomId,
              'roomName': roomName,
              'shiftId': originalShiftId,
              'shiftName': shiftName,
              'shiftStartTime': startTime,
              'shiftEndTime': endTime,
              'startMinutes': range.startMinutes,
              'endMinutes': range.endMinutes,
              'crossesMidnight': range.crossesMidnight,
              'isActive': true,
              'createdAt': FieldValue.serverTimestamp(),
              'updatedAt': FieldValue.serverTimestamp(),
              'releasedAt': null,
              'releaseReason': '',
            },
          );

          transaction.set(
            schedules.doc(originalSeatId),
            <String, dynamic>{
              'ownerUid': normalizedOwner,
              'libraryId': normalizedLibrary,
              'seatId': originalSeatId,
              'activeAssignments': activeAssignments,
              'updatedAt': FieldValue.serverTimestamp(),
            },
          );

          transaction.set(
            seats.doc(originalSeatId),
            _legacySeatOccupancyPatch(
              activeAssignments,
            ),
            SetOptions(merge: true),
          );
        } else {
          restored
            ..['assignmentId'] = ''
            ..['isSeatAssigned'] = false
            ..['reassignmentRequired'] = true
            ..['previousAssignmentSnapshot'] = previousAssignment
            ..['seatDocId'] = ''
            ..['seatId'] = ''
            ..['seatIdLower'] = ''
            ..['roomId'] = ''
            ..['roomName'] = ''
            ..['shiftId'] = ''
            ..['shiftName'] = ''
            ..['shiftStartTime'] = ''
            ..['shiftEndTime'] = '';
        }

        final context = StudentRestoreTransactionContext(
          studentRef: studentRef,
          studentData: restored,
          assignmentRestored: assignmentAvailable,
          physicalSeatBecameOccupied: physicalSeatBecameOccupied,
          roomId: restoredRoomId,
        );

        writeExistingBusinessData?.call(
          transaction,
          context,
        );

        transaction.set(
          studentRef,
          restored,
        );

        transaction.delete(
          deletedRef,
        );

        return StudentRestoreResult(
          studentId: normalizedStudent,
          status: assignmentAvailable
              ? StudentRestoreStatus.restoredWithAssignment
              : StudentRestoreStatus.reassignmentRequired,
          assignmentId: assignmentAvailable ? originalAssignmentId : '',
        );
      },
    );
  }

  Future<void> assertSeatCanBeDeleted({
    required String ownerUid,
    required String libraryId,
    required String seatId,
  }) async {
    final active = await _collection(
      ownerUid,
      libraryId,
      'seat_assignments',
    )
        .where(
          'seatId',
          isEqualTo: seatId.trim(),
        )
        .where(
          'isActive',
          isEqualTo: true,
        )
        .count()
        .get(
          source: AggregateSource.server,
        );

    final count = active.count ?? 0;

    if (count > 0) {
      throw SeatAssignmentConflictException(
        'This Seat has $count active Shift assignment${count == 1 ? '' : 's'}. '
        'Release or reassign them before deleting the Seat.',
      );
    }
  }

  Future<void> assertShiftCanBeDeleted({
    required String ownerUid,
    required String libraryId,
    required String shiftId,
  }) async {
    final active = await _collection(
      ownerUid,
      libraryId,
      'seat_assignments',
    )
        .where(
          'shiftId',
          isEqualTo: shiftId.trim(),
        )
        .where(
          'isActive',
          isEqualTo: true,
        )
        .count()
        .get(
          source: AggregateSource.server,
        );

    final count = active.count ?? 0;

    if (count > 0) {
      throw SeatAssignmentConflictException(
        'This Shift has $count active Seat assignment${count == 1 ? '' : 's'}. '
        'Release or reassign them before deleting the Shift.',
      );
    }
  }

  Future<int> _resolveSafeInitialCounter({
    required String ownerUid,
    required String libraryId,
  }) async {
    try {
      final snapshots = await Future.wait<QuerySnapshot<Map<String, dynamic>>>([
        _collection(
          ownerUid,
          libraryId,
          'students',
        ).get(
          const GetOptions(
            source: Source.server,
          ),
        ),
        _collection(
          ownerUid,
          libraryId,
          'deleted_records',
        )
            .where(
              'module',
              isEqualTo: 'students',
            )
            .get(
              const GetOptions(
                source: Source.server,
              ),
            ),
      ]);
      final students = snapshots[0];
      final deleted = snapshots[1];

      var highest = 0;

      for (final document in <QueryDocumentSnapshot<Map<String, dynamic>>>[
        ...students.docs,
        ...deleted.docs,
      ]) {
        final data = document.data();

        final number = _positiveInt(
          data['studentCodeNumber'],
        );

        final code = (data['studentCode'] ?? '').toString().trim();

        if (number <= 0 || code != StudentCodeService.format(number)) {
          throw const StudentCodeMigrationRequiredException();
        }

        if (number > highest) {
          highest = number;
        }
      }

      return highest;
    } on FirebaseException catch (error) {
      if (_isOfflineError(error)) {
        throw const StudentCodeOnlineRequiredException();
      }

      rethrow;
    }
  }

  void _assertNoLegacyOrScheduleConflict({
    required Map<String, dynamic> seatData,
    required Map<String, dynamic> activeAssignments,
    required String requestedShiftId,
    required ShiftTimeRange requestedRange,
  }) {
    if (activeAssignments.isEmpty && _hasUnresolvedLegacyOccupancy(seatData)) {
      throw const SeatAssignmentMigrationRequiredException();
    }

    final entries = <SeatScheduleEntry>[];

    for (final entry in activeAssignments.entries) {
      if (entry.value is! Map) {
        throw const SeatAssignmentMigrationRequiredException();
      }

      final existing = SeatScheduleEntry.fromMap(
        entry.key,
        Map<String, dynamic>.from(
          entry.value as Map,
        ),
      );

      if (existing.studentId.isEmpty || existing.shiftId.isEmpty) {
        throw const SeatAssignmentMigrationRequiredException();
      }

      entries.add(existing);
    }

    if (hasSeatScheduleConflict(
      existing: entries,
      requestedShiftId: requestedShiftId,
      requestedRange: requestedRange,
    )) {
      throw const SeatAssignmentConflictException(
        'This Seat is already occupied during the selected Shift time.',
      );
    }
  }

  void _assertShiftScheduleIdle(
    Map<String, dynamic>? operationData,
  ) {
    if (operationData != null &&
        const <String>{
          'preparing',
          'processing',
          'cleaning',
        }.contains(operationData['status'])) {
      throw const SeatAssignmentException(
        'This Shift timing is being updated. Please retry after it completes.',
      );
    }
  }
}

const Set<String> _assignmentMoveFinancialFields = <String>{
  'currentCycleFee',
  'feeAmount',
  'feeMode',
  'pendingFee',
  'pendingAmount',
  'totalPending',
  'advanceBalance',
  'walletBalance',
  'paidFee',
  'totalPaid',
  'initialPaid',
  'nextDueDate',
  'dueDate',
  'dueDateKey',
  'validityDays',
  'isPending',
  'feeStatus',
  'lastFeeTransactionId',
  'lastPaymentAt',
  'lastPaymentAmount',
  'paymentHistory',
  'receipts',
  'lastBillingCycleKey',
  'lastCycleFeeAdded',
  'lastWalletAdjusted',
  'lastBillingProcessedAt',
};

Map<String, dynamic> sanitizeAssignmentMovePatch(
  Map<String, dynamic> patch, {
  required bool preserveFinancialFields,
}) {
  final safe = Map<String, dynamic>.from(patch)
    ..remove('studentCode')
    ..remove('studentCodeLower')
    ..remove('studentCodeNumber');

  if (preserveFinancialFields) {
    for (final field in _assignmentMoveFinancialFields) {
      safe.remove(field);
    }
  }

  return safe;
}

bool _hasUnresolvedLegacyOccupancy(
  Map<String, dynamic> seatData,
) {
  final legacyStudentId = (seatData['studentId'] ?? '').toString().trim();

  final status = (seatData['status'] ?? '').toString().trim().toLowerCase();

  final assignmentCount = _positiveInt(
    seatData['activeAssignmentCount'],
  );

  return legacyStudentId.isNotEmpty ||
      assignmentCount > 0 ||
      (status.isNotEmpty &&
          status != 'empty' &&
          status != 'available' &&
          status != 'vacant');
}

Map<String, dynamic> _legacySeatOccupancyPatch(
  Map<String, dynamic> activeAssignments,
) {
  if (activeAssignments.isEmpty) {
    return <String, dynamic>{
      'activeAssignmentCount': 0,
      'status': 'empty',
      'studentId': '',
      'studentName': '',
      'updatedAt': FieldValue.serverTimestamp(),
    };
  }

  final first = Map<String, dynamic>.from(
    activeAssignments.values.first as Map,
  );

  return <String, dynamic>{
    'activeAssignmentCount': activeAssignments.length,
    'status': 'occupied',
    'studentId': (first['studentId'] ?? '').toString(),
    'studentName': '',
    'updatedAt': FieldValue.serverTimestamp(),
  };
}

Map<String, dynamic> _activeAssignmentMap(
  Map<String, dynamic>? scheduleData,
) {
  final raw = scheduleData?['activeAssignments'];

  if (raw == null) {
    return <String, dynamic>{};
  }

  if (raw is! Map) {
    throw const SeatAssignmentMigrationRequiredException();
  }

  return Map<String, dynamic>.from(raw);
}

String _seatNumber(
  String fallback,
  Map<String, dynamic> data,
) {
  return (data['seatNumber'] ??
          data['seatLabel'] ??
          data['seatNo'] ??
          data['sheetNo'] ??
          fallback)
      .toString()
      .trim();
}

int _positiveInt(dynamic value) {
  final parsed = value is int
      ? value
      : value is num
          ? value.toInt()
          : int.tryParse(
                value?.toString() ?? '',
              ) ??
              0;

  return parsed < 0 ? 0 : parsed;
}

bool _isOfflineError(
  FirebaseException error,
) {
  return error.code == 'unavailable' ||
      error.code == 'deadline-exceeded' ||
      error.code == 'network-request-failed';
}

class SeatAssignmentException implements Exception {
  const SeatAssignmentException(
    this.message,
  );

  final String message;

  @override
  String toString() => message;
}

class SeatAssignmentConflictException extends SeatAssignmentException {
  const SeatAssignmentConflictException(
    super.message,
  );
}

class SeatAssignmentMigrationRequiredException extends SeatAssignmentException {
  const SeatAssignmentMigrationRequiredException()
      : super(
          'This legacy Seat assignment must be reconciled before it can be reused.',
        );
}
