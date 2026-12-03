double _money(num value) => (value.toDouble() * 100).roundToDouble() / 100;

class FeePaymentCalculation {
  final double feeBalanceBefore;
  final double walletBalanceBefore;
  final double cashReceived;
  final double walletUsed;
  final double cashAppliedToFee;
  final double totalAppliedToFee;
  final double addedToWallet;
  final double remainingFee;
  final double walletBalanceAfter;
  final String paymentStatus;

  const FeePaymentCalculation({
    required this.feeBalanceBefore,
    required this.walletBalanceBefore,
    required this.cashReceived,
    required this.walletUsed,
    required this.cashAppliedToFee,
    required this.totalAppliedToFee,
    required this.addedToWallet,
    required this.remainingFee,
    required this.walletBalanceAfter,
    required this.paymentStatus,
  });

  double get cashRequiredToClear =>
      _money((feeBalanceBefore - walletUsed).clamp(0, double.infinity));

  double get totalPaidIncrement => cashReceived;
}

FeePaymentCalculation calculateFeePayment({
  required double pendingFee,
  required double advanceBalance,
  required double cashAmount,
  double requestedWalletAmount = 0,
  bool allowAdvance = false,
}) {
  final pending = _money(pendingFee.clamp(0, double.infinity));
  final walletBefore = _money(advanceBalance.clamp(0, double.infinity));
  final cash = _money(cashAmount.clamp(0, double.infinity));
  final requestedWallet =
      _money(requestedWalletAmount.clamp(0, double.infinity));

  if (pending <= 0) {
    if (requestedWallet > 0) {
      throw ArgumentError(
        'There is no pending fee, so wallet balance cannot be used.',
      );
    }
    if (cash > 0 && !allowAdvance) {
      throw ArgumentError(
        'There is no pending fee. Enable advance payment to add this amount to wallet.',
      );
    }
    return FeePaymentCalculation(
      feeBalanceBefore: 0,
      walletBalanceBefore: walletBefore,
      cashReceived: cash,
      walletUsed: 0,
      cashAppliedToFee: 0,
      totalAppliedToFee: 0,
      addedToWallet: cash,
      remainingFee: 0,
      walletBalanceAfter: _money(walletBefore + cash),
      paymentStatus: cash > 0 ? 'advance' : 'none',
    );
  }

  final walletUsed = _money(
    requestedWallet.clamp(0, walletBefore).clamp(0, pending),
  );
  final pendingAfterWallet = _money(pending - walletUsed);
  final cashApplied = _money(cash.clamp(0, pendingAfterWallet));
  final addedToWallet = _money(cash - cashApplied);
  if (addedToWallet > 0 && !allowAdvance) {
    throw ArgumentError(
      'Payment cannot be more than the pending fee unless advance payment is enabled.',
    );
  }
  final remainingFee = _money(pendingAfterWallet - cashApplied);
  final walletAfter = _money(walletBefore - walletUsed + addedToWallet);

  return FeePaymentCalculation(
    feeBalanceBefore: pending,
    walletBalanceBefore: walletBefore,
    cashReceived: cash,
    walletUsed: walletUsed,
    cashAppliedToFee: cashApplied,
    totalAppliedToFee: _money(walletUsed + cashApplied),
    addedToWallet: addedToWallet,
    remainingFee: remainingFee,
    walletBalanceAfter: walletAfter,
    paymentStatus: remainingFee <= 0 ? 'full' : 'partial',
  );
}

Map<String, double> buildFeePaymentFinancialRecord({
  required FeePaymentCalculation calculation,
  required double totalPaidAfter,
}) {
  return {
    'amount': _money(calculation.cashReceived + calculation.walletUsed),
    'cashAmount': calculation.cashReceived,
    'walletUsed': calculation.walletUsed,
    'totalApplied': calculation.totalAppliedToFee,
    'totalAppliedToPending': calculation.totalAppliedToFee,
    'cashAppliedToPending': calculation.cashAppliedToFee,
    'addedToAdvance': calculation.addedToWallet,
    'remainingPending': calculation.remainingFee,
    'advanceBalanceBefore': calculation.walletBalanceBefore,
    'advanceBalanceAfter': calculation.walletBalanceAfter,
    'totalPaidAfter': _money(totalPaidAfter),
  };
}

String formatIndianAmount(num value) {
  final normalized = _money(value);
  final negative = normalized < 0;
  final absolute = normalized.abs();
  final fixed = absolute == absolute.roundToDouble()
      ? absolute.toStringAsFixed(0)
      : absolute.toStringAsFixed(2);
  final parts = fixed.split('.');
  final digits = parts.first;
  final tail =
      digits.length <= 3 ? digits : digits.substring(digits.length - 3);
  var head = digits.length <= 3 ? '' : digits.substring(0, digits.length - 3);
  final groups = <String>[];
  while (head.length > 2) {
    groups.insert(0, head.substring(head.length - 2));
    head = head.substring(0, head.length - 2);
  }
  if (head.isNotEmpty) groups.insert(0, head);
  final whole = groups.isEmpty ? tail : '${groups.join(',')},$tail';
  final decimal = parts.length == 2 ? '.${parts[1]}' : '';
  return '${negative ? '-' : ''}$whole$decimal';
}
