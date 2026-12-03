import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:my123/firebase_options.dart';
import 'package:my123/services/local_subscription_cache_service.dart';
import 'package:my123/services/seat_assignment_service.dart';
import 'package:my123/services/shift_schedule_update_service.dart';
// ignore: depend_on_referenced_packages
import 'package:http/http.dart' as http;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'authenticated assignment concurrency, rollback, Shift update and restore',
    (tester) async {
      const firestoreHost = String.fromEnvironment('FIRESTORE_EMULATOR_HOST');
      const authHost = String.fromEnvironment('FIREBASE_AUTH_EMULATOR_HOST');
      _requireLocalHost('Cloud Firestore', firestoreHost);
      _requireLocalHost('Firebase Auth', authHost);
      debugPrint(
        'LOCAL_FIREBASE_EMULATORS_CONFIRMED '
        'auth=$authHost:9099 firestore=$firestoreHost:8080',
      );

      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp(
          options: DefaultFirebaseOptions.currentPlatform,
        );
      }
      final auth = FirebaseAuth.instance;
      await auth.useAuthEmulator(authHost, 9099);
      final firestore = FirebaseFirestore.instance;
      firestore.useFirestoreEmulator(firestoreHost, 8080);
      final runId = DateTime.now().microsecondsSinceEpoch;
      final credential = await auth.createUserWithEmailAndPassword(
        email: 'seat-safety-$runId@example.test',
        password: 'Seat-Safety-$runId-Aa1!',
      );
      final ownerUid = credential.user!.uid;
      await _bootstrapSubscription(
          firestoreHost, ownerUid, credential.user!.email!);
      await LocalSubscriptionCacheService.instance.refreshFromServer();

      const libraryId = 'default_library';
      final library = firestore
          .collection('users')
          .doc(ownerUid)
          .collection('libraries')
          .doc(libraryId);
      await library.set({
        'ownerUid': ownerUid,
        'libraryId': libraryId,
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
      final assignments = SeatAssignmentService(firestore: firestore);
      final schedules = ShiftScheduleUpdateService(firestore: firestore);

      await _createShift(library, ownerUid, 'same', '8:00 AM', '12:00 PM');
      await _createSeat(library, ownerUid, 'seat-same');
      final concurrent = await Future.wait<Object>([
        _capture(
          _createStudent(
            assignments,
            library,
            ownerUid,
            'concurrent-a',
            seatId: 'seat-same',
            shiftId: 'same',
          ),
        ),
        _capture(
          _createStudent(
            assignments,
            library,
            ownerUid,
            'concurrent-b',
            seatId: 'seat-same',
            shiftId: 'same',
          ),
        ),
      ]);
      expect(concurrent.whereType<StudentCreationResult>().length, 1,
          reason: 'Exactly one same-Seat/same-Shift create must win.');
      expect(concurrent.whereType<SeatAssignmentException>().length, 1);
      final deterministic = await library
          .collection('seat_assignments')
          .doc('same__seat-same')
          .get(const GetOptions(source: Source.server));
      expect(deterministic.data()?['isActive'], isTrue);

      await _createShift(library, ownerUid, 'early', '6:00 AM', '9:00 AM');
      await _createShift(library, ownerUid, 'late', '9:00 AM', '12:00 PM');
      await _createSeat(library, ownerUid, 'seat-shared');
      await _createStudent(
        assignments,
        library,
        ownerUid,
        'non-overlap-a',
        seatId: 'seat-shared',
        shiftId: 'early',
      );
      await _createStudent(
        assignments,
        library,
        ownerUid,
        'non-overlap-b',
        seatId: 'seat-shared',
        shiftId: 'late',
      );
      final sharedSchedule = await library
          .collection('seat_schedules')
          .doc('seat-shared')
          .get(const GetOptions(source: Source.server));
      expect(
        (sharedSchedule.data()?['activeAssignments'] as Map).length,
        2,
        reason: 'Adjacent non-overlapping Shifts may share one physical Seat.',
      );

      await _createShift(library, ownerUid, 'overlap', '8:30 AM', '10:30 AM');
      final overlapping = await _capture(
        _createStudent(
          assignments,
          library,
          ownerUid,
          'overlap-student',
          seatId: 'seat-shared',
          shiftId: 'overlap',
        ),
      );
      expect(overlapping, isA<SeatAssignmentConflictException>());

      await _createShift(library, ownerUid, 'move', '1:00 PM', '5:00 PM');
      await _createSeat(library, ownerUid, 'move-old');
      await _createSeat(library, ownerUid, 'move-target');
      await _createStudent(
        assignments,
        library,
        ownerUid,
        'move-source',
        seatId: 'move-old',
        shiftId: 'move',
      );
      await _createStudent(
        assignments,
        library,
        ownerUid,
        'move-blocker',
        seatId: 'move-target',
        shiftId: 'move',
      );
      final beforeMove = (await library
              .collection('students')
              .doc('move-source')
              .get(const GetOptions(source: Source.server)))
          .data()!;
      final occupiedMove = await _capture(
        assignments.changeStudentAssignment(
          ownerUid: ownerUid,
          libraryId: libraryId,
          studentId: 'move-source',
          newAssignment: const SeatAssignmentDraft(
            seatId: 'move-target',
            shiftId: 'move',
          ),
          studentAssignmentPatch: const <String, dynamic>{},
          preserveFinancialFields: true,
        ),
      );
      expect(occupiedMove, isA<SeatAssignmentConflictException>());
      expect(
        (await library.collection('students').doc('move-source').get())
            .data()?['assignmentId'],
        'move__move-old',
      );
      expect(
        (await library
                .collection('seat_assignments')
                .doc('move__move-old')
                .get())
            .data()?['isActive'],
        isTrue,
      );

      await _createSeat(library, ownerUid, 'move-failure');
      final callbackFailure = await _capture(
        assignments.changeStudentAssignment(
          ownerUid: ownerUid,
          libraryId: libraryId,
          studentId: 'move-source',
          newAssignment: const SeatAssignmentDraft(
            seatId: 'move-failure',
            shiftId: 'move',
          ),
          studentAssignmentPatch: const <String, dynamic>{},
          preserveFinancialFields: true,
          writeExistingBusinessData: (_, __) {
            throw StateError('injected-after-validation-failure');
          },
        ),
      );
      expect(callbackFailure, isA<StateError>());
      expect(
        (await library.collection('students').doc('move-source').get())
            .data()?['assignmentId'],
        'move__move-old',
      );

      await _createSeat(library, ownerUid, 'move-success');
      await assignments.changeStudentAssignment(
        ownerUid: ownerUid,
        libraryId: libraryId,
        studentId: 'move-source',
        newAssignment: const SeatAssignmentDraft(
          seatId: 'move-success',
          shiftId: 'move',
        ),
        studentAssignmentPatch: const <String, dynamic>{
          'pendingFee': 9999,
          'advanceBalance': 9999,
          'totalPaid': 9999,
          'feeAmount': 9999,
          'currentCycleFee': 9999,
          'nextDueDate': 'tampered',
          'receipts': <Object>[],
        },
        preserveFinancialFields: true,
      );
      final afterMove = (await library
              .collection('students')
              .doc('move-source')
              .get(const GetOptions(source: Source.server)))
          .data()!;
      expect(afterMove['assignmentId'], 'move__move-success');
      expect(
        (await library
                .collection('seat_assignments')
                .doc('move__move-old')
                .get())
            .data()?['isActive'],
        isFalse,
      );
      for (final field in _financialFields) {
        expect(afterMove[field], beforeMove[field], reason: '$field changed');
      }

      await _createShift(library, ownerUid, 'edit-a', '6:00 PM', '8:00 PM');
      await _createShift(library, ownerUid, 'edit-b', '9:00 PM', '11:00 PM');
      await _createSeat(library, ownerUid, 'edit-seat');
      await _createStudent(
        assignments,
        library,
        ownerUid,
        'edit-student-a',
        seatId: 'edit-seat',
        shiftId: 'edit-a',
      );
      await _createStudent(
        assignments,
        library,
        ownerUid,
        'edit-student-b',
        seatId: 'edit-seat',
        shiftId: 'edit-b',
      );
      final invalidEdit = await _capture(
        schedules.updateShift(
          ownerUid: ownerUid,
          libraryId: libraryId,
          shiftId: 'edit-a',
          shiftName: 'Edit A',
          startTime: '8:30 PM',
          endTime: '10:00 PM',
        ),
      );
      expect(invalidEdit, isA<ShiftScheduleConflictException>());
      expect(
        (await library.collection('shifts').doc('edit-a').get())
            .data()?['startTime'],
        '6:00 PM',
      );

      final validEdit = await schedules.updateShift(
        ownerUid: ownerUid,
        libraryId: libraryId,
        shiftId: 'edit-a',
        shiftName: 'Edit A Updated',
        startTime: '7:00 PM',
        endTime: '9:00 PM',
      );
      expect(validEdit.updatedAssignments, 1);
      expect(
        (await library.collection('shifts').doc('edit-a').get())
            .data()?['startTime'],
        '7:00 PM',
      );
      expect(
        (await library
                .collection('seat_assignments')
                .doc('edit-a__edit-seat')
                .get())
            .data()?['startMinutes'],
        1140,
      );
      final editedEntry =
          ((await library.collection('seat_schedules').doc('edit-seat').get())
              .data()?['activeAssignments'] as Map)['edit-a__edit-seat'] as Map;
      expect(editedEntry['startMinutes'], 1140);
      expect(editedEntry.containsKey('pendingOperationId'), isFalse);
      expect(
        (await library.collection('students').doc('edit-student-a').get())
            .data()?['shiftStartTime'],
        '7:00 PM',
      );

      await _createShift(library, ownerUid, 'resume', '12:00 AM', '2:00 AM');
      await _createSeat(library, ownerUid, 'resume-seat');
      await _createStudent(
        assignments,
        library,
        ownerUid,
        'resume-student',
        seatId: 'resume-seat',
        shiftId: 'resume',
      );
      const resumeOperation = 'resume-operation-1234567890';
      await library
          .collection('shift_schedule_operation_chunks')
          .doc(
            '${resumeOperation}_0',
          )
          .set({
        'operationId': resumeOperation,
        'shiftId': 'resume',
        'chunkIndex': 0,
        'targets': [
          {
            'assignmentId': 'resume__resume-seat',
            'studentId': 'resume-student',
            'seatId': 'resume-seat',
          },
        ],
        'stageStatus': 'pending',
        'applyStatus': 'pending',
        'cleanupStatus': 'pending',
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
      await library.collection('shift_schedule_operations').doc('resume').set({
        'operationId': resumeOperation,
        'ownerUid': ownerUid,
        'libraryId': libraryId,
        'shiftId': 'resume',
        'shiftName': 'Resume Updated',
        'startTime': '1:00 AM',
        'endTime': '3:00 AM',
        'startMinutes': 60,
        'endMinutes': 180,
        'crossesMidnight': false,
        'additionalShiftFields': <String, Object?>{},
        'status': 'preparing',
        'totalChunks': 1,
        'stagedChunks': 0,
        'processedChunks': 0,
        'cleanedChunks': 0,
        'assignmentCount': 1,
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
      await library.collection('shifts').doc('resume').update({
        'scheduleUpdateStatus': 'preparing',
        'scheduleUpdateOperationId': resumeOperation,
        'pendingShiftName': 'Resume Updated',
        'pendingStartTime': '1:00 AM',
        'pendingEndTime': '3:00 AM',
        'updatedAt': FieldValue.serverTimestamp(),
      });
      final resumed = await schedules.resumePendingUpdate(
        ownerUid: ownerUid,
        libraryId: libraryId,
        shiftId: 'resume',
      );
      expect(resumed?.resumed, isTrue);
      expect(
        (await library
                .collection('shift_schedule_operations')
                .doc('resume')
                .get())
            .data()?['status'],
        'completed',
      );
      expect(
        (await library
                .collection('seat_assignments')
                .doc('resume__resume-seat')
                .get())
            .data()?['startMinutes'],
        60,
      );

      await _createShift(library, ownerUid, 'restore', '3:00 AM', '5:00 AM');
      await _createSeat(library, ownerUid, 'restore-seat');
      await _createStudent(
        assignments,
        library,
        ownerUid,
        'restore-available',
        seatId: 'restore-seat',
        shiftId: 'restore',
      );
      final restoreBefore =
          (await library.collection('students').doc('restore-available').get())
              .data()!;
      await _archiveStudent(
        assignments,
        library,
        ownerUid,
        'restore-available',
      );
      final restoreResult = await assignments.restoreStudent(
        ownerUid: ownerUid,
        libraryId: libraryId,
        studentId: 'restore-available',
      );
      expect(restoreResult.status, StudentRestoreStatus.restoredWithAssignment);
      final restoreRetry = await assignments.restoreStudent(
        ownerUid: ownerUid,
        libraryId: libraryId,
        studentId: 'restore-available',
      );
      expect(restoreRetry.status, StudentRestoreStatus.alreadyRestored);
      final restoreAfter =
          (await library.collection('students').doc('restore-available').get())
              .data()!;
      expect(restoreAfter['studentCode'], restoreBefore['studentCode']);
      for (final field in _financialFields) {
        expect(restoreAfter[field], restoreBefore[field]);
      }

      await _createSeat(library, ownerUid, 'restore-conflict-seat');
      await _createStudent(
        assignments,
        library,
        ownerUid,
        'restore-conflict',
        seatId: 'restore-conflict-seat',
        shiftId: 'restore',
      );
      final conflictBefore =
          (await library.collection('students').doc('restore-conflict').get())
              .data()!;
      await _archiveStudent(
        assignments,
        library,
        ownerUid,
        'restore-conflict',
      );
      await _createStudent(
        assignments,
        library,
        ownerUid,
        'restore-blocker',
        seatId: 'restore-conflict-seat',
        shiftId: 'restore',
      );
      final conflictRestore = await assignments.restoreStudent(
        ownerUid: ownerUid,
        libraryId: libraryId,
        studentId: 'restore-conflict',
      );
      expect(
        conflictRestore.status,
        StudentRestoreStatus.reassignmentRequired,
      );
      final conflictAfter =
          (await library.collection('students').doc('restore-conflict').get())
              .data()!;
      expect(conflictAfter['assignmentId'], '');
      expect(conflictAfter['reassignmentRequired'], isTrue);
      expect(conflictAfter['studentCode'], conflictBefore['studentCode']);
      for (final field in _financialFields) {
        expect(conflictAfter[field], conflictBefore[field]);
      }
      expect(
        (await library
                .collection('seat_assignments')
                .doc('restore__restore-conflict-seat')
                .get())
            .data()?['studentId'],
        'restore-blocker',
      );

      final outsiderApp = await Firebase.initializeApp(
        name: 'seat-outsider-$runId',
        options: DefaultFirebaseOptions.currentPlatform,
      );
      try {
        final outsiderAuth = FirebaseAuth.instanceFor(app: outsiderApp);
        await outsiderAuth.useAuthEmulator(authHost, 9099);
        await outsiderAuth.createUserWithEmailAndPassword(
          email: 'seat-outsider-$runId@example.test',
          password: 'Seat-Outsider-$runId-Aa1!',
        );
        final outsiderStore = FirebaseFirestore.instanceFor(app: outsiderApp);
        outsiderStore.useFirestoreEmulator(firestoreHost, 8080);
        final crossOwner = await _capture(
          outsiderStore
              .collection('users')
              .doc(ownerUid)
              .collection('libraries')
              .doc(libraryId)
              .collection('seat_assignments')
              .doc('same__seat-same')
              .get(const GetOptions(source: Source.server)),
        );
        expect(crossOwner, isA<FirebaseException>());
        expect((crossOwner as FirebaseException).code, 'permission-denied');
      } finally {
        await outsiderApp.delete();
      }

      await auth.signOut();
    },
  );
}

const _financialFields = <String>[
  'currentCycleFee',
  'feeAmount',
  'feeMode',
  'pendingFee',
  'advanceBalance',
  'totalPaid',
  'nextDueDate',
  'receipts',
];

Future<Object> _capture(Future<Object?> future) async {
  try {
    return (await future) ?? const _VoidResult();
  } catch (error) {
    return error;
  }
}

Future<StudentCreationResult> _createStudent(
  SeatAssignmentService service,
  DocumentReference<Map<String, dynamic>> library,
  String ownerUid,
  String studentId, {
  required String seatId,
  required String shiftId,
}) {
  return service.createStudent(
    ownerUid: ownerUid,
    libraryId: 'default_library',
    studentRef: library.collection('students').doc(studentId),
    studentData: <String, dynamic>{
      'studentName': studentId,
      'studentNameLower': studentId.toLowerCase(),
      'studentType': 'booked',
      'isDeleted': false,
      'currentCycleFee': 600.0,
      'feeAmount': 500.0,
      'feeMode': 'default',
      'pendingFee': 200.0,
      'pendingAmount': 200.0,
      'totalPending': 200.0,
      'advanceBalance': 100.0,
      'totalPaid': 300.0,
      'nextDueDate': Timestamp.fromDate(DateTime.utc(2026, 12, 1)),
      'receipts': const <Object>['receipt-1'],
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    },
    assignment: SeatAssignmentDraft(seatId: seatId, shiftId: shiftId),
  );
}

Future<void> _archiveStudent(
  SeatAssignmentService service,
  DocumentReference<Map<String, dynamic>> library,
  String ownerUid,
  String studentId,
) {
  return service.changeStudentAssignment(
    ownerUid: ownerUid,
    libraryId: 'default_library',
    studentId: studentId,
    newAssignment: null,
    studentAssignmentPatch: const <String, dynamic>{},
    releaseReason: 'student_deleted',
    deleteStudentDocument: true,
    writeExistingBusinessData: (transaction, context) {
      transaction.set(library.collection('deleted_records').doc(studentId), {
        ...context.studentData,
        'originalId': studentId,
        'module': 'students',
        'deletedAt': FieldValue.serverTimestamp(),
      });
    },
  );
}

Future<void> _createShift(
  DocumentReference<Map<String, dynamic>> library,
  String ownerUid,
  String shiftId,
  String startTime,
  String endTime,
) {
  return library.collection('shifts').doc(shiftId).set({
    'ownerUid': ownerUid,
    'libraryId': 'default_library',
    'shiftName': _title(shiftId),
    'shiftNameLower': shiftId,
    'startTime': startTime,
    'endTime': endTime,
    'defaultMonthlyFee': 500.0,
    'defaultBillingCycleDays': 30,
    'isActive': true,
    'createdAt': FieldValue.serverTimestamp(),
    'updatedAt': FieldValue.serverTimestamp(),
  });
}

Future<void> _createSeat(
  DocumentReference<Map<String, dynamic>> library,
  String ownerUid,
  String seatId,
) {
  return library.collection('seats').doc(seatId).set({
    'ownerUid': ownerUid,
    'libraryId': 'default_library',
    'seatNumber': seatId,
    'roomId': 'room-1',
    'roomName': 'Hall',
    'isActive': true,
    'status': 'empty',
    'studentId': '',
    'activeAssignmentCount': 0,
    'createdAt': FieldValue.serverTimestamp(),
    'updatedAt': FieldValue.serverTimestamp(),
  });
}

Future<void> _bootstrapSubscription(
  String host,
  String ownerUid,
  String email,
) async {
  try {
    final response = await http.post(
      Uri.parse('http://$host:9199/bootstrap'),
      headers: const {'Content-Type': 'text/plain;charset=UTF-8'},
      body: jsonEncode({'uid': ownerUid, 'email': email}),
    );
    if (response.statusCode != 200) {
      throw StateError(
        'Local emulator bootstrap failed: HTTP ${response.statusCode}; '
        '${response.body}',
      );
    }
  } on http.ClientException {
    if (!kIsWeb) rethrow;
    // The helper intentionally has no CORS headers. The simple POST is still
    // delivered; refreshFromServer below verifies the seeded fixture.
  }
}

void _requireLocalHost(String name, String host) {
  if (!const <String>{'127.0.0.1', 'localhost', '10.0.2.2'}.contains(host)) {
    throw StateError(
        '$name emulator host must be explicitly local; got "$host".');
  }
}

String _title(String value) => value
    .split('-')
    .map((part) => '${part[0].toUpperCase()}${part.substring(1)}')
    .join(' ');

class _VoidResult {
  const _VoidResult();
}
