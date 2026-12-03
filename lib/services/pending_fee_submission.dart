import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'pending_fee_submission_store.dart';

const int pendingFeeSubmissionSchemaVersion = 1;

double normalizeFeePaymentMoney(dynamic value) {
  final parsed = value is num
      ? value.toDouble()
      : double.tryParse(value?.toString() ?? '') ?? 0;
  if (!parsed.isFinite || parsed < 0) return 0;
  return double.parse(parsed.toStringAsFixed(2));
}

class PendingFeeSubmission {
  const PendingFeeSubmission({
    required this.ownerUid,
    required this.libraryId,
    required this.studentId,
    required this.paymentId,
    required this.requestedCashAmount,
    required this.requestedWalletAmount,
    required this.allowAdvance,
    required this.createdAt,
    this.schemaVersion = pendingFeeSubmissionSchemaVersion,
  });

  final String ownerUid;
  final String libraryId;
  final String studentId;
  final String paymentId;
  final double requestedCashAmount;
  final double requestedWalletAmount;
  final bool allowAdvance;
  final DateTime createdAt;
  final int schemaVersion;

  bool matches({
    required String ownerUid,
    required String libraryId,
    required String studentId,
    required dynamic requestedCashAmount,
    required dynamic requestedWalletAmount,
    required bool allowAdvance,
  }) {
    return this.ownerUid == ownerUid.trim() &&
        this.libraryId == libraryId.trim() &&
        this.studentId == studentId.trim() &&
        this.requestedCashAmount ==
            normalizeFeePaymentMoney(requestedCashAmount) &&
        this.requestedWalletAmount ==
            normalizeFeePaymentMoney(requestedWalletAmount) &&
        this.allowAdvance == allowAdvance;
  }

  Map<String, dynamic> toMap() => {
        'ownerUid': ownerUid,
        'libraryId': libraryId,
        'studentId': studentId,
        'paymentId': paymentId,
        'requestedCashAmount': requestedCashAmount,
        'requestedWalletAmount': requestedWalletAmount,
        'allowAdvance': allowAdvance,
        'createdAt': createdAt.toUtc().toIso8601String(),
        'schemaVersion': schemaVersion,
      };

  factory PendingFeeSubmission.fromMap(Map<String, dynamic> map) {
    final schemaVersion = map['schemaVersion'];
    if (schemaVersion != pendingFeeSubmissionSchemaVersion) {
      throw const FormatException('Unsupported pending fee schema version.');
    }
    final ownerUid = map['ownerUid'];
    final libraryId = map['libraryId'];
    final studentId = map['studentId'];
    final paymentId = map['paymentId'];
    final allowAdvance = map['allowAdvance'];
    if (ownerUid is! String ||
        ownerUid.trim().isEmpty ||
        libraryId is! String ||
        libraryId.trim().isEmpty ||
        studentId is! String ||
        studentId.trim().isEmpty ||
        paymentId is! String ||
        !FeePaymentIdentity._isFirestoreCompatiblePaymentId(paymentId) ||
        allowAdvance is! bool) {
      throw const FormatException('Invalid pending fee identity fields.');
    }
    final requestedCashAmount =
        normalizeFeePaymentMoney(map['requestedCashAmount']);
    final requestedWalletAmount =
        normalizeFeePaymentMoney(map['requestedWalletAmount']);
    if (requestedCashAmount <= 0 && requestedWalletAmount <= 0) {
      throw const FormatException('Invalid pending fee payment amounts.');
    }
    return PendingFeeSubmission(
      ownerUid: ownerUid.trim(),
      libraryId: libraryId.trim(),
      studentId: studentId.trim(),
      paymentId: paymentId,
      requestedCashAmount: requestedCashAmount,
      requestedWalletAmount: requestedWalletAmount,
      allowAdvance: allowAdvance,
      createdAt: DateTime.parse(map['createdAt'].toString()),
      schemaVersion: schemaVersion as int,
    );
  }
}

