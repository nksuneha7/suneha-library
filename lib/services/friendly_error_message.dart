import 'dart:async';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';

import 'signup_bootstrap_exception.dart';

String friendlyErrorMessage(
  Object? error, {
  String fallback = 'Something went wrong. Please try again.',
}) {
  if (error == null) return fallback;

  if (error is TimeoutException) {
    return 'Request timed out. Please try again.';
  }

  if (error is FirebaseAuthException) {
    return _authMessage(error, fallback);
  }

  if (error is FirebaseException) {
    return _firebaseMessage(error, fallback);
  }
  if (error is SignupBootstrapException) {
    return error.message;
  }

  var text = error.toString().trim();
  text = text.replaceFirst(RegExp(r'^Exception:\s*'), '');
  text = text.replaceFirst(RegExp(r'^\[[^\]]+\]\s*'), '');
  text = text.replaceAll(RegExp(r'\s+'), ' ').trim();

  if (text.isEmpty) return fallback;
  if (text.contains('permission-denied') ||
      text.contains('Missing or insufficient permissions')) {
    return 'You do not have permission to perform this action.';
  }
  if (text.contains('Subscription expired')) {
    return 'Subscription expired. Please renew your plan.';
  }
  if (text.contains('Subscription validation is required')) {
    return 'Subscription validation is required. Please check your internet connection and try again.';
  }
  if (text.toLowerCase().contains('network')) {
    return 'Network problem. Please check your internet connection.';
  }
  return text;
}

String _authMessage(FirebaseAuthException error, String fallback) {
  switch (error.code) {
    case 'email-already-in-use':
      return 'This email is already in use.';
    case 'phone-already-in-use':
      return 'This phone number is already in use.';
    case 'userid-already-in-use':
      return 'This username is already in use.';
    case 'invalid-email':
      return 'Please enter a valid email address.';
    case 'weak-password':
      return 'Password is too weak.';
    case 'wrong-password':
    case 'invalid-credential':
      return 'The email or password is incorrect.';
    case 'invalid-phone-credential':
      return 'Invalid phone number or password.';
    case 'user-not-found':
      return 'No account was found for this email, phone, or username.';
    case 'too-many-requests':
      return 'Too many attempts. Please try again later.';
    case 'network-request-failed':
      return 'Network problem. Please check your internet connection.';
    case 'requires-recent-login':
      return 'Please log in again to continue.';
    case 'empty-login':
      return 'Please enter your email, phone, or username.';
    case 'not-logged-in':
      return 'Please log in to continue.';
    default:
      return error.message?.trim().isNotEmpty == true
          ? friendlyErrorMessage(error.message, fallback: fallback)
          : fallback;
  }
}

String _firebaseMessage(FirebaseException error, String fallback) {
  switch (error.code) {
    case 'permission-denied':
      if (_indicatesBlockedOwner(error)) {
        return 'Your account is blocked. Please contact support.';
      }
      return 'You do not have permission to perform this action.';
    case 'unavailable':
      return 'Service is temporarily unavailable. Please try again.';
    case 'deadline-exceeded':
      return 'Request timed out. Please try again.';
    case 'unauthenticated':
      return 'Please log in to continue.';
    case 'not-found':
      return 'The requested record was not found.';
    case 'already-exists':
      if (_indicatesPhoneAlreadyLinked(error)) {
        return 'This phone number is already linked to another account.';
      }
      if (_indicatesLibraryIdConflict(error)) {
        return error.message!.trim();
      }
      return 'This record already exists.';
    case 'resource-exhausted':
      return 'Too many requests right now. Please try again later.';
    default:
      return error.message?.trim().isNotEmpty == true
          ? friendlyErrorMessage(error.message, fallback: fallback)
          : fallback;
  }
}

bool _indicatesPhoneAlreadyLinked(FirebaseException error) {
  final evidence = _firebaseErrorEvidence(error);
  return evidence.contains('phone') &&
      evidence.contains('already linked') &&
      evidence.contains('another account');
}

bool _indicatesLibraryIdConflict(FirebaseException error) {
  final message = error.message?.trim() ?? '';
  if (message.isEmpty) return false;
  return _firebaseErrorEvidence(error).contains('library id');
}

bool _indicatesBlockedOwner(FirebaseException error) {
  final evidence = _firebaseErrorEvidence(error);
  return evidence.contains('account-blocked') ||
      (evidence.contains('account') && evidence.contains('blocked'));
}

String _firebaseErrorEvidence(FirebaseException error) {
  final details = error is FirebaseFunctionsException ? error.details : null;
  return '${error.message ?? ''} ${details ?? ''}'.toLowerCase();
}
