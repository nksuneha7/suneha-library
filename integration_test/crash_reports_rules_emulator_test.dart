import 'dart:convert';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:my123/firebase_options.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('crash_reports production Rules', () {
    late FirebaseFirestore firestore;
    late FirebaseAuth auth;
    late String firestoreHost;
    late String authHost;
    late _Account owner;
    late _Account otherOwner;
    late _Account admin;

    setUpAll(() async {
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp(
            options: DefaultFirebaseOptions.currentPlatform);
      }
      final defaultHost = switch (defaultTargetPlatform) {
        TargetPlatform.android => '10.0.2.2',
        TargetPlatform.windows => '127.0.0.1',
        _ =>
          throw UnsupportedError('Use Android or Windows for emulator tests.'),
      };
      const configuredFirestore =
          String.fromEnvironment('FIRESTORE_EMULATOR_HOST');
      const configuredAuth =
          String.fromEnvironment('FIREBASE_AUTH_EMULATOR_HOST');
      firestoreHost =
          configuredFirestore.isEmpty ? defaultHost : configuredFirestore;
      authHost = configuredAuth.isEmpty ? defaultHost : configuredAuth;
      auth = FirebaseAuth.instance;
      await auth.useAuthEmulator(authHost, 9099);
      firestore = FirebaseFirestore.instance;
      firestore.settings = Settings(
          host: '$firestoreHost:8080',
          sslEnabled: false,
          persistenceEnabled: false);
      final seed = DateTime.now().microsecondsSinceEpoch;
      owner = await _create(auth, 'crash-owner-$seed@example.test');
      otherOwner = await _create(auth, 'crash-other-$seed@example.test');
      admin = await _create(auth, 'crash-admin-$seed@example.test');
      await _bootstrapAdmin(firestoreHost, admin);
    });

    tearDownAll(() async => auth.signOut());

    testWidgets('owner can create only a strict immutable report for self',
        (_) async {
      await _signIn(auth, owner);
      final valid = firestore.collection('crash_reports').doc(_id('valid'));
      await valid.set(_report(owner.uid));

      await expectLater(
        firestore
            .collection('crash_reports')
            .doc(_id('spoof'))
            .set(_report(otherOwner.uid)),
        throwsA(isA<FirebaseException>()),
      );
      await expectLater(
        firestore
            .collection('crash_reports')
            .doc(_id('extra'))
            .set({..._report(owner.uid), 'email': 'forbidden@example.test'}),
        throwsA(isA<FirebaseException>()),
      );
      await expectLater(
        firestore
            .collection('crash_reports')
            .doc(_id('resolved'))
            .set({..._report(owner.uid), 'status': 'resolved'}),
        throwsA(isA<FirebaseException>()),
      );
      await expectLater(valid.get(), throwsA(isA<FirebaseException>()));
      await expectLater(firestore.collection('crash_reports').get(),
          throwsA(isA<FirebaseException>()));
      await expectLater(valid.update({'status': 'ignored'}),
          throwsA(isA<FirebaseException>()));
      await expectLater(valid.delete(), throwsA(isA<FirebaseException>()));
    });

    testWidgets('other owner and unauthenticated users cannot access reports',
        (_) async {
      await _signIn(auth, otherOwner);
      await expectLater(firestore.collection('crash_reports').limit(1).get(),
          throwsA(isA<FirebaseException>()));
      await auth.signOut();
      await expectLater(
        firestore
            .collection('crash_reports')
            .doc(_id('anonymous'))
            .set(_report(owner.uid)),
        throwsA(isA<FirebaseException>()),
      );
      await expectLater(firestore.collection('crash_reports').limit(1).get(),
          throwsA(isA<FirebaseException>()));
    });

    testWidgets('Super Admin can read and update workflow only', (_) async {
      await _signIn(auth, owner);
      final ref = firestore.collection('crash_reports').doc(_id('workflow'));
      await ref.set(_report(owner.uid));
      await _signIn(auth, admin);
      expect((await ref.get()).exists, isTrue);
      expect((await firestore.collection('crash_reports').limit(10).get()).docs,
          isNotEmpty);
      await ref.update({
        'status': 'resolved',
        'adminNote': 'Verified in emulator',
        'resolvedAt': FieldValue.serverTimestamp(),
        'resolvedBy': admin.uid,
        'updatedAt': FieldValue.serverTimestamp(),
      });
      expect((await ref.get()).data()?['status'], 'resolved');
      await expectLater(
          ref.update({
            'ownerUid': admin.uid,
            'updatedAt': FieldValue.serverTimestamp()
          }),
          throwsA(isA<FirebaseException>()));
      await expectLater(
          ref.update({
            'deviceModel': 'spoof',
            'updatedAt': FieldValue.serverTimestamp()
          }),
          throwsA(isA<FirebaseException>()));
    });

    testWidgets('invalid lengths and types are rejected', (_) async {
      await _signIn(auth, owner);
      await expectLater(
        firestore.collection('crash_reports').doc(_id('long')).set({
          ..._report(owner.uid),
          'errorMessage': List.filled(501, 'x').join()
        }),
        throwsA(isA<FirebaseException>()),
      );
      await expectLater(
        firestore
            .collection('crash_reports')
            .doc(_id('type'))
            .set({..._report(owner.uid), 'fatal': 'yes'}),
        throwsA(isA<FirebaseException>()),
      );
    });
  });
}

