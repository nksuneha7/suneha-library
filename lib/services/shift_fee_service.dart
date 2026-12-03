import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:crypto/crypto.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../models/shift_fee_models.dart';
import '../models/student_model.dart';
import 'crash_reporting/crash_reporting_service.dart';
import 'owner_data_change_notifier.dart';
import 'safe_firestore_write_service.dart';
import 'shift_schedule_update_service.dart';

abstract interface class ShiftFeeDataSource {
  String createOperationId(String shiftId);

  Future<ShiftFeeStudentPage> loadStudentPage({
    required String shiftId,
    String search = '',
    int limit = 40,
    DocumentSnapshot<Map<String, dynamic>>? startAfter,
  });

  Future<List<ShiftFeeStudent>> loadAllEligibleStudents({
    required String shiftId,
    Source source = Source.server,
  });

  Future<ShiftFeeApplyResult> applyShiftFeeChange({
    required String operationId,
    required String shiftId,
    required String shiftName,
    required String startTime,
    required String endTime,
    required double? expectedOldDefaultFee,
    required double newDefaultFee,
    required int newDefaultBillingCycleDays,
    required ShiftFeeSelection selection,
    required String previewSignature,
  });
}

bool isRetryableShiftFeeFailure(Object error) {
  if (error is! FirebaseException) return false;
  return const <String>{
    'aborted',
    'cancelled',
    'deadline-exceeded',
    'internal',
    'resource-exhausted',
    'unavailable',
    'unknown',
  }.contains(error.code);
}

Map<String, dynamic> buildShiftFeeOperationWriteFields({
  required Map<String, dynamic> operationFields,
  required Object serverTimestamp,
  required bool documentExists,
  required String ownerUid,
  required String libraryId,
}) {
  final fields = Map<String, dynamic>.from(operationFields)
    ..remove('ownerUid')
    ..remove('libraryId')
    ..remove('createdAt')
    ..remove('updatedAt');
  return <String, dynamic>{
    ...fields,
    if (!documentExists) 'ownerUid': ownerUid,
    if (!documentExists) 'libraryId': libraryId,
    if (!documentExists) 'createdAt': serverTimestamp,
    'updatedAt': serverTimestamp,
  };
}

const String shiftStudentIndexRequiredCode = 'SHIFT_STUDENT_INDEX_REQUIRED';

class ShiftStudentLoadFailure {
  const ShiftStudentLoadFailure({
    required this.title,
    required this.message,
    required this.supportCode,
  });

  final String title;
  final String message;
  final String supportCode;
}

ShiftStudentLoadFailure presentShiftStudentLoadFailure(Object error) {
  if (error is FirebaseException) {
    switch (error.code) {
      case 'failed-precondition':
        return const ShiftStudentLoadFailure(
          title: 'Student list unavailable',
          message: 'The student list needs a database setup update. Please try '
              'again after the update is completed.',
          supportCode: shiftStudentIndexRequiredCode,
        );
      case 'permission-denied':
        return const ShiftStudentLoadFailure(
          title: 'Student list unavailable',
          message: 'You do not have permission to view this student list.',
          supportCode: 'SHIFT_STUDENT_PERMISSION_DENIED',
        );
      case 'unavailable':
      case 'deadline-exceeded':
        return const ShiftStudentLoadFailure(
          title: 'Student list unavailable',
          message:
              'The student list is temporarily unavailable. Please try again.',
          supportCode: 'SHIFT_STUDENT_TEMPORARILY_UNAVAILABLE',
        );
    }
  }
  return const ShiftStudentLoadFailure(
    title: 'Student list unavailable',
    message: 'The student list could not be loaded. Please try again.',
    supportCode: 'SHIFT_STUDENT_LOAD_FAILED',
  );
}

String safeShiftStudentLoadDiagnostic(Object error) {
  final failure = presentShiftStudentLoadFailure(error);
  final firebaseCode = error is FirebaseException &&
          RegExp(r'^[a-z0-9-]{1,40}$').hasMatch(error.code)
      ? error.code
      : 'non-firebase';
  return 'supportCode=${failure.supportCode}; firebaseCode=$firebaseCode';
}

