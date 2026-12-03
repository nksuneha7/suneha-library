import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

int _shiftFeeStudentCodeNumber = 0;

void main() {
  const projectId = 'my123-99994';
  const host = '127.0.0.1';
  late _RestAccount owner;
  late _RestAccount outsider;
  late _FirestoreRest ownerClient;
  late _FirestoreRest outsiderClient;
  late String libraryPath;

  setUpAll(() async {
    final seed = DateTime.now().microsecondsSinceEpoch;
    owner = await _createAccount(
      host: host,
      email: 'shift-fee-$seed@example.test',
      password: 'Shift-Fee-$seed-Aa1!',
    );
    outsider = await _createAccount(
      host: host,
      email: 'shift-outsider-$seed@example.test',
      password: 'Shift-Outsider-$seed-Aa1!',
    );
    await _bootstrapActiveSubscription(host, owner.uid, owner.email);
    ownerClient = _FirestoreRest(
      projectId: projectId,
      host: host,
      idToken: owner.idToken,
    );
    outsiderClient = _FirestoreRest(
      projectId: projectId,
      host: host,
      idToken: outsider.idToken,
    );
    libraryPath = 'users/${owner.uid}/libraries/default_library';

    final studentFixtures = <String, Map<String, dynamic>>{
      'default-student': _student(
        ownerUid: owner.uid,
        name: 'Amit',
        fee: 600,
        feeMode: '',
        pending: 200,
        validityDays: 45,
      ),
      'custom-student': _student(
        ownerUid: owner.uid,
        name: 'Rahul',
        fee: 500,
        feeMode: 'custom',
        pending: 300,
        validityDays: 60,
      ),
      'unchanged-student': _student(
        ownerUid: owner.uid,
        name: 'Sunil',
        fee: 450,
        feeMode: 'custom',
        pending: 125,
        validityDays: 30,
      ),
      'deleted-student': _student(
        ownerUid: owner.uid,
        name: 'Deleted',
        fee: 600,
        feeMode: '',
        pending: 400,
        validityDays: 30,
        isDeleted: true,
      ),
    };

    expect(
      await ownerClient.commit([
        ownerClient.create(libraryPath, {
          'ownerUid': owner.uid,
          'libraryId': 'default_library',
        }, serverTimestamps: const [
          'createdAt',
          'updatedAt'
        ]),
        ownerClient.create('$libraryPath/shifts/morning', {
          'id': 'morning',
          'ownerUid': owner.uid,
          'libraryId': 'default_library',
          'shiftName': 'Morning',
          'shiftNameLower': 'morning',
          'startTime': '7:00 AM',
          'endTime': '1:00 PM',
          'defaultMonthlyFee': 600.0,
          'defaultBillingCycleDays': 30,
          'isActive': true,
        }, serverTimestamps: const [
          'createdAt',
          'updatedAt'
        ]),
        ownerClient.create('$libraryPath/seats/seat-a', {
          'ownerUid': owner.uid,
          'libraryId': 'default_library',
          'studentId': 'default-student',
          'pendingFee': 200.0,
          'totalPending': 200.0,
          'status': 'pending',
          'feeStatus': 'Pending',
        }, serverTimestamps: const [
          'createdAt',
          'updatedAt'
        ]),
        ownerClient.create('$libraryPath/dashboard_stats/current', {
          'ownerUid': owner.uid,
          'libraryId': 'default_library',
          'pending': 1025.0,
          'revenue': 1000.0,
          'earning': 1000.0,
        }, serverTimestamps: const [
          'createdAt',
          'updatedAt'
        ]),
      ]),
      200,
    );
    _shiftFeeStudentCodeNumber = 0;
    for (final entry in studentFixtures.entries) {
      _shiftFeeStudentCodeNumber += 1;
      expect(
        await _createCodedStudent(
          client: ownerClient,
          libraryPath: libraryPath,
          ownerUid: owner.uid,
          studentId: entry.key,
          studentData: entry.value,
          codeNumber: _shiftFeeStudentCodeNumber,
        ),
        200,
      );
    }
  });

  test('exact eligible Student query succeeds and excludes deleted documents',
      () async {
    final response = await ownerClient.queryShiftStudents(
      libraryPath: libraryPath,
      shiftId: 'morning',
    );

    expect(response.statusCode, 200, reason: response.body);
    final rows = jsonDecode(response.body) as List<dynamic>;
    final names = rows
        .whereType<Map>()
        .map((row) => row['document'])
        .whereType<Map>()
        .map((document) => document['fields'])
        .whereType<Map>()
        .map((fields) => (fields['studentName'] as Map)['stringValue'])
        .toList();
    expect(names, ['Amit', 'Rahul', 'Sunil']);
    expect(names, isNot(contains('Deleted')));
  });

  test('propagation update preserves all current-cycle and mirror state',
      () async {
    final studentPath = '$libraryPath/students/default-student';
    final studentBefore = await ownerClient.getDocument(studentPath);
    final seatBefore =
        await ownerClient.getDocument('$libraryPath/seats/seat-a');
    final dashboardBefore =
        await ownerClient.getDocument('$libraryPath/dashboard_stats/current');
    expect(studentBefore.statusCode, 200);

    expect(
      await ownerClient.commit([
        ownerClient.update(
          studentPath,
          {
            'feeAmount': 700.0,
            'feeMode': 'shiftDefault',
          },
          serverTimestamps: const ['updatedAt'],
        ),
      ]),
      200,
    );

    final studentAfter = await ownerClient.getDocument(studentPath);
    final beforeFields =
        Map<String, dynamic>.from(jsonDecode(studentBefore.body)['fields']);
    final afterFields =
        Map<String, dynamic>.from(jsonDecode(studentAfter.body)['fields']);
    final changedFields = <String>{
      ...beforeFields.keys,
      ...afterFields.keys,
    }.where((field) {
      return jsonEncode(beforeFields[field]) != jsonEncode(afterFields[field]);
    }).toSet();
    expect(changedFields, {'feeAmount', 'feeMode', 'updatedAt'});
    expect((afterFields['feeAmount'] as Map)['doubleValue'], 700);
    expect(
      (afterFields['feeMode'] as Map)['stringValue'],
      'shiftDefault',
    );
    for (final field in const [
      'currentCycleFee',
      'pendingFee',
      'pendingAmount',
      'totalPending',
      'nextDueDate',
      'dueDate',
      'dueDateKey',
      'validityDays',
      'totalPaid',
      'paidFee',
      'initialPaid',
      'advanceBalance',
      'walletBalance',
      'lastBillingCycleKey',
      'lastCycleFeeAdded',
      'lastWalletAdjusted',
    ]) {
      expect(afterFields[field], beforeFields[field], reason: field);
    }
    expect(
      (await ownerClient.getDocument('$libraryPath/seats/seat-a')).body,
      seatBefore.body,
    );
    expect(
      (await ownerClient.getDocument('$libraryPath/dashboard_stats/current'))
          .body,
      dashboardBefore.body,
    );
  });

  test('reusing an operation preserves protected fields and allows audit paths',
      () async {
    final operationPath = '$libraryPath/shift_fee_operations/reusable-shift';
    final activityPath = '$libraryPath/activity_logs/new-operation-123456';
    final chunkPath =
        '$libraryPath/shift_fee_operation_chunks/new-operation-123456-000000';

    expect(
      await ownerClient.commit([
        ownerClient.create(operationPath, {
          'operationId': 'old-operation-123456',
          'ownerUid': owner.uid,
          'libraryId': 'default_library',
          'shiftId': 'reusable-shift',
          'status': 'completed',
          'newDefaultFee': 600.0,
        }, serverTimestamps: const [
          'createdAt',
          'updatedAt'
        ]),
      ]),
      200,
    );
    final before = await ownerClient.getDocument(operationPath);
    final beforeFields =
        Map<String, dynamic>.from(jsonDecode(before.body)['fields']);

    final protectedTimestampRewrite = await ownerClient.commit([
      ownerClient.create(operationPath, {
        'operationId': 'new-operation-123456',
        'ownerUid': owner.uid,
        'libraryId': 'default_library',
        'shiftId': 'reusable-shift',
        'status': 'preparing',
        'newDefaultFee': 700.0,
      }, serverTimestamps: const [
        'createdAt',
        'updatedAt'
      ]),
    ]);
    expect(protectedTimestampRewrite, 403);

    expect(
      await ownerClient.commit([
        ownerClient.update(
          operationPath,
          {
            'operationId': 'new-operation-123456',
            'shiftId': 'reusable-shift',
            'status': 'preparing',
            'newDefaultFee': 700.0,
            'processedChunks': 0,
            'processedStudents': 0,
          },
          serverTimestamps: const ['updatedAt'],
        ),
        ownerClient.create(activityPath, {
          'id': 'new-operation-123456',
          'action': 'update_default_fee',
          'module': 'shifts',
          'recordId': 'reusable-shift',
          'ownerUid': owner.uid,
          'libraryId': 'default_library',
          'status': 'preparing',
        }, serverTimestamps: const [
          'createdAt',
          'updatedAt'
        ]),
        ownerClient.create(chunkPath, {
          'operationId': 'new-operation-123456',
          'ownerUid': owner.uid,
          'libraryId': 'default_library',
          'shiftId': 'reusable-shift',
          'chunkIndex': 0,
          'status': 'pending',
        }, serverTimestamps: const [
          'createdAt',
          'updatedAt'
        ]),
      ]),
      200,
    );

    final after = await ownerClient.getDocument(operationPath);
    final afterFields =
        Map<String, dynamic>.from(jsonDecode(after.body)['fields']);
    expect(afterFields['createdAt'], beforeFields['createdAt']);
    expect((afterFields['ownerUid'] as Map)['stringValue'], owner.uid);
    expect(
      (afterFields['libraryId'] as Map)['stringValue'],
      'default_library',
    );
    expect(
      (afterFields['operationId'] as Map)['stringValue'],
      'new-operation-123456',
    );

    expect(
      await outsiderClient.commit([
        outsiderClient.update(
          operationPath,
          {'status': 'completed'},
          serverTimestamps: const ['updatedAt'],
        ),
      ]),
      403,
    );
    expect(
      await outsiderClient.commit([
        outsiderClient.create(
          '$libraryPath/activity_logs/outsider-operation',
          {
            'ownerUid': outsider.uid,
            'libraryId': 'default_library',
            'status': 'completed',
          },
          serverTimestamps: const ['createdAt', 'updatedAt'],
        ),
      ]),
      403,
    );
  });

  test('future recurring fee leaves current pending until due processing',
      () async {
    final dueStudentPath = '$libraryPath/students/due-cycle-student';
    expect(
      await _createCodedStudent(
        client: ownerClient,
        libraryPath: libraryPath,
        ownerUid: owner.uid,
        studentId: 'due-cycle-student',
        studentData: _student(
          ownerUid: owner.uid,
          name: 'Due Cycle',
          fee: 600,
          feeMode: 'shiftDefault',
          pending: 200,
          validityDays: 45,
          shiftId: 'due-cycle-shift',
          nextDueDate: DateTime.now().toUtc().subtract(
                const Duration(days: 1),
              ),
        ),
        codeNumber: ++_shiftFeeStudentCodeNumber,
      ),
      200,
    );
    final before = await ownerClient.getDocument(dueStudentPath);
    final beforeFields =
        Map<String, dynamic>.from(jsonDecode(before.body)['fields']);

    expect(
      await ownerClient.commit([
        ownerClient.update(
          dueStudentPath,
          {
            'feeAmount': 700.0,
            'feeMode': 'shiftDefault',
          },
          serverTimestamps: const ['updatedAt'],
        ),
      ]),
      200,
    );
    final afterPropagation = await ownerClient.getDocument(dueStudentPath);
    final propagationFields = Map<String, dynamic>.from(
      jsonDecode(afterPropagation.body)['fields'],
    );
    expect((propagationFields['feeAmount'] as Map)['doubleValue'], 700);
    expect((propagationFields['currentCycleFee'] as Map)['doubleValue'], 600);
    expect((propagationFields['pendingFee'] as Map)['doubleValue'], 200);
    expect(
      propagationFields['nextDueDate'],
      beforeFields['nextDueDate'],
    );
    expect(
      propagationFields['validityDays'],
      beforeFields['validityDays'],
    );

    final pendingResponse = await ownerClient.queryPendingStudents(
      libraryPath: libraryPath,
    );
    expect(pendingResponse.statusCode, 200, reason: pendingResponse.body);
    final pendingRows = jsonDecode(pendingResponse.body) as List<dynamic>;
    final dueStudentFields = pendingRows
        .whereType<Map>()
        .map((row) => row['document'])
        .whereType<Map>()
        .where((document) =>
            (document['name'] as String).endsWith('/due-cycle-student'))
        .map((document) => document['fields'])
        .whereType<Map>()
        .single;
    expect((dueStudentFields['pendingFee'] as Map)['doubleValue'], 200);

    expect(
      await ownerClient.commit([
        ownerClient.update(
          dueStudentPath,
          {
            'pendingFee': 900.0,
            'pendingAmount': 900.0,
            'totalPending': 900.0,
            'currentCycleFee': 700.0,
            'lastBillingCycleKey': 'due-cycle-key',
            'lastCycleFeeAdded': 700.0,
            'lastWalletAdjusted': 0.0,
          },
          serverTimestamps: const [
            'lastBillingProcessedAt',
            'updatedAt',
          ],
        ),
      ]),
      200,
    );
    final afterDue = await ownerClient.getDocument(dueStudentPath);
    final afterDueFields =
        Map<String, dynamic>.from(jsonDecode(afterDue.body)['fields']);
    expect((afterDueFields['pendingFee'] as Map)['doubleValue'], 900);
    expect((afterDueFields['currentCycleFee'] as Map)['doubleValue'], 700);
    expect((afterDueFields['lastCycleFeeAdded'] as Map)['doubleValue'], 700);
  });

  test('other owner and owner without active subscription are denied',
      () async {
    final privateRead = await outsiderClient
        .getDocument('$libraryPath/students/default-student');
    expect(privateRead.statusCode, 403);

    final ownOperationPath =
        'users/${outsider.uid}/libraries/default_library/shift_fee_operations/test';
    final inactiveWrite = await outsiderClient.commit([
      outsiderClient.create(ownOperationPath, {
        'ownerUid': outsider.uid,
        'libraryId': 'default_library',
        'operationId': 'inactive-operation',
        'status': 'preparing',
      }, serverTimestamps: const [
        'createdAt',
        'updatedAt'
      ]),
    ]);
    expect(inactiveWrite, 403);
    final inactiveActivity = await outsiderClient.commit([
      outsiderClient.create(
        'users/${outsider.uid}/libraries/default_library/'
        'activity_logs/inactive-operation',
        {
          'ownerUid': outsider.uid,
          'libraryId': 'default_library',
          'status': 'preparing',
        },
        serverTimestamps: const ['createdAt', 'updatedAt'],
      ),
    ]);
    expect(inactiveActivity, 403);
  });
}

