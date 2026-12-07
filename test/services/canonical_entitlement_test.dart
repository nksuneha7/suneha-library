import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my123/services/canonical_entitlement.dart';
import 'package:my123/services/subscription_entitlement_snapshot.dart';

void main() {
  group('PlanLimit', () {
    test('finite limit allows under-limit delta and blocks over-limit delta',
        () {
      final limit = PlanLimit.finite(10);
      expect(limit.allows(7, 3), isTrue);
      expect(limit.allows(7, 4), isFalse);
      expect(limit.remaining(7), 3);
    });

    test('unlimited allows any valid projected usage', () {
      final limit = PlanLimit.unlimited();
      expect(limit.allows(1000000, 1000000), isTrue);
      expect(limit.remaining(1000000), isNull);
    });

    test('negative and zero finite values are rejected', () {
      expect(
        () => PlanLimit(unlimited: false, value: -1),
        throwsA(isA<MalformedPlanLimitException>()),
      );
      expect(
        () => PlanLimit(unlimited: false, value: 0),
        throwsA(isA<MalformedPlanLimitException>()),
      );
    });

    test('canonical serialization round-trip is deterministic', () {
      final source = PlanLimit.finite(25);
      expect(PlanLimit.fromMap(source.toMap()), source);
      expect(source.toMap(), {'unlimited': false, 'value': 25});
    });
  });

  group('legacy limit adaptation', () {
    test('studentLimit migrates and records normalization', () {
      final adapted = EntitlementLimits.fromLegacyMap({'studentLimit': 80});
      expect(adapted.limits.activeStudents, PlanLimit.finite(80));
      expect(
        adapted.normalizedFields,
        contains('studentLimit->maxActiveStudents'),
      );
    });

    test('maxActiveStudents is preferred when duplicate values agree', () {
      final adapted = EntitlementLimits.fromLegacyMap({
        'maxActiveStudents': 120,
        'studentLimit': 120.0,
      });
      expect(adapted.limits.activeStudents, PlanLimit.finite(120));
    });

    test('conflicting student fields are rejected', () {
      expect(
        () => EntitlementLimits.fromLegacyMap({
          'maxActiveStudents': 120,
          'studentLimit': 80,
        }),
        throwsA(isA<ConflictingEntitlementFieldsException>()),
      );
    });

    test('legacy deviceLimit migrates safely', () {
      final adapted = EntitlementLimits.fromLegacyMap({'deviceLimit': 2});
      expect(adapted.limits.devices, PlanLimit.finite(2));
      expect(adapted.normalizedFields, contains('deviceLimit->maxDevices'));
    });

    test('canonical fields reject conflicting flat aliases', () {
      final map = _canonicalLimits().toMap();
      expect(
        () => EntitlementLimits.fromPlanMap({
          'limits': map,
          'maxActiveStudents': 999,
        }),
        throwsA(isA<ConflictingEntitlementFieldsException>()),
      );
    });
  });

  group('canonical features', () {
    test('canonical feature parsing and serialization use canonical keys', () {
      final features = CanonicalFeatureSet.fromMap({
        'whatsapp': true,
        'reports': true,
      });
      expect(features.isEnabled(EntitlementFeature.whatsapp), isTrue);
      expect(features.isEnabled(EntitlementFeature.reports), isTrue);
      expect(
          features.toMap().keys,
          containsAll(<String>[
            'whatsapp',
            'reports',
            'exportPdf',
            'advancedAnalytics',
          ]));
      expect(features.toMap(), isNot(contains('whatsappReminder')));
    });

    test('known legacy aliases map to canonical features', () {
      final features = CanonicalFeatureSet.fromMap({
        'whatsappReminders': true,
        'canUseReports': true,
        'attendanceManagement': true,
        'canExportPdf': true,
        'analytics': true,
        'sunehaStudentApp': true,
      });
      expect(features.isEnabled(EntitlementFeature.whatsapp), isTrue);
      expect(features.isEnabled(EntitlementFeature.reports), isTrue);
      expect(features.isEnabled(EntitlementFeature.attendance), isTrue);
      expect(features.isEnabled(EntitlementFeature.exportPdf), isTrue);
      expect(features.isEnabled(EntitlementFeature.advancedAnalytics), isTrue);
      expect(features.isEnabled(EntitlementFeature.studentApp), isTrue);
    });

    test('unknown and malformed feature values stay disabled', () {
      final features = CanonicalFeatureSet.fromMap({
        'unknownPremiumFeature': true,
        'reports': 'true',
      });
      expect(features.isEnabledKey('unknownPremiumFeature'), isFalse);
      expect(features.isEnabled(EntitlementFeature.reports), isFalse);
    });

    test('conflicting canonical and alias values are rejected', () {
      expect(
        () => CanonicalFeatureSet.fromMap({
          'whatsapp': false,
          'whatsappReminder': true,
        }),
        throwsA(isA<ConflictingEntitlementFieldsException>()),
      );
    });
  });

  group('canonical snapshot', () {
    test('canonical snapshot round-trip writes no duplicate legacy fields', () {
      final snapshot = SubscriptionEntitlementSnapshot.fromMap(
        _canonicalSnapshotMap(),
      );
      final serialized = snapshot.toMap();
      final restored = SubscriptionEntitlementSnapshot.fromMap(serialized);
      expect(restored, snapshot);
      expect(serialized['schemaVersion'], 3);
      expect(serialized, isNot(contains('studentLimit')));
      expect(serialized, isNot(contains('maxActiveStudents')));
      expect(serialized, isNot(contains('featureFlags')));
    });

    test('missing canonical required field fails closed', () {
      final map = _canonicalSnapshotMap()..remove('limits');
      expect(
        () => SubscriptionEntitlementSnapshot.fromMap(map),
        throwsA(isA<SubscriptionEntitlementUnavailableException>()),
      );
    });

    test('unsupported future schema is rejected', () {
      final map = _canonicalSnapshotMap()..['schemaVersion'] = 99;
      expect(
        () => SubscriptionEntitlementSnapshot.fromMap(map),
        throwsA(isA<EntitlementSchemaUnsupportedException>()),
      );
    });

    test('legacy subscription remains readable and records adaptation', () {
      final snapshot = SubscriptionEntitlementSnapshot.fromSubscriptionMap({
        'planId': 'legacy-basic',
        'planName': 'Legacy Basic',
        'status': 'active',
        'studentLimit': 100,
        'deviceLimit': 1,
        'features': {'pdfExport': true},
      });
      expect(snapshot.schemaVersion, 3);
      expect(snapshot.sourceSchemaVersion, 1);
      expect(snapshot.limits.activeStudents, PlanLimit.finite(100));
      expect(snapshot.limits.devices, PlanLimit.finite(1));
      expect(snapshot.features.isEnabled(EntitlementFeature.exportPdf), isTrue);
      expect(snapshot.wasLegacyNormalized, isTrue);
    });
  });
}