void reportShiftStudentLoadFailure(
  Object error,
  StackTrace stackTrace, {
  required String screenName,
}) {
  final diagnostic = safeShiftStudentLoadDiagnostic(error);
  try {
    unawaited(
      CrashReportingService.instance.recordNonFatal(
        StateError(diagnostic),
        stackTrace,
        screenName: screenName,
        moduleName: 'shift_fee',
        operationName: 'load_shift_students',
      ),
    );
  } catch (_) {
    // Diagnostics must never block or replace the owner-facing error state.
  }
}

class ShiftFeeService implements ShiftFeeDataSource {
  ShiftFeeService({
    FirebaseFirestore? firestore,
    FirebaseAuth? auth,
  })  : _firestore = firestore ?? FirebaseFirestore.instance,
        _auth = auth ?? FirebaseAuth.instance;

  static final ShiftFeeService instance = ShiftFeeService();

  static const int studentPageSize = 40;
  static const int propagationChunkSize = 180;
  static const int _chunkDocumentBatchSize = 400;
  static const String _libraryId = 'default_library';

  final FirebaseFirestore _firestore;
  final FirebaseAuth _auth;
  final Map<String, Future<ShiftFeeApplyResult>> _inFlight =
      <String, Future<ShiftFeeApplyResult>>{};

  String get _ownerUid {
    final uid = _auth.currentUser?.uid;
    if (uid == null || uid.isEmpty) {
      throw StateError('Please sign in to manage Shift fees.');
    }
    return uid;
  }

  DocumentReference<Map<String, dynamic>> _libraryRef(String ownerUid) =>
      _firestore
          .collection('users')
          .doc(ownerUid)
          .collection('libraries')
          .doc(_libraryId);

  CollectionReference<Map<String, dynamic>> _studentsRef(String ownerUid) =>
      _libraryRef(ownerUid).collection('students');

  CollectionReference<Map<String, dynamic>> _shiftsRef(String ownerUid) =>
      _libraryRef(ownerUid).collection('shifts');

  CollectionReference<Map<String, dynamic>> _operationsRef(String ownerUid) =>
      _libraryRef(ownerUid).collection('shift_fee_operations');

  CollectionReference<Map<String, dynamic>> _operationChunksRef(
    String ownerUid,
  ) =>
      _libraryRef(ownerUid).collection('shift_fee_operation_chunks');

  CollectionReference<Map<String, dynamic>> _activityLogsRef(String ownerUid) =>
      _libraryRef(ownerUid).collection('activity_logs');

  @override
  String createOperationId(String shiftId) {
    final random = Random.secure();
    final entropy = List<int>.generate(24, (_) => random.nextInt(256));
    final source = <int>[
      ...utf8.encode(_ownerUid),
      ...utf8.encode(shiftId),
      ...utf8.encode(DateTime.now().microsecondsSinceEpoch.toString()),
      ...entropy,
    ];
    return sha256.convert(source).toString();
  }

  Future<DocumentSnapshot<Map<String, dynamic>>> getShift(String shiftId) {
    return _shiftsRef(_ownerUid).doc(shiftId).get(
          const GetOptions(source: Source.serverAndCache),
        );
  }

  @override
  Future<ShiftFeeStudentPage> loadStudentPage({
    required String shiftId,
    String search = '',
    int limit = studentPageSize,
    DocumentSnapshot<Map<String, dynamic>>? startAfter,
  }) async {
    final ownerUid = _ownerUid;
    Query<Map<String, dynamic>> query = _studentsRef(ownerUid)
        .where('shiftId', isEqualTo: shiftId)
        .where('isDeleted', isEqualTo: false)
        .orderBy('studentNameLower')
        .limit(limit);

    final normalizedSearch = search.trim().toLowerCase();
    if (normalizedSearch.isNotEmpty) {
      if (startAfter == null) {
        query = query.startAt(<Object?>[normalizedSearch]);
      } else {
        query = query.startAfterDocument(startAfter);
      }
      query = query.endAt(<Object?>['$normalizedSearch\uf8ff']);
    } else if (startAfter != null) {
      query = query.startAfterDocument(startAfter);
    }

    final snapshot = await query.get(
      const GetOptions(source: Source.serverAndCache),
    );
    return ShiftFeeStudentPage(
      students: snapshot.docs
          .map((doc) => ShiftFeeStudent.fromFirestore(doc.id, doc.data()))
          .toList(growable: false),
      lastDocument: snapshot.docs.isEmpty ? startAfter : snapshot.docs.last,
      hasMore: snapshot.docs.length == limit,
    );
  }

