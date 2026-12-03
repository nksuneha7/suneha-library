import 'package:flutter_test/flutter_test.dart';
import 'package:my123/services/usage_counters/canonical_usage_models.dart';
import 'package:my123/services/usage_counters/shadow_usage_reconciliation_models.dart';
import 'package:my123/services/usage_counters/shadow_usage_reconciliation_service.dart';
import 'package:my123/services/usage_counters/shadow_usage_repository.dart';
import 'package:my123/services/usage_counters/trusted_usage_clock.dart';

void main() {
  final trustedTime = DateTime.utc(2026, 7, 21, 12);

  AuthoritativeUsageInput input({int rooms = 1, bool malformed = false}) {
    return AuthoritativeUsageInput(
      ownerUid: 'owner-1',
      libraryId: 'default_library',
      periodKey: '202607',
      registeredDevices: 1,
      rooms: rooms,
      activeShifts: 1,
      expenseEntriesThisMonth: 2,
      students: [
        ScopedUsageDocument(
          id: 'student-1',
          data: {'studentType': malformed ? 'unknown' : 'booked'},
        ),
      ],
      seats: [
        ScopedUsageDocument(
          id: 'seat-1',
          data: const {'status': 'paid', 'studentId': 'student-1'},
        ),
      ],
      feeTransactions: [
        ScopedUsageDocument(
          id: 'fee-1',
          data: const {
            'studentId': 'student-1',
            'paymentStatus': 'full',
            'amount': 500,
          },
        ),
      ],
    );
  }

  ShadowUsageReconciliationService service(_FakeShadowUsageRepository repo) {
    return ShadowUsageReconciliationService(
      repository: repo,
      trustedClock: FixedTrustedUsageClock(trustedTime),
    );
  }

  test('first run publishes shadow state and counter version one', () async {
    final repo = _FakeShadowUsageRepository(input());

    final result = await service(repo).reconcile(
      ownerUid: 'owner-1',
      libraryId: 'default_library',
    );

    expect(result.succeeded, isTrue);
    expect(result.driftDetected, isTrue);
    expect(result.nextAccountCounterVersion, 1);
    expect(result.nextLibraryCounterVersion, 1);
    expect(result.migrationTransition?.next, MigrationState.shadow);
    expect(repo.stored.library?.migrationState, MigrationState.shadow);
  });

  test('identical rerun is idempotent and promotes shadow to verified',
      () async {
    final repo = _FakeShadowUsageRepository(input());
    await service(repo).reconcile(
      ownerUid: 'owner-1',
      libraryId: 'default_library',
    );

    final rerun = await service(repo).reconcile(
      ownerUid: 'owner-1',
      libraryId: 'default_library',
    );

    expect(rerun.succeeded, isTrue);
    expect(rerun.changedFields, isEmpty);
    expect(rerun.driftDetected, isFalse);
    expect(rerun.previousAccountCounterVersion, 1);
    expect(rerun.nextAccountCounterVersion, 1);
    expect(rerun.previousLibraryCounterVersion, 1);
    expect(rerun.nextLibraryCounterVersion, 1);
    expect(rerun.migrationTransition?.next, MigrationState.verified);
  });

  test('drift reports changed fields and increments only affected version',
      () async {
    final repo = _FakeShadowUsageRepository(input());
    await service(repo).reconcile(
      ownerUid: 'owner-1',
      libraryId: 'default_library',
    );
    await service(repo).reconcile(
      ownerUid: 'owner-1',
      libraryId: 'default_library',
    );
    repo.authoritative = input(rooms: 2);

    final result = await service(repo).reconcile(
      ownerUid: 'owner-1',
      libraryId: 'default_library',
    );

    expect(result.driftDetected, isTrue);
    expect(
      result.changedFields,
      contains(
        const UsageFieldChange(
          scope: 'library',
          field: 'rooms',
          previousValue: 1,
          calculatedValue: 2,
        ),
      ),
    );
    expect(result.nextAccountCounterVersion, 1);
    expect(result.nextLibraryCounterVersion, 2);
    expect(repo.stored.library?.rooms, 2);
  });

  test('malformed source preserves business counts and marks failed', () async {
    final repo = _FakeShadowUsageRepository(input());
    await service(repo).reconcile(
      ownerUid: 'owner-1',
      libraryId: 'default_library',
    );
    final before = repo.stored;
    repo.authoritative = input(rooms: 99, malformed: true);

    final result = await service(repo).reconcile(
      ownerUid: 'owner-1',
      libraryId: 'default_library',
    );

    expect(result.published, isFalse);
    expect(result.errors.first.code, 'invalid-student-type');
    expect(repo.stored.library?.rooms, before.library?.rooms);
    expect(repo.stored.library?.activeStudents, before.library?.activeStudents);
    expect(repo.stored.library?.migrationState, MigrationState.failed);
  });

  test('publication failure performs no partial business publication',
      () async {
    final repo = _FakeShadowUsageRepository(input());
    await service(repo).reconcile(
      ownerUid: 'owner-1',
      libraryId: 'default_library',
    );
    final oldRooms = repo.stored.library?.rooms;
    final oldMonthly = repo.stored.monthly?.expenseEntriesThisMonth;
    repo.authoritative = input(rooms: 10);
    repo.failPublish = true;

    final result = await service(repo).reconcile(
      ownerUid: 'owner-1',
      libraryId: 'default_library',
    );

    expect(result.published, isFalse);
    expect(repo.stored.library?.rooms, oldRooms);
    expect(repo.stored.monthly?.expenseEntriesThisMonth, oldMonthly);
    expect(repo.stored.library?.migrationState, MigrationState.failed);
  });

  test('compare-and-set conflict preserves the previous snapshot', () async {
    final repo = _FakeShadowUsageRepository(input());
    await service(repo).reconcile(
      ownerUid: 'owner-1',
      libraryId: 'default_library',
    );
    repo.simulateVersionConflict = true;

    final result = await service(repo).reconcile(
      ownerUid: 'owner-1',
      libraryId: 'default_library',
    );

    expect(result.published, isFalse);
    expect(result.errors.first.code, 'counter-version-conflict');
    expect(repo.stored.library?.counterVersion, 1);
  });
}

