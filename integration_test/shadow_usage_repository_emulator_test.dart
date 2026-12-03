import 'dart:convert';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:my123/firebase_options.dart';
import 'package:my123/services/usage_counters/canonical_usage_models.dart';
import 'package:my123/services/usage_counters/shadow_usage_reconciliation_models.dart';
import 'package:my123/services/usage_counters/shadow_usage_recount.dart';
import 'package:my123/services/usage_counters/shadow_usage_repository.dart';
import 'package:my123/services/usage_counters/usage_document_paths.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('shadow usage repository against production Rules', () {
    late FirebaseFirestore firestore;
    late FirebaseAuth auth;
    late String emulatorHost;
    late String ownerUid;
    const libraryId = 'default_library';
    const periodKey = '202607';

    setUpAll(() async {
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp(
          options: DefaultFirebaseOptions.currentPlatform,
        );
      }
      final defaultHost = switch (defaultTargetPlatform) {
        TargetPlatform.android => '10.0.2.2',
        TargetPlatform.windows => '127.0.0.1',
        _ => throw UnsupportedError(
            'Run on Windows or Android with local emulator access.',
          ),
      };
      const configuredFirestoreHost = String.fromEnvironment(
        'FIRESTORE_EMULATOR_HOST',
      );
      const configuredAuthHost = String.fromEnvironment(
        'FIREBASE_AUTH_EMULATOR_HOST',
      );
      emulatorHost = configuredFirestoreHost.isEmpty
          ? defaultHost
          : configuredFirestoreHost;
      var authHost =
          configuredAuthHost.isEmpty ? defaultHost : configuredAuthHost;
      if (defaultTargetPlatform == TargetPlatform.android &&
          configuredAuthHost == '127.0.0.1') {
        authHost = '127.0.0.2';
      }

      auth = FirebaseAuth.instance;
      await auth.useAuthEmulator(authHost, 9099);
      firestore = FirebaseFirestore.instance;
      firestore.settings = Settings(
        host: '$emulatorHost:8080',
        sslEnabled: false,
        persistenceEnabled: false,
      );

      final runId = DateTime.now().microsecondsSinceEpoch;
      final credential = await auth.createUserWithEmailAndPassword(
        email: 'shadow-usage-$runId@example.test',
        password: 'Shadow-Usage-$runId-Aa1!',
      );
      ownerUid = credential.user!.uid;
      await _seedActiveSubscription(
        emulatorHost: emulatorHost,
        ownerUid: ownerUid,
        email: credential.user!.email!,
      );
      await _seedSources(firestore, ownerUid, libraryId);
    });

    tearDownAll(() async => auth.signOut());

    testWidgets('queries authoritative scoped sources deterministically',
        (tester) async {
      final repository = FirestoreShadowUsageRepository(firestore);
      final source = await repository.readAuthoritativeUsage(
        ownerUid: ownerUid,
        libraryId: libraryId,
        periodKey: periodKey,
      );
      final calculated = const ShadowUsageRecountCalculator().calculate(source);

      expect(calculated.account.registeredDevices, 2);
      expect(calculated.library.activeStudents, 1);
      expect(calculated.library.demoStudents, 1);
      expect(calculated.library.rooms, 1);
      expect(calculated.library.totalSeats, 2);
      expect(calculated.library.allocatedSeats, 1);
      expect(calculated.library.availableSeats, 1);
      expect(calculated.library.activeShifts, 1);
      expect(calculated.monthly.expenseEntriesThisMonth, 1);
      expect(calculated.monthly.feePaymentsThisMonth, 1);
    });

    testWidgets(
      'production Rules reject account usage without partial library publish',
      (tester) async {
        final repository = FirestoreShadowUsageRepository(firestore);
        final now = DateTime.utc(2026, 7, 21);
        final publication = ShadowUsagePublication(
          ownerUid: ownerUid,
          libraryId: libraryId,
          periodKey: periodKey,
          expectedAccountCounterVersion: 0,
          expectedLibraryCounterVersion: 0,
          calculated: CalculatedShadowUsage(
            account: AccountUsage(
              migrationVersion: 1,
              migrationState: MigrationState.shadow,
              registeredDevices: 2,
              counterVersion: 1,
              updatedAt: now,
              lastReconciledAt: now,
            ),
            library: LibraryUsage(
              migrationVersion: 1,
              migrationState: MigrationState.shadow,
              rooms: 1,
              counterVersion: 1,
              updatedAt: now,
              lastReconciledAt: now,
            ),
            monthly: MonthlyUsage(
              periodKey: periodKey,
              createdAt: now,
              updatedAt: now,
              lastReconciledAt: now,
            ),
          ),
        );

        await expectLater(
          repository.publish(publication),
          throwsA(
            isA<FirebaseException>().having(
              (error) => error.code,
              'code',
              'permission-denied',
            ),
          ),
        );

        final libraryUsage = await firestore
            .doc(UsageDocumentPaths.libraryCurrent(ownerUid, libraryId))
            .get(const GetOptions(source: Source.server));
        final monthlyUsage = await firestore
            .doc(
              UsageDocumentPaths.libraryMonthly(
                ownerUid,
                libraryId,
                periodKey,
              ),
            )
            .get(const GetOptions(source: Source.server));
        expect(libraryUsage.exists, isFalse);
        expect(monthlyUsage.exists, isFalse);
      },
    );
  });
}

