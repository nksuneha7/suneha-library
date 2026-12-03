import 'dart:convert';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:crypto/crypto.dart';

import '../models/seat_assignment_model.dart';
import 'safe_firestore_write_service.dart';

abstract interface class ShiftScheduleDataSource {
  Future<void> validateShiftTiming({
    required String ownerUid,
    required String libraryId,
    required String shiftId,
    required String startTime,
    required String endTime,
  });

  Future<ShiftScheduleUpdateResult?> resumePendingUpdate({
    required String ownerUid,
    required String libraryId,
    required String shiftId,
  });

  Future<ShiftScheduleUpdateResult> updateShift({
    required String ownerUid,
    required String libraryId,
    required String shiftId,
    required String shiftName,
    required String startTime,
    required String endTime,
    Map<String, Object?> additionalShiftFields,
  });
}

class ShiftScheduleUpdateResult {
  const ShiftScheduleUpdateResult({
    required this.operationId,
    required this.updatedAssignments,
    required this.resumed,
  });

  final String operationId;
  final int updatedAssignments;
  final bool resumed;
}

class ShiftScheduleConflictException implements Exception {
  const ShiftScheduleConflictException(this.conflictCount);

  final int conflictCount;

  String get message =>
      'This timing conflicts with $conflictCount existing Seat '
      'assignment${conflictCount == 1 ? '' : 's'}. Change the timing or move '
      'the affected Student${conflictCount == 1 ? '' : 's'} first.';

  @override
  String toString() => message;
}

class ShiftScheduleUpdateInProgressException implements Exception {
  const ShiftScheduleUpdateInProgressException();

  @override
  String toString() =>
      'Another timing update for this Shift is still in progress.';
}

class ShiftScheduleUpdateService implements ShiftScheduleDataSource {
  ShiftScheduleUpdateService({FirebaseFirestore? firestore})
      : _firestore = firestore ?? FirebaseFirestore.instance;

  static const int assignmentChunkSize = 35;
  static const int _chunkWriteBatchSize = 400;

  final FirebaseFirestore _firestore;

  DocumentReference<Map<String, dynamic>> _libraryRef(
    String ownerUid,
    String libraryId,
  ) =>
      _firestore
          .collection('users')
          .doc(ownerUid)
          .collection('libraries')
          .doc(libraryId);

  String _newOperationId(String ownerUid, String libraryId, String shiftId) {
    final random = Random.secure();
    final entropy = List<int>.generate(24, (_) => random.nextInt(256));
    return sha256.convert(<int>[
      ...utf8.encode(ownerUid),
      ...utf8.encode(libraryId),
      ...utf8.encode(shiftId),
      ...utf8.encode(DateTime.now().microsecondsSinceEpoch.toString()),
      ...entropy,
    ]).toString();
  }

  @override
  Future<void> validateShiftTiming({
    required String ownerUid,
    required String libraryId,
    required String shiftId,
    required String startTime,
    required String endTime,
  }) async {
    final normalizedShift = shiftId.trim();
    final proposedRange = ShiftTimeRange.parse(start: startTime, end: endTime);
    final library = _libraryRef(ownerUid.trim(), libraryId.trim());
    final assignments = await library
        .collection('seat_assignments')
        .where('shiftId', isEqualTo: normalizedShift)
        .where('isActive', isEqualTo: true)
        .get(const GetOptions(source: Source.server));
    final targets = assignments.docs
        .map((document) => <String, Object?>{
              'assignmentId': document.id,
              'studentId': (document.data()['studentId'] ?? '').toString(),
              'seatId': (document.data()['seatId'] ?? '').toString(),
            })
        .toList(growable: false);
    final conflicts = await _countConflicts(
      library: library,
      shiftId: normalizedShift,
      proposedRange: proposedRange,
      targets: targets,
    );
    if (conflicts > 0) throw ShiftScheduleConflictException(conflicts);
  }

  @override
  Future<ShiftScheduleUpdateResult?> resumePendingUpdate({
    required String ownerUid,
    required String libraryId,
    required String shiftId,
  }) async {
    final library = _libraryRef(ownerUid, libraryId);
    final operation = await library
        .collection('shift_schedule_operations')
        .doc(shiftId.trim())
        .get(const GetOptions(source: Source.server));
    final data = operation.data();
    if (data == null ||
        !const <String>{'preparing', 'processing', 'cleaning'}
            .contains(data['status'])) {
      return null;
    }
    return _resume(
      ownerUid: ownerUid,
      libraryId: libraryId,
      shiftId: shiftId.trim(),
      operationData: data,
      resumed: true,
    );
  }

