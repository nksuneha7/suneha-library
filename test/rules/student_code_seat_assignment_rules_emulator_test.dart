import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  const projectId = 'my123-99994';
  late _RulesClient client;
  late _Account owner;
  late _Account outsider;
  late String libraryPath;

  setUpAll(() async {
    client = const _RulesClient(projectId: projectId);
    final seed = DateTime.now().microsecondsSinceEpoch;
    owner = await client.createAccount('assignment-owner-$seed');
    outsider = await client.createAccount('assignment-outsider-$seed');
    libraryPath = 'users/${owner.uid}/libraries/default_library';
    await client.seed('users/${owner.uid}', {
      'ownerUid': owner.uid,
      'libraryId': 'default_library',
    });
    await client.seed(libraryPath, {
      'ownerUid': owner.uid,
      'libraryId': 'default_library',
    });
    await client.seed('users/${owner.uid}/subscription/current', {
      'status': 'active',
      'endDate': DateTime.now().toUtc().add(const Duration(days: 30)),
    });
    await client.seed('$libraryPath/shifts/morning', {
      'ownerUid': owner.uid,
      'libraryId': 'default_library',
      'shiftName': 'Morning',
      'startTime': '8:00 AM',
      'endTime': '12:00 PM',
      'isActive': true,
    });
    await client.seed('$libraryPath/seats/seat-1', {
      'ownerUid': owner.uid,
      'libraryId': 'default_library',
      'seatNo': 1,
      'roomId': 'room-1',
      'roomName': 'Hall',
      'isActive': true,
      'studentId': '',
      'status': 'empty',
    });
  });

  test('Student and counter must be created atomically with canonical code',
      () async {
    await _seedStudentCreationReservation(
      client: client,
      account: owner,
      studentId: 'student-1',
    );

    final status = await client.commit(owner.idToken, [
      _Write.create(
        '$libraryPath/students/student-1',
        {
          'id': 'student-1',
          'ownerUid': owner.uid,
          'libraryId': 'default_library',
          'studentName': 'Rahul',
          'studentCode': 'STD-0001',
          'studentCodeLower': 'std-0001',
          'studentCodeNumber': 1,
          'studentType': 'booked',
          'isDeleted': false,
        },
        serverTimestamps: const [
          'createdAt',
          'updatedAt',
        ],
      ),
      _Write.create(
        '$libraryPath/counters/student_code',
        {
          'ownerUid': owner.uid,
          'libraryId': 'default_library',
          'lastNumber': 1,
          'lastStudentId': 'student-1',
        },
        serverTimestamps: const [
          'updatedAt',
        ],
      ),
    ]);

    expect(status, 200);
  });

  test('direct Student create without reservation is denied', () async {
    final status = await client.commit(owner.idToken, [
      _Write.create(
        '$libraryPath/students/direct-bypass',
        {
          'id': 'direct-bypass',
          'ownerUid': owner.uid,
          'libraryId': 'default_library',
          'studentName': 'Direct Bypass',
          'studentCode': 'STD-0002',
          'studentCodeLower': 'std-0002',
          'studentCodeNumber': 2,
          'studentType': 'demo',
          'isDeleted': false,
        },
        serverTimestamps: const [
          'createdAt',
          'updatedAt',
        ],
      ),
      _Write.create(
        '$libraryPath/counters/student_code',
        {
          'ownerUid': owner.uid,
          'libraryId': 'default_library',
          'lastNumber': 2,
          'lastStudentId': 'direct-bypass',
        },
        serverTimestamps: const [
          'updatedAt',
        ],
      ),
    ]);

    expect(status, 403);
  });

  test('direct Expense create is denied', () async {
    final status = await client.commit(owner.idToken, [
      _Write.create(
        '$libraryPath/expenses/direct-expense-bypass',
        {
          'id': 'direct-expense-bypass',
          'ownerUid': owner.uid,
          'libraryId': 'default_library',
          'title': 'Direct Expense Bypass',
          'amount': 100.0,
        },
        serverTimestamps: const [
          'createdAt',
          'updatedAt',
        ],
      ),
    ]);

    expect(status, 403);
  });

  test('Student create without counter and malformed code are denied',
      () async {
    await _seedStudentCreationReservation(
      client: client,
      account: owner,
      studentId: 'no-counter',
    );
    expect(
      await client.commit(owner.idToken, [
        _Write.create(
          '$libraryPath/students/no-counter',
          {
            'id': 'no-counter',
            'ownerUid': owner.uid,
            'libraryId': 'default_library',
            'studentName': 'No Counter',
            'studentCode': 'STD-0002',
            'studentCodeLower': 'std-0002',
            'studentCodeNumber': 2,
            'studentType': 'booked',
            'isDeleted': false,
          },
          serverTimestamps: const ['createdAt', 'updatedAt'],
        ),
      ]),
      403,
    );
    expect(
      await client.commit(owner.idToken, [
        _Write.create(
          '$libraryPath/students/bad-code',
          {
            'id': 'bad-code',
            'ownerUid': owner.uid,
            'libraryId': 'default_library',
            'studentName': 'Bad Code',
            'studentCode': 'STD-2',
            'studentCodeLower': 'std-2',
            'studentCodeNumber': 2,
            'studentType': 'booked',
            'isDeleted': false,
          },
          serverTimestamps: const ['createdAt', 'updatedAt'],
        ),
        _Write.update(
          '$libraryPath/counters/student_code',
          {'lastNumber': 2, 'lastStudentId': 'bad-code'},
          serverTimestamps: const ['updatedAt'],
        ),
      ]),
      403,
    );
  });

  test('owner cannot edit Student Code after creation', () async {
    expect(
      await client.commit(owner.idToken, [
        _Write.update(
          '$libraryPath/students/student-1',
          {
            'studentCode': 'STD-0099',
            'studentCodeLower': 'std-0099',
            'studentCodeNumber': 99,
          },
          serverTimestamps: const ['updatedAt'],
        ),
      ]),
      403,
    );
  });

  test('canonical assignment and matching schedule are allowed atomically',
      () async {
    const assignmentId = 'morning__seat-1';
    expect(
      await client.commit(owner.idToken, [
        _Write.update(
          '$libraryPath/students/student-1',
          {
            'assignmentId': assignmentId,
            'isSeatAssigned': true,
            'seatDocId': 'seat-1',
            'shiftId': 'morning',
          },
          serverTimestamps: const ['updatedAt'],
        ),
        _Write.create(
          '$libraryPath/seat_assignments/$assignmentId',
          {
            'assignmentId': assignmentId,
            'ownerUid': owner.uid,
            'libraryId': 'default_library',
            'studentId': 'student-1',
            'studentCode': 'STD-0001',
            'studentName': 'Rahul',
            'seatId': 'seat-1',
            'seatNumber': 'S-01',
            'roomId': 'room-1',
            'roomName': 'Hall',
            'shiftId': 'morning',
            'shiftName': 'Morning',
            'shiftStartTime': '8:00 AM',
            'shiftEndTime': '12:00 PM',
            'startMinutes': 480,
            'endMinutes': 720,
            'crossesMidnight': false,
            'isActive': true,
            'releasedAt': null,
            'releaseReason': '',
          },
          serverTimestamps: const ['createdAt', 'updatedAt'],
        ),
        _Write.create(
          '$libraryPath/seat_schedules/seat-1',
          {
            'ownerUid': owner.uid,
            'libraryId': 'default_library',
            'seatId': 'seat-1',
            'activeAssignments': {
              assignmentId: {
                'studentId': 'student-1',
                'shiftId': 'morning',
                'startMinutes': 480,
                'endMinutes': 720,
                'crossesMidnight': false,
              },
            },
          },
          serverTimestamps: const ['updatedAt'],
        ),
      ]),
      200,
    );
  });

  test('Shift schedule operation may update all active timing snapshots',
      () async {
    const assignmentId = 'morning__seat-1';
    const operationId = 'schedule-operation-123456';
    expect(
      await client.commit(owner.idToken, [
        _Write.create(
          '$libraryPath/shift_schedule_operations/morning',
          {
            'operationId': operationId,
            'ownerUid': owner.uid,
            'libraryId': 'default_library',
            'shiftId': 'morning',
            'shiftName': 'Late Morning',
            'startTime': '9:00 AM',
            'endTime': '1:00 PM',
            'startMinutes': 540,
            'endMinutes': 780,
            'crossesMidnight': false,
            'status': 'processing',
          },
          serverTimestamps: const ['createdAt', 'updatedAt'],
        ),
        _Write.update(
          '$libraryPath/students/student-1',
          {
            'shiftName': 'Late Morning',
            'shiftStartTime': '9:00 AM',
            'shiftEndTime': '1:00 PM',
          },
          serverTimestamps: const ['updatedAt'],
        ),
        _Write.update(
          '$libraryPath/seat_assignments/$assignmentId',
          {
            'shiftName': 'Late Morning',
            'shiftStartTime': '9:00 AM',
            'shiftEndTime': '1:00 PM',
            'startMinutes': 540,
            'endMinutes': 780,
            'crossesMidnight': false,
          },
          serverTimestamps: const ['updatedAt'],
        ),
        _Write.update(
          '$libraryPath/seat_schedules/seat-1',
          {
            'activeAssignments': {
              assignmentId: {
                'studentId': 'student-1',
                'shiftId': 'morning',
                'startMinutes': 540,
                'endMinutes': 780,
                'crossesMidnight': false,
                'pendingStartMinutes': 540,
                'pendingEndMinutes': 780,
                'pendingCrossesMidnight': false,
                'pendingOperationId': operationId,
              },
            },
          },
          serverTimestamps: const ['updatedAt'],
        ),
      ]),
      200,
    );
  });

  test('assignment timing snapshot cannot change without operation proof',
      () async {
    expect(
      await client.commit(owner.idToken, [
        _Write.update(
          '$libraryPath/seat_assignments/morning__seat-1',
          {
            'shiftStartTime': '10:00 AM',
            'startMinutes': 600,
          },
          serverTimestamps: const ['updatedAt'],
        ),
      ]),
      403,
    );
  });

  test(
      'deleted Student restores when Seat isActive true and optional finance mirrors are absent',
      () async {
    final createdAt = DateTime.utc(2026, 1, 1);
    await client.seed('$libraryPath/shifts/evening', {
      'ownerUid': owner.uid,
      'libraryId': 'default_library',
      'shiftName': 'Evening',
      'startTime': '2:00 PM',
      'endTime': '6:00 PM',
      'isActive': true,
    });
    await client.seed('$libraryPath/seats/seat-2', {
      'ownerUid': owner.uid,
      'libraryId': 'default_library',
      'roomId': 'room-1',
      'isActive': true,
      'status': 'empty',
    });
    await client.seed('$libraryPath/deleted_records/restore-1', {
      'id': 'restore-1',
      'originalId': 'restore-1',
      'module': 'students',
      'ownerUid': owner.uid,
      'libraryId': 'default_library',
      'studentName': 'Restored Student',
      'studentCode': 'STD-0042',
      'studentCodeLower': 'std-0042',
      'studentCodeNumber': 42,
      'studentType': 'booked',
      'isDeleted': false,
      'assignmentId': 'evening__seat-2',
      'seatDocId': 'seat-2',
      'shiftId': 'evening',
      'currentCycleFee': 700.0,
      'feeAmount': 700.0,
      'feeMode': 'default',
      'pendingFee': 200.0,
      'advanceBalance': 100.0,
      'totalPaid': 500.0,
      'createdAt': createdAt,
    });

    await _seedStudentCreationReservation(
      client: client,
      account: owner,
      studentId: 'restore-1',
    );

    expect(
      await client.commit(owner.idToken, [
        _Write.create(
          '$libraryPath/students/restore-1',
          {
            'id': 'restore-1',
            'ownerUid': owner.uid,
            'libraryId': 'default_library',
            'studentName': 'Restored Student',
            'studentCode': 'STD-0042',
            'studentCodeLower': 'std-0042',
            'studentCodeNumber': 42,
            'studentType': 'booked',
            'isDeleted': false,
            'assignmentId': 'evening__seat-2',
            'isSeatAssigned': true,
            'seatDocId': 'seat-2',
            'shiftId': 'evening',
            'currentCycleFee': 700.0,
            'feeAmount': 700.0,
            'feeMode': 'default',
            'pendingFee': 200.0,
            'advanceBalance': 100.0,
            'totalPaid': 500.0,
            'createdAt': createdAt,
          },
          serverTimestamps: const ['updatedAt'],
        ),
        _Write.create(
          '$libraryPath/seat_assignments/evening__seat-2',
          {
            'assignmentId': 'evening__seat-2',
            'ownerUid': owner.uid,
            'libraryId': 'default_library',
            'studentId': 'restore-1',
            'studentCode': 'STD-0042',
            'studentName': 'Restored Student',
            'seatId': 'seat-2',
            'seatNumber': 'S-02',
            'roomId': 'room-1',
            'roomName': 'Hall',
            'shiftId': 'evening',
            'shiftName': 'Evening',
            'shiftStartTime': '2:00 PM',
            'shiftEndTime': '6:00 PM',
            'startMinutes': 840,
            'endMinutes': 1080,
            'crossesMidnight': false,
            'isActive': true,
            'releasedAt': null,
            'releaseReason': '',
          },
          serverTimestamps: const ['createdAt', 'updatedAt'],
        ),
        _Write.create(
          '$libraryPath/seat_schedules/seat-2',
          {
            'ownerUid': owner.uid,
            'libraryId': 'default_library',
            'seatId': 'seat-2',
            'activeAssignments': {
              'evening__seat-2': {
                'studentId': 'restore-1',
                'shiftId': 'evening',
                'startMinutes': 840,
                'endMinutes': 1080,
                'crossesMidnight': false,
              },
            },
          },
          serverTimestamps: const ['updatedAt'],
        ),
        _Write.delete('$libraryPath/deleted_records/restore-1'),
      ]),
      200,
    );
  });

  test('conflicting deleted Student may restore unassigned with finance intact',
      () async {
    await client.seed('$libraryPath/deleted_records/restore-conflict', {
      'id': 'restore-conflict',
      'originalId': 'restore-conflict',
      'module': 'students',
      'ownerUid': owner.uid,
      'libraryId': 'default_library',
      'studentName': 'Conflict Student',
      'studentCode': 'STD-0043',
      'studentCodeLower': 'std-0043',
      'studentCodeNumber': 43,
      'studentType': 'booked',
      'isDeleted': false,
      'assignmentId': 'evening__seat-2',
      'seatDocId': 'seat-2',
      'shiftId': 'evening',
      'feeAmount': 700.0,
      'pendingFee': 300.0,
      'advanceBalance': 50.0,
      'totalPaid': 400.0,
    });
    await _seedStudentCreationReservation(
      client: client,
      account: owner,
      studentId: 'restore-conflict',
    );
    expect(
      await client.commit(owner.idToken, [
        _Write.create(
          '$libraryPath/students/restore-conflict',
          {
            'id': 'restore-conflict',
            'ownerUid': owner.uid,
            'libraryId': 'default_library',
            'studentName': 'Conflict Student',
            'studentCode': 'STD-0043',
            'studentCodeLower': 'std-0043',
            'studentCodeNumber': 43,
            'studentType': 'booked',
            'isDeleted': false,
            'assignmentId': '',
            'isSeatAssigned': false,
            'reassignmentRequired': true,
            'seatDocId': '',
            'shiftId': '',
            'feeAmount': 700.0,
            'pendingFee': 300.0,
            'advanceBalance': 50.0,
            'totalPaid': 400.0,
          },
          serverTimestamps: const ['updatedAt'],
        ),
        _Write.delete('$libraryPath/deleted_records/restore-conflict'),
      ]),
      200,
    );
  });

  test('legacy Seat without isActive restores every document atomically',
      () async {
    final fixture = await _seedRestoreFixture(
      client: client,
      account: owner,
      suffix: 'legacy-seat',
      codeNumber: 51,
    );

    await _seedStudentCreationReservation(
      client: client,
      account: owner,
      studentId: fixture.studentId,
    );

    expect(
      await client.commit(
        owner.idToken,
        _restoreWrites(fixture: fixture, account: owner),
      ),
      200,
    );

    final student =
        await client.getDocument(fixture.studentPath, owner.idToken);
    expect(student?['studentCode'], fixture.studentCode);
    expect(student?['pendingFee'], 200.0);
    expect(await client.get(fixture.deletedPath, owner.idToken), 404);

    final assignment =
        await client.getDocument(fixture.assignmentPath, owner.idToken);
    expect(assignment?['isActive'], isTrue);
    expect(assignment?['studentId'], fixture.studentId);

    final schedule =
        await client.getDocument(fixture.schedulePath, owner.idToken);
    expect(
      (schedule?['activeAssignments'] as Map?)?[fixture.assignmentId],
      isA<Map>(),
    );

    final seat = await client.getDocument(fixture.seatPath, owner.idToken);
    expect(seat?['status'], 'occupied');
    expect(seat?['studentId'], fixture.studentId);
    expect(seat?['activeAssignmentCount'], 1);

    final room = await client.getDocument(fixture.roomPath, owner.idToken);
    expect(room?['occupiedSeats'], 1);
    expect(room?['vacantSeats'], 0);

    final dashboard =
        await client.getDocument(fixture.dashboardPath, owner.idToken);
    expect(dashboard?['studentCount'], 1);
    expect(dashboard?['totalStudents'], 1);
    expect(dashboard?['activeStudents'], 1);
    expect(dashboard?['availableSeats'], -1);
    expect(dashboard?['pending'], 200.0);
    expect(dashboard?['totalFee'], 700.0);
  });

  test(
      'Seat with explicit isActive false denies restore without partial writes',
      () async {
    final fixture = await _seedRestoreFixture(
      client: client,
      account: owner,
      suffix: 'inactive-seat',
      codeNumber: 52,
      seatIsActive: false,
    );
    await _seedStudentCreationReservation(
      client: client,
      account: owner,
      studentId: fixture.studentId,
    );

    expect(
      await client.commit(
        owner.idToken,
        _restoreWrites(fixture: fixture, account: owner),
      ),
      403,
    );

    expect(await client.get(fixture.studentPath, owner.idToken), 404);
    expect(await client.get(fixture.deletedPath, owner.idToken), 200);
    final assignment =
        await client.getDocument(fixture.assignmentPath, owner.idToken);
    expect(assignment?['isActive'], isFalse);
    final schedule =
        await client.getDocument(fixture.schedulePath, owner.idToken);
    expect(schedule?['activeAssignments'], isEmpty);
    final seat = await client.getDocument(fixture.seatPath, owner.idToken);
    expect(seat?['status'], 'empty');
    final room = await client.getDocument(fixture.roomPath, owner.idToken);
    expect(room?['occupiedSeats'], 0);
    final dashboard =
        await client.getDocument(fixture.dashboardPath, owner.idToken);
    expect(dashboard?['studentCount'], 0);
    expect(dashboard?['pending'], 0.0);
  });

  test('cross-owner restore remains denied', () async {
    final fixture = await _seedRestoreFixture(
      client: client,
      account: owner,
      suffix: 'cross-owner',
      codeNumber: 53,
    );

    await _seedStudentCreationReservation(
      client: client,
      account: owner,
      studentId: fixture.studentId,
    );
    expect(
      await client.commit(
        outsider.idToken,
        _restoreWrites(fixture: fixture, account: owner),
      ),
      403,
    );
    expect(await client.get(fixture.studentPath, owner.idToken), 404);
    expect(await client.get(fixture.deletedPath, owner.idToken), 200);
  });

  test('inactive and expired subscriptions remain denied', () async {
    final seed = DateTime.now().microsecondsSinceEpoch;
    final inactive = await client.createAccount('restore-inactive-$seed');
    await _seedOwnerEnvelope(
      client: client,
      account: inactive,
      status: 'inactive',
      endDate: DateTime.now().toUtc().add(const Duration(days: 30)),
    );
    final inactiveFixture = await _seedRestoreFixture(
      client: client,
      account: inactive,
      suffix: 'inactive-subscription',
      codeNumber: 54,
    );
    await _seedStudentCreationReservation(
      client: client,
      account: inactive,
      studentId: inactiveFixture.studentId,
    );
    expect(
      await client.commit(
        inactive.idToken,
        _restoreWrites(fixture: inactiveFixture, account: inactive),
      ),
      403,
    );

    final expired = await client.createAccount('restore-expired-$seed');
    await _seedOwnerEnvelope(
      client: client,
      account: expired,
      status: 'active',
      endDate: DateTime.now().toUtc().subtract(const Duration(days: 1)),
    );
    final expiredFixture = await _seedRestoreFixture(
      client: client,
      account: expired,
      suffix: 'expired-subscription',
      codeNumber: 55,
    );

    await _seedStudentCreationReservation(
      client: client,
      account: expired,
      studentId: expiredFixture.studentId,
    );

    expect(
      await client.commit(
        expired.idToken,
        _restoreWrites(fixture: expiredFixture, account: expired),
      ),
      403,
    );
  });

  test('Student Code mismatch remains denied', () async {
    final fixture = await _seedRestoreFixture(
      client: client,
      account: owner,
      suffix: 'code-mismatch',
      codeNumber: 56,
    );
    await _seedStudentCreationReservation(
      client: client,
      account: owner,
      studentId: fixture.studentId,
    );

    expect(
      await client.commit(
        owner.idToken,
        _restoreWrites(
          fixture: fixture,
          account: owner,
          restoredStudentCode: 'STD-9999',
        ),
      ),
      403,
    );
    expect(await client.get(fixture.studentPath, owner.idToken), 404);
    expect(await client.get(fixture.deletedPath, owner.idToken), 200);
  });

  test('protected financial-field mismatch remains denied', () async {
    final fixture = await _seedRestoreFixture(
      client: client,
      account: owner,
      suffix: 'finance-mismatch',
      codeNumber: 57,
    );

    await _seedStudentCreationReservation(
      client: client,
      account: owner,
      studentId: fixture.studentId,
    );

    expect(
      await client.commit(
        owner.idToken,
        _restoreWrites(
          fixture: fixture,
          account: owner,
          restoredPendingFee: 199.0,
        ),
      ),
      403,
    );
    expect(await client.get(fixture.studentPath, owner.idToken), 404);
    expect(await client.get(fixture.deletedPath, owner.idToken), 200);
  });

  test('wrong assignment ID and another active Student overwrite are denied',
      () async {
    expect(
      await client.commit(owner.idToken, [
        _Write.create(
          '$libraryPath/seat_assignments/wrong-id',
          {
            'assignmentId': 'wrong-id',
            'ownerUid': owner.uid,
            'libraryId': 'default_library',
            'studentId': 'student-1',
            'studentCode': 'STD-0001',
            'seatId': 'seat-1',
            'shiftId': 'morning',
            'isActive': true,
          },
          serverTimestamps: const ['createdAt', 'updatedAt'],
        ),
      ]),
      403,
    );
    expect(
      await client.commit(owner.idToken, [
        _Write.update(
          '$libraryPath/seat_assignments/morning__seat-1',
          {'studentId': 'another-student'},
          serverTimestamps: const ['updatedAt'],
        ),
      ]),
      403,
    );
  });

  test('cross-owner reads and writes are denied', () async {
    expect(
      await client.get(
        '$libraryPath/seat_assignments/morning__seat-1',
        outsider.idToken,
      ),
      403,
    );
    expect(
      await client.commit(outsider.idToken, [
        _Write.update(
          '$libraryPath/seat_schedules/seat-1',
          {'activeAssignments': <String, dynamic>{}},
          serverTimestamps: const ['updatedAt'],
        ),
      ]),
      403,
    );
  });
}

