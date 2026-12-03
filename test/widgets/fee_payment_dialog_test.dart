import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my123/models/student_model.dart';
import 'package:my123/widgets/fee_payment_dialog.dart';

StudentModel _student({
  double pending = 500,
  double wallet = 200,
  double totalPaid = 0,
  double currentCycleFee = 500,
  double recurringFee = 500,
  double automaticallyApplied = 0,
}) {
  return StudentModel.empty().copyWith(
    id: 'student-1',
    studentName: 'Rahul Kumar',
    studentType: 'booked',
    feeAmount: recurringFee,
    currentCycleFee: currentCycleFee,
    pendingFeeAmount: pending,
    advanceBalance: wallet,
    totalPaid: totalPaid,
    isPending: pending > 0,
    dueDate: '10/09/2026',
    lastWalletAdjusted: automaticallyApplied,
    lastBillingCycleKey: automaticallyApplied > 0 ? '20260810' : '',
  );
}

Widget _app(StudentModel student) {
  return MaterialApp(
    theme: ThemeData(useMaterial3: true),
    home: Scaffold(body: FeePaymentDialog(student: student)),
  );
}

Map<String, dynamic> _receipt() => {
      'studentName': 'Rahul Kumar',
      'studentCode': 'STU-1',
      'seatId': 'A1',
      'roomName': 'Room 1',
      'paidAmount': 500,
      'walletUsed': 200,
      'remainingPending': 0,
      'paymentDate': '2026-10-03T10:00:00.000Z',
      'nextDueDate': '10/11/2026',
      'paymentId': 'payment-1',
      'receiptNo': 'payment-1',
      'feeTransactionId': 'payment-1',
    };

