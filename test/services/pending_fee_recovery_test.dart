import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:my123/services/pending_fee_submission.dart';
import 'package:my123/services/pending_fee_submission_store.dart';

void main() {
  test('force-close before Firestore reuses identity after reconstruction',
      () async {
    final memory = _MemoryValue();
    final first = PendingFeeSubmissionService(store: _MemoryStore(memory));
    final prepared = await _prepare(first);

    final reconstructed =
        PendingFeeSubmissionService(store: _MemoryStore(memory));
    final retried = await _prepare(reconstructed);

    expect(retried.paymentId, prepared.paymentId);
  });

  test('malformed JSON fails safely and remains available for recovery',
      () async {
    final memory = _MemoryValue()..value = '{not-json';
    final service = PendingFeeSubmissionService(store: _MemoryStore(memory));

    await expectLater(
      service.read(
        ownerUid: 'owner-1',
        libraryId: 'default_library',
        studentId: 'student-1',
      ),
      throwsA(isA<PendingFeeSubmissionStorageException>()),
    );
    expect(memory.value, '{not-json');
  });

  test('schema mismatch fails safely without clearing stored data', () async {
    final raw = jsonEncode({
      'schemaVersion': 999,
      'submissions': <String, dynamic>{},
    });
    final memory = _MemoryValue()..value = raw;
    final service = PendingFeeSubmissionService(store: _MemoryStore(memory));

    await expectLater(
      service.read(
        ownerUid: 'owner-1',
        libraryId: 'default_library',
        studentId: 'student-1',
      ),
      throwsA(isA<PendingFeeSubmissionStorageException>()),
    );
    expect(memory.value, raw);
  });

  test('missing fields and invalid paymentId fail safely', () async {
    Future<void> expectInvalid(Map<String, dynamic> submission) async {
      final key = PendingFeeSubmissionService.scopeKey(
        'owner-1',
        'default_library',
        'student-1',
      );
      final memory = _MemoryValue()
        ..value = jsonEncode({
          'schemaVersion': pendingFeeSubmissionSchemaVersion,
          'submissions': {key: submission},
        });
      final service = PendingFeeSubmissionService(store: _MemoryStore(memory));
      await expectLater(
        service.read(
          ownerUid: 'owner-1',
          libraryId: 'default_library',
          studentId: 'student-1',
        ),
        throwsA(isA<PendingFeeSubmissionStorageException>()),
      );
    }

    await expectInvalid({'schemaVersion': pendingFeeSubmissionSchemaVersion});
    await expectInvalid({
      ..._validSubmissionMap(),
      'paymentId': 'invalid/id',
    });
  });

  test('scope-key mismatch cannot leak a submission across owners', () async {
    final wrongKey = PendingFeeSubmissionService.scopeKey(
      'owner-2',
      'default_library',
      'student-1',
    );
    final memory = _MemoryValue()
      ..value = jsonEncode({
        'schemaVersion': pendingFeeSubmissionSchemaVersion,
        'submissions': {wrongKey: _validSubmissionMap()},
      });
    final service = PendingFeeSubmissionService(store: _MemoryStore(memory));

    await expectLater(
      service.read(
        ownerUid: 'owner-2',
        libraryId: 'default_library',
        studentId: 'student-1',
      ),
      throwsA(isA<PendingFeeSubmissionStorageException>()),
    );
  });

  test('owners, libraries, and students have isolated pending identities',
      () async {
    final service =
        PendingFeeSubmissionService(store: _MemoryStore(_MemoryValue()));
    final first = await _prepare(service);
    final differentOwner = await _prepare(service, ownerUid: 'owner-2');
    final differentLibrary = await _prepare(service, libraryId: 'library-2');
    final differentStudent = await _prepare(service, studentId: 'student-2');

    expect(
      {
        first.paymentId,
        differentOwner.paymentId,
        differentLibrary.paymentId,
        differentStudent.paymentId,
      },
      hasLength(4),
    );
  });

  test('different-owner cleanup cannot remove original owner pending state',
      () async {
    final service =
        PendingFeeSubmissionService(store: _MemoryStore(_MemoryValue()));
    final original = await _prepare(service);
    final otherOwner = await _prepare(service, ownerUid: 'owner-2');

    await service.remove(
      ownerUid: 'owner-2',
      libraryId: 'default_library',
      studentId: 'student-1',
      paymentId: otherOwner.paymentId,
    );
    expect(
      (await service.read(
        ownerUid: 'owner-1',
        libraryId: 'default_library',
        studentId: 'student-1',
      ))
          ?.paymentId,
      original.paymentId,
    );
  });
}

Future<PendingFeeSubmission> _prepare(
  PendingFeeSubmissionService service, {
  String ownerUid = 'owner-1',
  String libraryId = 'default_library',
  String studentId = 'student-1',
}) {
  return service.prepare(
    ownerUid: ownerUid,
    libraryId: libraryId,
    studentId: studentId,
    requestedCashAmount: 500,
    requestedWalletAmount: 25,
    allowAdvance: false,
  );
}

Map<String, dynamic> _validSubmissionMap() => {
      'ownerUid': 'owner-1',
      'libraryId': 'default_library',
      'studentId': 'student-1',
      'paymentId': 'ABCDEFGHIJKLMNOPQRST',
      'requestedCashAmount': 500,
      'requestedWalletAmount': 25,
      'allowAdvance': false,
      'createdAt': DateTime.utc(2026, 7, 20).toIso8601String(),
      'schemaVersion': pendingFeeSubmissionSchemaVersion,
    };

class _MemoryValue {
  String? value;
}

class _MemoryStore extends PendingFeeSubmissionStore {
  _MemoryStore(this.memory);

  final _MemoryValue memory;

  @override
  Future<String?> read() async => memory.value;

  @override
  Future<void> write(String value) async {
    memory.value = value;
  }

  @override
  Future<void> clear() async {
    memory.value = null;
  }
}