Map<String, dynamic> _student({
  required String ownerUid,
  required String name,
  required double fee,
  required String feeMode,
  required double pending,
  required int validityDays,
  String shiftId = 'morning',
  DateTime? nextDueDate,
  bool isDeleted = false,
}) {
  return {
    'ownerUid': ownerUid,
    'libraryId': 'default_library',
    'studentName': name,
    'studentNameLower': name.toLowerCase(),
    'studentType': 'booked',
    'shiftId': shiftId,
    'feeAmount': fee,
    'currentCycleFee': fee,
    if (feeMode.isNotEmpty) 'feeMode': feeMode,
    'validityDays': validityDays,
    'pendingFee': pending,
    'pendingAmount': pending,
    'totalPending': pending,
    'nextDueDate':
        nextDueDate ?? DateTime.now().toUtc().add(const Duration(days: 10)),
    'dueDate': '09/08/2026',
    'dueDateKey': '20260809',
    'isPending': true,
    'feeStatus': 'pending',
    'totalPaid': 100.0,
    'paidFee': 100.0,
    'initialPaid': 100.0,
    'advanceBalance': 50.0,
    'walletBalance': 50.0,
    'lastBillingCycleKey': '20260710',
    'lastCycleFeeAdded': fee,
    'lastWalletAdjusted': 0.0,
    'isDeleted': isDeleted,
  };
}

