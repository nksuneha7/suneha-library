import 'dart:convert';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my123/services/shift_fee_service.dart';

void main() {
  test('transient Firestore failures remain resumable', () {
    for (final code in const [
      'aborted',
      'cancelled',
      'deadline-exceeded',
      'internal',
      'resource-exhausted',
      'unavailable',
      'unknown',
    ]) {
      expect(
        isRetryableShiftFeeFailure(
          FirebaseException(plugin: 'cloud_firestore', code: code),
        ),
        isTrue,
        reason: code,
      );
    }
  });

  test('permission and validation failures do not stay processing', () {
    for (final code in const [
      'permission-denied',
      'failed-precondition',
      'invalid-argument',
      'not-found',
    ]) {
      expect(
        isRetryableShiftFeeFailure(
          FirebaseException(plugin: 'cloud_firestore', code: code),
        ),
        isFalse,
        reason: code,
      );
    }
    expect(isRetryableShiftFeeFailure(StateError('bad state')), isFalse);
  });

  test('new operation writes canonical ownership and timestamps', () {
    final timestamp = Object();
    final fields = buildShiftFeeOperationWriteFields(
      operationFields: const {
        'operationId': 'new-operation',
        'status': 'preparing',
      },
      serverTimestamp: timestamp,
      documentExists: false,
      ownerUid: 'owner-a',
      libraryId: 'default_library',
    );

    expect(fields['ownerUid'], 'owner-a');
    expect(fields['libraryId'], 'default_library');
    expect(fields['createdAt'], same(timestamp));
    expect(fields['updatedAt'], same(timestamp));
  });

  test('reused operation never rewrites protected identity or createdAt', () {
    final timestamp = Object();
    final fields = buildShiftFeeOperationWriteFields(
      operationFields: const {
        'operationId': 'replacement-operation',
        'ownerUid': 'malformed-owner-input',
        'libraryId': 'malformed-library-input',
        'createdAt': 'replacement-created-at',
        'updatedAt': 'replacement-updated-at',
        'status': 'preparing',
      },
      serverTimestamp: timestamp,
      documentExists: true,
      ownerUid: 'owner-a',
      libraryId: 'default_library',
    );

    expect(fields, isNot(contains('ownerUid')));
    expect(fields, isNot(contains('libraryId')));
    expect(fields, isNot(contains('createdAt')));
    expect(fields['updatedAt'], same(timestamp));
    expect(fields['operationId'], 'replacement-operation');
    expect(fields['status'], 'preparing');
  });

  test('required Shift student index exists exactly once', () {
    final decoded = jsonDecode(
      File('firestore.indexes.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    final indexes = decoded['indexes'] as List<dynamic>;
    final matches = indexes.where((value) {
      final index = value as Map<String, dynamic>;
      final fields = (index['fields'] as List<dynamic>)
          .map((field) => field as Map<String, dynamic>)
          .toList();
      return index['collectionGroup'] == 'students' &&
          index['queryScope'] == 'COLLECTION' &&
          fields.length == 3 &&
          fields[0]['fieldPath'] == 'shiftId' &&
          fields[0]['order'] == 'ASCENDING' &&
          fields[1]['fieldPath'] == 'isDeleted' &&
          fields[1]['order'] == 'ASCENDING' &&
          fields[2]['fieldPath'] == 'studentNameLower' &&
          fields[2]['order'] == 'ASCENDING';
    });

    expect(matches, hasLength(1));
  });

  test('missing-index presentation and diagnostic never expose raw details',
      () {
    final error = FirebaseException(
      plugin: 'cloud_firestore',
      code: 'failed-precondition',
      message: 'The query requires an index. Create it at '
          'https://console.firebase.google.com/project/my123-99994/'
          'firestore/indexes?create_composite=secret-index-token',
    );

    final presentation = presentShiftStudentLoadFailure(error);
    final diagnostic = safeShiftStudentLoadDiagnostic(error);

    expect(presentation.title, 'Student list unavailable');
    expect(
      presentation.message,
      'The student list needs a database setup update. Please try again '
      'after the update is completed.',
    );
    expect(presentation.supportCode, shiftStudentIndexRequiredCode);
    expect(diagnostic, contains(shiftStudentIndexRequiredCode));
    expect(diagnostic, isNot(contains('firebase.google.com')));
    expect(diagnostic, isNot(contains('my123-99994')));
    expect(diagnostic, isNot(contains('secret-index-token')));
    expect(diagnostic, isNot(contains(error.message!)));
  });
}