  @override
  Future<ShiftScheduleUpdateResult> updateShift({
    required String ownerUid,
    required String libraryId,
    required String shiftId,
    required String shiftName,
    required String startTime,
    required String endTime,
    Map<String, Object?> additionalShiftFields = const <String, Object?>{},
  }) async {
    final normalizedOwner = ownerUid.trim();
    final normalizedLibrary = libraryId.trim();
    final normalizedShift = shiftId.trim();
    final normalizedName = shiftName.trim();
    final normalizedStart = startTime.trim();
    final normalizedEnd = endTime.trim();
    if (normalizedOwner.isEmpty ||
        normalizedLibrary.isEmpty ||
        normalizedShift.isEmpty ||
        normalizedName.isEmpty) {
      throw ArgumentError(
          'Owner, library, Shift ID and Shift name are required.');
    }
    final proposedRange = ShiftTimeRange.parse(
      start: normalizedStart,
      end: normalizedEnd,
    );
    _validateAdditionalFields(additionalShiftFields);

    final library = _libraryRef(normalizedOwner, normalizedLibrary);
    final operationRef =
        library.collection('shift_schedule_operations').doc(normalizedShift);
    final existingOperation = await operationRef.get(
      const GetOptions(source: Source.server),
    );
    final existingData = existingOperation.data();
    if (existingData != null &&
        const <String>{'preparing', 'processing', 'cleaning'}
            .contains(existingData['status'])) {
      if (!_sameTarget(
        existingData,
        shiftName: normalizedName,
        startTime: normalizedStart,
        endTime: normalizedEnd,
        additionalShiftFields: additionalShiftFields,
      )) {
        throw const ShiftScheduleUpdateInProgressException();
      }
      return _resume(
        ownerUid: normalizedOwner,
        libraryId: normalizedLibrary,
        shiftId: normalizedShift,
        operationData: existingData,
        resumed: true,
      );
    }

    final shiftRef = library.collection('shifts').doc(normalizedShift);
    final shift = await shiftRef.get(const GetOptions(source: Source.server));
    if (!shift.exists || shift.data()?['isActive'] != true) {
      throw StateError('The active Shift could not be found.');
    }
    final shiftData = shift.data()!;
    final currentName = (shiftData['shiftName'] ?? '').toString().trim();
    final currentRange = ShiftTimeRange.parse(
      start: (shiftData['startTime'] ?? '').toString(),
      end: (shiftData['endTime'] ?? '').toString(),
    );
    final snapshotChange = currentName != normalizedName ||
        currentRange.startMinutes != proposedRange.startMinutes ||
        currentRange.endMinutes != proposedRange.endMinutes;
    if (!snapshotChange) {
      await SafeFirestoreWriteService.instance.runGuardedTransaction(
        _firestore,
        (transaction) async {
          final current = await transaction.get(shiftRef);
          if (!current.exists || current.data()?['isActive'] != true) {
            throw StateError('The active Shift could not be found.');
          }
          transaction.update(shiftRef, <String, Object?>{
            ...additionalShiftFields,
            'updatedAt': FieldValue.serverTimestamp(),
          });
        },
      );
      return const ShiftScheduleUpdateResult(
        operationId: '',
        updatedAssignments: 0,
        resumed: false,
      );
    }

    final assignments = await library
        .collection('seat_assignments')
        .where('shiftId', isEqualTo: normalizedShift)
        .where('isActive', isEqualTo: true)
        .get(const GetOptions(source: Source.server));
    final targets = assignments.docs
        .map((document) => <String, Object?>{
              'assignmentId': document.id,
              'studentId': (document.data()['studentId'] ?? '').toString(),
              'seatId': (document.data()['seatId'] ?? '').toString(),
            })
        .toList(growable: false)
      ..sort((left, right) => (left['assignmentId'] ?? '')
          .toString()
          .compareTo((right['assignmentId'] ?? '').toString()));

    final conflictCount = await _countConflicts(
      library: library,
      shiftId: normalizedShift,
      proposedRange: proposedRange,
      targets: targets,
    );
    if (conflictCount > 0) {
      throw ShiftScheduleConflictException(conflictCount);
    }

    final operationId = _newOperationId(
      normalizedOwner,
      normalizedLibrary,
      normalizedShift,
    );
    final chunks = <List<Map<String, Object?>>>[];
    for (var offset = 0;
        offset < targets.length;
        offset += assignmentChunkSize) {
      chunks.add(
        targets.sublist(
          offset,
          min(offset + assignmentChunkSize, targets.length),
        ),
      );
    }
    await _writeChunks(
      library: library,
      operationId: operationId,
      shiftId: normalizedShift,
      chunks: chunks,
    );
    await SafeFirestoreWriteService.instance.runGuardedTransaction(
      _firestore,
      (transaction) async {
        final currentShift = await transaction.get(shiftRef);
        final currentOperation = await transaction.get(operationRef);
        if (!currentShift.exists || currentShift.data()?['isActive'] != true) {
          throw StateError('The active Shift could not be found.');
        }
        final operationData = currentOperation.data();
        if (operationData != null &&
            const <String>{'preparing', 'processing', 'cleaning'}
                .contains(operationData['status'])) {
          throw const ShiftScheduleUpdateInProgressException();
        }
        final currentData = currentShift.data()!;
        final verifiedRange = ShiftTimeRange.parse(
          start: (currentData['startTime'] ?? '').toString(),
          end: (currentData['endTime'] ?? '').toString(),
        );
        if ((currentData['shiftName'] ?? '').toString().trim() != currentName ||
            verifiedRange.startMinutes != currentRange.startMinutes ||
            verifiedRange.endMinutes != currentRange.endMinutes) {
          throw StateError('The Shift changed while the timing was validated.');
        }
        transaction.set(operationRef, <String, Object?>{
          'operationId': operationId,
          'ownerUid': normalizedOwner,
          'libraryId': normalizedLibrary,
          'shiftId': normalizedShift,
          'shiftName': normalizedName,
          'startTime': normalizedStart,
          'endTime': normalizedEnd,
          'startMinutes': proposedRange.startMinutes,
          'endMinutes': proposedRange.endMinutes,
          'crossesMidnight': proposedRange.crossesMidnight,
          'additionalShiftFields': additionalShiftFields,
          'status': 'preparing',
          'totalChunks': chunks.length,
          'stagedChunks': 0,
          'processedChunks': 0,
          'cleanedChunks': 0,
          'assignmentCount': targets.length,
          'createdAt': FieldValue.serverTimestamp(),
          'updatedAt': FieldValue.serverTimestamp(),
        });
        transaction.update(shiftRef, <String, Object?>{
          'scheduleUpdateStatus': 'preparing',
          'scheduleUpdateOperationId': operationId,
          'pendingShiftName': normalizedName,
          'pendingStartTime': normalizedStart,
          'pendingEndTime': normalizedEnd,
          'updatedAt': FieldValue.serverTimestamp(),
        });
      },
    );

    return _resume(
      ownerUid: normalizedOwner,
      libraryId: normalizedLibrary,
      shiftId: normalizedShift,
      operationData: <String, Object?>{
        'operationId': operationId,
        'ownerUid': normalizedOwner,
        'libraryId': normalizedLibrary,
        'shiftId': normalizedShift,
        'shiftName': normalizedName,
        'startTime': normalizedStart,
        'endTime': normalizedEnd,
        'startMinutes': proposedRange.startMinutes,
        'endMinutes': proposedRange.endMinutes,
        'crossesMidnight': proposedRange.crossesMidnight,
        'additionalShiftFields': additionalShiftFields,
        'status': 'preparing',
        'totalChunks': chunks.length,
        'assignmentCount': targets.length,
      },
      resumed: false,
    );
  }

