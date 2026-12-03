import 'package:cloud_firestore/cloud_firestore.dart';

import 'canonical_usage_models.dart';
import 'shadow_usage_reconciliation_models.dart';
import 'usage_document_paths.dart';

abstract interface class ShadowUsageRepository {
  Future<ShadowUsageSnapshot> readStoredUsage({
    required String ownerUid,
    required String libraryId,
    required String periodKey,
  });

  Future<AuthoritativeUsageInput> readAuthoritativeUsage({
    required String ownerUid,
    required String libraryId,
    required String periodKey,
  });

  Future<void> publish(ShadowUsagePublication publication);

  Future<void> markFailed({
    required String ownerUid,
    required String libraryId,
    required int migrationVersion,
  });
}

class FirestoreShadowUsageRepository implements ShadowUsageRepository {
  final FirebaseFirestore firestore;

  const FirestoreShadowUsageRepository(this.firestore);

  @override
  Future<ShadowUsageSnapshot> readStoredUsage({
    required String ownerUid,
    required String libraryId,
    required String periodKey,
  }) async {
    final accountFuture = firestore
        .doc(UsageDocumentPaths.accountCurrent(ownerUid))
        .get(const GetOptions(source: Source.server));
    final libraryFuture = firestore
        .doc(UsageDocumentPaths.libraryCurrent(ownerUid, libraryId))
        .get(const GetOptions(source: Source.server));
    final monthlyFuture = firestore
        .doc(UsageDocumentPaths.libraryMonthly(ownerUid, libraryId, periodKey))
        .get(const GetOptions(source: Source.server));

    final account = await accountFuture;
    final library = await libraryFuture;
    final monthly = await monthlyFuture;
    return ShadowUsageSnapshot(
      account: account.exists ? AccountUsage.fromMap(account.data()) : null,
      library: library.exists ? LibraryUsage.fromMap(library.data()) : null,
      monthly: monthly.exists ? MonthlyUsage.fromMap(monthly.data()) : null,
    );
  }

  @override
  Future<AuthoritativeUsageInput> readAuthoritativeUsage({
    required String ownerUid,
    required String libraryId,
    required String periodKey,
  }) async {
    final owner = firestore.collection('users').doc(ownerUid);
    final library = owner.collection('libraries').doc(libraryId);
    final period = _periodBounds(periodKey);

    final devicesFuture = owner.collection('devices').count().get();
    final roomsFuture = library.collection('rooms').count().get();
    final activeShiftsFuture = library
        .collection('shifts')
        .where('isActive', isEqualTo: true)
        .count()
        .get();
    final expensesFuture = library
        .collection('expenses')
        .where(
          'createdAt',
          isGreaterThanOrEqualTo: Timestamp.fromDate(period.start),
        )
        .where('createdAt', isLessThan: Timestamp.fromDate(period.end))
        .count()
        .get();
    final studentsFuture = library
        .collection('students')
        .get(const GetOptions(source: Source.server));
    final seatsFuture = library
        .collection('seats')
        .get(const GetOptions(source: Source.server));
    final feeTransactionsFuture = library
        .collection('fee_transactions')
        .where(
          'createdAt',
          isGreaterThanOrEqualTo: Timestamp.fromDate(period.start),
        )
        .where('createdAt', isLessThan: Timestamp.fromDate(period.end))
        .get(const GetOptions(source: Source.server));

    final devices = await devicesFuture;
    final rooms = await roomsFuture;
    final activeShifts = await activeShiftsFuture;
    final expenses = await expensesFuture;
    final students = await studentsFuture;
    final seats = await seatsFuture;
    final feeTransactions = await feeTransactionsFuture;

    return AuthoritativeUsageInput(
      ownerUid: ownerUid,
      libraryId: libraryId,
      periodKey: periodKey,
      registeredDevices: devices.count ?? 0,
      rooms: rooms.count ?? 0,
      activeShifts: activeShifts.count ?? 0,
      expenseEntriesThisMonth: expenses.count ?? 0,
      students: students.docs.map(
        (doc) => ScopedUsageDocument(id: doc.id, data: doc.data()),
      ),
      seats: seats.docs.map(
        (doc) => ScopedUsageDocument(id: doc.id, data: doc.data()),
      ),
      feeTransactions: feeTransactions.docs.map(
        (doc) => ScopedUsageDocument(id: doc.id, data: doc.data()),
      ),
    );
  }