class _FirestoreRest {
  const _FirestoreRest({
    required this.projectId,
    required this.host,
    required this.idToken,
  });

  final String projectId;
  final String host;
  final String idToken;

  String _name(String path) =>
      'projects/$projectId/databases/(default)/documents/$path';

  Map<String, dynamic> create(
    String path,
    Map<String, dynamic> data, {
    List<String> serverTimestamps = const [],
  }) {
    return {
      'update': {'name': _name(path), 'fields': _fields(data)},
      if (serverTimestamps.isNotEmpty)
        'updateTransforms': [
          for (final field in serverTimestamps)
            {'fieldPath': field, 'setToServerValue': 'REQUEST_TIME'},
        ],
    };
  }

  Map<String, dynamic> update(
    String path,
    Map<String, dynamic> data, {
    List<String> serverTimestamps = const [],
  }) {
    return {
      'update': {'name': _name(path), 'fields': _fields(data)},
      'updateMask': {
        'fieldPaths': [...data.keys, ...serverTimestamps],
      },
      if (serverTimestamps.isNotEmpty)
        'updateTransforms': [
          for (final field in serverTimestamps)
            {'fieldPath': field, 'setToServerValue': 'REQUEST_TIME'},
        ],
    };
  }

  Future<int> commit(List<Map<String, dynamic>> writes) async {
    final response = await _request(
      method: 'POST',
      uri: Uri.parse(
        'http://$host:8080/v1/projects/$projectId/'
        'databases/(default)/documents:commit',
      ),
      body: {'writes': writes},
    );
    return response.statusCode;
  }