  @override
  Future<List<ShiftFeeStudent>> loadAllEligibleStudents({
    required String shiftId,
    Source source = Source.server,
  }) async {
    final ownerUid = _ownerUid;
    final students = <ShiftFeeStudent>[];
    DocumentSnapshot<Map<String, dynamic>>? cursor;

    while (true) {
      Query<Map<String, dynamic>> query = _studentsRef(ownerUid)
          .where('shiftId', isEqualTo: shiftId)
          .where('isDeleted', isEqualTo: false)
          .orderBy('studentNameLower')
          .limit(200);
      if (cursor != null) query = query.startAfterDocument(cursor);

      final snapshot = await query.get(GetOptions(source: source));
      students.addAll(
        snapshot.docs.map(
          (doc) => ShiftFeeStudent.fromFirestore(doc.id, doc.data()),
        ),
      );
      if (snapshot.docs.length < 200) break;
      cursor = snapshot.docs.last;
    }

    return students;
  }

  Future<ShiftFeePreview> buildAuthoritativePreview({
    required String shiftId,
    required double? oldShiftDefaultFee,
    required ShiftFeeSelection selection,
    Source source = Source.server,
  }) async {
    final students = await loadAllEligibleStudents(
      shiftId: shiftId,
      source: source,
    );
    return buildShiftFeePreview(
      students: students,
      oldShiftDefaultFee: oldShiftDefaultFee,
      selection: selection,
    );
  }

  @override
  Future<ShiftFeeApplyResult> applyShiftFeeChange({
    required String operationId,
    required String shiftId,
    required String shiftName,
    required String startTime,
    required String endTime,
    required double? expectedOldDefaultFee,
    required double newDefaultFee,
    required int newDefaultBillingCycleDays,
    required ShiftFeeSelection selection,
    required String previewSignature,
  }) {
    final existing = _inFlight[shiftId];
    if (existing != null) return existing;

    final future = _applyShiftFeeChange(
      operationId: operationId,
      shiftId: shiftId,
      shiftName: shiftName,
      startTime: startTime,
      endTime: endTime,
      expectedOldDefaultFee: expectedOldDefaultFee,
      newDefaultFee: newDefaultFee,
      newDefaultBillingCycleDays: newDefaultBillingCycleDays,
      selection: selection,
      previewSignature: previewSignature,
    );
    _inFlight[shiftId] = future;
    future.whenComplete(() {
      if (identical(_inFlight[shiftId], future)) {
        _inFlight.remove(shiftId);
      }
    });
    return future;
  }

