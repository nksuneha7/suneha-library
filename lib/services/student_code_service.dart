class StudentCodeAllocation {
  const StudentCodeAllocation({
    required this.number,
    required this.code,
  });

  final int number;
  final String code;

  Map<String, dynamic> get studentFields => <String, dynamic>{
        'studentCode': code,
        'studentCodeLower': code.toLowerCase(),
        'studentCodeNumber': number,
      };
}

class StudentCodeService {
  const StudentCodeService._();

  static final RegExp canonicalPattern = RegExp(r'^STD-[0-9]{4,}$');

  static String format(int number) {
    if (number <= 0) {
      throw ArgumentError.value(number, 'number', 'Must be positive.');
    }
    return 'STD-${number.toString().padLeft(4, '0')}';
  }

  static StudentCodeAllocation next(int lastNumber) {
    if (lastNumber < 0) {
      throw ArgumentError.value(lastNumber, 'lastNumber', 'Cannot be negative.');
    }
    final number = lastNumber + 1;
    return StudentCodeAllocation(number: number, code: format(number));
  }

  /// Use the transaction's counter; reconcile history only if it is missing.
  static Future<StudentCodeAllocation> nextFromCounter({
    required int? lastNumber,
    required Future<int> Function() resolveInitialCounter,
  }) async {
    return next(lastNumber ?? await resolveInitialCounter());
  }

  static bool isCanonical(String value) =>
      canonicalPattern.hasMatch(value.trim());
}

class StudentCodeMigrationRequiredException implements Exception {
  const StudentCodeMigrationRequiredException();

  @override
  String toString() =>
      'Existing Students must be reconciled before new Student Codes can be allocated.';
}

class StudentCodeOnlineRequiredException implements Exception {
  const StudentCodeOnlineRequiredException();

  @override
  String toString() =>
      'Internet connection is required to create the Student Code and save this Student.';
}