  Future<ShiftScheduleUpdateResult> _resume({
    required String ownerUid,
    required String libraryId,
    required String shiftId,
    required Map<String, dynamic> operationData,
    required bool resumed,
  }) async {
    final library = _libraryRef(ownerUid, libraryId);
    final operationId = (operationData['operationId'] ?? '').toString();
    final totalChunks = (operationData['totalChunks'] as num?)?.toInt() ?? 0;
    var status = (operationData['status'] ?? '').toString();

    if (status == 'preparing') {
      try {
        for (var index = 0; index < totalChunks; index++) {
          await _stageChunk(
            library: library,
            shiftId: shiftId,
            operationId: operationId,
            chunkIndex: index,
          );
        }
        await _activateProcessing(
          library: library,
          shiftId: shiftId,
          operationId: operationId,
          totalChunks: totalChunks,
        );
        status = 'processing';
      } on ShiftScheduleConflictException {
        await _rollbackStagedRanges(
          library: library,
          shiftId: shiftId,
          operationId: operationId,
          totalChunks: totalChunks,
        );
        rethrow;
      }
    }
    if (status == 'processing') {
      for (var index = 0; index < totalChunks; index++) {
        await _applyChunk(
          library: library,
          shiftId: shiftId,
          operationId: operationId,
          chunkIndex: index,
        );
      }
      await _finalizeShift(
        library: library,
        shiftId: shiftId,
        operationId: operationId,
        totalChunks: totalChunks,
      );
      status = 'cleaning';
    }
    if (status == 'cleaning') {
      for (var index = 0; index < totalChunks; index++) {
        await _cleanupChunk(
          library: library,
          shiftId: shiftId,
          operationId: operationId,
          chunkIndex: index,
        );
      }
      await _complete(
        library: library,
        shiftId: shiftId,
        operationId: operationId,
        totalChunks: totalChunks,
      );
    }
    return ShiftScheduleUpdateResult(
      operationId: operationId,
      updatedAssignments:
          (operationData['assignmentCount'] as num?)?.toInt() ?? 0,
      resumed: resumed,
    );
  }

