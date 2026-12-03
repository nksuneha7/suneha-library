import 'package:flutter_test/flutter_test.dart';
import 'package:my123/services/fee_payment_calculation.dart';

void main() {
  test('selected wallet reduces the cash required to clear pending', () {
    final result = calculateFeePayment(
      pendingFee: 500,
      advanceBalance: 200,
      cashAmount: 300,
      requestedWalletAmount: 200,
    );

    expect(result.walletUsed, 200);
    expect(result.cashAppliedToFee, 300);
    expect(result.remainingFee, 0);
    expect(result.walletBalanceAfter, 0);
    expect(result.totalPaidIncrement, 300);
  });

  test('unchecked wallet remains available and cash clears the fee', () {
    final result = calculateFeePayment(
      pendingFee: 500,
      advanceBalance: 200,
      cashAmount: 500,
    );

    expect(result.walletUsed, 0);
    expect(result.cashRequiredToClear, 500);
    expect(result.remainingFee, 0);
    expect(result.walletBalanceAfter, 200);
  });

  test('extra cash is applied to fee then added to existing wallet', () {
    final result = calculateFeePayment(
      pendingFee: 500,
      advanceBalance: 0,
      cashAmount: 700,
      allowAdvance: true,
    );

    expect(result.cashAppliedToFee, 500);
    expect(result.addedToWallet, 200);
    expect(result.remainingFee, 0);
    expect(result.walletBalanceAfter, 200);
    expect(result.totalPaidIncrement, 700);
  });

  test('wallet plus extra cash cannot apply more than pending', () {
    final result = calculateFeePayment(
      pendingFee: 500,
      advanceBalance: 100,
      cashAmount: 600,
      requestedWalletAmount: 100,
      allowAdvance: true,
    );

    expect(result.walletUsed, 100);
    expect(result.cashAppliedToFee, 400);
    expect(result.totalAppliedToFee, 500);
    expect(result.addedToWallet, 200);
    expect(result.walletBalanceAfter, 200);
  });

  test('advance payment with no pending leaves pending at zero', () {
    final result = calculateFeePayment(
      pendingFee: 0,
      advanceBalance: 75,
      cashAmount: 500,
      allowAdvance: true,
    );

    expect(result.remainingFee, 0);
    expect(result.addedToWallet, 500);
    expect(result.walletBalanceAfter, 575);
    expect(result.totalPaidIncrement, 500);
  });

  test('reusing stored wallet never increments total paid a second time', () {
    final result = calculateFeePayment(
      pendingFee: 500,
      advanceBalance: 200,
      cashAmount: 300,
      requestedWalletAmount: 200,
    );

    expect(result.totalAppliedToFee, 500);
    expect(result.totalPaidIncrement, 300);
    expect(result.totalPaidIncrement, isNot(result.totalAppliedToFee));
  });

  test('receipt and history financial fields match the transaction result', () {
    final calculation = calculateFeePayment(
      pendingFee: 500,
      advanceBalance: 100,
      cashAmount: 600,
      requestedWalletAmount: 100,
      allowAdvance: true,
    );
    final record = buildFeePaymentFinancialRecord(
      calculation: calculation,
      totalPaidAfter: 1600,
    );

    expect(record, {
      'amount': 700,
      'cashAmount': 600,
      'walletUsed': 100,
      'totalApplied': 500,
      'totalAppliedToPending': 500,
      'cashAppliedToPending': 400,
      'addedToAdvance': 200,
      'remainingPending': 0,
      'advanceBalanceBefore': 100,
      'advanceBalanceAfter': 200,
      'totalPaidAfter': 1600,
    });
  });

  test('overpayment remains blocked unless advance is explicitly allowed', () {
    expect(
      () => calculateFeePayment(
        pendingFee: 500,
        advanceBalance: 0,
        cashAmount: 700,
      ),
      throwsArgumentError,
    );
  });

  test('Indian amount formatting is compact and readable', () {
    expect(formatIndianAmount(3600), '3,600');
    expect(formatIndianAmount(125000), '1,25,000');
    expect(formatIndianAmount(500.5), '500.50');
  });
}
