import 'canonical_usage_models.dart';
import 'shadow_usage_reconciliation_models.dart';

class ShadowUsageRecountCalculator {
  static const Set<String> activeStudentTypes = {'booked', 'seat booked'};
  static const Set<String> allocatedSeatStatuses = {
    'paid',
    'pending',
    'booked',
    'seat booked',
    'occupied',
  };
  static const Set<String> availableSeatStatuses = {
    'empty',
    'available',
    'vacant',
  };
  static const Set<String> validPaymentStatuses = {
    'partial',
    'full',
    'advance',
  };

  const ShadowUsageRecountCalculator();

  CalculatedShadowUsage calculate(AuthoritativeUsageInput input) {
    _validateScopeId(input.ownerUid, field: 'ownerUid');
    _validateScopeId(input.libraryId, field: 'libraryId');
    _validateNonNegative('registeredDevices', input.registeredDevices);
    _validateNonNegative('rooms', input.rooms);
    _validateNonNegative('activeShifts', input.activeShifts);
    _validateNonNegative(
      'expenseEntriesThisMonth',
      input.expenseEntriesThisMonth,
    );

    var activeStudents = 0;
    var demoStudents = 0;
    for (final document in input.students) {
      _validateDocumentScope(document, input, collection: 'students');
      if (_isDeleted(document.data)) continue;
      final type = _studentType(document);
      if (type == 'demo') {
        demoStudents++;
      } else if (activeStudentTypes.contains(type)) {
        activeStudents++;
      } else if (type != 'inactive' && type != 'deactivated') {
        throw ShadowUsageDataException(
          code: 'invalid-student-type',
          message: 'Unsupported studentType: $type',
          collection: 'students',
          documentId: document.id,
        );
      }
    }

    var totalSeats = 0;
    var allocatedSeats = 0;
    var availableSeats = 0;
    for (final document in input.seats) {
      _validateDocumentScope(document, input, collection: 'seats');
      if (_isDeleted(document.data)) continue;
      final status = _requiredText(
        document.data['status'],
        field: 'status',
        collection: 'seats',
        documentId: document.id,
      );
      final studentId = (document.data['studentId'] ?? '').toString().trim();
      totalSeats++;
      if (studentId.isNotEmpty && allocatedSeatStatuses.contains(status)) {
        allocatedSeats++;
      } else if (availableSeatStatuses.contains(status)) {
        availableSeats++;
      }
    }

    var feePayments = 0;
    for (final document in input.feeTransactions) {
      _validateDocumentScope(
        document,
        input,
        collection: 'fee_transactions',
      );
      if (_isDeleted(document.data) || document.data['reversedAt'] != null) {
        continue;
      }
      _validateFeeTransaction(document);
      feePayments++;
    }

    return CalculatedShadowUsage(
      account: AccountUsage(registeredDevices: input.registeredDevices),
      library: LibraryUsage(
        activeStudents: activeStudents,
        demoStudents: demoStudents,
        rooms: input.rooms,
        totalSeats: totalSeats,
        allocatedSeats: allocatedSeats,
        availableSeats: availableSeats,
        activeShifts: input.activeShifts,
      ),
      monthly: MonthlyUsage(
        periodKey: input.periodKey,
        expenseEntriesThisMonth: input.expenseEntriesThisMonth,
        feePaymentsThisMonth: feePayments,
      ),
    );
  }

  static void _validateDocumentScope(
    ScopedUsageDocument document,
    AuthoritativeUsageInput input, {
    required String collection,
  }) {
    final owner = document.data['ownerUid'];
    final library = document.data['libraryId'];
    if ((owner != null && owner != input.ownerUid) ||
        (library != null && library != input.libraryId)) {
      throw ShadowUsageDataException(
        code: 'scope-mismatch',
        message: 'Source document belongs to another owner or library.',
        collection: collection,
        documentId: document.id,
      );
    }
  }

  static String _studentType(ScopedUsageDocument document) {
    for (final field in const ['studentType', 'type']) {
      final value =
          (document.data[field] ?? '').toString().trim().toLowerCase();
      if (value.isNotEmpty) return value;
    }
    throw ShadowUsageDataException(
      code: 'missing-student-type',
      message: 'Student document has no studentType.',
      collection: 'students',
      documentId: document.id,
    );
  }

  static void _validateFeeTransaction(ScopedUsageDocument document) {
    final data = document.data;
    final studentId = (data['studentId'] ?? '').toString().trim();
    final status = _requiredText(
      data['paymentStatus'],
      field: 'paymentStatus',
      collection: 'fee_transactions',
      documentId: document.id,
    );
    final amount = _number(data['amount']);
    final cashAmount = _number(data['cashAmount']);
    final walletUsed = _number(data['walletUsed']);
    if (studentId.isEmpty ||
        !validPaymentStatuses.contains(status) ||
        (amount <= 0 && cashAmount <= 0 && walletUsed <= 0)) {
      throw ShadowUsageDataException(
        code: 'invalid-fee-transaction',
        message: 'Fee transaction is missing valid payment identity or value.',
        collection: 'fee_transactions',
        documentId: document.id,
      );
    }
  }

  static bool _isDeleted(Map<String, dynamic> data) =>
      data['isDeleted'] == true;

  static double _number(Object? value) {
    if (value == null) return 0;
    if (value is num && value.isFinite) return value.toDouble();
    throw const ShadowUsageDataException(
      code: 'invalid-number',
      message: 'Usage source contains a malformed numeric value.',
    );
  }

  static String _requiredText(
    Object? value, {
    required String field,
    required String collection,
    required String documentId,
  }) {
    final text = (value ?? '').toString().trim().toLowerCase();
    if (text.isNotEmpty) return text;
    throw ShadowUsageDataException(
      code: 'missing-required-field',
      message: '$field is required.',
      collection: collection,
      documentId: documentId,
    );
  }

  static void _validateScopeId(String value, {required String field}) {
    if (value.trim().isEmpty || value.contains('/')) {
      throw ShadowUsageDataException(
        code: 'invalid-scope',
        message: '$field is invalid.',
      );
    }
  }

  static void _validateNonNegative(String field, int value) {
    if (value < 0) {
      throw ShadowUsageDataException(
        code: 'invalid-count',
        message: '$field cannot be negative.',
      );
    }
  }
}