Future<void> _seedStudentCreationReservation({
  required _RulesClient client,
  required _Account account,
  required String studentId,
}) async {
  final libraryPath = 'users/${account.uid}/libraries/default_library';

  await client.seed(
    '$libraryPath/entitlement_internal/'
    'student_creation_lock/reservations/$studentId',
    {
      'ownerUid': account.uid,
      'libraryId': 'default_library',
      'studentId': studentId,
      'token': 'rules-test-$studentId',
      'expiresAt': DateTime.now().toUtc().add(const Duration(minutes: 5)),
    },
  );
}

Future<void> _seedOwnerEnvelope({
  required _RulesClient client,
  required _Account account,
  required String status,
  required DateTime endDate,
}) async {
  final libraryPath = 'users/${account.uid}/libraries/default_library';
  await client.seed('users/${account.uid}', {
    'ownerUid': account.uid,
    'libraryId': 'default_library',
  });
  await client.seed(libraryPath, {
    'ownerUid': account.uid,
    'libraryId': 'default_library',
  });
  await client.seed('users/${account.uid}/subscription/current', {
    'status': status,
    'endDate': endDate,
  });
}

Future<_RestoreFixture> _seedRestoreFixture({
  required _RulesClient client,
  required _Account account,
  required String suffix,
  required int codeNumber,
  bool? seatIsActive,
}) async {
  final libraryPath = 'users/${account.uid}/libraries/default_library';
  final fixture = _RestoreFixture(
    libraryPath: libraryPath,
    studentId: 'restore-$suffix',
    studentCode: 'STD-${codeNumber.toString().padLeft(4, '0')}',
    seatId: 'seat-$suffix',
    shiftId: 'shift-$suffix',
    roomId: 'room-$suffix',
  );
  final createdAt = DateTime.utc(2026, 1, 1);
  final nextDueDate = DateTime.utc(2026, 12, 1);

  await client.seed(fixture.shiftPath, {
    'ownerUid': account.uid,
    'libraryId': 'default_library',
    'shiftName': 'Restore Shift',
    'startTime': '8:00 AM',
    'endTime': '12:00 PM',
    'isActive': true,
  });
  await client.seed(fixture.seatPath, {
    'ownerUid': account.uid,
    'libraryId': 'default_library',
    'roomId': fixture.roomId,
    'roomName': 'Restore Room',
    'seatNo': 1,
    'status': 'empty',
    'studentId': '',
    'studentName': '',
    'activeAssignmentCount': 0,
    if (seatIsActive != null) 'isActive': seatIsActive,
  });
  await client.seed(fixture.assignmentPath, {
    'assignmentId': fixture.assignmentId,
    'ownerUid': account.uid,
    'libraryId': 'default_library',
    'studentId': fixture.studentId,
    'studentCode': fixture.studentCode,
    'studentName': 'Restore Student',
    'seatId': fixture.seatId,
    'seatNumber': 'S-01',
    'roomId': fixture.roomId,
    'roomName': 'Restore Room',
    'shiftId': fixture.shiftId,
    'shiftName': 'Restore Shift',
    'shiftStartTime': '8:00 AM',
    'shiftEndTime': '12:00 PM',
    'startMinutes': 480,
    'endMinutes': 720,
    'crossesMidnight': false,
    'isActive': false,
    'releasedAt': createdAt,
    'releaseReason': 'student_deleted',
    'createdAt': createdAt,
    'updatedAt': createdAt,
  });
  await client.seed(fixture.schedulePath, {
    'ownerUid': account.uid,
    'libraryId': 'default_library',
    'seatId': fixture.seatId,
    'activeAssignments': <String, dynamic>{},
    'updatedAt': createdAt,
  });
  await client.seed(fixture.roomPath, {
    'ownerUid': account.uid,
    'libraryId': 'default_library',
    'occupiedSeats': 0,
    'vacantSeats': 1,
    'pendingSeats': 0,
    'createdAt': createdAt,
    'updatedAt': createdAt,
  });
  await client.seed(fixture.dashboardPath, {
    'studentCount': 0,
    'totalStudents': 0,
    'activeStudents': 0,
    'availableSeats': 0,
    'pending': 0.0,
    'totalFee': 0.0,
    'updatedAt': createdAt,
  });
  await client.seed(fixture.deletedPath, {
    'id': fixture.studentId,
    'originalId': fixture.studentId,
    'module': 'students',
    'ownerUid': account.uid,
    'libraryId': 'default_library',
    'studentName': 'Restore Student',
    'studentCode': fixture.studentCode,
    'studentCodeLower': fixture.studentCode.toLowerCase(),
    'studentCodeNumber': codeNumber,
    'studentType': 'booked',
    'isDeleted': false,
    'assignmentId': fixture.assignmentId,
    'seatDocId': fixture.seatId,
    'roomId': fixture.roomId,
    'roomName': 'Restore Room',
    'shiftId': fixture.shiftId,
    'shiftName': 'Restore Shift',
    'currentCycleFee': 700.0,
    'feeAmount': 700.0,
    'feeMode': 'default',
    'pendingFee': 200.0,
    'totalPending': 200.0,
    'paidFee': 500.0,
    'totalPaid': 500.0,
    'nextDueDate': nextDueDate,
    'dueDate': '01/12/2026',
    'validityDays': 30,
    'createdAt': createdAt,
  });
  return fixture;
}