  Future<int> _countConflicts({
    required DocumentReference<Map<String, dynamic>> library,
    required String shiftId,
    required ShiftTimeRange proposedRange,
    required List<Map<String, Object?>> targets,
  }) async {
    final schedules = library.collection('seat_schedules');
    final snapshots = await Future.wait(
      targets.map(
        (target) => schedules
            .doc((target['seatId'] ?? '').toString())
            .get(const GetOptions(source: Source.server)),
      ),
    );
    var conflicts = 0;
    for (var index = 0; index < targets.length; index++) {
      final target = targets[index];
      final assignmentId = (target['assignmentId'] ?? '').toString();
      final active = _activeAssignments(snapshots[index].data());
      if (!active.containsKey(assignmentId) ||
          _hasConflict(
            active,
            assignmentId: assignmentId,
            shiftId: shiftId,
            proposedRange: proposedRange,
          )) {
        conflicts++;
      }
    }
    return conflicts;
  }

  Future<void> _writeChunks({
    required DocumentReference<Map<String, dynamic>> library,
    required String operationId,
    required String shiftId,
    required List<List<Map<String, Object?>>> chunks,
  }) async {
    final refs = library.collection('shift_schedule_operation_chunks');
    for (var offset = 0;
        offset < chunks.length;
        offset += _chunkWriteBatchSize) {
      final batch = _firestore.batch();
      final end = min(offset + _chunkWriteBatchSize, chunks.length);
      for (var index = offset; index < end; index++) {
        batch.set(refs.doc('${operationId}_$index'), <String, Object?>{
          'operationId': operationId,
          'shiftId': shiftId,
          'chunkIndex': index,
          'targets': chunks[index],
          'stageStatus': 'pending',
          'applyStatus': 'pending',
          'cleanupStatus': 'pending',
          'createdAt': FieldValue.serverTimestamp(),
          'updatedAt': FieldValue.serverTimestamp(),
        });
      }
      await SafeFirestoreWriteService.instance.commitGuardedBatch(batch);
    }
  }