  Future<ShiftFeeApplyResult> _applyShiftFeeChange({
    required String operationId,
    required String shiftId,
    required String shiftName,
    required String startTime,
    required String endTime,
    required double? expectedOldDefaultFee,
    required double newDefaultFee,
    required int newDefaultBillingCycleDays,
    required ShiftFeeSelection selection,
    required String previewSignature,
  }) async {
    if (operationId.length < 16) {
      throw ArgumentError.value(operationId, 'operationId');
    }
    final normalizedNewFee = normalizeRecurringFee(newDefaultFee);
    if (normalizedNewFee <= 0) {
      throw ArgumentError.value(newDefaultFee, 'newDefaultFee');
    }
    if (newDefaultBillingCycleDays <= 0) {
      throw ArgumentError.value(
        newDefaultBillingCycleDays,
        'newDefaultBillingCycleDays',
      );
    }
    if (!selection.hasExistingSelection && !selection.futureOnlyConfirmed) {
      throw const ShiftFeeOperationConflictException(
        'Confirm that the fee should apply only to future new Students.',
      );
    }

    final ownerUid = _ownerUid;
    final operationRef = _operationsRef(ownerUid).doc(shiftId);
    final existingOperation = await operationRef.get(
      const GetOptions(source: Source.server),
    );
    final existingData = existingOperation.data();

    if (existingData != null &&
        existingData['operationId'] == operationId &&
        existingData['status'] == 'completed') {
      return ShiftFeeApplyResult(
        operationId: operationId,
        affectedStudents: const <StudentModel>[],
        uniqueAffectedCount:
            (existingData['uniqueAffectedCount'] as num?)?.toInt() ?? 0,
        alreadyCompleted: true,
      );
    }
    if (existingData != null &&
        existingData['operationId'] == operationId &&
        existingData['status'] == 'processing') {
      return _resumeProcessingOperation(
        ownerUid: ownerUid,
        operationId: operationId,
        shiftId: shiftId,
        newDefaultFee: normalizedNewFee,
        totalChunks: (existingData['totalChunks'] as num?)?.toInt() ?? 0,
        uniqueAffectedCount:
            (existingData['uniqueAffectedCount'] as num?)?.toInt() ?? 0,
      );
    }
    if (existingData != null &&
        existingData['operationId'] == operationId &&
        (existingData['status'] == 'failed' ||
            existingData['status'] == 'stale')) {
      throw const ShiftFeeOperationConflictException(
        'This Shift fee operation cannot be retried. Refresh and create a new preview.',
      );
    }

    final preview = await buildAuthoritativePreview(
      shiftId: shiftId,
      oldShiftDefaultFee: expectedOldDefaultFee,
      selection: selection,
      source: Source.server,
    );
    if (preview.signature != previewSignature) {
      throw const ShiftFeePreviewStaleException();
    }

    final studentById = <String, ShiftFeeStudent>{
      for (final student in preview.students) student.id: student,
    };
    final targets = preview.affectedStudentIds
        .map((id) => studentById[id])
        .whereType<ShiftFeeStudent>()
        .toList(growable: false)
      ..sort((left, right) => left.id.compareTo(right.id));
    final chunks = chunkShiftFeeItems(
      targets,
      chunkSize: propagationChunkSize,
    );

    await _prepareOperation(
      ownerUid: ownerUid,
      operationId: operationId,
      shiftId: shiftId,
      shiftName: shiftName,
      startTime: startTime,
      endTime: endTime,
      expectedOldDefaultFee: expectedOldDefaultFee,
      newDefaultFee: normalizedNewFee,
      newDefaultBillingCycleDays: newDefaultBillingCycleDays,
      selection: selection,
      preview: preview,
      previewSignature: previewSignature,
      totalChunks: chunks.length,
    );
    await _writeTargetChunks(
      ownerUid: ownerUid,
      operationId: operationId,
      shiftId: shiftId,
      chunks: chunks,
    );
    await _activateOperationAndUpdateShift(
      ownerUid: ownerUid,
      operationId: operationId,
      shiftId: shiftId,
      shiftName: shiftName,
      startTime: startTime,
      endTime: endTime,
      expectedOldDefaultFee: expectedOldDefaultFee,
      newDefaultFee: normalizedNewFee,
      newDefaultBillingCycleDays: newDefaultBillingCycleDays,
      totalChunks: chunks.length,
    );

    final updatedStudents = <StudentModel>[];
    try {
      for (var index = 0; index < chunks.length; index++) {
        updatedStudents.addAll(
          await _applyChunk(
            ownerUid: ownerUid,
            operationId: operationId,
            shiftId: shiftId,
            chunkIndex: index,
            newDefaultFee: normalizedNewFee,
          ),
        );
      }
      await _completeOperation(
        ownerUid: ownerUid,
        operationId: operationId,
        shiftId: shiftId,
        uniqueAffectedCount: preview.uniqueAffectedCount,
      );
    } catch (error) {
      if (!isRetryableShiftFeeFailure(error)) {
        await _markOperationFailed(
          ownerUid: ownerUid,
          operationId: operationId,
          shiftId: shiftId,
          error: error,
        );
      }
      rethrow;
    }

    if (updatedStudents.isNotEmpty) {
      OwnerDataChangeNotifier.instance.notifyShiftFeeUpdated(
        ownerUid: ownerUid,
        operationId: operationId,
        updatedStudents: updatedStudents,
      );
    }
    return ShiftFeeApplyResult(
      operationId: operationId,
      affectedStudents: List.unmodifiable(updatedStudents),
      uniqueAffectedCount: preview.uniqueAffectedCount,
      alreadyCompleted: false,
    );
  }

