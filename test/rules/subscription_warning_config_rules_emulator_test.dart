import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  const projectId = 'my123-99994';
  const host = '127.0.0.1';
  late _RulesClient client;
  late _Account admin;
  late _Account owner;
  late _Account inactiveAdmin;
  late _Account wrongRole;

  setUpAll(() async {
    client = const _RulesClient(projectId: projectId, host: host);
    final seed = DateTime.now().microsecondsSinceEpoch;
    admin = await client.createAccount('warning-admin-$seed');
    owner = await client.createAccount('warning-owner-$seed');
    inactiveAdmin = await client.createAccount('warning-inactive-$seed');
    wrongRole = await client.createAccount('warning-role-$seed');

    await client.seed('super_admins/${admin.uid}', {
      'role': 'super_admin',
      'isActive': true,
    });
    await client.seed('super_admins/${inactiveAdmin.uid}', {
      'role': 'super_admin',
      'isActive': false,
    });
    await client.seed('super_admins/${wrongRole.uid}', {
      'role': 'owner',
      'isActive': true,
    });
    await client.seed('app_config/global', {
      'subscriptionExpiryWarningDays': 3,
      'maintenanceMode': false,
    });
  });

  test('canonical active Super Admin can update the value', () async {
    expect(await client.updateField(5, admin.idToken), 200);
  });

  test('ordinary owner cannot update the value', () async {
    expect(await client.updateField(5, owner.idToken), 403);
  });

  test('unauthenticated user cannot update the value', () async {
    expect(await client.updateField(5, null), 403);
  });

  test('inactive and wrong-role Super Admin accounts are denied', () async {
    expect(await client.updateField(5, inactiveAdmin.idToken), 403);
    expect(await client.updateField(5, wrongRole.idToken), 403);
  });

  test('minimum value one is accepted', () async {
    expect(await client.updateField(1, admin.idToken), 200);
  });

  test('maximum value thirty is accepted', () async {
    expect(await client.updateField(30, admin.idToken), 200);
  });

  test('value zero is rejected', () async {
    expect(await client.updateField(0, admin.idToken), 403);
  });

  test('value thirty-one is rejected', () async {
    expect(await client.updateField(31, admin.idToken), 403);
  });

  test('string and non-integer values are rejected', () async {
    expect(await client.updateField('5', admin.idToken), 403);
    expect(await client.updateField(2.5, admin.idToken), 403);
  });

  test('unrelated App Control fields remain protected', () async {
    expect(
      await client.update(
        {'maintenanceMode': true},
        owner.idToken,
      ),
      403,
    );
  });
}

class _RulesClient {
  const _RulesClient({
    required this.projectId,
    required this.host,
  });

  final String projectId;
  final String host;

  Future<_Account> createAccount(String prefix) async {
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
        'email': '$prefix@example.test',
        'password': 'Rules-Test-$prefix-Aa1!',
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
      );
    } finally {
      client.close(force: true);
    }
  }

  Future<void> seed(String path, Map<String, Object?> data) async {
    final status = await _commit(
      path: path,
      data: data,
      idToken: 'owner',
      useMask: false,
    );
    if (status != 200) {
      throw StateError('Firestore emulator seed failed with HTTP $status.');
    }
  }

  Future<int> updateField(Object value, String? idToken) {
    return update(
      {'subscriptionExpiryWarningDays': value},
      idToken,
    );
  }

  Future<int> update(Map<String, Object?> data, String? idToken) {
    return _commit(
      path: 'app_config/global',
      data: data,
      idToken: idToken,
      useMask: true,
    );
  }

  Future<int> _commit({
    required String path,
    required Map<String, Object?> data,
    required String? idToken,
    required bool useMask,
  }) async {
    final client = HttpClient();
    try {
      final request = await client.postUrl(
        Uri.parse(
          'http://$host:8080/v1/projects/$projectId/'
          'databases/(default)/documents:commit',
        ),
      );
      request.headers.contentType = ContentType.json;
      if (idToken != null) {
        request.headers.set(
          HttpHeaders.authorizationHeader,
          'Bearer $idToken',
        );
      }
      request.write(jsonEncode({
        'writes': [
          {
            'update': {
              'name': 'projects/$projectId/databases/(default)/documents/$path',
              'fields': {
                for (final entry in data.entries)
                  entry.key: _firestoreValue(entry.value),
              },
            },
            if (useMask)
              'updateMask': {
                'fieldPaths': data.keys.toList(growable: false),
              },
          },
        ],
      }));
      final response = await request.close();
      await response.drain<void>();
      return response.statusCode;
    } finally {
      client.close(force: true);
    }
  }
}

Map<String, Object> _firestoreValue(Object? value) {
  if (value is String) return {'stringValue': value};
  if (value is bool) return {'booleanValue': value};
  if (value is int) return {'integerValue': '$value'};
  if (value is double) return {'doubleValue': value};
  throw ArgumentError('Unsupported Firestore test value.');
}

class _Account {
  const _Account({
    required this.uid,
    required this.idToken,
  });

  final String uid;
  final String idToken;
}
