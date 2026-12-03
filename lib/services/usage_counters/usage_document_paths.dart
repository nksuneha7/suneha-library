import 'trusted_usage_clock.dart';

abstract final class UsageDocumentPaths {
  static String accountCurrent(String ownerUid) {
    _validateDocumentId(ownerUid, field: 'ownerUid');
    return 'users/$ownerUid/usage/current';
  }

  static String libraryCurrent(String ownerUid, String libraryId) {
    _validateDocumentId(ownerUid, field: 'ownerUid');
    _validateDocumentId(libraryId, field: 'libraryId');
    return 'users/$ownerUid/libraries/$libraryId/usage/current';
  }

  static String libraryMonthly(
    String ownerUid,
    String libraryId,
    String periodKey,
  ) {
    _validateDocumentId(ownerUid, field: 'ownerUid');
    _validateDocumentId(libraryId, field: 'libraryId');
    if (!UsagePeriodKey.isValid(periodKey)) {
      throw ArgumentError.value(periodKey, 'periodKey', 'Expected YYYYMM.');
    }
    return 'users/$ownerUid/libraries/$libraryId/usage_monthly/$periodKey';
  }

  static void _validateDocumentId(String value, {required String field}) {
    if (value.trim().isEmpty || value.contains('/')) {
      throw ArgumentError.value(
        value,
        field,
        'Must be a non-empty Firestore document ID without slashes.',
      );
    }
  }
}