  Future<void> _stageChunk({
    required DocumentReference<Map<String, dynamic>> library,
    required String shiftId,
    required String operationId,
    required int chunkIndex,
  }) async {
    final operationRef =
        library.collection('shift_schedule_operations').doc(shiftId);
    final chunkRef = library
        .collection('shift_schedule_operation_chunks')
        .doc('${operationId}_$chunkIndex');
    await SafeFirestoreWriteService.instance.runGuardedTransaction(
      _firestore,
      (transaction) async {
        final operation = await transaction.get(operationRef);
        final chunk = await transaction.get(chunkRef);
        if (operation.data()?['operationId'] != operationId ||
            operation.data()?['status'] != 'preparing' ||
            !chunk.exists) {
          throw const ShiftScheduleUpdateInProgressException();
        }
        if (chunk.data()?['stageStatus'] == 'complete') return;
        final range = ShiftTimeRange(
          startMinutes: (operation.data()?['startMinutes'] as num).toInt(),
          endMinutes: (operation.data()?['endMinutes'] as num).toInt(),
        );
        final targets = _targets(chunk.data());
        final scheduleSnapshots = <DocumentSnapshot<Map<String, dynamic>>>[];
        for (final target in targets) {
          scheduleSnapshots.add(
            await transaction.get(
              library.collection('seat_schedules').doc(target.seatId),
            ),
          );
        }
        for (var index = 0; index < targets.length; index++) {
          final target = targets[index];
          final active = _activeAssignments(scheduleSnapshots[index].data());
          if (!active.containsKey(target.assignmentId) ||
              _hasConflict(
                active,
                assignmentId: target.assignmentId,
                shiftId: shiftId,
                proposedRange: range,
              )) {
            throw const ShiftScheduleConflictException(1);
          }
          final entry = Map<String, dynamic>.from(
            active[target.assignmentId] as Map,
          )
            ..['pendingStartMinutes'] = range.startMinutes
            ..['pendingEndMinutes'] = range.endMinutes
            ..['pendingCrossesMidnight'] = range.crossesMidnight
            ..['pendingOperationId'] = operationId;
          active[target.assignmentId] = entry;
          transaction.update(scheduleSnapshots[index].reference, {
            'activeAssignments': active,
            'updatedAt': FieldValue.serverTimestamp(),
          });
        }
        transaction.update(chunkRef, {
          'stageStatus': 'complete',
          'updatedAt': FieldValue.serverTimestamp(),
        });
        transaction.update(operationRef, {
          'stagedChunks': FieldValue.increment(1),
          'updatedAt': FieldValue.serverTimestamp(),
        });
      },
    );
  }

  Future<void> _activateProcessing({
    required DocumentReference<Map<String, dynamic>> library,
    required String shiftId,
    required String operationId,
    required int totalChunks,
  }) async {
    final operationRef =
        library.collection('shift_schedule_operations').doc(shiftId);
    final shiftRef = library.collection('shifts').doc(shiftId);
    await SafeFirestoreWriteService.instance.runGuardedTransaction(
      _firestore,
      (transaction) async {
        final operation = await transaction.get(operationRef);
        if (operation.data()?['operationId'] != operationId) {
          throw const ShiftScheduleUpdateInProgressException();
        }
        if (operation.data()?['status'] == 'processing') return;
        if (operation.data()?['status'] != 'preparing' ||
            (operation.data()?['stagedChunks'] as num?)?.toInt() !=
                totalChunks) {
          throw const ShiftScheduleUpdateInProgressException();
        }
        transaction.update(operationRef, {
          'status': 'processing',
          'updatedAt': FieldValue.serverTimestamp(),
        });
        transaction.update(shiftRef, {
          'scheduleUpdateStatus': 'processing',
          'updatedAt': FieldValue.serverTimestamp(),
        });
      },
    );
  }

