import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my123/services/canonical_entitlement.dart';
import 'package:my123/services/subscription_entitlement_snapshot.dart';

void main() {
  group('SubscriptionEntitlementSnapshot', () {
    for (final version in [2, 3]) {
      test('schema v$version nested canonical limits remain finite', () {
        final snapshot = SubscriptionEntitlementSnapshot.fromSubscriptionMap({
          'entitlementSnapshot': _growthSnapshot(version),
        });

        expect(snapshot.sourceSchemaVersion, version);
        expect(snapshot.schemaVersion, 3);
        expect(snapshot.planVersion, 4);
        expect(snapshot.maxActiveStudents, 250);
        expect(snapshot.maxTotalSeats, 150);
        expect(snapshot.maxRooms, 3);
        expect(snapshot.maxDevices, 3);
        expect(snapshot.maxExpenseEntriesPerMonth, 600);
        expect(snapshot.limits.activeStudents.unlimited, isFalse);
        expect(snapshot.limits.activeStudents.allows(250, 1), isFalse);
        expect(snapshot.limits.totalSeats.allows(150, 1), isFalse);
        expect(snapshot.limits.rooms.allows(3, 1), isFalse);
        expect(snapshot.limits.devices.allows(3, 1), isFalse);
        expect(snapshot.legacyNormalizedFields, isEmpty);
        expect(snapshot.featureFlags['reports'], isTrue);
        expect(snapshot.endDate, DateTime.utc(2026, 11, 10));
      });
    }

    test('schema v2 genuine flat legacy limits preserve finite and zero values',
        () {
      final snapshot = SubscriptionEntitlementSnapshot.fromMap({
        ..._planData(name: 'Legacy Growth', planVersion: 4, students: 250),
        'planId': 'growth',
        'maxTotalSeats': 150,
        'maxRooms': 3,
        'maxDevices': 3,
        'maxExpenseEntriesPerMonth': 0,
      });

      expect(snapshot.sourceSchemaVersion, 2);
      expect(snapshot.maxActiveStudents, 250);
      expect(snapshot.maxTotalSeats, 150);
      expect(snapshot.maxRooms, 3);
      expect(snapshot.maxDevices, 3);
      expect(snapshot.limits.expenseEntriesPerMonth.unlimited, isTrue);
      expect(snapshot.legacyNormalizedFields,
          contains('maxExpenseEntriesPerMonth:nonPositive->unlimited'));
    });

    test('schema v2 direct canonical snapshot uses the same strict parser', () {
      final snapshot = SubscriptionEntitlementSnapshot.fromSubscriptionMap(
        _growthSnapshot(2),
      );
      expect(snapshot.maxActiveStudents, 250);
      expect(snapshot.sourceSchemaVersion, 2);
    });

    test('schema v2 honors explicit canonical Unlimited, not inferred values',
        () {
      final map = _growthSnapshot(2);
      (map['limits'] as Map)['activeStudents'] =
          {'unlimited': true, 'value': 0};
      final snapshot = SubscriptionEntitlementSnapshot.fromMap(map);
      expect(snapshot.limits.activeStudents.unlimited, isTrue);
      expect(snapshot.maxDevices, 3);
      expect(snapshot.legacyNormalizedFields, isEmpty);
    });

    for (final badLimits in [null, [], <String, dynamic>{}]) {
      test('schema v2 malformed limits $badLimits never use legacy fallback',
          () {
        expect(
          () => SubscriptionEntitlementSnapshot.fromMap({
            ..._growthSnapshot(2),
            'limits': badLimits,
            'maxActiveStudents': 0,
            'maxDevices': 0,
          }),
          throwsA(isA<EntitlementException>()),
        );
      });
    }

    for (final badLimit in [
      null,
      {'unlimited': false, 'value': 0},
      {'unlimited': false, 'value': -1},
      {'value': 250},
      {'unlimited': false, 'value': '250'},
    ]) {
      test('schema v2 malformed student limit $badLimit fails closed', () {
        final map = _growthSnapshot(2);
        (map['limits'] as Map)['activeStudents'] = badLimit;
        expect(
          () => SubscriptionEntitlementSnapshot.fromMap(map),
          throwsA(isA<EntitlementException>()),
        );
      });
    }

    test('missing paid-plan limits are not synthesized as Unlimited', () {
      final map = _growthSnapshot(2)..remove('limits');
      expect(
        () => SubscriptionEntitlementSnapshot.fromMap(map),
        throwsA(isA<SubscriptionEntitlementUnavailableException>()),
      );
    });

    test('future schema is rejected for nested and direct snapshots', () {
      for (final map in [
        _growthSnapshot(4),
        {'entitlementSnapshot': _growthSnapshot(4)},
      ]) {
        expect(
          () => SubscriptionEntitlementSnapshot.fromSubscriptionMap(map),
          throwsA(isA<EntitlementSchemaUnsupportedException>()),
        );
      }
    });

    test('malformed nested snapshot cannot fall back to outer legacy limits',
        () {
      expect(
        () => SubscriptionEntitlementSnapshot.fromSubscriptionMap({
          'entitlementSnapshot': [],
          'planId': 'growth',
          'studentLimit': 0,
        }),
        throwsA(isA<SubscriptionEntitlementUnavailableException>()),
      );
    });

    test(
        'old subscription document without nested snapshot deserializes safely',
        () {
      final snapshot = SubscriptionEntitlementSnapshot.fromSubscriptionMap({
        'planId': 'basic',
        'planName': 'Basic',
        'status': 'active',
        'billingCycle': 'monthly',
        'studentLimit': 120,
        'deviceLimit': 2,
        'features': {'reports': true},
      });

      expect(snapshot.planId, 'basic');
      expect(snapshot.planName, 'Basic');
      expect(snapshot.schemaVersion, 3);
      expect(snapshot.sourceSchemaVersion, 1);
      expect(snapshot.planVersion, 1);
      expect(snapshot.maxActiveStudents, 120);
      expect(snapshot.maxDevices, 2);
      expect(snapshot.maxSeatsPerRoom, 200);
      expect(snapshot.featureFlags['reports'], true);
    });

    test('snapshot serializes and deserializes entitlement fields', () {
      final startDate = DateTime(2026, 7, 1);
      final endDate = DateTime(2026, 8, 1);
      final snapshot = SubscriptionEntitlementSnapshot(
        planId: 'standard',
        planName: 'Standard',
        schemaVersion: 2,
        planVersion: 4,
        status: 'active',
        billingCycle: 'monthly',
        startDate: startDate,
        endDate: endDate,
        trialDays: 0,
        maxActiveStudents: 200,
        maxRooms: 4,
        maxTotalSeats: 250,
        maxDevices: 3,
        maxShifts: 6,
        maxExpenseEntriesPerMonth: 300,
        maxFeePaymentsPerMonth: 600,
        maxSeatsPerRoom: 80,
        maxSeatCreatePerOperation: 40,
        featureFlags: const {'reports': true, 'backup': true},
        fairUse: const {'maxSeatCreatePerOperation': 40},
        createdAt: startDate,
        updatedAt: startDate,
      );

      final restored = SubscriptionEntitlementSnapshot.fromMap(
        snapshot.toMap(),
      );

      expect(restored, snapshot);
      expect(restored.endDate, endDate);
      expect(restored.featureFlags['backup'], true);
    });

    test('upgrade creates a new snapshot from the purchased plan version', () {
      final oldPlan = _planData(name: 'Basic', planVersion: 1, students: 120);
      final newPlan = _planData(name: 'Premium', planVersion: 2, students: 500);

      final oldSnapshot = SubscriptionEntitlementSnapshotMapper.forWrite(
        planId: 'basic',
        planData: oldPlan,
        status: 'active',
        billingCycle: 'monthly',
        startDate: DateTime(2026, 7, 1),
        endDate: DateTime(2026, 8, 1),
      );
      final upgradedSnapshot = SubscriptionEntitlementSnapshotMapper.forWrite(
        planId: 'premium',
        planData: newPlan,
        status: 'active',
        billingCycle: 'yearly',
        startDate: DateTime(2026, 7, 10),
        endDate: DateTime(2027, 7, 10),
      );

      expect(oldSnapshot['planId'], 'basic');
      expect(upgradedSnapshot['planId'], 'premium');
      expect(upgradedSnapshot['planVersion'], 2);
      expect(
        ((upgradedSnapshot['limits'] as Map)['activeStudents'] as Map)['value'],
        500,
      );
    });

    test('downgrade creates a new snapshot from the downgraded plan', () {
      final downgradedSnapshot = SubscriptionEntitlementSnapshotMapper.forWrite(
        planId: 'basic',
        planData: _planData(name: 'Basic', planVersion: 3, students: 80),
        status: 'active',
        billingCycle: 'monthly',
        startDate: DateTime(2026, 7, 1),
        endDate: DateTime(2026, 8, 1),
      );

      expect(downgradedSnapshot['planName'], 'Basic');
      expect(downgradedSnapshot['planVersion'], 3);
      expect(
        ((downgradedSnapshot['limits'] as Map)['activeStudents']
            as Map)['value'],
        80,
      );
    });

    test('renewal creates a fresh snapshot for the renewed term', () {
      final renewedSnapshot = SubscriptionEntitlementSnapshotMapper.forWrite(
        planId: 'standard',
        planData: _planData(name: 'Standard', planVersion: 5, students: 250),
        status: 'active',
        billingCycle: 'sixMonths',
        startDate: DateTime(2026, 7, 1),
        endDate: DateTime(2027, 1, 1),
      );

      expect(renewedSnapshot['billingCycle'], 'sixMonths');
      expect(renewedSnapshot['planVersion'], 5);
      expect(renewedSnapshot['endDate'], isA<Timestamp>());
    });

    test('plan edit does not mutate an existing entitlement snapshot', () {
      final planData =
          _planData(name: 'Standard', planVersion: 1, students: 200);
      final existingSnapshot = SubscriptionEntitlementSnapshotMapper.forWrite(
        planId: 'standard',
        planData: planData,
        status: 'active',
        billingCycle: 'monthly',
        startDate: DateTime(2026, 7, 1),
        endDate: DateTime(2026, 8, 1),
      );

      planData['planVersion'] = 2;
      planData['maxActiveStudents'] = 300;

      expect(existingSnapshot['planVersion'], 1);
      expect(
        ((existingSnapshot['limits'] as Map)['activeStudents'] as Map)['value'],
        200,
      );
    });
  });
}

