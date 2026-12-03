import 'usage_counter_models.dart';

class DemoStudentUsageContribution {
  final int demoStudents;

  const DemoStudentUsageContribution({this.demoStudents = 0});
}

class RoomUsageContribution {
  final int rooms;

  const RoomUsageContribution({this.rooms = 0});
}

class SeatUsageContribution {
  final int totalSeats;
  final int allocatedSeats;
  final int availableSeats;

  const SeatUsageContribution({
    this.totalSeats = 0,
    this.allocatedSeats = 0,
    this.availableSeats = 0,
  });
}

class ShiftUsageContribution {
  final int activeShifts;

  const ShiftUsageContribution({this.activeShifts = 0});
}

enum UsageOperationKind {
  create,
  update,
  delete,
  restore,
  reversal,
}

class UsageContributionCalculator {
  static const Set<String> allocatedSeatStatuses = {
    'paid',
    'booked',
    'seat booked',
    'occupied',
  };

  static const Set<String> availableSeatStatuses = {
    'empty',
    'available',
    'vacant',
  };

  static DemoStudentUsageContribution demoStudent(
    Map<String, dynamic>? data,
  ) {
    if (data == null || _isStudentDeleted(data)) {
      return const DemoStudentUsageContribution();
    }

    final studentType =
        _firstText(data, const ['studentType', 'type', 'status']);
    return DemoStudentUsageContribution(
      demoStudents: studentType == 'demo' ? 1 : 0,
    );
  }

  static RoomUsageContribution room(Map<String, dynamic>? data) {
    return RoomUsageContribution(rooms: data == null ? 0 : 1);
  }

  static SeatUsageContribution seat(Map<String, dynamic>? data) {
    if (data == null) return const SeatUsageContribution();

    final status = _text(data['status']);
    final studentId = (data['studentId'] ?? '').toString().trim();
    final allocated =
        studentId.isNotEmpty && allocatedSeatStatuses.contains(status);
    final available = availableSeatStatuses.contains(status);

    return SeatUsageContribution(
      totalSeats: 1,
      allocatedSeats: allocated ? 1 : 0,
      availableSeats: available ? 1 : 0,
    );
  }

  static ShiftUsageContribution shift(Map<String, dynamic>? data) {
    if (data == null) return const ShiftUsageContribution();
    return ShiftUsageContribution(
      activeShifts: data['isActive'] == true ? 1 : 0,
    );
  }

  static CurrentUsageCounters currentFromDocuments({
    Iterable<Map<String, dynamic>> students = const [],
    Iterable<Map<String, dynamic>> rooms = const [],
    Iterable<Map<String, dynamic>> seats = const [],
    Iterable<Map<String, dynamic>> shifts = const [],
  }) {
    var result = const CurrentUsageCounters();

    for (final data in students) {
      final contribution = demoStudent(data);
      result = result.copyWith(
        demoStudents: result.demoStudents + contribution.demoStudents,
      );
    }

    for (final data in rooms) {
      final contribution = room(data);
      result = result.copyWith(rooms: result.rooms + contribution.rooms);
    }

    for (final data in seats) {
      final contribution = seat(data);
      result = result.copyWith(
        totalSeats: result.totalSeats + contribution.totalSeats,
        allocatedSeats: result.allocatedSeats + contribution.allocatedSeats,
        availableSeats: result.availableSeats + contribution.availableSeats,
      );
    }

    for (final data in shifts) {
      final contribution = shift(data);
      result = result.copyWith(
        activeShifts: result.activeShifts + contribution.activeShifts,
      );
    }

    return result;
  }
}

class UsageDeltaCalculator {
  static CurrentUsageCounters demoStudentDelta({
    Map<String, dynamic>? oldData,
    Map<String, dynamic>? newData,
  }) {
    final oldContribution =
        UsageContributionCalculator.demoStudent(oldData).demoStudents;
    final newContribution =
        UsageContributionCalculator.demoStudent(newData).demoStudents;
    return CurrentUsageCounters(
        demoStudents: newContribution - oldContribution);
  }

  static CurrentUsageCounters roomDelta({
    Map<String, dynamic>? oldData,
    Map<String, dynamic>? newData,
  }) {
    final oldContribution = UsageContributionCalculator.room(oldData).rooms;
    final newContribution = UsageContributionCalculator.room(newData).rooms;
    return CurrentUsageCounters(rooms: newContribution - oldContribution);
  }

  static CurrentUsageCounters seatDelta({
    Map<String, dynamic>? oldData,
    Map<String, dynamic>? newData,
  }) {
    final oldContribution = UsageContributionCalculator.seat(oldData);
    final newContribution = UsageContributionCalculator.seat(newData);
    return CurrentUsageCounters(
      totalSeats: newContribution.totalSeats - oldContribution.totalSeats,
      allocatedSeats:
          newContribution.allocatedSeats - oldContribution.allocatedSeats,
      availableSeats:
          newContribution.availableSeats - oldContribution.availableSeats,
    );
  }

  static CurrentUsageCounters shiftDelta({
    Map<String, dynamic>? oldData,
    Map<String, dynamic>? newData,
  }) {
    final oldContribution =
        UsageContributionCalculator.shift(oldData).activeShifts;
    final newContribution =
        UsageContributionCalculator.shift(newData).activeShifts;
    return CurrentUsageCounters(
      activeShifts: newContribution - oldContribution,
    );
  }
}

class MonthlyUsageContributionCalculator {
  static MonthlyUsageCounters expenseOperation({
    required String periodKey,
    required UsageOperationKind operation,
    String? operationId,
    Map<String, dynamic>? data,
  }) {
    return MonthlyUsageCounters(
      periodKey: periodKey,
      expenseEntriesThisMonth:
          operation == UsageOperationKind.create && _hasCreatedAt(data) ? 1 : 0,
    );
  }

  static MonthlyUsageCounters feeTransactionOperation({
    required String periodKey,
    required UsageOperationKind operation,
    String? operationId,
    Map<String, dynamic>? data,
  }) {
    return MonthlyUsageCounters(
      periodKey: periodKey,
      feePaymentsThisMonth:
          operation == UsageOperationKind.create && _isValidFeeTransaction(data)
              ? 1
              : 0,
    );
  }
}

bool _isStudentDeleted(Map<String, dynamic> data) {
  return data['isDeleted'] == true;
}

bool _hasCreatedAt(Map<String, dynamic>? data) {
  return data != null && data['createdAt'] != null;
}

bool _isValidFeeTransaction(Map<String, dynamic>? data) {
  if (data == null || data['createdAt'] == null) return false;
  final studentId = (data['studentId'] ?? '').toString().trim();
  final amount = _numValue(data['amount']);
  final cashAmount = _numValue(data['cashAmount']);
  final walletUsed = _numValue(data['walletUsed']);
  final status = _text(data['paymentStatus']);
  final hasValidStatus = status.isEmpty ||
      status == 'partial' ||
      status == 'full' ||
      status == 'advance';
  return studentId.isNotEmpty &&
      hasValidStatus &&
      (amount > 0 || cashAmount > 0 || walletUsed > 0);
}

String _firstText(Map<String, dynamic> data, List<String> keys) {
  for (final key in keys) {
    final value = _text(data[key]);
    if (value.isNotEmpty) return value;
  }
  return '';
}

String _text(dynamic value) => (value ?? '').toString().trim().toLowerCase();

double _numValue(dynamic value) {
  if (value is num) return value.toDouble();
  return double.tryParse((value ?? '').toString()) ?? 0;
}
