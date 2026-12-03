import 'dart:convert';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:my123/firebase_options.dart';
import 'package:my123/services/expense_idempotency.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('expense idempotency against Firestore Emulator', () {
    late FirebaseFirestore firestore;
    late FirebaseAuth auth;
    late String firestoreEmulatorHost;
    late String authEmulatorHost;
    late String ownerUid;
    const libraryId = 'default_library';

    setUpAll(() async {
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp(
          options: DefaultFirebaseOptions.currentPlatform,
        );
      }

      final defaultEmulatorHost = switch (defaultTargetPlatform) {
        TargetPlatform.android => '10.0.2.2',
        TargetPlatform.windows => '127.0.0.1',
        _ => throw UnsupportedError(
            'Run this integration test on Windows or an Android emulator.',
          ),
      };
      const configuredFirestoreHost = String.fromEnvironment(
        'FIRESTORE_EMULATOR_HOST',
      );
      const configuredAuthHost = String.fromEnvironment(
        'FIREBASE_AUTH_EMULATOR_HOST',
      );
      firestoreEmulatorHost = configuredFirestoreHost.isEmpty
          ? defaultEmulatorHost
          : configuredFirestoreHost;
      authEmulatorHost =
          configuredAuthHost.isEmpty ? defaultEmulatorHost : configuredAuthHost;
      if (defaultTargetPlatform == TargetPlatform.android &&
          configuredAuthHost == '127.0.0.1') {
        // The Android Auth SDK remaps 127.0.0.1 to 10.0.2.2. ADB reverse also
        // serves the adjacent loopback alias without triggering that remap.
        authEmulatorHost = '127.0.0.2';
      }

      auth = FirebaseAuth.instance;
      await auth.useAuthEmulator(authEmulatorHost, 9099);
      firestore = FirebaseFirestore.instance;
      firestore.settings = Settings(
        host: '$firestoreEmulatorHost:8080',
        sslEnabled: false,
        persistenceEnabled: false,
      );

      final runId = DateTime.now().microsecondsSinceEpoch;
      final credential = await auth.createUserWithEmailAndPassword(
        email: 'expense-idempotency-$runId@example.test',
        password: 'Expense-Test-$runId-Aa1!',
      );
      ownerUid = credential.user!.uid;
      await _seedActiveSubscription(
        emulatorHost: firestoreEmulatorHost,
        ownerUid: ownerUid,
        email: credential.user!.email!,
      );
    });

    tearDownAll(() async {
      await auth.signOut();
    });

    Future<ExpenseCreateOutcome> create(
      String expenseId, {
      String title = 'Wi-Fi Bill',
      double amount = 500,
    }) {
      final library = firestore
          .collection('users')
          .doc(ownerUid)
          .collection('libraries')
          .doc(libraryId);
      return runIdempotentExpenseCreate(
        runTransaction: (handler) => _runEmulatorTransaction(
          firestore,
          handler,
        ),
        expenseRef: library.collection('expenses').doc(expenseId),
        dashboardStatsRef: library.collection('dashboard_stats').doc('current'),
        ownerUid: ownerUid,
        libraryId: libraryId,
        title: title,
        amount: amount,
      );
    }

    testWidgets(
      'retry and concurrent calls create and increment exactly once',
      (tester) async {
        final id = 'retry-${DateTime.now().microsecondsSinceEpoch}';
        final outcomes =
            await Future.wait([create(id), create(id), create(id)]);
        expect(
          outcomes.where((value) => value == ExpenseCreateOutcome.created),
          hasLength(1),
        );
        expect(
          outcomes.where(
            (value) => value == ExpenseCreateOutcome.alreadyCommitted,
          ),
          hasLength(2),
        );

        final library = firestore
            .collection('users')
            .doc(ownerUid)
            .collection('libraries')
            .doc(libraryId);
        final expense = await library.collection('expenses').doc(id).get();
        final dashboard =
            await library.collection('dashboard_stats').doc('current').get();
        expect(expense.exists, true);
        expect(dashboard.data()?['expenses'], 500);
        expect(dashboard.data()?['earning'], -500);
      },
    );

    testWidgets(
      'same ID with changed immutable data fails safely',
      (tester) async {
        final id = 'identity-${DateTime.now().microsecondsSinceEpoch}';
        expect(await create(id), ExpenseCreateOutcome.created);
        await expectLater(create(id, title: 'Water Bill'), throwsStateError);
        await expectLater(create(id, amount: 501), throwsStateError);
      },
    );

    testWidgets(
      'different IDs with identical data create genuine expenses',
      (tester) async {
        final seed = DateTime.now().microsecondsSinceEpoch;
        expect(await create('first-$seed'), ExpenseCreateOutcome.created);
        expect(await create('second-$seed'), ExpenseCreateOutcome.created);
      },
    );
  });
}

Future<ExpenseCreateOutcome> _runEmulatorTransaction(
  FirebaseFirestore firestore,
  TransactionHandler<ExpenseCreateOutcome> handler,
) async {
  for (var attempt = 1; attempt <= 5; attempt++) {
    try {
      return await firestore.runTransaction(handler);
    } on TypeError {
      if (attempt == 5) rethrow;
      // cloud_firestore 4.17.5 can decode an Emulator transaction-conflict
      // error payload as a String instead of a Map on Android. Retrying the
      // complete transaction preserves the same production transaction body.
      await Future<void>.delayed(Duration(milliseconds: attempt * 50));
    }
  }
  throw StateError('Unreachable transaction retry state.');
}

Future<void> _seedActiveSubscription({
  required String emulatorHost,
  required String ownerUid,
  required String email,
}) async {
  final client = HttpClient();
  try {
    final request = await client.postUrl(
      Uri.parse('http://$emulatorHost:9199/bootstrap'),
    );
    request.headers.contentType = ContentType.json;
    request.write(jsonEncode({'uid': ownerUid, 'email': email}));
    final response = await request.close();
    final body = await utf8.decodeStream(response);
    if (response.statusCode != HttpStatus.ok) {
      throw StateError(
        'Emulator fixture bootstrap failed (${response.statusCode}): $body',
      );
    }
  } finally {
    client.close(force: true);
  }
}