Map<String, dynamic> _growthSnapshot(int schemaVersion) => {
      'schemaVersion': schemaVersion,
      'planId': 'growth',
      'planName': 'Growth Plan',
      'planType': 'paid',
      'planVersion': 4,
      'status': 'active',
      'billingCycle': 'monthly',
      'startDate': DateTime.utc(2026, 10, 10),
      'endDate': DateTime.utc(2026, 11, 10),
      'trialDays': 0,
      'limits': <String, dynamic>{
        for (final entry in const {
          'activeStudents': 250,
          'totalSeats': 150,
          'rooms': 3,
          'devices': 3,
          'expenseEntriesPerMonth': 600,
          'shifts': 6,
          'feePaymentsPerMonth': 600,
          'maxSeatsPerRoom': 150,
          'maxSeatCreatePerOperation': 50,
        }.entries)
          entry.key: {'unlimited': false, 'value': entry.value},
      },
      'features': {'reports': true},
    };

Map<String, dynamic> _planData({
  required String name,
  required int planVersion,
  required int students,
}) {
  return {
    'name': name,
    'schemaVersion': 2,
    'planVersion': planVersion,
    'maxActiveStudents': students,
    'maxRooms': 4,
    'maxTotalSeats': 250,
    'maxDevices': 3,
    'maxShifts': 5,
    'maxExpenseEntriesPerMonth': 100,
    'maxFeePaymentsPerMonth': 300,
    'maxSeatsPerRoom': 80,
    'maxSeatCreatePerOperation': 40,
    'features': {
      'reports': true,
      'pdfExport': true,
    },
    'trialDays': 0,
  };
}
