import 'package:flutter_test/flutter_test.dart';
import 'package:my123/screens/profile/owner_profile_model.dart';

void main() {
  test('schema v2 Growth snapshot exposes finite profile plan limits', () {
    final model = _growthProfile(_growthSnapshot());

    expect(model.planName, 'Growth Plan');
    expect(model.entitlementSource, 'subscription_snapshot');
    expect(model.maxActiveStudents, 250);
    expect(model.maxTotalSeats, 150);
    expect(model.resolvedStudentLimit?.unlimited, isFalse);
    expect(model.resolvedSeatLimit?.unlimited, isFalse);
    expect(model.roomLimit?.value, 3);
    expect(model.deviceLimit?.value, 3);
    expect(model.expenseEntryLimit?.value, 600);
    expect(model.studentUsage, 18 / 250);
    // A later edited catalog plan must not replace purchased snapshot limits.
    expect(model.resolvedStudentLimit?.value, isNot(999));
  });

  test('schema v2 invalid snapshot never falls back to unlimited catalog plan',
      () {
    for (final snapshot in [
      _growthSnapshot()..remove('limits'),
      _growthSnapshot()..['limits'] = {},
      _growthSnapshot()..['schemaVersion'] = 4,
    ]) {
      final model = _growthProfile(snapshot);
      expect(model.entitlementSource, 'invalid_subscription_snapshot');
      expect(model.resolvedStudentLimit, isNull);
      expect(model.resolvedSeatLimit, isNull);
      expect(model.roomLimit, isNull);
      expect(model.deviceLimit, isNull);
    }
  });

  test('binds real profile, subscription and usage source values', () {
    final model = OwnerProfileModel.fromSources(
      uid: 'owner-123',
      authEmail: 'owner@example.com',
      authEmailVerified: true,
      user: const {
        'ownerName': 'Asha',
        'phone': '9000000000',
        'userId': 'ASHA01',
      },
      profile: const {
        'libraryName': 'Asha Reading Room',
        'address': {'town': 'Hisar', 'state': 'Haryana'},
      },
      library: const {},
      stats: const {
        'activeStudents': 18,
        'totalSeats': 30,
        'availableSeats': 7,
      },
      subscription: const {
        'planId': 'starter',
        'planName': 'Starter',
        'status': 'active',
      },
    );

    expect(model.ownerName, 'Asha');
    expect(model.libraryName, 'Asha Reading Room');
    expect(model.email, 'owner@example.com');
    expect(model.activeStudents, 18);
    expect(model.seatsUsed, 23);
    expect(model.address, 'Hisar, Haryana');
    expect(model.isVerified, isTrue);
  });

  test('missing source values use graceful production fallbacks', () {
    final model = OwnerProfileModel.fromSources(
      uid: 'owner-123',
      authEmail: '',
      authEmailVerified: false,
      user: const {},
      profile: const {},
      library: const {},
      stats: const {},
      subscription: const {},
    );

    expect(model.displayOwnerName, 'Name not added yet');
    expect(model.displayLibraryName, 'Library name not added yet');
    expect(model.displayPhone, 'Not added yet');
    expect(model.displayEmail, 'Not added yet');
    expect(model.displayPlanName, 'No plan assigned');
    expect(model.displayUserId, 'owner-123');
    expect(model.walletAutoPayEnabled, isFalse);
    expect(model.showFeeReceiptAfterPayment, isTrue);
  });

  test('fee receipt preference is read from library and defaults to true', () {
    final disabled = OwnerProfileModel.fromSources(
      uid: 'owner-123',
      authEmail: '',
      authEmailVerified: false,
      user: const {},
      profile: const {},
      library: const {'showFeeReceiptAfterPayment': false},
      stats: const {},
      subscription: const {},
    );

    expect(disabled.showFeeReceiptAfterPayment, isFalse);
  });

  test('wallet auto-pay is read only from the library document', () {
    final model = OwnerProfileModel.fromSources(
      uid: 'owner-123',
      authEmail: '',
      authEmailVerified: false,
      user: const {'walletAutoPayEnabled': false},
      profile: const {},
      library: const {'walletAutoPayEnabled': true},
      stats: const {},
      subscription: const {},
    );

    expect(model.walletAutoPayEnabled, isTrue);
  });

  test('immutable subscription snapshot wins over later plan data', () {
    final model = OwnerProfileModel.fromSources(
      uid: 'owner-123',
      authEmail: '',
      authEmailVerified: false,
      user: const {},
      profile: const {},
      library: const {},
      stats: const {'activeStudents': 7, 'totalSeats': 20},
      subscription: {
        'planId': 'trial-id',
        'planName': 'Changed Outer Name',
        'status': 'trial',
        'startDate': DateTime.utc(2026, 7, 1),
        'endDate': DateTime.utc(2026, 7, 8),
        'entitlementSnapshot': {
          'schemaVersion': 1,
          'planId': 'trial-id',
          'planName': 'Purchased Trial',
          'planType': 'trial',
          'status': 'trial',
          'billingCycle': 'free',
          'startDate': DateTime.utc(2026, 7, 1),
          'endDate': DateTime.utc(2026, 7, 8),
          'maxActiveStudents': 12,
          'maxTotalSeats': 40,
          'features': {'reports': true},
        },
      },
      plan: const {
        'id': 'trial-id',
        'name': 'Later Edited Plan',
        'studentLimit': 99,
        'maxTotalSeats': 99,
      },
    );

    expect(model.planName, 'Purchased Trial');
    expect(model.planType, 'trial');
    expect(model.maxActiveStudents, 12);
    expect(model.maxTotalSeats, 40);
    expect(model.planFeatures['reports'], isTrue);
    expect(model.entitlementSource, 'subscription_snapshot');
  });

  test('referenced plan is used only when subscription entitlement is absent',
      () {
    final model = OwnerProfileModel.fromSources(
      uid: 'owner-123',
      authEmail: '',
      authEmailVerified: false,
      user: const {},
      profile: const {},
      library: const {},
      stats: const {},
      subscription: {
        'planId': 'legacy-plan',
        'status': 'active',
        'startDate': DateTime.utc(2026, 7, 1),
        'endDate': DateTime.utc(2026, 8, 1),
      },
      plan: const {
        'id': 'legacy-plan',
        'name': 'Legacy Gold',
        'planType': 'paid',
        'studentLimit': 30,
        'maxTotalSeats': 50,
        'features': {'reports': true},
      },
    );

    expect(model.planName, 'Legacy Gold');
    expect(model.maxActiveStudents, 30);
    expect(model.maxTotalSeats, 50);
    expect(model.entitlementSource, 'referenced_plan');
  });

  test(
      'displayLibraryCode prioritizes libraryCode over auto-generated userId/username',
      () {
    final withDefaultOnly = OwnerProfileModel.fromSources(
      uid: 'owner-1',
      authEmail: 'o@example.com',
      authEmailVerified: true,
      user: const {'username': 'SUN00005'},
      profile: const {},
      library: const {},
      stats: const {},
      subscription: const {},
    );
    expect(withDefaultOnly.publicUserId, 'SUN00005');
    expect(withDefaultOnly.displayLibraryCode, 'SUN00005');

    final withCustomLibraryCode = OwnerProfileModel.fromSources(
      uid: 'owner-1',
      authEmail: 'o@example.com',
      authEmailVerified: true,
      user: const {'username': 'SUN00005', 'userId': 'SUN00005'},
      profile: const {},
      library: const {'libraryCode': 'APEX-LIB'},
      stats: const {},
      subscription: const {},
    );
    expect(withCustomLibraryCode.publicUserId, 'SUN00005');
    expect(withCustomLibraryCode.displayLibraryCode, 'APEX-LIB');
  });
}

OwnerProfileModel _growthProfile(Map<String, dynamic> snapshot) =>
    OwnerProfileModel.fromSources(
      uid: 'owner-growth',
      authEmail: '',
      authEmailVerified: false,
      user: const {},
      profile: const {},
      library: const {},
      stats: const {
        'activeStudents': 18,
        'totalStudents': 18,
        'totalSeats': 30,
      },
      subscription: {
        'planId': 'growth',
        'status': 'active',
        'entitlementSnapshot': snapshot,
      },
      plan: const {'id': 'growth', 'studentLimit': 999, 'maxTotalSeats': 0},
    );

Map<String, dynamic> _growthSnapshot() => {
      'schemaVersion': 2,
      'planId': 'growth',
      'planName': 'Growth Plan',
      'planType': 'paid',
      'planVersion': 1,
      'status': 'active',
      'billingCycle': 'monthly',
      'startDate': DateTime.utc(2026, 10, 10),
      'endDate': DateTime.utc(2026, 11, 10),
      'trialDays': 0,
      'limits': {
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
      'features': <String, dynamic>{},
    };
