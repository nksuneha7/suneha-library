import 'package:flutter_test/flutter_test.dart';
import 'package:my123/services/student_code_service.dart';

void main() {
  test('formats Student Codes with at least four digits', () {
    expect(StudentCodeService.format(1), 'STD-0001');
    expect(StudentCodeService.format(42), 'STD-0042');
    expect(StudentCodeService.format(10000), 'STD-10000');
  });

  test('separate library counters can both allocate STD-0001', () {
    final firstLibrary = StudentCodeService.next(0);
    final secondLibrary = StudentCodeService.next(0);
    expect(firstLibrary.code, 'STD-0001');
    expect(secondLibrary.code, 'STD-0001');
  });

  test('deleted numbers remain consumed because allocation only increments', () {
    expect(StudentCodeService.next(9).code, 'STD-0010');
    expect(StudentCodeService.next(10).code, 'STD-0011');
  });

  test('existing transaction counter skips historical bootstrap reads',
      () async {
    var scans = 0;
    final code = await StudentCodeService.nextFromCounter(
      lastNumber: 9,
      resolveInitialCounter: () async {
        scans++;
        return 100;
      },
    );
    expect(code.code, 'STD-0010');
    expect(scans, 0);
  });

  test('missing counter reconciles history before allocating', () async {
    var scans = 0;
    final code = await StudentCodeService.nextFromCounter(
      lastNumber: null,
      resolveInitialCounter: () async {
        scans++;
        return 12;
      },
    );
    expect(code.code, 'STD-0013');
    expect(scans, 1);
  });

  test(
      'transaction retry uses its newly read counter instead of stale allocation',
      () async {
    Future<int> noBootstrap() async => throw StateError('unexpected scan');
    final first = await StudentCodeService.nextFromCounter(
      lastNumber: 9,
      resolveInitialCounter: noBootstrap,
    );
    final retried = await StudentCodeService.nextFromCounter(
      lastNumber: 10,
      resolveInitialCounter: noBootstrap,
    );
    expect(first.code, 'STD-0010');
    expect(retried.code, 'STD-0011');
  });

  test('missing-counter migration or offline failure prevents allocation',
      () async {
    for (final error in [
      const StudentCodeMigrationRequiredException(),
      const StudentCodeOnlineRequiredException(),
    ]) {
      await expectLater(
        StudentCodeService.nextFromCounter(
          lastNumber: null,
          resolveInitialCounter: () async => throw error,
        ),
        throwsA(same(error)),
      );
    }
  });
}
