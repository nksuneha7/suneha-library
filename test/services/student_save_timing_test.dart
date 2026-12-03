import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:my123/services/student_save_timing.dart';

void main() {
  test('activity does not block save completion while its write is pending',
      () async {
    final activity = Completer<void>();
    var calls = 0;
    final timing = StudentSaveTiming();

    timing.runActivity(() {
      calls++;
      return activity.future;
    });
    timing.finish();

    expect(calls, 1);
    expect(activity.isCompleted, isFalse);
    activity.complete();
    await Future<void>.delayed(Duration.zero);
  });

  test('asynchronous activity failure is handled without invalidating save',
      () async {
    final activity = Completer<void>();
    final timing = StudentSaveTiming();
    timing.runActivity(() => activity.future);
    activity.completeError(StateError('log write failed'));
    await Future<void>.delayed(Duration.zero);
  });

  test('synchronous activity failure is handled', () async {
    StudentSaveTiming().runActivity(() => throw StateError('log unavailable'));
    await Future<void>.delayed(Duration.zero);
  });

  test('measured critical save operation still awaits and propagates failure',
      () async {
    final operation = Completer<void>();
    final future =
        StudentSaveTiming().measure('transaction', () => operation.future);
    final expectation = expectLater(future, throwsStateError);
    operation.completeError(StateError('transaction failed'));
    await expectation;
  });
}