  Future<_Response> getDocument(String path) {
    return _request(
      method: 'GET',
      uri: Uri.parse(
        'http://$host:8080/v1/projects/$projectId/'
        'databases/(default)/documents/$path',
      ),
    );
  }

  Future<_Response> queryShiftStudents({
    required String libraryPath,
    required String shiftId,
  }) {
    return _request(
      method: 'POST',
      uri: Uri.parse(
        'http://$host:8080/v1/projects/$projectId/databases/(default)/'
        'documents/$libraryPath:runQuery',
      ),
      body: {
        'structuredQuery': {
          'from': [
            {'collectionId': 'students'},
          ],
          'where': {
            'compositeFilter': {
              'op': 'AND',
              'filters': [
                {
                  'fieldFilter': {
                    'field': {'fieldPath': 'shiftId'},
                    'op': 'EQUAL',
                    'value': {'stringValue': shiftId},
                  },
                },
                {
                  'fieldFilter': {
                    'field': {'fieldPath': 'isDeleted'},
                    'op': 'EQUAL',
                    'value': {'booleanValue': false},
                  },
                },
              ],
            },
          },
          'orderBy': [
            {
              'field': {'fieldPath': 'studentNameLower'},
              'direction': 'ASCENDING',
            },
          ],
        },
      },
    );
  }