EntitlementLimits _canonicalLimits() => EntitlementLimits(
      activeStudents: PlanLimit.finite(100),
      rooms: PlanLimit.finite(4),
      totalSeats: PlanLimit.finite(200),
      shifts: PlanLimit.finite(5),
      devices: PlanLimit.finite(2),
      expenseEntriesPerMonth: PlanLimit.finite(300),
      feePaymentsPerMonth: PlanLimit.unlimited(),
      maxSeatsPerRoom: PlanLimit.finite(100),
      maxSeatCreatePerOperation: PlanLimit.finite(50),
    );

Map<String, dynamic> _canonicalSnapshotMap() => {
      'schemaVersion': 3,
      'planVersion': 2,
      'planId': 'growth',
      'planName': 'Growth',
      'planType': 'paid',
      'status': 'active',
      'billingCycle': 'monthly',
      'startDate': Timestamp.fromDate(DateTime.utc(2026, 7, 1)),
      'endDate': Timestamp.fromDate(DateTime.utc(2026, 8, 1)),
      'trialDays': 0,
      'limits': _canonicalLimits().toMap(),
      'features': {
        'whatsapp': true,
        'reports': true,
        'attendance': false,
        'exportPdf': true,
        'exportExcel': false,
        'backup': false,
        'wallet': true,
        'advancedAnalytics': false,
        'receiptSharing': true,
        'multiDevice': true,
      },
      'fairUse': <String, dynamic>{},
    };