  Future<ShiftFeeApplyResult?> resumePendingOperation(String shiftId) async {
    final ownerUid = _ownerUid;
    final operation = await _operationsRef(ownerUid).doc(shiftId).get(
          const GetOptions(source: Source.server),
        );
    final data = operation.data();
    if (data == null) return null;
    final operationId = (data['operationId'] ?? '').toString();
    final status = (data['status'] ?? '').toString();
    if (operationId.isEmpty ||
        !const {'preparing', 'processing'}.contains(status)) {
      return null;
    }

    if (status == 'processing') {
      return _resumeProcessingOperation(
        ownerUid: ownerUid,
        operationId: operationId,
        shiftId: shiftId,
        newDefaultFee: normalizeRecurringFee(data['newDefaultFee']),
        totalChunks: (data['totalChunks'] as num?)?.toInt() ?? 0,
        uniqueAffectedCount:
            (data['uniqueAffectedCount'] as num?)?.toInt() ?? 0,
      );
    }

    final rawManualIds = data['manualSelectedStudentIds'];
    final manualIds = rawManualIds is List
        ? rawManualIds.map((value) => value.toString()).toSet()
        : <String>{};
    return applyShiftFeeChange(
      operationId: operationId,
      shiftId: shiftId,
      shiftName: (data['shiftName'] ?? '').toString(),
      startTime: (data['startTime'] ?? '').toString(),
      endTime: (data['endTime'] ?? '').toString(),
      expectedOldDefaultFee: data['oldDefaultFee'] == null
          ? null
          : normalizeRecurringFee(data['oldDefaultFee']),
      newDefaultFee: normalizeRecurringFee(data['newDefaultFee']),
      newDefaultBillingCycleDays:
          (data['newDefaultBillingCycleDays'] as num?)?.toInt() ?? 0,
      selection: ShiftFeeSelection(
        includeDefaultFeeStudents: data['includeDefaultFeeStudents'] == true,
        includeCustomFeeStudents: data['includeCustomFeeStudents'] == true,
        manuallySelectedStudentIds: manualIds,
        futureOnlyConfirmed:
            ((data['uniqueAffectedCount'] as num?)?.toInt() ?? 0) == 0,
      ),
      previewSignature: (data['previewSignature'] ?? '').toString(),
    );
  }

  Future<ShiftFeeApplyResult> _resumeProcessingOperation({
    required String ownerUid,
    required String operationId,
    required String shiftId,
    required double newDefaultFee,
    required int totalChunks,
    required int uniqueAffectedCount,
  }) async {
    final updatedStudents = <StudentModel>[];
    for (var index = 0; index < totalChunks; index++) {
      updatedStudents.addAll(
        await _applyChunk(
          ownerUid: ownerUid,
          operationId: operationId,
          shiftId: shiftId,
          chunkIndex: index,
          newDefaultFee: newDefaultFee,
        ),
      );
    }
    await _completeOperation(
      ownerUid: ownerUid,
      operationId: operationId,
      shiftId: shiftId,
      uniqueAffectedCount: uniqueAffectedCount,
    );
    if (updatedStudents.isNotEmpty) {
      OwnerDataChangeNotifier.instance.notifyShiftFeeUpdated(
        ownerUid: ownerUid,
        operationId: operationId,
        updatedStudents: updatedStudents,
      );
    }
    return ShiftFeeApplyResult(
      operationId: operationId,
      affectedStudents: List.unmodifiable(updatedStudents),
      uniqueAffectedCount: uniqueAffectedCount,
      alreadyCompleted: updatedStudents.isEmpty,
    );
  }