  Future<void> _applyChunk({
    required DocumentReference<Map<String, dynamic>> library,
    required String shiftId,
    required String operationId,
    required int chunkIndex,
  }) async {
    final operationRef =
        library.collection('shift_schedule_operations').doc(shiftId);
    final chunkRef = library
        .collection('shift_schedule_operation_chunks')
        .doc('${operationId}_$chunkIndex');
    await SafeFirestoreWriteService.instance.runGuardedTransaction(
      _firestore,
      (transaction) async {
        final operation = await transaction.get(operationRef);
        final chunk = await transaction.get(chunkRef);
        if (operation.data()?['operationId'] != operationId ||
            operation.data()?['status'] != 'processing' ||
            !chunk.exists) {
          throw const ShiftScheduleUpdateInProgressException();
        }
        if (chunk.data()?['applyStatus'] == 'complete') return;
        final operationData = operation.data()!;
        final range = ShiftTimeRange(
          startMinutes: (operationData['startMinutes'] as num).toInt(),
          endMinutes: (operationData['endMinutes'] as num).toInt(),
        );
        final shiftName = (operationData['shiftName'] ?? '').toString();
        final startTime = (operationData['startTime'] ?? '').toString();
        final endTime = (operationData['endTime'] ?? '').toString();
        final targets = _targets(chunk.data());
        final assignmentSnapshots = <DocumentSnapshot<Map<String, dynamic>>>[];
        final scheduleSnapshots = <DocumentSnapshot<Map<String, dynamic>>>[];
        final studentSnapshots = <DocumentSnapshot<Map<String, dynamic>>>[];
        for (final target in targets) {
          assignmentSnapshots.add(
            await transaction.get(
              library.collection('seat_assignments').doc(target.assignmentId),
            ),
          );
          scheduleSnapshots.add(
            await transaction.get(
              library.collection('seat_schedules').doc(target.seatId),
            ),
          );
          studentSnapshots.add(
            await transaction.get(
              library.collection('students').doc(target.studentId),
            ),
          );
        }
        for (var index = 0; index < targets.length; index++) {
          final target = targets[index];
          final assignment = assignmentSnapshots[index];
          final student = studentSnapshots[index];
          final active = _activeAssignments(scheduleSnapshots[index].data());
          final scheduleEntry = active[target.assignmentId];
          if (!assignment.exists ||
              assignment.data()?['isActive'] != true ||
              assignment.data()?['shiftId'] != shiftId ||
              assignment.data()?['studentId'] != target.studentId ||
              scheduleEntry is! Map ||
              scheduleEntry['pendingOperationId'] != operationId ||
              !student.exists ||
              student.data()?['assignmentId'] != target.assignmentId) {
            throw StateError('A Shift assignment changed during the update.');
          }
          transaction.update(assignment.reference, {
            'shiftName': shiftName,
            'shiftStartTime': startTime,
            'shiftEndTime': endTime,
            'startMinutes': range.startMinutes,
            'endMinutes': range.endMinutes,
            'crossesMidnight': range.crossesMidnight,
            'updatedAt': FieldValue.serverTimestamp(),
          });
          final updatedEntry = Map<String, dynamic>.from(scheduleEntry)
            ..['startMinutes'] = range.startMinutes
            ..['endMinutes'] = range.endMinutes
            ..['crossesMidnight'] = range.crossesMidnight;
          active[target.assignmentId] = updatedEntry;
          transaction.update(scheduleSnapshots[index].reference, {
            'activeAssignments': active,
            'updatedAt': FieldValue.serverTimestamp(),
          });
          transaction.update(student.reference, {
            'shiftName': shiftName,
            'shiftStartTime': startTime,
            'shiftEndTime': endTime,
            'updatedAt': FieldValue.serverTimestamp(),
          });
        }
        transaction.update(chunkRef, {
          'applyStatus': 'complete',
          'updatedAt': FieldValue.serverTimestamp(),
        });
        transaction.update(operationRef, {
          'processedChunks': FieldValue.increment(1),
          'updatedAt': FieldValue.serverTimestamp(),
        });
      },
    );
  }

  Future<void> _finalizeShift({
    required DocumentReference<Map<String, dynamic>> library,
    required String shiftId,
    required String operationId,
    required int totalChunks,
  }) async {
    final operationRef =
        library.collection('shift_schedule_operations').doc(shiftId);
    final shiftRef = library.collection('shifts').doc(shiftId);
    await SafeFirestoreWriteService.instance.runGuardedTransaction(
      _firestore,
      (transaction) async {
        final operation = await transaction.get(operationRef);
        if (operation.data()?['operationId'] != operationId) {
          throw const ShiftScheduleUpdateInProgressException();
        }
        if (operation.data()?['status'] == 'cleaning') return;
        if (operation.data()?['status'] != 'processing' ||
            (operation.data()?['processedChunks'] as num?)?.toInt() !=
                totalChunks) {
          throw const ShiftScheduleUpdateInProgressException();
        }
        final data = operation.data()!;
        final extra = Map<String, Object?>.from(
          data['additionalShiftFields'] is Map
              ? data['additionalShiftFields'] as Map
              : const <String, Object?>{},
        );
        transaction.update(shiftRef, <String, Object?>{
          'shiftName': data['shiftName'],
          'shiftNameLower': data['shiftName'].toString().toLowerCase(),
          'startTime': data['startTime'],
          'endTime': data['endTime'],
          ...extra,
          'scheduleUpdateStatus': 'cleaning',
          'updatedAt': FieldValue.serverTimestamp(),
        });
        transaction.update(operationRef, {
          'status': 'cleaning',
          'updatedAt': FieldValue.serverTimestamp(),
        });
      },
    );
  }

