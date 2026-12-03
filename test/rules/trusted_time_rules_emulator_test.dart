import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

int _trustedStudentCodeNumber = 0;

void main() {
  const projectId = 'my123-99994';
  const host = '127.0.0.1';
  late _EmulatorClient client;
  late String uid;
  late _EmulatorClient adminClient;
  late _EmulatorClient trialClient;
  late String trialUid;
  late _EmulatorClient forgedTrialClient;
  late String forgedTrialUid;
  const trialPlanId = 'trusted-time-first-free';

  setUpAll(() async {
    final seed = DateTime.now().microsecondsSinceEpoch;
    final email = 'trusted-time-$seed@example.test';
    final account = await _createAccount(
      host: host,
      email: email,
      password: 'Trusted-Time-$seed-Aa1!',
    );
    uid = account.uid;
    await _bootstrapActiveSubscription(host, uid, email);
    client = _EmulatorClient(
      projectId: projectId,
      host: host,
      idToken: account.idToken,
    );
    expect(
      await client.commit([
        client.create(
          'users/$uid/libraries/default_library',
          {
            'ownerUid': uid,
            'libraryId': 'default_library',
          },
          serverTimestamps: const ['createdAt'],
        ),
      ]),
      200,
    );

    final admin = await _createAccount(
      host: host,
      email: 'crash-admin-$seed@example.test',
      password: 'Trusted-Admin-$seed-Aa1!',
    );
    await _bootstrapSuperAdmin(host, admin.uid, admin.email);
    adminClient = _EmulatorClient(
      projectId: projectId,
      host: host,
      idToken: admin.idToken,
    );
    expect(
      await adminClient.commit([
        adminClient.create(
          'plans/$trialPlanId',
          {
            'name': 'Trusted Trial',
            'planType': 'trial',
            'isFirstFreePlan': true,
            'isActive': true,
            'trialDays': 7,
          },
        ),
      ]),
      200,
    );

    final trialAccount = await _createAccount(
      host: host,
      email: 'trial-owner-$seed@example.test',
      password: 'Trusted-Trial-$seed-Aa1!',
    );
    trialUid = trialAccount.uid;
    trialClient = _EmulatorClient(
      projectId: projectId,
      host: host,
      idToken: trialAccount.idToken,
    );
    final forgedTrialAccount = await _createAccount(
      host: host,
      email: 'forged-trial-$seed@example.test',
      password: 'Forged-Trial-$seed-Aa1!',
    );
    forgedTrialUid = forgedTrialAccount.uid;
    forgedTrialClient = _EmulatorClient(
      projectId: projectId,
      host: host,
      idToken: forgedTrialAccount.idToken,
    );
  });

  test('request.time rejects early pending conversion', () async {
    final path = _studentPath(uid, 'future-due');
    final futureDue = DateTime.now().toUtc().add(const Duration(hours: 2));
    expect(await _createStudent(client, host, path, uid, futureDue), 200);

    final status = await client.commit([
      client.update(
        path,
        {
          'isPending': true,
          'pendingFee': 500.0,
          'feeStatus': 'pending',
          'lastBillingCycleKey': 'future',
        },
        serverTimestamps: const ['lastBillingProcessedAt', 'updatedAt'],
      ),
    ]);
    expect(status, 403);
  });

  test('request.time permits valid conversion at or after due', () async {
    final path = _studentPath(uid, 'past-due');
    final pastDue = DateTime.now().toUtc().subtract(const Duration(hours: 2));
    expect(await _createStudent(client, host, path, uid, pastDue), 200);

    final status = await client.commit([
      client.update(
        path,
        {
          'isPending': true,
          'pendingFee': 500.0,
          'feeStatus': 'pending',
          'lastBillingCycleKey': 'past',
        },
        serverTimestamps: const ['lastBillingProcessedAt', 'updatedAt'],
      ),
    ]);
    expect(status, 200);
  });

  test('request.time rejects premature next-due advancement', () async {
    final path = _studentPath(uid, 'advance-early');
    final futureDue = DateTime.now().toUtc().add(const Duration(hours: 2));
    expect(await _createStudent(client, host, path, uid, futureDue), 200);

    final status = await client.commit([
      client.update(
        path,
        {
          'nextDueDate': futureDue.add(const Duration(days: 30)),
        },
        serverTimestamps: const ['updatedAt'],
      ),
    ]);
    expect(status, 403);
  });

  test('billing processing timestamp cannot be forged', () async {
    final path = _studentPath(uid, 'forged-time');
    final pastDue = DateTime.now().toUtc().subtract(const Duration(hours: 2));
    expect(await _createStudent(client, host, path, uid, pastDue), 200);

    final status = await client.commit([
      client.update(
        path,
        {
          'lastBillingCycleKey': 'forged',
          'lastBillingProcessedAt':
              DateTime.now().toUtc().subtract(const Duration(days: 1)),
        },
        serverTimestamps: const ['updatedAt'],
      ),
    ]);
    expect(status, 403);
  });

  test('overdue pending state cannot be reduced without payment proof',
      () async {
    final path = _studentPath(uid, 'reduce-without-proof');
    final pastDue = DateTime.now().toUtc().subtract(const Duration(hours: 2));
    expect(
      await _createStudent(
        client,
        host,
        path,
        uid,
        pastDue,
        isPending: true,
        pendingFee: 500,
      ),
      200,
    );

    final status = await client.commit([
      client.update(
        path,
        {
          'isPending': false,
          'pendingFee': 0.0,
          'feeStatus': 'paid',
        },
        serverTimestamps: const ['updatedAt'],
      ),
    ]);
    expect(status, 403);
  });

  test('same-request fee proof permits authoritative pending reduction',
      () async {
    final path = _studentPath(uid, 'reduce-with-proof');
    final pastDue = DateTime.now().toUtc().subtract(const Duration(hours: 2));
    expect(
      await _createStudent(
        client,
        host,
        path,
        uid,
        pastDue,
        isPending: true,
        pendingFee: 500,
      ),
      200,
    );
    const paymentId = 'rules_payment_1234567890';

    final status = await client.commit([
      client.update(
        path,
        {
          'isPending': false,
          'pendingFee': 0.0,
          'feeStatus': 'paid',
          'lastFeeTransactionId': paymentId,
        },
        serverTimestamps: const ['updatedAt'],
      ),
      client.create(
        'users/$uid/libraries/default_library/fee_transactions/$paymentId',
        {
          'ownerUid': uid,
          'libraryId': 'default_library',
          'studentId': 'reduce-with-proof',
          'remainingPending': 0.0,
        },
        serverTimestamps: const ['createdAt'],
      ),
    ]);
    expect(status, 200);
  });

  test('owners cannot directly create even a correctly dated trial', () async {
    final path = 'users/$trialUid/subscription/current';
    final endDate = DateTime.now().toUtc().add(const Duration(days: 7));
    final status = await trialClient.commit([
      trialClient.create(
        path,
        {
          'planId': trialPlanId,
          'status': 'trial',
          'planType': 'trial',
          'isFirstFreePlan': true,
          'isFreeTrial': true,
          'assignedBy': 'system',
          'endDate': endDate,
        },
        serverTimestamps: const [
          'startDate',
          'createdAt',
          'updatedAt',
        ],
      ),
    ]);
    expect(status, 403);

    final restartStatus = await trialClient.commit([
      trialClient.update(
        path,
        {'endDate': endDate.add(const Duration(days: 7))},
        serverTimestamps: const ['updatedAt'],
      ),
    ]);
    expect(restartStatus, 403);
  });

  for (final forged in <String, dynamic>{
    'limits': {
      'activeStudents': {'unlimited': true, 'value': 0}
    },
    'planVersion': 999,
    'features': {'reports': true},
  }.entries) {
    test('direct trial creation rejects forged ${forged.key}', () async {
      expect(
          await forgedTrialClient.commit([
            forgedTrialClient.create(
              'users/$forgedTrialUid/subscription/current',
              {
                'planId': trialPlanId,
                'status': 'trial',
                'planType': 'trial',
                'isFirstFreePlan': true,
                'isFreeTrial': true,
                'assignedBy': 'system',
                'endDate': DateTime.now().toUtc().add(const Duration(days: 7)),
                'entitlementSnapshot': {forged.key: forged.value},
              },
              serverTimestamps: const ['startDate', 'createdAt', 'updatedAt'],
            ),
          ]),
          403);
    });
  }

  test('redemption marker cannot be created by owner', () async {
    expect(
        await trialClient.commit([
          trialClient.create('users/$trialUid/internal/first_free_trial', {}),
        ]),
        403);
  });

  test('Super Admin paid assignment remains allowed; owner replacement denied',
      () async {
    final path = 'users/$forgedTrialUid/subscription/current';
    expect(
        await adminClient.commit([
          adminClient.create(path, {'status': 'active', 'planId': 'paid'}),
        ]),
        200);
    expect(
        await forgedTrialClient.commit([
          forgedTrialClient.update(path, {
            'entitlementSnapshot': {'planVersion': 999},
          }),
        ]),
        403);
    expect(
        await adminClient.commit([
          adminClient.update(path, {'planId': 'paid-upgrade'}),
        ]),
        200);
  });

  test('phone-shifted trial expiry beyond configured duration is rejected',
      () async {
    final status = await forgedTrialClient.commit([
      forgedTrialClient.create(
        'users/$forgedTrialUid/subscription/current',
        {
          'planId': trialPlanId,
          'status': 'trial',
          'planType': 'trial',
          'isFirstFreePlan': true,
          'isFreeTrial': true,
          'assignedBy': 'system',
          'endDate': DateTime.now().toUtc().add(const Duration(days: 31)),
        },
        serverTimestamps: const [
          'startDate',
          'createdAt',
          'updatedAt',
        ],
      ),
    ]);
    expect(status, 403);
  });
}

