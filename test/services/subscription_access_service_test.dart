import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my123/services/subscription_access_service.dart';

void main() {
  final expiry = DateTime.utc(2026, 7, 28);
  final data = {
    'status': 'active',
    'planName': 'Basic',
    'endDate': Timestamp.fromDate(expiry),
  };

  test('phone clock moved forward cannot prematurely expire access', () {
    final state = SubscriptionAccessState.fromMap(
      data,
      trustedNowUtc: DateTime.utc(2026, 7, 27),
    );

    expect(state.hasActiveAccess, isTrue);
    expect(state.isReadOnly, isFalse);
  });

  test('phone clock moved backward cannot extend expired access', () {
    final state = SubscriptionAccessState.fromMap(
      data,
      trustedNowUtc: DateTime.utc(2026, 7, 29),
    );

    expect(state.hasActiveAccess, isFalse);
    expect(state.isReadOnly, isTrue);
  });

  test('unverified time is read-only without claiming expired status', () {
    final state = SubscriptionAccessState.fromMap(
      data,
      trustedNowUtc: null,
    );

    expect(state.status, 'active');
    expect(state.isTimeVerified, isFalse);
    expect(state.hasActiveAccess, isFalse);
    expect(state.isReadOnly, isTrue);
  });
}