Future<void> _seedSources(
  FirebaseFirestore firestore,
  String ownerUid,
  String libraryId,
) async {
  final owner = firestore.collection('users').doc(ownerUid);
  final library = owner.collection('libraries').doc(libraryId);
  final batch = firestore.batch();
  for (final id in const ['device-1', 'device-2']) {
    batch.set(owner.collection('devices').doc(id), {'id': id});
  }
  batch.set(library.collection('rooms').doc('room-1'), {
    'ownerUid': ownerUid,
    'libraryId': libraryId,
    'roomName': 'A',
  });
  batch.set(library.collection('students').doc('active'), {
    'ownerUid': ownerUid,
    'libraryId': libraryId,
    'studentType': 'booked',
    'isDeleted': false,
  });
  batch.set(library.collection('students').doc('demo'), {
    'ownerUid': ownerUid,
    'libraryId': libraryId,
    'studentType': 'demo',
    'isDeleted': false,
  });
  batch.set(library.collection('students').doc('deleted'), {
    'ownerUid': ownerUid,
    'libraryId': libraryId,
    'studentType': 'booked',
    'isDeleted': true,
  });
  batch.set(library.collection('seats').doc('available'), {
    'ownerUid': ownerUid,
    'libraryId': libraryId,
    'status': 'empty',
    'studentId': '',
  });
  batch.set(library.collection('seats').doc('allocated'), {
    'ownerUid': ownerUid,
    'libraryId': libraryId,
    'status': 'pending',
    'studentId': 'active',
  });
  batch.set(library.collection('shifts').doc('active'), {
    'ownerUid': ownerUid,
    'libraryId': libraryId,
    'isActive': true,
  });
  batch.set(library.collection('shifts').doc('inactive'), {
    'ownerUid': ownerUid,
    'libraryId': libraryId,
    'isActive': false,
  });
  batch.set(library.collection('expenses').doc('current'), {
    'ownerUid': ownerUid,
    'libraryId': libraryId,
    'createdAt': Timestamp.fromDate(DateTime.utc(2026, 7, 10)),
  });
  batch.set(library.collection('expenses').doc('previous'), {
    'ownerUid': ownerUid,
    'libraryId': libraryId,
    'createdAt': Timestamp.fromDate(DateTime.utc(2026, 6, 30)),
  });
  batch.set(library.collection('fee_transactions').doc('current'), {
    'ownerUid': ownerUid,
    'libraryId': libraryId,
    'studentId': 'active',
    'paymentStatus': 'partial',
    'amount': 500,
    'createdAt': Timestamp.fromDate(DateTime.utc(2026, 7, 11)),
  });
  batch.set(library.collection('fee_transactions').doc('previous'), {
    'ownerUid': ownerUid,
    'libraryId': libraryId,
    'studentId': 'active',
    'paymentStatus': 'full',
    'amount': 500,
    'createdAt': Timestamp.fromDate(DateTime.utc(2026, 6, 30)),
  });
  await batch.commit();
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
