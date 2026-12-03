import 'package:flutter_test/flutter_test.dart';
import 'package:my123/services/friendly_error_message.dart';
import 'package:my123/services/signup_bootstrap_exception.dart';

void main() {
  test('permission denied setup error keeps a precise setup message', () {
    const error = SignupBootstrapException(
      failingMethod: 'LocalSubscriptionCacheService._syncTrustedServerTime',
      firestorePath: 'users/u1/internal/trusted_time',
      plugin: 'cloud_firestore',
      code: 'permission-denied',
      originalMessage: 'Missing or insufficient permissions.',
      message:
          'Setup could not be confirmed because Firestore permission was denied.',
    );

    expect(
      friendlyErrorMessage(error),
      'Setup could not be confirmed because Firestore permission was denied.',
    );
    expect(error.diagnosticMessage,
        contains('path=users/u1/internal/trusted_time'));
    expect(error.diagnosticMessage, contains('code=permission-denied'));
  });
}