List<_Write> _restoreWrites({
  required _RestoreFixture fixture,
  required _Account account,
  String? restoredStudentCode,
  double restoredPendingFee = 200.0,
}) {
  final studentCode = restoredStudentCode ?? fixture.studentCode;
  final codeNumber = int.parse(studentCode.substring(4));
  final createdAt = DateTime.utc(2026, 1, 1);
  return [
    _Write.create(
      fixture.assignmentPath,
      {
        'assignmentId': fixture.assignmentId,
        'ownerUid': account.uid,
        'libraryId': 'default_library',
        'studentId': fixture.studentId,
        'studentCode': studentCode,
        'studentName': 'Restore Student',
        'seatId': fixture.seatId,
        'seatNumber': 'S-01',
        'roomId': fixture.roomId,
        'roomName': 'Restore Room',
        'shiftId': fixture.shiftId,
        'shiftName': 'Restore Shift',
        'shiftStartTime': '8:00 AM',
        'shiftEndTime': '12:00 PM',
        'startMinutes': 480,
        'endMinutes': 720,
        'crossesMidnight': false,
        'isActive': true,
        'releasedAt': null,
        'releaseReason': '',
      },
      serverTimestamps: const ['createdAt', 'updatedAt'],
    ),
    _Write.update(
      fixture.schedulePath,
      {
        'activeAssignments': {
          fixture.assignmentId: {
            'studentId': fixture.studentId,
            'shiftId': fixture.shiftId,
            'startMinutes': 480,
            'endMinutes': 720,
            'crossesMidnight': false,
          },
        },
      },
      serverTimestamps: const ['updatedAt'],
    ),
    _Write.update(
      fixture.seatPath,
      {
        'activeAssignmentCount': 1,
        'status': 'occupied',
        'studentId': fixture.studentId,
        'studentName': '',
      },
      serverTimestamps: const ['updatedAt'],
    ),
    _Write.update(
      fixture.roomPath,
      {
        'occupiedSeats': 1,
        'vacantSeats': 0,
        'pendingSeats': 0,
      },
      serverTimestamps: const ['updatedAt'],
    ),
    _Write.update(
      fixture.dashboardPath,
      {
        'studentCount': 1,
        'totalStudents': 1,
        'activeStudents': 1,
        'availableSeats': -1,
        'pending': 200.0,
        'totalFee': 700.0,
      },
      serverTimestamps: const ['updatedAt'],
    ),
    _Write.create(
      fixture.studentPath,
      {
        'id': fixture.studentId,
        'ownerUid': account.uid,
        'libraryId': 'default_library',
        'studentName': 'Restore Student',
        'studentCode': studentCode,
        'studentCodeLower': studentCode.toLowerCase(),
        'studentCodeNumber': codeNumber,
        'studentType': 'booked',
        'isDeleted': false,
        'assignmentId': fixture.assignmentId,
        'isSeatAssigned': true,
        'reassignmentRequired': false,
        'seatDocId': fixture.seatId,
        'roomId': fixture.roomId,
        'roomName': 'Restore Room',
        'shiftId': fixture.shiftId,
        'shiftName': 'Restore Shift',
        'shiftStartTime': '8:00 AM',
        'shiftEndTime': '12:00 PM',
        'currentCycleFee': 700.0,
        'feeAmount': 700.0,
        'feeMode': 'default',
        'pendingFee': restoredPendingFee,
        'totalPending': 200.0,
        'paidFee': 500.0,
        'totalPaid': 500.0,
        'nextDueDate': DateTime.utc(2026, 12, 1),
        'dueDate': '01/12/2026',
        'validityDays': 30,
        'createdAt': createdAt,
      },
      serverTimestamps: const ['updatedAt'],
    ),
    _Write.delete(fixture.deletedPath),
  ];
}