  Future<void> _cleanupChunk({
    required DocumentReference<Map<String, dynamic>> library,
    required String shiftId,
    required String operationId,
    required int chunkIndex,
  }) async {
    final operationRef =
        library.collection('shift_schedule_operations').doc(shiftId);
    final chunkRef = library
        .collection('shift_schedule_operation_chunks')
        .doc('${operationId}_$chunkIndex');
    await SafeFirestoreWriteService.instance.runGuardedTransaction(
      _firestore,
      (transaction) async {
        final operation = await transaction.get(operationRef);
        final chunk = await transaction.get(chunkRef);
        if (operation.data()?['operationId'] != operationId ||
            operation.data()?['status'] != 'cleaning' ||
            !chunk.exists) {
          throw const ShiftScheduleUpdateInProgressException();
        }
        if (chunk.data()?['cleanupStatus'] == 'complete') return;
        final targets = _targets(chunk.data());
        final scheduleSnapshots = <DocumentSnapshot<Map<String, dynamic>>>[];
        for (final target in targets) {
          scheduleSnapshots.add(
            await transaction.get(
              library.collection('seat_schedules').doc(target.seatId),
            ),
          );
        }
        for (var index = 0; index < targets.length; index++) {
          final target = targets[index];
          final active = _activeAssignments(scheduleSnapshots[index].data());
          final raw = active[target.assignmentId];
          if (raw is! Map) continue;
          final entry = Map<String, dynamic>.from(raw);
          if (entry['pendingOperationId'] == operationId) {
            entry
              ..remove('pendingStartMinutes')
              ..remove('pendingEndMinutes')
              ..remove('pendingCrossesMidnight')
              ..remove('pendingOperationId');
            active[target.assignmentId] = entry;
            transaction.update(scheduleSnapshots[index].reference, {
              'activeAssignments': active,
              'updatedAt': FieldValue.serverTimestamp(),
            });
          }
        }
        transaction.update(chunkRef, {
          'cleanupStatus': 'complete',
          'updatedAt': FieldValue.serverTimestamp(),
        });
        transaction.update(operationRef, {
          'cleanedChunks': FieldValue.increment(1),
          'updatedAt': FieldValue.serverTimestamp(),
        });
      },
    );
  }

  Future<void> _complete({
    required DocumentReference<Map<String, dynamic>> library,
    required String shiftId,
    required String operationId,
    required int totalChunks,
  }) async {
    final operationRef =
        library.collection('shift_schedule_operations').doc(shiftId);
    final shiftRef = library.collection('shifts').doc(shiftId);
    await SafeFirestoreWriteService.instance.runGuardedTransaction(
      _firestore,
      (transaction) async {
        final operation = await transaction.get(operationRef);
        if (operation.data()?['operationId'] != operationId) {
          throw const ShiftScheduleUpdateInProgressException();
        }
        if (operation.data()?['status'] == 'completed') return;
        if (operation.data()?['status'] != 'cleaning' ||
            (operation.data()?['cleanedChunks'] as num?)?.toInt() !=
                totalChunks) {
          throw const ShiftScheduleUpdateInProgressException();
        }
        transaction.update(operationRef, {
          'status': 'completed',
          'completedAt': FieldValue.serverTimestamp(),
          'updatedAt': FieldValue.serverTimestamp(),
        });
        transaction.update(shiftRef, {
          'scheduleUpdateStatus': FieldValue.delete(),
          'scheduleUpdateOperationId': FieldValue.delete(),
          'pendingShiftName': FieldValue.delete(),
          'pendingStartTime': FieldValue.delete(),
          'pendingEndTime': FieldValue.delete(),
          'updatedAt': FieldValue.serverTimestamp(),
        });
      },
    );
  }