class _FakeShadowUsageRepository implements ShadowUsageRepository {
  AuthoritativeUsageInput authoritative;
  ShadowUsageSnapshot stored = const ShadowUsageSnapshot();
  bool failPublish = false;
  bool simulateVersionConflict = false;

  _FakeShadowUsageRepository(this.authoritative);

  @override
  Future<AuthoritativeUsageInput> readAuthoritativeUsage({
    required String ownerUid,
    required String libraryId,
    required String periodKey,
  }) async {
    return authoritative;
  }

  @override
  Future<ShadowUsageSnapshot> readStoredUsage({
    required String ownerUid,
    required String libraryId,
    required String periodKey,
  }) async {
    return stored;
  }

  @override
  Future<void> publish(ShadowUsagePublication publication) async {
    if (failPublish) throw StateError('Atomic publication failed.');
    final actualAccountVersion = stored.account?.counterVersion ?? 0;
    final actualLibraryVersion = stored.library?.counterVersion ?? 0;
    if (simulateVersionConflict ||
        actualAccountVersion != publication.expectedAccountCounterVersion ||
        actualLibraryVersion != publication.expectedLibraryCounterVersion) {
      throw ShadowUsageCounterVersionConflictException(
        expectedAccountVersion: publication.expectedAccountCounterVersion,
        actualAccountVersion: actualAccountVersion + 1,
        expectedLibraryVersion: publication.expectedLibraryCounterVersion,
        actualLibraryVersion: actualLibraryVersion + 1,
      );
    }
    stored = ShadowUsageSnapshot(
      account: publication.calculated.account,
      library: publication.calculated.library,
      monthly: publication.calculated.monthly,
    );
  }

  @override
  Future<void> markFailed({
    required String ownerUid,
    required String libraryId,
    required int migrationVersion,
  }) async {
    stored = ShadowUsageSnapshot(
      account: stored.account?.copyWith(
        migrationVersion: migrationVersion,
        migrationState: MigrationState.failed,
      ),
      library: stored.library?.copyWith(
        migrationVersion: migrationVersion,
        migrationState: MigrationState.failed,
        driftDetected: true,
      ),
      monthly: stored.monthly,
    );
  }
}