Widget _dialogLauncher({
  required Future<Map<String, dynamic>> Function(FeePaymentRequest request)
      onPaymentConfirmed,
  bool showReceiptAfterPayment = true,
}) {
  return MaterialApp(
    home: Scaffold(
      body: Builder(
        builder: (context) => FilledButton(
          key: const Key('open-payment-dialog'),
          onPressed: () => showFeePaymentDialog(
            context,
            student: _student(),
            showReceiptAfterPayment: showReceiptAfterPayment,
            onPaymentConfirmed: onPaymentConfirmed,
          ),
          child: const Text('Open payment'),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('wallet checkbox updates only the payment preview',
      (tester) async {
    await tester.pumpWidget(_app(_student()));

    expect(find.byKey(const Key('use-wallet-checkbox')), findsOneWidget);
    expect(find.byKey(const Key('wallet-balance-value')), findsOneWidget);

    await tester.tap(find.byKey(const Key('use-wallet-checkbox')));
    await tester.pump();

    expect(
      tester.widget<Text>(find.byKey(const Key('wallet-applied-value'))).data,
      '₹200',
    );
    expect(
      tester.widget<Text>(find.byKey(const Key('cash-required-value'))).data,
      '₹300',
    );
  });

  testWidgets('unchecked wallet leaves full cash amount required',
      (tester) async {
    await tester.pumpWidget(_app(_student()));

    expect(
      tester.widget<Text>(find.byKey(const Key('wallet-applied-value'))).data,
      '₹0',
    );
    expect(
      tester.widget<Text>(find.byKey(const Key('cash-required-value'))).data,
      '₹500',
    );
  });

  testWidgets('automatically applied wallet is read-only', (tester) async {
    await tester.pumpWidget(
      _app(
        _student(
          pending: 300,
          wallet: 0,
          automaticallyApplied: 200,
        ),
      ),
    );

    expect(find.byKey(const Key('wallet-already-applied-row')), findsOneWidget);
    expect(find.text('Wallet balance applied'), findsOneWidget);
    expect(find.byKey(const Key('use-wallet-checkbox')), findsNothing);
    expect(
      tester.widget<Text>(find.byKey(const Key('wallet-applied-value'))).data,
      '₹200',
    );
  });

  testWidgets('overpayment preview shows the amount added to wallet',
      (tester) async {
    await tester.pumpWidget(_app(_student(wallet: 0)));

    await tester.enterText(
      find.byKey(const Key('fee-payment-cash-field')),
      '700',
    );
    await tester.pump();
    await tester.scrollUntilVisible(
      find.byKey(const Key('added-to-wallet-value')),
      120,
      scrollable: find.byType(Scrollable).first,
    );

    expect(
      tester.widget<Text>(find.byKey(const Key('added-to-wallet-value'))).data,
      '₹200',
    );
  });

  testWidgets('no pending allows advance collection without fake pending',
      (tester) async {
    await tester.pumpWidget(_app(_student(pending: 0, wallet: 200)));

    expect(find.byKey(const Key('no-fee-due-message')), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const Key('fee-balance-value'))).data,
      '₹0',
    );
  });

  testWidgets('successful payment switches the same dialog to its receipt view',
      (tester) async {
    var submissions = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(useMaterial3: true),
        home: Scaffold(
          body: FeePaymentDialog(
            student: _student(),
            onPaymentConfirmed: (_) async {
              submissions++;
              return _receipt();
            },
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(const Key('fee-payment-confirm')));
    await tester.pumpAndSettle();

    expect(submissions, 1);
    expect(find.byKey(const Key('fee-payment-success-title')), findsOneWidget);
    expect(find.byKey(const Key('fee-payment-inline-receipt')), findsOneWidget);
    expect(find.byKey(const Key('fee-payment-cash-field')), findsNothing);
    expect(find.byKey(const Key('fee-payment-success-close')), findsOneWidget);
    expect(find.byKey(const Key('fee-payment-whatsapp')), findsOneWidget);
    expect(find.byKey(const Key('fee-payment-download')), findsOneWidget);
    expect(find.byKey(const Key('fee-payment-print')), findsOneWidget);
    expect(find.text('payment-1'), findsOneWidget);
  });

  for (final pending in [200, 0, 500]) {
    testWidgets(
        'receipt separates transaction and cycle paid with pending $pending',
        (tester) async {
      var submissions = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: FeePaymentDialog(
              student: _student(
                recurringFee: 400,
                currentCycleFee: 400,
                pending: 300,
                wallet: 0,
              ),
              onPaymentConfirmed: (_) async {
                submissions++;
                return {
                  ..._receipt(),
                  'feeAmount': 400,
                  'paidAmount': 100,
                  'remainingPending': pending,
                  'walletUsed': 0,
                };
              },
            ),
          ),
        ),
      );
      await tester.enterText(
        find.byKey(const Key('fee-payment-cash-field')),
        '100',
      );
      await tester.tap(find.byKey(const Key('fee-payment-confirm')));
      await tester.pumpAndSettle();

      void expectRow(String label, String value) {
        final row = find
            .ancestor(
              of: find.text(label),
              matching: find.byType(Row),
            )
            .first;
        expect(
          find.descendant(of: row, matching: find.text(value)),
          findsOneWidget,
        );
      }

      expect(submissions, 1);
      expectRow('Total Fee', '₹400');
      expectRow('This Payment', '₹100');
      expectRow(
          'Paid This Cycle',
          pending == 200
              ? '₹200'
              : pending == 0
                  ? '₹400'
                  : '₹0');
      expectRow('Pending Fee', '₹$pending');
      expect(find.text('Amount Paid'), findsNothing);
      expect(find.byKey(const Key('fee-payment-whatsapp')), findsOneWidget);
      expect(find.byKey(const Key('fee-payment-download')), findsOneWidget);
      expect(find.byKey(const Key('fee-payment-print')), findsOneWidget);
      expect(
          find.byKey(const Key('fee-payment-success-close')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('disabled receipt setting closes after successful payment',
      (tester) async {
    var submissions = 0;
    await tester.pumpWidget(
      _dialogLauncher(
        showReceiptAfterPayment: false,
        onPaymentConfirmed: (_) async {
          submissions++;
          return _receipt();
        },
      ),
    );
    await tester.tap(find.byKey(const Key('open-payment-dialog')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('fee-payment-confirm')));
    await tester.pumpAndSettle();

    expect(submissions, 1);
    expect(find.byKey(const Key('fee-payment-success-title')), findsNothing);
    expect(find.byKey(const Key('fee-payment-cash-field')), findsNothing);
    expect(find.byKey(const Key('open-payment-dialog')), findsOneWidget);
  });

  testWidgets('processing blocks Back and receipt closes with one Back',
      (tester) async {
    final completion = Completer<Map<String, dynamic>>();
    await tester.pumpWidget(
      _dialogLauncher(onPaymentConfirmed: (_) => completion.future),
    );
    await tester.tap(find.byKey(const Key('open-payment-dialog')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('fee-payment-confirm')));
    await tester.pump();

    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(find.text('Pay Fee'), findsOneWidget);

    completion.complete(_receipt());
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('fee-payment-success-title')), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('fee-payment-success-title')), findsNothing);
    expect(find.byKey(const Key('open-payment-dialog')), findsOneWidget);
  });

  testWidgets('failed payment stays in payment state without fake receipt',
      (tester) async {
    await tester.pumpWidget(
      _dialogLauncher(
        onPaymentConfirmed: (_) async => throw Exception('submission failed'),
      ),
    );
    await tester.tap(find.byKey(const Key('open-payment-dialog')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('fee-payment-confirm')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('fee-payment-cash-field')), findsOneWidget);
    expect(find.byKey(const Key('fee-payment-success-title')), findsNothing);
  });

  testWidgets('duplicate payment submission is prevented', (tester) async {
    final completion = Completer<Map<String, dynamic>>();
    var submissions = 0;
    await tester.pumpWidget(
      _dialogLauncher(
        onPaymentConfirmed: (_) {
          submissions++;
          return completion.future;
        },
      ),
    );
    await tester.tap(find.byKey(const Key('open-payment-dialog')));
    await tester.pumpAndSettle();
    final confirm = find.byKey(const Key('fee-payment-confirm'));
    await tester.tap(confirm);
    await tester.tap(confirm, warnIfMissed: false);
    await tester.pump();

    expect(submissions, 1);
    completion.complete(_receipt());
    await tester.pumpAndSettle();
  });

  testWidgets('small phone layout has no overflow', (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(_app(_student()));
    await tester.pump();

    expect(tester.takeException(), isNull);
  });
}