class _RestoreFixture {
  const _RestoreFixture({
    required this.libraryPath,
    required this.studentId,
    required this.studentCode,
    required this.seatId,
    required this.shiftId,
    required this.roomId,
  });

  final String libraryPath;
  final String studentId;
  final String studentCode;
  final String seatId;
  final String shiftId;
  final String roomId;

  String get assignmentId => '${shiftId}__$seatId';
  String get studentPath => '$libraryPath/students/$studentId';
  String get deletedPath => '$libraryPath/deleted_records/$studentId';
  String get seatPath => '$libraryPath/seats/$seatId';
  String get shiftPath => '$libraryPath/shifts/$shiftId';
  String get assignmentPath => '$libraryPath/seat_assignments/$assignmentId';
  String get schedulePath => '$libraryPath/seat_schedules/$seatId';
  String get roomPath => '$libraryPath/rooms/$roomId';
  String get dashboardPath => '$libraryPath/dashboard_stats/current';
}

class _RulesClient {
  const _RulesClient({required this.projectId});

  final String projectId;
  static const host = '127.0.0.1';

  Future<_Account> createAccount(String prefix) async {
    final request = await HttpClient().postUrl(Uri.parse(
      'http://$host:9099/identitytoolkit.googleapis.com/v1/accounts:signUp?key=fake',
    ));
    request.headers.contentType = ContentType.json;
    request.write(jsonEncode({
      'email': '$prefix@example.test',
      'password': 'Rules-Test-$prefix-Aa1!',
      'returnSecureToken': true,
    }));
    final response = await request.close();
    final body = await utf8.decoder.bind(response).join();
    if (response.statusCode != 200) throw StateError(body);
    final data = jsonDecode(body) as Map<String, dynamic>;
    return _Account(data['localId'] as String, data['idToken'] as String);
  }

