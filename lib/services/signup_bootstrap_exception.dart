import 'package:cloud_firestore/cloud_firestore.dart';

class SignupBootstrapException implements Exception {
  const SignupBootstrapException({
    required this.failingMethod,
    required this.message,
    this.firestorePath,
    this.plugin,
    this.code,
    this.originalMessage,
  });

  factory SignupBootstrapException.fromFirebase({
    required String failingMethod,
    required FirebaseException error,
    String? firestorePath,
  }) {
    return SignupBootstrapException(
      failingMethod: failingMethod,
      firestorePath: firestorePath,
      plugin: error.plugin,
      code: error.code,
      originalMessage: error.message,
      message: _messageForFirebaseCode(error.code),
    );
  }

  final String failingMethod;
  final String message;
  final String? firestorePath;
  final String? plugin;
  final String? code;
  final String? originalMessage;

  String get diagnosticMessage {
    final details = <String>[
      'method=$failingMethod',
      if (firestorePath != null) 'path=$firestorePath',
      if (plugin != null) 'plugin=$plugin',
      if (code != null) 'code=$code',
      if (originalMessage != null && originalMessage!.trim().isNotEmpty)
        'message=$originalMessage',
    ];
    return '$message (${details.join(', ')})';
  }

  @override
  String toString() => diagnosticMessage;
}

String _messageForFirebaseCode(String code) {
  switch (code) {
    case 'permission-denied':
      return 'Setup could not be confirmed because Firestore permission was denied.';
    case 'unauthenticated':
      return 'Setup could not be confirmed because the login session expired.';
    case 'unavailable':
      return 'Setup could not be confirmed because the service is temporarily unavailable.';
    case 'failed-precondition':
      return 'Setup could not be confirmed because a required Firestore condition failed.';
    default:
      return 'Setup could not be confirmed. Please try again.';
  }
}