  @override
  Future<void> publish(ShadowUsagePublication publication) {
    final accountRef = firestore.doc(
      UsageDocumentPaths.accountCurrent(publication.ownerUid),
    );
    final libraryRef = firestore.doc(
      UsageDocumentPaths.libraryCurrent(
        publication.ownerUid,
        publication.libraryId,
      ),
    );
    final monthlyRef = firestore.doc(
      UsageDocumentPaths.libraryMonthly(
        publication.ownerUid,
        publication.libraryId,
        publication.periodKey,
      ),
    );

    return firestore.runTransaction((transaction) async {
      final accountSnapshot = await transaction.get(accountRef);
      final librarySnapshot = await transaction.get(libraryRef);
      final monthlySnapshot = await transaction.get(monthlyRef);
      final actualAccountVersion = _counterVersion(accountSnapshot.data());
      final actualLibraryVersion = _counterVersion(librarySnapshot.data());
      if (actualAccountVersion != publication.expectedAccountCounterVersion ||
          actualLibraryVersion != publication.expectedLibraryCounterVersion) {
        throw ShadowUsageCounterVersionConflictException(
          expectedAccountVersion: publication.expectedAccountCounterVersion,
          actualAccountVersion: actualAccountVersion,
          expectedLibraryVersion: publication.expectedLibraryCounterVersion,
          actualLibraryVersion: actualLibraryVersion,
        );
      }

      transaction.set(accountRef, {
        ...publication.calculated.account.toMap(),
        'updatedAt': FieldValue.serverTimestamp(),
        'lastReconciledAt': FieldValue.serverTimestamp(),
      });
      transaction.set(libraryRef, {
        ...publication.calculated.library.toMap(),
        'updatedAt': FieldValue.serverTimestamp(),
        'lastReconciledAt': FieldValue.serverTimestamp(),
      });
      transaction.set(monthlyRef, {
        ...publication.calculated.monthly.toMap(),
        'createdAt': monthlySnapshot.data()?['createdAt'] ??
            FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
        'lastReconciledAt': FieldValue.serverTimestamp(),
      });
    });
  }

  @override
  Future<void> markFailed({
    required String ownerUid,
    required String libraryId,
    required int migrationVersion,
  }) {
    final accountRef =
        firestore.doc(UsageDocumentPaths.accountCurrent(ownerUid));
    final libraryRef = firestore.doc(
      UsageDocumentPaths.libraryCurrent(ownerUid, libraryId),
    );
    return firestore.runTransaction((transaction) async {
      final account = await transaction.get(accountRef);
      final library = await transaction.get(libraryRef);
      if (account.exists) {
        transaction.update(accountRef, {
          'migrationVersion': migrationVersion,
          'migrationState': MigrationState.failed.name,
          'updatedAt': FieldValue.serverTimestamp(),
        });
      }
      if (library.exists) {
        transaction.update(libraryRef, {
          'migrationVersion': migrationVersion,
          'migrationState': MigrationState.failed.name,
          'driftDetected': true,
          'updatedAt': FieldValue.serverTimestamp(),
        });
      }
    });
  }

  static int _counterVersion(Map<String, dynamic>? data) {
    final value = data?['counterVersion'];
    if (value == null) return 0;
    if (value is num && value.isFinite && value == value.roundToDouble()) {
      return value.toInt();
    }
    throw const ShadowUsageDataException(
      code: 'invalid-counter-version',
      message: 'Stored counterVersion is malformed.',
    );
  }

  static ({DateTime start, DateTime end}) _periodBounds(String periodKey) {
    if (!RegExp(r'^\d{6}$').hasMatch(periodKey)) {
      throw const ShadowUsageDataException(
        code: 'invalid-period',
        message: 'Monthly period must use YYYYMM.',
      );
    }
    final year = int.parse(periodKey.substring(0, 4));
    final month = int.parse(periodKey.substring(4, 6));
    if (month < DateTime.january || month > DateTime.december) {
      throw const ShadowUsageDataException(
        code: 'invalid-period',
        message: 'Monthly period contains an invalid month.',
      );
    }
    final start = DateTime.utc(year, month);
    final end = month == DateTime.december
        ? DateTime.utc(year + 1)
        : DateTime.utc(year, month + 1);
    return (start: start, end: end);
  }
}