  Future<void> seed(String path, Map<String, Object?> data) async {
    final status = await commit('owner', [_Write.create(path, data)]);
    if (status != 200) throw StateError('Seed failed: HTTP $status');
  }

  Future<int> get(String path, String token) async {
    final request = await HttpClient().getUrl(Uri.parse(
      'http://$host:8080/v1/projects/$projectId/databases/(default)/documents/$path',
    ));
    request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
    final response = await request.close();
    await response.drain<void>();
    return response.statusCode;
  }

  Future<Map<String, dynamic>?> getDocument(
    String path,
    String token,
  ) async {
    final request = await HttpClient().getUrl(Uri.parse(
      'http://$host:8080/v1/projects/$projectId/databases/(default)/documents/$path',
    ));
    request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
    final response = await request.close();
    final body = await utf8.decoder.bind(response).join();
    if (response.statusCode == 404) return null;
    if (response.statusCode != 200) {
      throw StateError('Read failed: HTTP ${response.statusCode}: $body');
    }
    final json = jsonDecode(body) as Map<String, dynamic>;
    final fields = Map<String, dynamic>.from(json['fields'] as Map);
    return {
      for (final entry in fields.entries)
        entry.key: _decodeValue(Map<String, dynamic>.from(entry.value as Map)),
    };
  }

