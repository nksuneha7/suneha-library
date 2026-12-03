import 'package:flutter_test/flutter_test.dart';
import 'package:my123/models/student_model.dart';

void main() {
  test('explicit current cycle fee stays separate from recurring fee', () {
    final student = StudentModel.fromMap('student-1', const {
      'studentType': 'booked',
      'feeAmount': 500,
      'currentCycleFee': 600,
      'pendingFee': 0,
      'totalPaid': 600,
    });

    expect(student.currentCycleFee, 600);
    expect(student.feeAmount, 500);
    expect(student.totalPaid, 600);
  });

  test('legacy cycle metadata is preferred over future recurring fee', () {
    final student = StudentModel.fromMap('student-1', const {
      'studentType': 'booked',
      'feeAmount': 500,
      'lastCycleFeeAdded': 600,
      'lastBillingCycleKey': '20260710',
    });

    expect(student.currentCycleFee, 600);
  });

  test('legacy student finally falls back to feeAmount without crashing', () {
    final student = StudentModel.fromMap('student-1', const {
      'studentType': 'booked',
      'feeAmount': 500,
    });

    expect(student.currentCycleFee, 500);
  });

  test('creation writes a current cycle snapshot', () {
    final data = StudentModel.empty().copyWith(feeAmount: 700).toMapForCreate();

    expect(data['currentCycleFee'], 700);
  });

  test('ordinary student update does not overwrite current cycle snapshot', () {
    final student = StudentModel.empty().copyWith(
      feeAmount: 500,
      currentCycleFee: 600,
    );

    expect(student.toMapForUpdate(), isNot(contains('currentCycleFee')));
    expect(student.copyWith(feeAmount: 550).currentCycleFee, 600);
  });
}
