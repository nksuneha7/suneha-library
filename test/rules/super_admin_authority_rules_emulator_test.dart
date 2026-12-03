import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  const projectId = 'my123-99994';
  const host = '127.0.0.1';
  late _RulesClient client;
  late _Account canonicalAdmin;
  late _Account owner;
  late _Account inactiveAdmin;
  late _Account wrongRole;
  late _Account leadingSpaceRole;
  late _Account trailingSpaceIsActive;

  setUpAll(() async {
    client = const _RulesClient(projectId: projectId, host: host);
    final seed = DateTime.now().microsecondsSinceEpoch;

    canonicalAdmin = await client.createAccount('canonical-admin-$seed');
    owner = await client.createAccount('ordinary-owner-$seed');
    inactiveAdmin = await client.createAccount('inactive-admin-$seed');
    wrongRole = await client.createAccount('wrong-role-$seed');
    leadingSpaceRole = await client.createAccount('space-role-$seed');
    trailingSpaceIsActive = await client.createAccount('space-active-$seed');

    await client.seed('super_admins/${canonicalAdmin.uid}', {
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
    await client.seed('super_admins/${leadingSpaceRole.uid}', {
      ' role': 'super_admin',
      'isActive': true,
    });
    await client.seed('super_admins/${trailingSpaceIsActive.uid}', {
      'role': 'super_admin',
      'isActive ': true,
    });

    await client.seed('users/authority-test-owner', {
      'status': 'active',
    });
    await client.seed('payments/authority-test-payment', {
      'status': 'paid',
    });
    await client.seed('subscriptions/authority-test-subscription', {
      'status': 'active',
    });
    await client.seed('subscription_requests/authority-test-request', {
      'ownerUid': owner.uid,
      'status': 'pending',
    });
    await client.seed('crash_reports/authority-test-crash', {
      'status': 'open',
    });
  });

  test('canonical active Super Admin is allowed', () async {
    expect(await client.list('users', canonicalAdmin.idToken), 200);
  });

  test('ordinary owner is denied', () async {
    expect(await client.list('users', owner.idToken), 403);
  });

  test('unauthenticated user is denied', () async {
    expect(await client.list('users', null), 403);
  });

  test('inactive Super Admin is denied', () async {
    expect(await client.list('users', inactiveAdmin.idToken), 403);
  });

  test('wrong role is denied', () async {
    expect(await client.list('users', wrongRole.idToken), 403);
  });

  test('leading-space role is denied', () async {
    expect(await client.list('users', leadingSpaceRole.idToken), 403);
  });

  test('trailing-space isActive is denied', () async {
    expect(await client.list('users', trailingSpaceIsActive.idToken), 403);
  });

  test('valid Super Admin can list all required global collections', () async {
    for (final collection in const [
      'users',
      'payments',
      'subscriptions',
      'subscription_requests',
      'crash_reports',
    ]) {
      expect(
        await client.list(collection, canonicalAdmin.idToken),
        200,
        reason: 'Expected Super Admin list access to /$collection.',
      );
    }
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
    final email = '$prefix@example.test';
    final password = 'Rules-Test-$prefix-Aa1!';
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
      );
    } finally {
      client.close(force: true);
    }
  }

  Future<void> seed(String path, Map<String, Object?> data) async {
    final client = HttpClient();
    try {
      final request = await client.postUrl(
        Uri.parse(
          'http://$host:8080/v1/projects/$projectId/'
          'databases/(default)/documents:commit',
        ),
      );
      request.headers.contentType = ContentType.json;
      request.headers.set(HttpHeaders.authorizationHeader, 'Bearer owner');
      request.write(jsonEncode({
        'writes': [
          {
            'update': {
              'name':
                  'projects/$projectId/databases/(default)/documents/$path',
              'fields': {
                for (final entry in data.entries)
                  entry.key: _firestoreValue(entry.value),
              },
            },
          },
        ],
      }));
      final response = await request.close();
      final body = await utf8.decoder.bind(response).join();
      if (response.statusCode != 200) {
        throw StateError('Firestore emulator seed failed: $body');
      }
    } finally {
      client.close(force: true);
    }
  }

  Future<int> list(String collection, String? idToken) async {
    final client = HttpClient();
    try {
      final request = await client.getUrl(
        Uri.parse(
          'http://$host:8080/v1/projects/$projectId/'
          'databases/(default)/documents/$collection?pageSize=10',
        ),
      );
      if (idToken != null) {
        request.headers.set(
          HttpHeaders.authorizationHeader,
          'Bearer $idToken',
        );
      }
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
  throw ArgumentError('Unsupported Firestore seed value: $value');
}

class _Account {
  const _Account({
    required this.uid,
    required this.idToken,
  });

  final String uid;
  final String idToken;
}