  Future<int> commit(String token, List<_Write> writes) async {
    final request = await HttpClient().postUrl(Uri.parse(
      'http://$host:8080/v1/projects/$projectId/databases/(default)/documents:commit',
    ));
    request.headers.contentType = ContentType.json;
    request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
    request.write(
        jsonEncode({'writes': writes.map((write) => write.json).toList()}));
    final response = await request.close();
    await response.drain<void>();
    return response.statusCode;
  }
}

class _Write {
  const _Write(this.json);

  final Map<String, Object?> json;

  factory _Write.create(
    String path,
    Map<String, Object?> data, {
    List<String> serverTimestamps = const [],
  }) =>
      _Write(_json(path, data, serverTimestamps: serverTimestamps));

  factory _Write.update(
    String path,
    Map<String, Object?> data, {
    List<String> serverTimestamps = const [],
  }) =>
      _Write(_json(
        path,
        data,
        serverTimestamps: serverTimestamps,
        updateMask: data.keys.toList(growable: false),
      ));

  factory _Write.delete(String path) => _Write({
        'delete': 'projects/my123-99994/databases/(default)/documents/$path',
      });

  static Map<String, Object?> _json(
    String path,
    Map<String, Object?> data, {
    required List<String> serverTimestamps,
    List<String>? updateMask,
  }) {
    return {
      'update': {
        'name': 'projects/my123-99994/databases/(default)/documents/$path',
        'fields': {
          for (final entry in data.entries) entry.key: _value(entry.value)
        },
      },
      if (updateMask != null) 'updateMask': {'fieldPaths': updateMask},
      if (serverTimestamps.isNotEmpty)
        'updateTransforms': [
          for (final field in serverTimestamps)
            {'fieldPath': field, 'setToServerValue': 'REQUEST_TIME'},
        ],
    };
  }
}