String _studentPath(String uid, String id) =>
    'users/$uid/libraries/default_library/students/$id';

Future<int> _createStudent(
  _EmulatorClient client,
  String host,
  String path,
  String uid,
  DateTime due, {
  bool isPending = false,
  double pendingFee = 0,
}) async {
  final number = ++_trustedStudentCodeNumber;
  final code = 'STD-${number.toString().padLeft(4, '0')}';
  final studentId = path.split('/').last;
  final libraryPath = path.substring(0, path.lastIndexOf('/students/'));

  await _bootstrapStudentReservation(
    host,
    uid,
    studentId,
  );

  return client.commit([
    client.create(
      path,
      {
        'ownerUid': uid,
        'libraryId': 'default_library',
        'studentName': 'Rules Student',
        'studentCode': code,
        'studentCodeLower': code.toLowerCase(),
        'studentCodeNumber': number,
        'studentType': 'Seat Booked',
        'isDeleted': false,
        'isPending': isPending,
        'pendingFee': pendingFee,
        'feeStatus': isPending ? 'pending' : 'paid',
        'nextDueDate': due,
      },
      serverTimestamps: const ['createdAt', 'updatedAt'],
    ),
    if (number == 1)
      client.create(
        '$libraryPath/counters/student_code',
        {
          'ownerUid': uid,
          'libraryId': 'default_library',
          'lastNumber': number,
          'lastStudentId': studentId,
        },
        serverTimestamps: const ['updatedAt'],
      )
    else
      client.update(
        '$libraryPath/counters/student_code',
        {
          'lastNumber': number,
          'lastStudentId': studentId,
        },
        serverTimestamps: const ['updatedAt'],
      ),
  ]);
}