  Future<void> _prepareOperation({
    required String ownerUid,
    required String operationId,
    required String shiftId,
    required String shiftName,
    required String startTime,
    required String endTime,
    required double? expectedOldDefaultFee,
    required double newDefaultFee,
    required int newDefaultBillingCycleDays,
    required ShiftFeeSelection selection,
    required ShiftFeePreview preview,
    required String previewSignature,
    required int totalChunks,
  }) async {
    final operationRef = _operationsRef(ownerUid).doc(shiftId);
    final activityRef = _activityLogsRef(ownerUid).doc(operationId);
    await SafeFirestoreWriteService.instance.runGuardedTransaction(
      _firestore,
      (transaction) async {
        final existing = await transaction.get(operationRef);
        final data = existing.data();
        if (data != null) {
          final existingId = (data['operationId'] ?? '').toString();
          final status = (data['status'] ?? '').toString();
          if (existingId == operationId) return;
          if (status == 'preparing' || status == 'processing') {
            throw const ShiftFeeOperationConflictException(
              'Another Shift fee update is still in progress.',
            );
          }
        }

        final operationFields = buildShiftFeeOperationWriteFields(
          operationFields: {
            'operationId': operationId,
            'shiftId': shiftId,
            'shiftName': shiftName,
            'startTime': startTime,
            'endTime': endTime,
            'oldDefaultFee': expectedOldDefaultFee,
            'newDefaultFee': newDefaultFee,
            'newDefaultBillingCycleDays': newDefaultBillingCycleDays,
            'includeDefaultFeeStudents': selection.includeDefaultFeeStudents,
            'includeCustomFeeStudents': selection.includeCustomFeeStudents,
            'manualSelectedCount': preview.manualSelectionCount,
            'manualSelectedStudentIds':
                selection.manuallySelectedStudentIds.toList(growable: false),
            'uniqueAffectedCount': preview.uniqueAffectedCount,
            'duplicateSelectionCount': preview.duplicateSelectionCount,
            'totalChunks': totalChunks,
            'processedChunks': 0,
            'processedStudents': 0,
            'status': 'preparing',
            'previewSignature': previewSignature,
          },
          serverTimestamp: FieldValue.serverTimestamp(),
          documentExists: existing.exists,
          ownerUid: ownerUid,
          libraryId: _libraryId,
        );
        if (existing.exists) {
          if (data?['ownerUid'] != ownerUid ||
              data?['libraryId'] != _libraryId) {
            throw const ShiftFeeOperationConflictException(
              'The existing Shift fee operation has invalid ownership.',
            );
          }
          transaction.update(operationRef, operationFields);
        } else {
          transaction.set(operationRef, operationFields);
        }
        transaction.set(activityRef, {
          'id': operationId,
          'action': 'update_default_fee',
          'module': 'shifts',
          'recordId': shiftId,
          'ownerUid': ownerUid,
          'libraryId': _libraryId,
          'status': 'preparing',
          'data': {
            'operationId': operationId,
            'shiftId': shiftId,
            'oldDefaultFee': expectedOldDefaultFee,
            'newDefaultFee': newDefaultFee,
            'includeDefaultFeeStudents': selection.includeDefaultFeeStudents,
            'includeCustomFeeStudents': selection.includeCustomFeeStudents,
            'manualSelectedCount': preview.manualSelectionCount,
            'uniqueAffectedCount': preview.uniqueAffectedCount,
          },
          'createdAt': FieldValue.serverTimestamp(),
          'updatedAt': FieldValue.serverTimestamp(),
        });
      },
    );
  }

  Future<void> _writeTargetChunks({
    required String ownerUid,
    required String operationId,
    required String shiftId,
    required List<List<ShiftFeeStudent>> chunks,
  }) async {
    for (var offset = 0;
        offset < chunks.length;
        offset += _chunkDocumentBatchSize) {
      final batch = _firestore.batch();
      final end = min(offset + _chunkDocumentBatchSize, chunks.length);
      for (var index = offset; index < end; index++) {
        final ref = _operationChunksRef(ownerUid).doc(
          _chunkDocumentId(operationId, index),
        );
        batch.set(
            ref,
            {
              'operationId': operationId,
              'ownerUid': ownerUid,
              'libraryId': _libraryId,
              'shiftId': shiftId,
              'chunkIndex': index,
              'status': 'pending',
              'targets': chunks[index]
                  .map(
                    (student) => {
                      'studentId': student.id,
                      'feeAmount': student.feeAmount,
                      'feeMode': student.feeMode,
                      'updatedAt': student.updatedAt,
                    },
                  )
                  .toList(growable: false),
              'createdAt': FieldValue.serverTimestamp(),
              'updatedAt': FieldValue.serverTimestamp(),
            },
            SetOptions(merge: true));
      }
      await SafeFirestoreWriteService.instance.commitGuardedBatch(batch);
    }
  }