Map<String, Object?> _value(Object? value) {
  if (value == null) return {'nullValue': null};
  if (value is String) return {'stringValue': value};
  if (value is bool) return {'booleanValue': value};
  if (value is int) return {'integerValue': '$value'};
  if (value is double) return {'doubleValue': value};
  if (value is DateTime) return {'timestampValue': value.toIso8601String()};
  if (value is Map) {
    return {
      'mapValue': {
        'fields': {
          for (final entry in value.entries)
            entry.key.toString(): _value(entry.value),
        },
      },
    };
  }
  throw ArgumentError('Unsupported Rules test value: $value');
}

Object? _decodeValue(Map<String, dynamic> value) {
  if (value.containsKey('nullValue')) return null;
  if (value.containsKey('stringValue')) return value['stringValue'];
  if (value.containsKey('booleanValue')) return value['booleanValue'];
  if (value.containsKey('integerValue')) {
    return int.parse(value['integerValue'] as String);
  }
  if (value.containsKey('doubleValue')) return value['doubleValue'];
  if (value.containsKey('timestampValue')) return value['timestampValue'];
  if (value.containsKey('mapValue')) {
    final mapValue = Map<String, dynamic>.from(value['mapValue'] as Map);
    final fields = Map<String, dynamic>.from(
      (mapValue['fields'] as Map?) ?? const <String, dynamic>{},
    );
    return {
      for (final entry in fields.entries)
        entry.key: _decodeValue(Map<String, dynamic>.from(entry.value as Map)),
    };
  }
  throw ArgumentError('Unsupported decoded Rules value: $value');
}

class _Account {
  const _Account(this.uid, this.idToken);
  final String uid;
  final String idToken;
}
