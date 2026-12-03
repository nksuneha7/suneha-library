import 'dart:async';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/foundation.dart';

import 'student_save_timing.dart';

class StudentEntitlementException implements Exception {
  const StudentEntitlementException(
    this.message, {
    this.code = '',
  });

  final String message;
  final String code;

  @override
  String toString() => message;
}

class StudentCreationReservation {
  const StudentCreationReservation({
    required this.studentId,
    required this.token,
    required this.expiresAtMillis,
  });

  final String studentId;
  final String token;
  final int expiresAtMillis;
}

class StudentEntitlementService {
  StudentEntitlementService._();

  static final StudentEntitlementService instance =
      StudentEntitlementService._();

  final FirebaseFunctions _functions = FirebaseFunctions.instance;

  static const Duration _callableTimeout = Duration(seconds: 25);
  static const Duration _failureReleaseTimeout = Duration(seconds: 8);

  Future<StudentCreationReservation> reserveCreationSlot({
    required String studentId,
  }) async {
    final normalizedStudentId = studentId.trim();

    if (normalizedStudentId.isEmpty) {
      throw const StudentEntitlementException(
        'Student ID is required.',
      );
    }

    try {
      final callable = _functions.httpsCallable(
        'reserveStudentCreationSlot',
        options: HttpsCallableOptions(
          timeout: _callableTimeout,
        ),
      );

      final result = await callable
          .call(<String, dynamic>{
            'studentId': normalizedStudentId,
          })
          .timeout(const Duration(seconds: 28));

      final data = _resultMap(result.data);

      final returnedStudentId = (data['studentId'] ?? '').toString().trim();

      final token = (data['token'] ?? '').toString().trim();

      final rawExpiresAt = data['expiresAtMillis'];
      final expiresAtMillis = rawExpiresAt is num ? rawExpiresAt.toInt() : 0;

      if (returnedStudentId != normalizedStudentId ||
          token.isEmpty ||
          expiresAtMillis <= 0) {
        throw const StudentEntitlementException(
          'Student reservation could not be created.',
        );
      }

      return StudentCreationReservation(
        studentId: returnedStudentId,
        token: token,
        expiresAtMillis: expiresAtMillis,
      );
    } on FirebaseFunctionsException catch (error) {
      throw StudentEntitlementException(
        _functionsErrorMessage(error),
        code: error.code,
      );
    } on TimeoutException {
      throw const StudentEntitlementException(
        'Request timed out. Please try again.',
        code: 'deadline-exceeded',
      );
    } on StudentEntitlementException {
      rethrow;
    } catch (_) {
      throw const StudentEntitlementException(
        'Student could not be reserved. Please try again.',
      );
    }
  }

  Future<void> releaseCreationSlot({
    required StudentCreationReservation reservation,
  }) async {
    try {
      final callable = _functions.httpsCallable(
        'releaseStudentCreationSlot',
        options: HttpsCallableOptions(
          timeout: _callableTimeout,
        ),
      );

      await callable.call(<String, dynamic>{
        'studentId': reservation.studentId,
        'token': reservation.token,
      });
    } on FirebaseFunctionsException catch (error) {
      throw StudentEntitlementException(
        _functionsErrorMessage(error),
        code: error.code,
      );
    } on StudentEntitlementException {
      rethrow;
    } catch (_) {
      throw const StudentEntitlementException(
        'Student reservation could not be released.',
      );
    }
  }

  Future<T> runWithReservedCreationSlot<T>({
    required String studentId,
    required Future<T> Function() operation,
  }) {
    final timing = StudentSaveTiming();
    return executeWithReservedCreationSlot<T>(
      reserve: () => timing.measure(
        'limit_reservation',
        () => reserveCreationSlot(studentId: studentId),
      ),
      release: (reservation) => releaseCreationSlot(
        reservation: reservation,
      ),
      operation: operation,
      timing: timing,
    );
  }

  /// Reserves a creation slot, runs [operation], and cleans up the slot
  /// without blocking successful saves while ensuring bounded cleanup on error.
  @visibleForTesting
  static Future<T> executeWithReservedCreationSlot<T>({
    required Future<StudentCreationReservation> Function() reserve,
    required Future<void> Function(StudentCreationReservation reservation)
        release,
    required Future<T> Function() operation,
    StudentSaveTiming? timing,
    Duration failureReleaseTimeout = _failureReleaseTimeout,
  }) async {
    final reservation = await reserve();
    final activeTiming = timing ?? StudentSaveTiming();

    try {
      final result = await operation();
      // Background cleanup after commit keeps the UI fast; server expiry
      // remains the safety net if cleanup transiently fails.
      unawaited(
        activeTiming
            .measure(
              'reservation_release',
              () => Future<void>.sync(() => release(reservation)),
            )
            .catchError((Object error, StackTrace stackTrace) {
          if (kDebugMode) {
            debugPrint(
              '[student-save] phase=reservation_release failed type=${error.runtimeType}',
            );
          }
        }),
      );
      return result;
    } catch (_) {
      try {
        await activeTiming.measure(
          'reservation_release',
          () => Future<void>.sync(() => release(reservation))
              .timeout(failureReleaseTimeout),
        );
      } catch (_) {
        // Best-effort cleanup so retries are not blocked while preserving the
        // original save failure.
      }
      rethrow;
    }
  }

  Map<String, dynamic> _resultMap(dynamic value) {
    if (value is Map) {
      return value.map(
        (key, value) => MapEntry(
          key.toString(),
          value,
        ),
      );
    }

    return <String, dynamic>{};
  }

  String _functionsErrorMessage(
    FirebaseFunctionsException exception,
  ) {
    final message = exception.message?.trim() ?? '';
    final normalizedUpper = message.toUpperCase();

    if (message.isNotEmpty &&
        normalizedUpper != 'DEADLINE_EXCEEDED' &&
        normalizedUpper != 'UNAVAILABLE') {
      return message;
    }

    switch (exception.code) {
      case 'unauthenticated':
        return 'Please sign in again.';
      case 'permission-denied':
        return 'Your subscription does not allow this operation.';
      case 'failed-precondition':
        return 'Your subscription could not be verified.';
      case 'resource-exhausted':
        return 'Student limit reached.';
      case 'deadline-exceeded':
        return 'Request timed out. Please try again.';
      case 'unavailable':
        return 'Server is temporarily unavailable. Please try again.';
      default:
        return 'Student operation failed. Please try again.';
    }
  }
}