  Future<_Response> queryPendingStudents({
    required String libraryPath,
  }) {
    return _request(
      method: 'POST',
      uri: Uri.parse(
        'http://$host:8080/v1/projects/$projectId/databases/(default)/'
        'documents/$libraryPath:runQuery',
      ),
      body: {
        'structuredQuery': {
          'from': [
            {'collectionId': 'students'},
          ],
          'where': {
            'compositeFilter': {
              'op': 'AND',
              'filters': [
                {
                  'fieldFilter': {
                    'field': {'fieldPath': 'isDeleted'},
                    'op': 'EQUAL',
                    'value': {'booleanValue': false},
                  },
                },
                {
                  'fieldFilter': {
                    'field': {'fieldPath': 'pendingFee'},
                    'op': 'GREATER_THAN',
                    'value': {'doubleValue': 0.0},
                  },
                },
              ],
            },
          },
          'orderBy': [
            {
              'field': {'fieldPath': 'pendingFee'},
              'direction': 'DESCENDING',
            },
            {
              'field': {'fieldPath': 'nextDueDate'},
              'direction': 'ASCENDING',
            },
          ],
        },
      },
    );
  }

  Future<_Response> _request({
    required String method,
    required Uri uri,
    Map<String, dynamic>? body,
  }) async {
    final client = HttpClient();
    try {
      final request = method == 'GET'
          ? await client.getUrl(uri)
          : await client.postUrl(uri);
      request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $idToken');
      if (body != null) {
        request.headers.contentType = ContentType.json;
        request.write(jsonEncode(body));
      }
      final response = await request.close();
      return _Response(
        response.statusCode,
        await utf8.decoder.bind(response).join(),
      );
    } finally {
      client.close(force: true);
    }
  }
}

