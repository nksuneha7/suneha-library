import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:my123/services/student_entitlement_service.dart';

void main() {
  const reservation = StudentCreationReservation(
    studentId: 'student-1',
    token: 'token-1',
    expiresAtMillis: 1800000000000,
  );

  test(
      'executeWithReservedCreationSlot returns immediately on success while releasing in background',
      () async {
    final releaseCompleter = Completer<void>();
    var releasedToken = '';

    final result = await StudentEntitlementService.executeWithReservedCreationSlot(
      reserve: () async => reservation,
      release: (value) {
        releasedToken = value.token;
        return releaseCompleter.future;
      },
      operation: () async => 'saved-ok',
    );

    expect(result, 'saved-ok');
    expect(releasedToken, 'token-1');
    expect(releaseCompleter.isCompleted, isFalse);

    releaseCompleter.complete();
    await Future<void>.delayed(Duration.zero);
  });

  test('background release error on success is swallowed safely', () async {
    final releaseCompleter = Completer<void>();

    final result = await StudentEntitlementService.executeWithReservedCreationSlot(
      reserve: () async => reservation,
      release: (_) => releaseCompleter.future,
      operation: () async => 42,
    );

    expect(result, 42);
    releaseCompleter.completeError(StateError('transient release failure'));
    await Future<void>.delayed(Duration.zero);
  });

  test(
      'executeWithReservedCreationSlot awaits release before rethrowing on save failure',
      () async {
    final releaseCompleter = Completer<void>();
    var releaseCalled = false;
    var saveFinished = false;

    final future = StudentEntitlementService.executeWithReservedCreationSlot(
      reserve: () async => reservation,
      release: (_) {
        releaseCalled = true;
        return releaseCompleter.future;
      },
      operation: () async => throw StateError('save failed'),
    ).whenComplete(() {
      saveFinished = true;
    });

    await Future<void>.delayed(Duration.zero);
    expect(releaseCalled, isTrue);
    expect(saveFinished, isFalse);

    final expectation = expectLater(future, throwsStateError);
    releaseCompleter.complete();
    await expectation;
  });

  test('failed release on save error preserves original save exception',
      () async {
    final future = StudentEntitlementService.executeWithReservedCreationSlot(
      reserve: () async => reservation,
      release: (_) async => throw Exception('cleanup unavailable'),
      operation: () async => throw const StudentEntitlementException(
        'seat conflict',
        code: 'aborted',
      ),
    );

    await expectLater(
      future,
      throwsA(
        isA<StudentEntitlementException>()
            .having((e) => e.message, 'message', 'seat conflict'),
      ),
    );
  });

  test('hung release on save error respects bounded timeout', () async {
    final neverEndingRelease = Completer<void>();

    final future = StudentEntitlementService.executeWithReservedCreationSlot(
      reserve: () async => reservation,
      release: (_) => neverEndingRelease.future,
      operation: () async => throw StateError('save failed'),
      failureReleaseTimeout: const Duration(milliseconds: 20),
    );

    await expectLater(future, throwsStateError);
  });
}