class FeePaymentIdentity {
  static const _alphabet =
      'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789';

  static PendingFeeSubmission createPendingSubmission({
    required String ownerUid,
    required String libraryId,
    required String studentId,
    required dynamic requestedCashAmount,
    required dynamic requestedWalletAmount,
    required bool allowAdvance,
    DateTime? createdAt,
    String Function()? paymentIdGenerator,
  }) {
    final normalizedOwnerUid = ownerUid.trim();
    final normalizedLibraryId = libraryId.trim();
    final normalizedStudentId = studentId.trim();
    final normalizedCash = normalizeFeePaymentMoney(requestedCashAmount);
    final normalizedWallet = normalizeFeePaymentMoney(requestedWalletAmount);

    if (normalizedOwnerUid.isEmpty ||
        normalizedLibraryId.isEmpty ||
        normalizedStudentId.isEmpty) {
      throw const FeePaymentValidationException(
        'Owner, library, and student IDs are required.',
      );
    }
    if (normalizedCash <= 0 && normalizedWallet <= 0) {
      throw const FeePaymentValidationException(
        'A positive cash or wallet amount is required.',
      );
    }

    // The ID is deliberately generated only after the basic validation above.
    final paymentId = (paymentIdGenerator ?? generatePaymentId)();
    if (!_isFirestoreCompatiblePaymentId(paymentId)) {
      throw const FeePaymentValidationException(
        'The generated payment ID is not Firestore-compatible.',
      );
    }

    return PendingFeeSubmission(
      ownerUid: normalizedOwnerUid,
      libraryId: normalizedLibraryId,
      studentId: normalizedStudentId,
      paymentId: paymentId,
      requestedCashAmount: normalizedCash,
      requestedWalletAmount: normalizedWallet,
      allowAdvance: allowAdvance,
      createdAt: (createdAt ?? DateTime.now()).toUtc(),
    );
  }

  static String generatePaymentId() {
    final random = Random.secure();
    return List.generate(
      20,
      (_) => _alphabet[random.nextInt(_alphabet.length)],
    ).join();
  }

  static bool _isFirestoreCompatiblePaymentId(String value) =>
      RegExp(r'^[A-Za-z0-9]{20}$').hasMatch(value);
}

class PendingFeeSubmissionService {
  PendingFeeSubmissionService({PendingFeeSubmissionStore? store})
      : _store = store ?? PendingFeeSubmissionStore();

  static final PendingFeeSubmissionService instance =
      PendingFeeSubmissionService();

  final PendingFeeSubmissionStore _store;
  Future<void> _operationTail = Future<void>.value();

  Future<T> _serialized<T>(Future<T> Function() operation) async {
    final previous = _operationTail;
    final release = Completer<void>();
    _operationTail = previous.then((_) => release.future);
    await previous;
    try {
      return await operation();
    } finally {
      release.complete();
    }
  }

  Future<PendingFeeSubmission?> read({
    required String ownerUid,
    required String libraryId,
    required String studentId,
  }) =>
      _serialized(
        () async =>
            (await _readAll())[scopeKey(ownerUid, libraryId, studentId)],
      );

  Future<void> save(PendingFeeSubmission submission) => _serialized(() async {
        final submissions = await _readAll();
        final key = scopeKey(
          submission.ownerUid,
          submission.libraryId,
          submission.studentId,
        );
        final existing = submissions[key];
        if (existing != null &&
            (existing.paymentId != submission.paymentId ||
                !existing.matches(
                  ownerUid: submission.ownerUid,
                  libraryId: submission.libraryId,
                  studentId: submission.studentId,
                  requestedCashAmount: submission.requestedCashAmount,
                  requestedWalletAmount: submission.requestedWalletAmount,
                  allowAdvance: submission.allowAdvance,
                ))) {
          throw const PendingFeeSubmissionConflictException();
        }
        submissions[key] = submission;
        await _writeAll(submissions);
      });