  Future<void> _rollbackStagedRanges({
    required DocumentReference<Map<String, dynamic>> library,
    required String shiftId,
    required String operationId,
    required int totalChunks,
  }) async {
    for (var index = 0; index < totalChunks; index++) {
      final chunk = await library
          .collection('shift_schedule_operation_chunks')
          .doc('${operationId}_$index')
          .get(const GetOptions(source: Source.server));
      if (!chunk.exists) continue;
      for (final target in _targets(chunk.data())) {
        final scheduleRef =
            library.collection('seat_schedules').doc(target.seatId);
        await SafeFirestoreWriteService.instance.runGuardedTransaction(
          _firestore,
          (transaction) async {
            final schedule = await transaction.get(scheduleRef);
            final active = _activeAssignments(schedule.data());
            final raw = active[target.assignmentId];
            if (raw is! Map) return;
            final entry = Map<String, dynamic>.from(raw);
            if (entry['pendingOperationId'] != operationId) return;
            entry
              ..remove('pendingStartMinutes')
              ..remove('pendingEndMinutes')
              ..remove('pendingCrossesMidnight')
              ..remove('pendingOperationId');
            active[target.assignmentId] = entry;
            transaction.update(scheduleRef, {
              'activeAssignments': active,
              'updatedAt': FieldValue.serverTimestamp(),
            });
          },
        );
      }
    }
    final operationRef =
        library.collection('shift_schedule_operations').doc(shiftId);
    final shiftRef = library.collection('shifts').doc(shiftId);
    await SafeFirestoreWriteService.instance.runGuardedTransaction(
      _firestore,
      (transaction) async {
        final operation = await transaction.get(operationRef);
        if (operation.data()?['operationId'] != operationId) return;
        transaction.update(operationRef, {
          'status': 'failed',
          'updatedAt': FieldValue.serverTimestamp(),
        });
        transaction.update(shiftRef, {
          'scheduleUpdateStatus': FieldValue.delete(),
          'scheduleUpdateOperationId': FieldValue.delete(),
          'pendingShiftName': FieldValue.delete(),
          'pendingStartTime': FieldValue.delete(),
          'pendingEndTime': FieldValue.delete(),
          'updatedAt': FieldValue.serverTimestamp(),
        });
      },
    );
  }

  bool _hasConflict(
    Map<String, dynamic> active, {
    required String assignmentId,
    required String shiftId,
    required ShiftTimeRange proposedRange,
  }) {
    final entries = <SeatScheduleEntry>[];
    for (final entry in active.entries) {
      if (entry.key == assignmentId) continue;
      if (entry.value is! Map) return true;
      final parsed = SeatScheduleEntry.fromMap(
        entry.key,
        Map<String, dynamic>.from(entry.value as Map),
      );
      if (parsed.studentId.isEmpty || parsed.shiftId.isEmpty) return true;
      entries.add(parsed);
    }
    return hasSeatScheduleConflict(
      existing: entries,
      requestedShiftId: shiftId,
      requestedRange: proposedRange,
    );
  }

  Map<String, dynamic> _activeAssignments(Map<String, dynamic>? data) {
    final raw = data?['activeAssignments'];
    if (raw is! Map) return <String, dynamic>{};
    return Map<String, dynamic>.from(raw);
  }

  List<_ShiftScheduleTarget> _targets(Map<String, dynamic>? data) {
    final raw = data?['targets'];
    if (raw is! List) return const <_ShiftScheduleTarget>[];
    return raw
        .whereType<Map>()
        .map((value) => _ShiftScheduleTarget.fromMap(
              Map<String, dynamic>.from(value),
            ))
        .toList(growable: false);
  }

  bool _sameTarget(
    Map<String, dynamic> data, {
    required String shiftName,
    required String startTime,
    required String endTime,
    required Map<String, Object?> additionalShiftFields,
  }) {
    final existingAdditional = Map<String, Object?>.from(
      data['additionalShiftFields'] is Map
          ? data['additionalShiftFields'] as Map
          : const <String, Object?>{},
    );
    return (data['shiftName'] ?? '').toString().trim() == shiftName &&
        (data['startTime'] ?? '').toString().trim() == startTime &&
        (data['endTime'] ?? '').toString().trim() == endTime &&
        _mapsEqual(existingAdditional, additionalShiftFields);
  }

  bool _mapsEqual(Map<String, Object?> left, Map<String, Object?> right) {
    if (left.length != right.length) return false;
    return left.entries.every((entry) => right[entry.key] == entry.value);
  }

  void _validateAdditionalFields(Map<String, Object?> fields) {
    const allowed = <String>{
      'defaultMonthlyFee',
      'defaultBillingCycleDays',
    };
    if (fields.keys.any((key) => !allowed.contains(key))) {
      throw ArgumentError('Unsupported Shift field in schedule update.');
    }
  }
}

class _ShiftScheduleTarget {
  const _ShiftScheduleTarget({
    required this.assignmentId,
    required this.studentId,
    required this.seatId,
  });

  final String assignmentId;
  final String studentId;
  final String seatId;

  factory _ShiftScheduleTarget.fromMap(Map<String, dynamic> data) {
    return _ShiftScheduleTarget(
      assignmentId: (data['assignmentId'] ?? '').toString(),
      studentId: (data['studentId'] ?? '').toString(),
      seatId: (data['seatId'] ?? '').toString(),
    );
  }
}
