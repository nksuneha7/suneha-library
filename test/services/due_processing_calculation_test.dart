import 'package:flutter_test/flutter_test.dart';
import 'package:my123/services/firestore_service.dart';

void main() {
  test('carries existing pending into the new fee cycle exactly once', () {
    final result = calculateDueCyclePending(
      oldPending: 200,
      feeAmount: 700,
      advanceBalance: 0,
    );

    expect(result.pendingFee, 900);
    expect(result.dashboardPendingDelta, 700);
    expect(result.isFullyCovered, isFalse);
  });

  test('settled existing pending creates only the new cycle fee', () {
    final result = calculateDueCyclePending(
      oldPending: 0,
      feeAmount: 700,
      advanceBalance: 0,
    );

    expect(result.pendingFee, 700);
    expect(result.dashboardPendingDelta, 700);
    expect(result.currentCycleFee, 700);
    expect(result.studentCycleFields['currentCycleFee'], 700);
  });

  test('advance applies against combined old and new pending', () {
    final result = calculateDueCyclePending(
      oldPending: 200,
      feeAmount: 700,
      advanceBalance: 100,
      walletAutoPayEnabled: true,
    );

    expect(result.pendingFee, 800);
    expect(result.advanceApplied, 100);
    expect(result.remainingAdvance, 0);
    expect(result.dashboardPendingDelta, 600);
  });

  test('fully covering advance preserves the intended zero remainder', () {
    final result = calculateDueCyclePending(
      oldPending: 200,
      feeAmount: 700,
      advanceBalance: 900,
      walletAutoPayEnabled: true,
    );

    expect(result.pendingFee, 0);
    expect(result.advanceApplied, 900);
    expect(result.remainingAdvance, 0);
    expect(result.dashboardPendingDelta, -200);
    expect(result.isFullyCovered, isTrue);
  });

  test('advance above combined due retains only the unused remainder', () {
    final result = calculateDueCyclePending(
      oldPending: 200,
      feeAmount: 700,
      advanceBalance: 950,
      walletAutoPayEnabled: true,
    );

    expect(result.pendingFee, 0);
    expect(result.advanceApplied, 900);
    expect(result.remainingAdvance, 50);
    expect(result.dashboardPendingDelta, -200);
  });

  test('pending mirrors share the single authoritative amount', () {
    final result = calculateDueCyclePending(
      oldPending: 200,
      feeAmount: 700,
      advanceBalance: 100,
      walletAutoPayEnabled: true,
    );

    expect(result.studentPendingMirrors, {
      'pendingFee': 800,
      'pendingAmount': 800,
      'totalPending': 800,
    });
    expect(result.seatPendingMirrors, {
      'pendingFee': 800,
      'totalPending': 800,
    });
  });

  test('next due date advances only when combined due is fully covered', () {
    final stillPending = calculateDueCyclePending(
      oldPending: 200,
      feeAmount: 700,
      advanceBalance: 100,
      walletAutoPayEnabled: true,
    );

    final fullyCovered = calculateDueCyclePending(
      oldPending: 200,
      feeAmount: 700,
      advanceBalance: 900,
      walletAutoPayEnabled: true,
    );

    expect(stillPending.shouldAdvanceDueDate, isFalse);
    expect(fullyCovered.shouldAdvanceDueDate, isTrue);
  });

  test('currency rounding does not double-add old pending', () {
    final result = calculateDueCyclePending(
      oldPending: 200.125,
      feeAmount: 700.125,
      advanceBalance: 0,
    );

    expect(result.pendingFee, 900.26);
    expect(result.dashboardPendingDelta, 700.13);
  });

  test('auto pay off preserves wallet and creates the full new pending fee', () {
    final result = calculateDueCyclePending(
      oldPending: 0,
      feeAmount: 500,
      advanceBalance: 500,
      walletAutoPayEnabled: false,
    );

    expect(result.pendingFee, 500);
    expect(result.remainingAdvance, 500);
    expect(result.advanceApplied, 0);
    expect(result.dashboardPendingDelta, 500);
  });

  test('auto pay on fully uses an exactly matching wallet', () {
    final result = calculateDueCyclePending(
      oldPending: 0,
      feeAmount: 500,
      advanceBalance: 500,
      walletAutoPayEnabled: true,
    );

    expect(result.pendingFee, 0);
    expect(result.remainingAdvance, 0);
    expect(result.advanceApplied, 500);
  });

  test('auto pay on applies a partial wallet without going negative', () {
    final result = calculateDueCyclePending(
      oldPending: 0,
      feeAmount: 500,
      advanceBalance: 200,
      walletAutoPayEnabled: true,
    );

    expect(result.pendingFee, 300);
    expect(result.remainingAdvance, 0);
    expect(result.advanceApplied, 200);
    expect(result.dashboardPendingDelta, 300);
  });

  test('auto pay on retains wallet above the amount due', () {
    final result = calculateDueCyclePending(
      oldPending: 0,
      feeAmount: 500,
      advanceBalance: 800,
      walletAutoPayEnabled: true,
    );

    expect(result.pendingFee, 0);
    expect(result.remainingAdvance, 300);
    expect(result.advanceApplied, 500);
  });

  test('missing library auto-pay setting defaults to off', () {
    expect(walletAutoPayEnabledFromLibrary(const {}), isFalse);
    expect(walletAutoPayEnabledFromLibrary(null), isFalse);
    expect(
      walletAutoPayEnabledFromLibrary(
        const {'walletAutoPayEnabled': true},
      ),
      isTrue,
    );
  });

  test('matching billing cycle key preserves retry idempotency guard', () {
    expect(
      isBillingCycleAlreadyProcessed(
        lastBillingCycleKey: '20261003',
        cycleKey: '20261003',
      ),
      isTrue,
    );

    expect(
      isBillingCycleAlreadyProcessed(
        lastBillingCycleKey: '20260903',
        cycleKey: '20261003',
      ),
      isFalse,
    );
  });
}