Future<void> _bootstrapStudentReservation(
  String host,
  String uid,
  String studentId,
) async {
  final client = HttpClient();

  try {
    final request = await client.postUrl(
      Uri.parse(
        'http://$host:9199/bootstrap-student-reservation',
      ),
    );

    request.headers.contentType = ContentType.json;

    request.write(
      jsonEncode({
        'uid': uid,
        'studentId': studentId,
      }),
    );

    final response = await request.close();
    final body = await utf8.decoder.bind(response).join();

    if (response.statusCode != 200) {
      throw StateError(
        'Student reservation bootstrap failed: $body',
      );
    }
  } finally {
    client.close(force: true);
  }
}

class _EmulatorClient {
  _EmulatorClient({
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
      'update': {
        'name': _name(path),
        'fields': _fields(data),
      },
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
      'update': {
        'name': _name(path),
        'fields': _fields(data),
      },
      'updateMask': {
        'fieldPaths': data.keys.toList(growable: false),
      },
      if (serverTimestamps.isNotEmpty)
        'updateTransforms': [
          for (final field in serverTimestamps)
            {'fieldPath': field, 'setToServerValue': 'REQUEST_TIME'},
        ],
    };
  }

  Future<int> commit(List<Map<String, dynamic>> writes) async {
    final client = HttpClient();
    try {
      final request = await client.postUrl(
        Uri.parse(
          'http://$host:8080/v1/projects/$projectId/'
          'databases/(default)/documents:commit',
        ),
      );
      request.headers.contentType = ContentType.json;
      request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $idToken');
      request.write(jsonEncode({'writes': writes}));
      final response = await request.close();
      await response.drain<void>();
      return response.statusCode;
    } finally {
      client.close(force: true);
    }
  }
}

Map<String, dynamic> _fields(Map<String, dynamic> data) {
  return {
    for (final entry in data.entries) entry.key: _value(entry.value),
  };
}

Map<String, dynamic> _value(dynamic value) {
  if (value is Map<String, dynamic>) {
    return {
      'mapValue': {'fields': _fields(value)}
    };
  }
  if (value is String) return {'stringValue': value};
  if (value is bool) return {'booleanValue': value};
  if (value is int) return {'integerValue': value.toString()};
  if (value is num) return {'doubleValue': value.toDouble()};
  if (value is DateTime) {
    return {'timestampValue': value.toUtc().toIso8601String()};
  }
  throw ArgumentError('Unsupported Firestore REST value: $value');
}

Future<_Account> _createAccount({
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
    return _Account(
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

Future<void> _bootstrapSuperAdmin(
  String host,
  String uid,
  String email,
) async {
  final client = HttpClient();
  try {
    final request = await client.postUrl(
      Uri.parse('http://$host:9199/bootstrap-super-admin'),
    );
    request.headers.contentType = ContentType.json;
    request.write(jsonEncode({'uid': uid, 'email': email}));
    final response = await request.close();
    final body = await utf8.decoder.bind(response).join();
    if (response.statusCode != 200) {
      throw StateError('Super Admin bootstrap failed: $body');
    }
  } finally {
    client.close(force: true);
  }
}

class _Account {
  const _Account({
    required this.uid,
    required this.idToken,
    required this.email,
  });

  final String uid;
  final String idToken;
  final String email;
}