  Future<void> _activateOperationAndUpdateShift({
    required String ownerUid,
    required String operationId,
    required String shiftId,
    required String shiftName,
    required String startTime,
    required String endTime,
    required double? expectedOldDefaultFee,
    required double newDefaultFee,
    required int newDefaultBillingCycleDays,
    required int totalChunks,
  }) async {
    await ShiftScheduleUpdateService(firestore: _firestore).updateShift(
      ownerUid: ownerUid,
      libraryId: _libraryId,
      shiftId: shiftId,
      shiftName: shiftName,
      startTime: startTime,
      endTime: endTime,
    );
    final operationRef = _operationsRef(ownerUid).doc(shiftId);
    final shiftRef = _shiftsRef(ownerUid).doc(shiftId);
    final activityRef = _activityLogsRef(ownerUid).doc(operationId);

    await SafeFirestoreWriteService.instance.runGuardedTransaction(
      _firestore,
      (transaction) async {
        final operation = await transaction.get(operationRef);
        final shift = await transaction.get(shiftRef);
        if (!operation.exists || !shift.exists) {
          throw const ShiftFeeOperationConflictException(
            'The Shift fee update could not be prepared.',
          );
        }
        final operationData = operation.data() ?? {};
        if (operationData['operationId'] != operationId) {
          throw const ShiftFeeOperationConflictException(
            'A newer Shift fee update replaced this operation.',
          );
        }
        if (operationData['status'] == 'completed') return;

        final shiftData = shift.data() ?? {};
        final currentDefaults = ShiftFeeDefaults.fromMap(shiftData);
        final expected = expectedOldDefaultFee == null
            ? null
            : normalizeRecurringFee(expectedOldDefaultFee);
        final current = currentDefaults.monthlyFee;
        final alreadyActivated =
            current == newDefaultFee && operationData['status'] == 'processing';
        if (!alreadyActivated && current != expected) {
          throw const ShiftFeePreviewStaleException();
        }

        if (!alreadyActivated) {
          transaction.update(shiftRef, {
            'shiftName': shiftName.trim(),
            'shiftNameLower': shiftName.trim().toLowerCase(),
            'startTime': startTime.trim(),
            'endTime': endTime.trim(),
            'defaultMonthlyFee': newDefaultFee,
            'defaultBillingCycleDays': newDefaultBillingCycleDays,
            'updatedAt': FieldValue.serverTimestamp(),
          });
        }
        transaction.update(operationRef, {
          'status': totalChunks == 0 ? 'completed' : 'processing',
          'activatedAt': FieldValue.serverTimestamp(),
          if (totalChunks == 0) 'completedAt': FieldValue.serverTimestamp(),
          'updatedAt': FieldValue.serverTimestamp(),
        });
        transaction.update(activityRef, {
          'status': totalChunks == 0 ? 'completed' : 'processing',
          if (totalChunks == 0) 'completedAt': FieldValue.serverTimestamp(),
          'updatedAt': FieldValue.serverTimestamp(),
        });
      },
    );
  }

  Future<List<StudentModel>> _applyChunk({
    required String ownerUid,
    required String operationId,
    required String shiftId,
    required int chunkIndex,
    required double newDefaultFee,
  }) {
    final operationRef = _operationsRef(ownerUid).doc(shiftId);
    final shiftRef = _shiftsRef(ownerUid).doc(shiftId);
    final chunkRef = _operationChunksRef(ownerUid).doc(
      _chunkDocumentId(operationId, chunkIndex),
    );

    return SafeFirestoreWriteService.instance.runGuardedTransaction(
      _firestore,
      (transaction) async {
        final operation = await transaction.get(operationRef);
        final shift = await transaction.get(shiftRef);
        final chunk = await transaction.get(chunkRef);
        final operationData = operation.data() ?? {};
        final shiftData = shift.data() ?? {};
        final chunkData = chunk.data() ?? {};

        if (operationData['operationId'] != operationId) {
          throw const ShiftFeeOperationConflictException(
            'A newer Shift fee update replaced this operation.',
          );
        }
        if (operationData['status'] == 'completed' ||
            chunkData['status'] == 'completed') {
          return <StudentModel>[];
        }
        if (operationData['status'] != 'processing' ||
            normalizeRecurringFee(shiftData['defaultMonthlyFee']) !=
                newDefaultFee) {
          throw const ShiftFeeOperationConflictException(
            'The Shift fee operation is no longer current.',
          );
        }

        final rawTargets = chunkData['targets'];
        if (rawTargets is! List) {
          throw const ShiftFeeOperationConflictException(
            'The Shift fee operation target list is invalid.',
          );
        }
        final targets = rawTargets
            .whereType<Map>()
            .map((value) => Map<String, dynamic>.from(value))
            .toList(growable: false);
        final snapshots = <DocumentSnapshot<Map<String, dynamic>>>[];
        for (final target in targets) {
          final studentId = (target['studentId'] ?? '').toString();
          snapshots.add(
            await transaction.get(_studentsRef(ownerUid).doc(studentId)),
          );
        }

        final updated = <StudentModel>[];
        for (var index = 0; index < targets.length; index++) {
          final target = targets[index];
          final snapshot = snapshots[index];
          final data = snapshot.data();
          if (!snapshot.exists ||
              data == null ||
              data['isDeleted'] != false ||
              (data['shiftId'] ?? '').toString() != shiftId ||
              normalizeRecurringFee(data['feeAmount'] ?? data['monthlyFee']) !=
                  normalizeRecurringFee(target['feeAmount']) ||
              (data['feeMode'] ?? '').toString() !=
                  (target['feeMode'] ?? '').toString() ||
              !_timestampEquals(data['updatedAt'], target['updatedAt'])) {
            throw const ShiftFeePreviewStaleException();
          }

          transaction.update(
            snapshot.reference,
            buildShiftFeeStudentPatch(
              newFee: newDefaultFee,
              updatedAt: FieldValue.serverTimestamp(),
            ),
          );
          updated.add(
            StudentModel.fromMap(snapshot.id, {
              ...data,
              'feeAmount': newDefaultFee,
              'feeMode': StudentModel.feeModeShiftDefault,
            }),
          );
        }

        transaction.update(chunkRef, {
          'status': 'completed',
          'completedAt': FieldValue.serverTimestamp(),
          'updatedAt': FieldValue.serverTimestamp(),
        });
        transaction.update(operationRef, {
          'processedChunks': FieldValue.increment(1),
          'processedStudents': FieldValue.increment(updated.length),
          'updatedAt': FieldValue.serverTimestamp(),
        });
        return updated;
      },
    );
  }