  Future<PendingFeeSubmission> prepare({
    required String ownerUid,
    required String libraryId,
    required String studentId,
    required dynamic requestedCashAmount,
    required dynamic requestedWalletAmount,
    required bool allowAdvance,
    DateTime? createdAt,
    String Function()? paymentIdGenerator,
  }) =>
      _serialized(() async {
        final submissions = await _readAll();
        final key = scopeKey(ownerUid, libraryId, studentId);
        final existing = submissions[key];
        if (existing != null) {
          if (existing.matches(
            ownerUid: ownerUid,
            libraryId: libraryId,
            studentId: studentId,
            requestedCashAmount: requestedCashAmount,
            requestedWalletAmount: requestedWalletAmount,
            allowAdvance: allowAdvance,
          )) {
            return existing;
          }
          throw const PendingFeeSubmissionConflictException();
        }

        final submission = FeePaymentIdentity.createPendingSubmission(
          ownerUid: ownerUid,
          libraryId: libraryId,
          studentId: studentId,
          requestedCashAmount: requestedCashAmount,
          requestedWalletAmount: requestedWalletAmount,
          allowAdvance: allowAdvance,
          createdAt: createdAt,
          paymentIdGenerator: paymentIdGenerator,
        );
        submissions[key] = submission;
        await _writeAll(submissions);
        return submission;
      });

  Future<bool> remove({
    required String ownerUid,
    required String libraryId,
    required String studentId,
    required String paymentId,
  }) =>
      _serialized(() async {
        final submissions = await _readAll();
        final key = scopeKey(ownerUid, libraryId, studentId);
        final existing = submissions[key];
        if (existing == null) return true;
        if (existing.paymentId != paymentId) return false;
        submissions.remove(key);
        await _writeAll(submissions);
        final persisted = await _readAll();
        return !persisted.containsKey(key);
      });

  static String scopeKey(
    String ownerUid,
    String libraryId,
    String studentId,
  ) =>
      jsonEncode([ownerUid.trim(), libraryId.trim(), studentId.trim()]);

  Future<Map<String, PendingFeeSubmission>> _readAll() async {
    final value = await _store.read();
    if (value == null || value.trim().isEmpty) return {};
    try {
      final decoded = jsonDecode(value) as Map<String, dynamic>;
      if (decoded['schemaVersion'] != pendingFeeSubmissionSchemaVersion) {
        throw const FormatException('Unsupported pending fee store version.');
      }
      final stored = decoded['submissions'] as Map<String, dynamic>;
      return stored.map((key, value) {
        final submission = PendingFeeSubmission.fromMap(
          value as Map<String, dynamic>,
        );
        if (key !=
            scopeKey(
              submission.ownerUid,
              submission.libraryId,
              submission.studentId,
            )) {
          throw const FormatException('Pending fee scope key mismatch.');
        }
        return MapEntry(key, submission);
      });
    } catch (error) {
      throw PendingFeeSubmissionStorageException(error);
    }
  }

  Future<void> _writeAll(
    Map<String, PendingFeeSubmission> submissions,
  ) =>
      _store.write(
        jsonEncode({
          'schemaVersion': pendingFeeSubmissionSchemaVersion,
          'submissions': submissions.map(
            (key, value) => MapEntry(key, value.toMap()),
          ),
        }),
      );
}

class FeePaymentValidationException implements Exception {
  const FeePaymentValidationException(this.message);

  final String message;

  @override
  String toString() => 'FeePaymentValidationException: $message';
}

class PendingFeeSubmissionConflictException implements Exception {
  const PendingFeeSubmissionConflictException();

  @override
  String toString() =>
      'PendingFeeSubmissionConflictException: an unmatched uncertain payment '
      'is already pending for this student.';
}

class PendingFeeSubmissionStorageException implements Exception {
  const PendingFeeSubmissionStorageException(this.cause);

  final Object cause;

  @override
  String toString() => 'PendingFeeSubmissionStorageException: $cause';
}
