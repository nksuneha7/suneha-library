import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my123/services/usage_counters/canonical_usage_models.dart';
import 'package:my123/services/usage_counters/trusted_usage_clock.dart';
import 'package:my123/services/usage_counters/usage_document_paths.dart';

void main() {
  group('AccountUsage', () {
    test('serializes Firestore-compatible canonical data and round trips', () {
      final source = AccountUsage(
        migrationVersion: 3,
        migrationState: MigrationState.shadow,
        registeredDevices: 2,
        counterVersion: 8,
        updatedAt: DateTime.utc(2026, 7, 21, 10),
        lastReconciledAt: DateTime.utc(2026, 7, 21, 9),
      );

      expect(AccountUsage.fromMap(source.toMap()), source);
      expect(source.toMap()['migrationState'], 'shadow');
    });

    test('copyWith updates counters and can clear nullable metadata', () {
      final source = AccountUsage(
        registeredDevices: 1,
        updatedAt: DateTime.utc(2026, 7, 21),
      );

      final changed = source.copyWith(
        registeredDevices: 2,
        counterVersion: 1,
        updatedAt: null,
      );

      expect(changed.registeredDevices, 2);
      expect(changed.counterVersion, 1);
      expect(changed.updatedAt, isNull);
    });

    test('missing document and legacy missing metadata default safely', () {
      expect(AccountUsage.fromMap(null), AccountUsage());

      final legacy = AccountUsage.fromMap({'registeredDevices': 4.0});
      expect(legacy.schemaVersion, UsageDocumentSchema.currentVersion);
      expect(legacy.registeredDevices, 4);
      expect(legacy.migrationVersion, 0);
      expect(legacy.migrationState, MigrationState.notStarted);
      expect(legacy.counterVersion, 0);
    });
  });

  group('LibraryUsage', () {
    test('serializes every counter and drift field', () {
      final source = LibraryUsage(
        migrationVersion: 1,
        migrationState: MigrationState.verified,
        activeStudents: 10,
        demoStudents: 2,
        rooms: 3,
        totalSeats: 40,
        allocatedSeats: 21,
        availableSeats: 19,
        activeShifts: 4,
        counterVersion: 12,
        driftDetected: true,
        updatedAt: DateTime.utc(2026, 7, 21),
        lastReconciledAt: DateTime.utc(2026, 7, 20),
      );

      expect(LibraryUsage.fromMap(source.toMap()), source);
      expect(source.toMap()['driftDetected'], isTrue);
    });

    test('legacy missing fields normalize without creating a document', () {
      final legacy = LibraryUsage.fromMap({
        'schemaVersion': 1,
        'rooms': 2.0,
      });

      expect(legacy.rooms, 2);
      expect(legacy.activeStudents, 0);
      expect(legacy.driftDetected, isFalse);
      expect(legacy.migrationState, MigrationState.notStarted);
      expect(legacy.counterVersion, 0);
    });

    test('copyWith preserves immutable source and updates drift metadata', () {
      final source = LibraryUsage(lastReconciledAt: DateTime.utc(2026, 7, 1));
      final changed = source.copyWith(
        driftDetected: true,
        counterVersion: 2,
        lastReconciledAt: null,
      );

      expect(source.driftDetected, isFalse);
      expect(changed.driftDetected, isTrue);
      expect(changed.counterVersion, 2);
      expect(changed.lastReconciledAt, isNull);
    });
  });

  group('MonthlyUsage', () {
    test('supports Timestamp input and canonical round trip', () {
      final created = DateTime.utc(2026, 7, 1);
      final map = {
        'schemaVersion': UsageDocumentSchema.currentVersion,
        'periodKey': '202607',
        'expenseEntriesThisMonth': 3.0,
        'feePaymentsThisMonth': 5,
        'createdAt': Timestamp.fromDate(created),
        'updatedAt': null,
        'lastReconciledAt': null,
      };

      final usage = MonthlyUsage.fromMap(map);

      expect(usage.createdAt, created);
      expect(usage.expenseEntriesThisMonth, 3);
      expect(MonthlyUsage.fromMap(usage.toMap()), usage);
    });

    test('missing monthly document requires and uses an external period key',
        () {
      final usage = MonthlyUsage.fromMap(
        null,
        missingDocumentPeriodKey: '202607',
      );

      expect(usage.periodKey, '202607');
      expect(usage.expenseEntriesThisMonth, 0);
      expect(usage.feePaymentsThisMonth, 0);
    });

    test('legacy document tolerates missing counters and timestamps', () {
      final usage = MonthlyUsage.fromMap({'periodKey': '202607'});

      expect(usage.expenseEntriesThisMonth, 0);
      expect(usage.feePaymentsThisMonth, 0);
      expect(usage.createdAt, isNull);
    });
  });

  group('schema and field validation', () {
    test('canonical schema fails closed when a required field is missing', () {
      expect(
        () => AccountUsage.fromMap({
          'schemaVersion': UsageDocumentSchema.currentVersion,
        }),
        throwsA(isA<UsageDocumentValidationException>()),
      );
    });

    test('unsupported schema version fails closed', () {
      expect(
        () => LibraryUsage.fromMap({'schemaVersion': 999}),
        throwsA(isA<UsageDocumentSchemaException>()),
      );
    });

    test('negative, fractional, and malformed values fail validation', () {
      expect(
        () => AccountUsage(registeredDevices: -1),
        throwsA(isA<UsageDocumentValidationException>()),
      );
      expect(
        () => LibraryUsage.fromMap({'rooms': 1.5}),
        throwsA(isA<UsageDocumentValidationException>()),
      );
      expect(
        () => LibraryUsage.fromMap({'driftDetected': 'yes'}),
        throwsA(isA<UsageDocumentValidationException>()),
      );
    });

    test('all migration states serialize and parse', () {
      for (final state in MigrationState.values) {
        final restored = AccountUsage.fromMap(
          AccountUsage(migrationState: state).toMap(),
        );
        expect(restored.migrationState, state);
      }
    });
  });

  group('UTC period and canonical paths', () {
    test('period generation uses UTC across a local month boundary', () {
      final localTime = DateTime.parse('2026-08-01T00:30:00+05:30');

      expect(UsagePeriodKey.fromTrustedTime(localTime), '202607');
      expect(UsagePeriodKey.isValid('202607'), isTrue);
      expect(UsagePeriodKey.isValid('202613'), isFalse);
    });

    test('builds account, library, and monthly document paths', () {
      expect(
        UsageDocumentPaths.accountCurrent('owner-1'),
        'users/owner-1/usage/current',
      );
      expect(
        UsageDocumentPaths.libraryCurrent('owner-1', 'default_library'),
        'users/owner-1/libraries/default_library/usage/current',
      );
      expect(
        UsageDocumentPaths.libraryMonthly(
          'owner-1',
          'default_library',
          '202607',
        ),
        'users/owner-1/libraries/default_library/usage_monthly/202607',
      );
    });

    test('rejects unsafe document IDs and invalid monthly periods', () {
      expect(
        () => UsageDocumentPaths.accountCurrent('owner/bad'),
        throwsArgumentError,
      );
      expect(
        () => UsageDocumentPaths.libraryMonthly('owner', 'library', '202600'),
        throwsArgumentError,
      );
    });
  });
}