Map<String, Object?> _report(String uid) => {
      'schemaVersion': 1,
      'fingerprint': List.filled(64, 'a').join(),
      'ownerUid': uid,
      'libraryId': 'default_library',
      'deviceInstallId': 'random-install-id',
      'deviceManufacturer': 'Samsung',
      'deviceModel': 'SM-A146B',
      'platform': 'android',
      'androidVersion': '15',
      'androidSdkInt': 35,
      'appVersion': '1.0.0',
      'buildNumber': '1',
      'environment': 'debug',
      'routeName': '/home',
      'screenName': 'home',
      'moduleName': 'home',
      'operationName': 'load',
      'errorType': 'StateError',
      'errorMessage': 'Safe message',
      'stackTrace': '#0 safe frame',
      'fatal': false,
      'source': 'emulator_test',
      'status': 'open',
      'adminNote': '',
      'receivedAt': FieldValue.serverTimestamp(),
      'resolvedAt': null,
      'resolvedBy': '',
      'updatedAt': FieldValue.serverTimestamp(),
    };

String _id(String prefix) =>
    '${prefix}_${DateTime.now().microsecondsSinceEpoch}';

Future<_Account> _create(FirebaseAuth auth, String email) async {
  const password = 'Crash-Test-Aa1!';
  final credential = await auth.createUserWithEmailAndPassword(
      email: email, password: password);
  return _Account(credential.user!.uid, email, password);
}

Future<void> _signIn(FirebaseAuth auth, _Account account) async {
  await auth.signOut();
  await auth.signInWithEmailAndPassword(
      email: account.email, password: account.password);
}

Future<void> _bootstrapAdmin(String host, _Account admin) async {
  const configuredPort =
      int.fromEnvironment('EMULATOR_BOOTSTRAP_PORT', defaultValue: 9199);
  final request =
      await HttpClient().post(host, configuredPort, '/bootstrap-super-admin');
  request.headers.contentType = ContentType.json;
  request.write(jsonEncode({'uid': admin.uid, 'email': admin.email}));
  final response = await request.close();
  final body = await utf8.decoder.bind(response).join();
  if (response.statusCode != HttpStatus.ok) {
    throw StateError('Admin bootstrap failed: $body');
  }
}

class _Account {
  final String uid;
  final String email;
  final String password;
  const _Account(this.uid, this.email, this.password);
}