  Future<void> _completeOperation({
    required String ownerUid,
    required String operationId,
    required String shiftId,
    required int uniqueAffectedCount,
  }) async {
    final operationRef = _operationsRef(ownerUid).doc(shiftId);
    final activityRef = _activityLogsRef(ownerUid).doc(operationId);
    await SafeFirestoreWriteService.instance.runGuardedTransaction(
      _firestore,
      (transaction) async {
        final snapshot = await transaction.get(operationRef);
        final data = snapshot.data() ?? {};
        if (data['operationId'] != operationId) {
          throw const ShiftFeeOperationConflictException(
            'A newer Shift fee update replaced this operation.',
          );
        }
        final totalChunks = (data['totalChunks'] as num?)?.toInt() ?? 0;
        final processedChunks = (data['processedChunks'] as num?)?.toInt() ?? 0;
        if (processedChunks < totalChunks) {
          throw const ShiftFeeOperationConflictException(
            'Not every Shift fee batch completed.',
          );
        }
        transaction.update(operationRef, {
          'status': 'completed',
          'uniqueAffectedCount': uniqueAffectedCount,
          'completedAt': FieldValue.serverTimestamp(),
          'updatedAt': FieldValue.serverTimestamp(),
        });
        transaction.update(activityRef, {
          'status': 'completed',
          'completedAt': FieldValue.serverTimestamp(),
          'updatedAt': FieldValue.serverTimestamp(),
        });
      },
    );
  }

  Future<void> _markOperationFailed({
    required String ownerUid,
    required String operationId,
    required String shiftId,
    required Object error,
  }) async {
    try {
      final operationRef = _operationsRef(ownerUid).doc(shiftId);
      final activityRef = _activityLogsRef(ownerUid).doc(operationId);
      final failureStatus =
          error is ShiftFeePreviewStaleException ? 'stale' : 'failed';
      await SafeFirestoreWriteService.instance.runGuardedTransaction(
        _firestore,
        (transaction) async {
          final operation = await transaction.get(operationRef);
          if ((operation.data()?['operationId'] ?? '').toString() !=
              operationId) {
            return;
          }
          transaction.update(operationRef, {
            'status': failureStatus,
            'updatedAt': FieldValue.serverTimestamp(),
          });
          transaction.set(
            activityRef,
            {
              'status': failureStatus,
              'updatedAt': FieldValue.serverTimestamp(),
            },
            SetOptions(merge: true),
          );
        },
      );
    } catch (_) {
      // The original operation error remains authoritative.
    }
  }

  String _chunkDocumentId(String operationId, int index) =>
      '$operationId-${index.toString().padLeft(6, '0')}';

  bool _timestampEquals(dynamic left, dynamic right) {
    if (left == null && right == null) return true;
    if (left is! Timestamp || right is! Timestamp) return false;
    return left.seconds == right.seconds &&
        left.nanoseconds == right.nanoseconds;
  }
}
