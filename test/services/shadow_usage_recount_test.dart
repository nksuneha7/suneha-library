import 'package:flutter_test/flutter_test.dart';
import 'package:my123/services/usage_counters/shadow_usage_reconciliation_models.dart';
import 'package:my123/services/usage_counters/shadow_usage_recount.dart';

void main() {
  const calculator = ShadowUsageRecountCalculator();

  AuthoritativeUsageInput input({
    int devices = 0,
    int rooms = 0,
    int shifts = 0,
    int expenses = 0,
    Iterable<ScopedUsageDocument> students = const [],
    Iterable<ScopedUsageDocument> seats = const [],
    Iterable<ScopedUsageDocument> fees = const [],
  }) {
    return AuthoritativeUsageInput(
      ownerUid: 'owner-1',
      libraryId: 'default_library',
      periodKey: '202607',
      registeredDevices: devices,
      rooms: rooms,
      activeShifts: shifts,
      expenseEntriesThisMonth: expenses,
      students: students,
      seats: seats,
      feeTransactions: fees,
    );
  }

  ScopedUsageDocument doc(String id, Map<String, dynamic> data) =>
      ScopedUsageDocument(id: id, data: data);

  test('empty owner and library produce zero authoritative usage', () {
    final result = calculator.calculate(input());

    expect(result.account.registeredDevices, 0);
    expect(result.library.activeStudents, 0);
    expect(result.library.demoStudents, 0);
    expect(result.library.rooms, 0);
    expect(result.library.totalSeats, 0);
    expect(result.library.activeShifts, 0);
    expect(result.monthly.expenseEntriesThisMonth, 0);
    expect(result.monthly.feePaymentsThisMonth, 0);
  });

  test('counts active and demo students but excludes inactive and deleted', () {
    final result = calculator.calculate(
      input(
        students: [
          doc('active-1', {'studentType': 'booked', 'isDeleted': false}),
          doc('active-2', {'studentType': 'seat booked'}),
          doc('demo', {'studentType': 'demo'}),
          doc('inactive', {'studentType': 'inactive'}),
          doc('deleted', {'studentType': 'booked', 'isDeleted': true}),
        ],
      ),
    );

    expect(result.library.activeStudents, 2);
    expect(result.library.demoStudents, 1);
  });

  test('counts seat totals, pending allocation, availability, and deletion',
      () {
    final result = calculator.calculate(
      input(
        seats: [
          doc('empty', {'status': 'empty', 'studentId': ''}),
          doc('paid', {'status': 'paid', 'studentId': 'student-1'}),
          doc('pending', {'status': 'pending', 'studentId': 'student-2'}),
          doc('reserved', {'status': 'reserved', 'studentId': ''}),
          doc('deleted', {
            'status': 'empty',
            'studentId': '',
            'isDeleted': true,
          }),
        ],
      ),
    );

    expect(result.library.totalSeats, 4);
    expect(result.library.allocatedSeats, 2);
    expect(result.library.availableSeats, 1);
  });

  test('uses aggregate room, active-shift, expense, and device totals', () {
    final result = calculator.calculate(
      input(devices: 3, rooms: 2, shifts: 4, expenses: 5),
    );

    expect(result.account.registeredDevices, 3);
    expect(result.library.rooms, 2);
    expect(result.library.activeShifts, 4);
    expect(result.monthly.expenseEntriesThisMonth, 5);
  });

  test('counts valid monthly fee documents and excludes reversals/deletions',
      () {
    Map<String, dynamic> valid() => {
          'studentId': 'student-1',
          'paymentStatus': 'partial',
          'amount': 500,
        };

    final result = calculator.calculate(
      input(
        fees: [
          doc('cash', valid()),
          doc('wallet', {
            'studentId': 'student-2',
            'paymentStatus': 'full',
            'amount': 100,
            'walletUsed': 100,
          }),
          doc('advance', {
            'studentId': 'student-3',
            'paymentStatus': 'advance',
            'cashAmount': 200,
          }),
          doc('reversed', {...valid(), 'reversedAt': 'present'}),
          doc('deleted', {...valid(), 'isDeleted': true}),
        ],
      ),
    );

    expect(result.monthly.feePaymentsThisMonth, 3);
  });

  test('malformed fee transaction fails the complete recount', () {
    expect(
      () => calculator.calculate(
        input(
          fees: [
            doc('bad-fee', {
              'studentId': '',
              'paymentStatus': 'partial',
              'amount': 500,
            }),
          ],
        ),
      ),
      throwsA(
        isA<ShadowUsageDataException>().having(
          (error) => error.documentId,
          'documentId',
          'bad-fee',
        ),
      ),
    );
  });

  test('owner and library mismatch is rejected instead of cross-counted', () {
    expect(
      () => calculator.calculate(
        input(
          students: [
            doc('foreign', {
              'ownerUid': 'other-owner',
              'libraryId': 'default_library',
              'studentType': 'booked',
            }),
          ],
        ),
      ),
      throwsA(
        isA<ShadowUsageDataException>().having(
          (error) => error.code,
          'code',
          'scope-mismatch',
        ),
      ),
    );
  });
}