Future<int> _createCodedStudent({
  required _FirestoreRest client,
  required String libraryPath,
  required String ownerUid,
  required String studentId,
  required Map<String, dynamic> studentData,
  required int codeNumber,
}) {
  final code = 'STD-${codeNumber.toString().padLeft(4, '0')}';
  return client.commit([
    client.create(
      '$libraryPath/students/$studentId',
      {
        ...studentData,
        'studentCode': code,
        'studentCodeLower': code.toLowerCase(),
        'studentCodeNumber': codeNumber,
      },
      serverTimestamps: const ['createdAt', 'updatedAt'],
    ),
    if (codeNumber == 1)
      client.create(
        '$libraryPath/counters/student_code',
        {
          'ownerUid': ownerUid,
          'libraryId': 'default_library',
          'lastNumber': codeNumber,
          'lastStudentId': studentId,
        },
        serverTimestamps: const ['updatedAt'],
      )
    else
      client.update(
        '$libraryPath/counters/student_code',
        {
          'lastNumber': codeNumber,
          'lastStudentId': studentId,
        },
        serverTimestamps: const ['updatedAt'],
      ),
  ]);
}

Map<String, dynamic> _fields(Map<String, dynamic> data) => {
      for (final entry in data.entries) entry.key: _value(entry.value),
    };

Map<String, dynamic> _value(dynamic value) {
  if (value is String) return {'stringValue': value};
  if (value is bool) return {'booleanValue': value};
  if (value is int) return {'integerValue': value.toString()};
  if (value is num) return {'doubleValue': value.toDouble()};
  if (value is DateTime) {
    return {'timestampValue': value.toUtc().toIso8601String()};
  }
  throw ArgumentError('Unsupported Firestore REST value: $value');
}

Future<_RestAccount> _createAccount({
  required String host,
  required String email,
  required String password,
}) async {
  final client = HttpClient();
  try {
    final request = await client.postUrl(
      Uri.parse(
        'http://$host:9099/identitytoolkit.googleapis.com/v1/'
        'accounts:signUp?key=fake-api-key',
      ),
    );
    request.headers.contentType = ContentType.json;
    request.write(jsonEncode({
      'email': email,
      'password': password,
      'returnSecureToken': true,
    }));
    final response = await request.close();
    final body = await utf8.decoder.bind(response).join();
    if (response.statusCode != 200) {
      throw StateError('Auth emulator signup failed: $body');
    }
    final data = jsonDecode(body) as Map<String, dynamic>;
    return _RestAccount(
      uid: data['localId'] as String,
      idToken: data['idToken'] as String,
      email: email,
    );
  } finally {
    client.close(force: true);
  }
}

Future<void> _bootstrapActiveSubscription(
  String host,
  String uid,
  String email,
) async {
  final client = HttpClient();
  try {
    final request =
        await client.postUrl(Uri.parse('http://$host:9199/bootstrap'));
    request.headers.contentType = ContentType.json;
    request.write(jsonEncode({'uid': uid, 'email': email}));
    final response = await request.close();
    final body = await utf8.decoder.bind(response).join();
    if (response.statusCode != 200) {
      throw StateError('Emulator bootstrap failed: $body');
    }
  } finally {
    client.close(force: true);
  }
}

class _RestAccount {
  const _RestAccount({
    required this.uid,
    required this.idToken,
    required this.email,
  });

  final String uid;
  final String idToken;
  final String email;
}

class _Response {
  const _Response(this.statusCode, this.body);

  final int statusCode;
  final String body;
}
