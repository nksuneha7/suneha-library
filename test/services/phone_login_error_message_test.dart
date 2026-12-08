import 'dart:async';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my123/services/friendly_error_message.dart';

class TestFunctionsException extends FirebaseFunctionsException {
  TestFunctionsException({
    required super.code,
    required super.message,
    super.details,
  });
}

void main() {
  test('phone credential failure remains generic', () {
    final message = friendlyErrorMessage(
      FirebaseAuthException(
        code: 'invalid-phone-credential',
        message: 'Internal detail must not be shown.',
      ),
    );

    expect(message, 'Invalid phone number or password.');
    expect(message, isNot(contains('Internal detail')));
  });

  test('duplicate phone function error gets the phone-specific message', () {
    final message = friendlyErrorMessage(
      TestFunctionsException(
        code: 'already-exists',
        message: 'This phone number is already linked to another account.',
      ),
      fallback: 'Profile update failed.',
    );

    expect(
      message,
      'This phone number is already linked to another account.',
    );
  });

  test('blocked account function details get the blocked-owner message', () {
    final message = friendlyErrorMessage(
      TestFunctionsException(
        code: 'permission-denied',
        message: 'Permission denied.',
        details: const {'reason': 'account-blocked'},
      ),
      fallback: 'Profile update failed.',
    );

    expect(message, 'Your account is blocked. Please contact support.');
  });

  test('unrelated already-exists error keeps the generic mapping', () {
    final message = friendlyErrorMessage(
      FirebaseException(
        plugin: 'test',
        code: 'already-exists',
        message: 'This document already exists.',
      ),
    );

    expect(message, 'This record already exists.');
  });

  test('library ID already-exists preserves actionable server message', () {
    final message = friendlyErrorMessage(
      TestFunctionsException(
        code: 'already-exists',
        message: 'This Library ID is already in use by another library.',
      ),
    );

    expect(message, 'This Library ID is already in use by another library.');
  });

  test('unrelated permission-denied error keeps the generic mapping', () {
    final message = friendlyErrorMessage(
      FirebaseException(
        plugin: 'test',
        code: 'permission-denied',
        message: 'Missing or insufficient permissions.',
      ),
    );

    expect(message, 'You do not have permission to perform this action.');
  });

  test('timeout exception shows friendly timeout message', () {
    final message = friendlyErrorMessage(
      TimeoutException('Request timed out'),
    );

    expect(message, 'Request timed out. Please try again.');
  });
}
