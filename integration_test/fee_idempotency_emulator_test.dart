import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:my123/firebase_options.dart';
import 'package:my123/models/student_model.dart';
import 'package:my123/services/fee_payment_idempotency.dart';
import 'package:my123/services/fee_payment_submission_coordinator.dart';
import 'package:my123/services/firestore_service.dart';
import 'package:my123/services/pending_fee_submission.dart';

import 'support/emulator_subscription_bootstrap.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('fee idempotency against authenticated Firestore Emulator', () {
    late FirebaseFirestore firestore;
    late FirebaseAuth auth;
    late String firestoreEmulatorHost;
    late String authEmulatorHost;
    late String ownerUid;
    late DocumentReference<Map<String, dynamic>> library;
    const libraryId = 'default_library';

    setUpAll(() async {
      const configuredFirestoreHost = String.fromEnvironment(
        'FIRESTORE_EMULATOR_HOST',
      );
      const configuredAuthHost = String.fromEnvironment(
        'FIREBASE_AUTH_EMULATOR_HOST',
      );
      _requireLocalEmulatorHost(
        name: 'Cloud Firestore',
        host: configuredFirestoreHost,
      );
      _requireLocalEmulatorHost(
        name: 'Firebase Auth',
        host: configuredAuthHost,
      );
      firestoreEmulatorHost = configuredFirestoreHost;
      authEmulatorHost = configuredAuthHost;
      debugPrint(
        'LOCAL_FIREBASE_EMULATORS_CONFIRMED '
        'auth=$authEmulatorHost:9099 firestore=$firestoreEmulatorHost:8080',
      );

      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp(
          options: DefaultFirebaseOptions.currentPlatform,
        );
      }

      auth = FirebaseAuth.instance;
      await auth.useAuthEmulator(authEmulatorHost, 9099);
      firestore = FirebaseFirestore.instance;
      firestore.useFirestoreEmulator(firestoreEmulatorHost, 8080);

      final runId = DateTime.now().microsecondsSinceEpoch;
      final credential = await auth.createUserWithEmailAndPassword(
        email: 'fee-idempotency-$runId@example.test',
        password: 'Fee-Test-$runId-Aa1!',
      );
      ownerUid = credential.user!.uid;
      await seedActiveSubscription(
        emulatorHost: firestoreEmulatorHost,
        ownerUid: ownerUid,
        email: credential.user!.email!,
      );
      await _waitForActiveSubscription(
        firestore: firestore,
        ownerUid: ownerUid,
      );

      library = firestore
          .collection('users')
          .doc(ownerUid)
          .collection('libraries')
          .doc(libraryId);
      await library.collection('dashboard_stats').doc('current').set({
        'ownerUid': ownerUid,
        'libraryId': libraryId,
        'revenue': 0.0,
        'earning': 0.0,
        'pending': 0.0,
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    });

    tearDownAll(() async {
      await auth.signOut();
    });

    testWidgets(
      'wallet, overpayment, advance, due cycle, and replay stay authoritative',
      (tester) async {
        final dueDate = DateTime.now().subtract(const Duration(days: 1));
        final dueDateText = _dateText(dueDate);
        final dueCycleKey = _dateKey(dueDate);
        final futureText = _dateText(
          DateTime.now().add(const Duration(days: 10)),
        );

        final dueStudent = await _seedStudent(
          library: library,
          ownerUid: ownerUid,
          id: 'exact-due-student',
          pending: 200,
          totalPaid: 0,
          advance: 200,
          dueDate: dueDateText,
          nextDueDate: dueDate,
          feeAmount: 500,
          currentCycleFee: 600,
          seatDocId: 'exact-due-seat',
        );
        expect(await FirestoreService.instance.processDueStudents(), 1);

        var stored = await _studentData(library, dueStudent.id);
        expect(stored['feeAmount'], 500);
        expect(stored['currentCycleFee'], 500);
        expect(stored['pendingFee'], 500);
        expect(stored['pendingAmount'], 500);
        expect(stored['totalPending'], 500);
        expect(stored['advanceBalance'], 0);
        expect(stored['lastCycleFeeAdded'], 500);
        expect(stored['lastWalletAdjusted'], 200);
        expect(stored['lastBillingCycleKey'], dueCycleKey);
        expect(stored['dueDate'], dueDateText);
        expect(stored['dueDateKey'], dueCycleKey);
        expect(
          _dateText((stored['nextDueDate'] as Timestamp).toDate()),
          dueDateText,
        );
        expect(stored['lastBillingProcessedAt'], isA<Timestamp>());
        var seat = await library.collection('seats').doc('exact-due-seat').get();
        expect(seat.data()?['pendingFee'], 500);
        expect(seat.data()?['totalPending'], 500);
        expect(seat.data()?['status'], 'pending');
        var dashboard =
            await library.collection('dashboard_stats').doc('current').get();
        expect(dashboard.data()?['pending'], 300);

        expect(await FirestoreService.instance.processDueStudents(), 0);
        stored = await _studentData(library, dueStudent.id);
        expect(stored['pendingFee'], 500);
        expect(stored['advanceBalance'], 0);
        dashboard =
            await library.collection('dashboard_stats').doc('current').get();
        expect(dashboard.data()?['pending'], 300);

        final walletStudent = await _seedStudent(
          library: library,
          ownerUid: ownerUid,
          id: 'exact-wallet-student',
          pending: 500,
          totalPaid: 0,
          advance: 200,
          dueDate: futureText,
          feeAmount: 500,
          currentCycleFee: 600,
          seatDocId: 'exact-wallet-seat',
        );
        final walletPaymentId = _paymentId('J');
        final walletResult = await _pay(
          walletPaymentId,
          walletStudent,
          cash: 300,
          wallet: 200,
        );
        expect(walletResult.created, isTrue);
        expect(walletResult.cashAmount, 300);
        expect(walletResult.walletUsed, 200);
        expect(walletResult.remainingPending, 0);

        stored = await _studentData(library, walletStudent.id);
        expect(stored['currentCycleFee'], 600);
        expect(stored['feeAmount'], 500);
        expect(stored['pendingFee'], 0);
        expect(stored['pendingAmount'], 0);
        expect(stored['totalPending'], 0);
        expect(stored['advanceBalance'], 0);
        expect(stored['totalPaid'], 300);
        expect(stored['paidFee'], 300);
        seat = await library.collection('seats').doc('exact-wallet-seat').get();
        expect(seat.data()?['pendingFee'], 0);
        expect(seat.data()?['totalPending'], 0);
        expect(seat.data()?['paidFee'], 300);
        expect(seat.data()?['status'], 'paid');
        final walletTransaction = await library
            .collection('fee_transactions')
            .doc(walletPaymentId)
            .get();
        expect(walletTransaction.exists, isTrue);
        expect(walletTransaction.data()?['studentId'], walletStudent.id);
        expect(walletTransaction.data()?['feeAmount'], 600);
        expect(walletTransaction.data()?['cashAmount'], 300);
        expect(walletTransaction.data()?['walletUsed'], 200);
        expect(walletTransaction.data()?['totalAppliedToPending'], 500);
        expect(walletTransaction.data()?['remainingPending'], 0);
        expect(walletTransaction.data()?['totalPaidAfter'], 300);

        dashboard =
            await library.collection('dashboard_stats').doc('current').get();
        expect(dashboard.data()?['revenue'], 300);
        expect(dashboard.data()?['earning'], 300);
        expect(dashboard.data()?['pending'], -200);

        final beforeReplayStudent = Map<String, dynamic>.from(stored);
        final beforeReplaySeat = Map<String, dynamic>.from(seat.data()!);
        final beforeReplayDashboard =
            Map<String, dynamic>.from(dashboard.data()!);
        final walletReplay = await _pay(
          walletPaymentId,
          walletStudent,
          cash: 300,
          wallet: 200,
        );
        expect(
          walletReplay.outcome,
          FeePaymentCreateOutcome.alreadyCommitted,
        );
        stored = await _studentData(library, walletStudent.id);
        seat = await library.collection('seats').doc('exact-wallet-seat').get();
        dashboard =
            await library.collection('dashboard_stats').doc('current').get();
        _expectFinancialStudentStateUnchanged(beforeReplayStudent, stored);
        _expectFinancialSeatStateUnchanged(beforeReplaySeat, seat.data()!);
        _expectFinancialDashboardStateUnchanged(
          beforeReplayDashboard,
          dashboard.data()!,
        );
        final walletTransactions = await library
            .collection('fee_transactions')
            .where('studentId', isEqualTo: walletStudent.id)
            .get();
        expect(walletTransactions.docs, hasLength(1));

        final overpaymentStudent = await _seedStudent(
          library: library,
          ownerUid: ownerUid,
          id: 'exact-overpayment-student',
          pending: 500,
          totalPaid: 0,
          advance: 0,
          dueDate: futureText,
          feeAmount: 500,
        );
        final overpaymentResult = await _pay(
          _paymentId('K'),
          overpaymentStudent,
          cash: 700,
          allowAdvance: true,
        );
        expect(overpaymentResult.created, isTrue);
        stored = await _studentData(library, overpaymentStudent.id);
        expect(stored['pendingFee'], 0);
        expect(stored['advanceBalance'], 200);
        expect(stored['totalPaid'], 700);

        final advanceStudent = await _seedStudent(
          library: library,
          ownerUid: ownerUid,
          id: 'exact-advance-student',
          pending: 0,
          totalPaid: 0,
          advance: 0,
          dueDate: futureText,
          feeAmount: 500,
        );
        final advanceResult = await _pay(
          _paymentId('L'),
          advanceStudent,
          cash: 500,
          allowAdvance: true,
        );
        expect(advanceResult.created, isTrue);
        stored = await _studentData(library, advanceStudent.id);
        expect(stored['pendingFee'], 0);
        expect(stored['advanceBalance'], 500);
        expect(stored['totalPaid'], 500);

        dashboard =
            await library.collection('dashboard_stats').doc('current').get();
        expect(dashboard.data()?['revenue'], 1500);
        expect(dashboard.data()?['earning'], 1500);
        expect(dashboard.data()?['pending'], -700);
      },
    );

    testWidgets(
      'all financial effects are applied exactly once across fee variants',
      (tester) async {
        final transactionsBefore =
            (await library.collection('fee_transactions').get()).docs.length;
        final logsBefore =
            (await library.collection('activity_logs').get()).docs.length;
        final dashboardBefore =
            await library.collection('dashboard_stats').doc('current').get();
        final revenueBefore =
            (dashboardBefore.data()?['revenue'] as num).toDouble();
        final earningBefore =
            (dashboardBefore.data()?['earning'] as num).toDouble();
        final pendingBefore =
            (dashboardBefore.data()?['pending'] as num).toDouble();
        final today = DateTime.now();
        final todayText = _dateText(today);
        final futureText = _dateText(today.add(const Duration(days: 10)));

        final mixed = await _seedStudent(
          library: library,
          ownerUid: ownerUid,
          id: 'mixed-student',
          pending: 1000,
          totalPaid: 0,
          advance: 200,
          dueDate: todayText,
          seatDocId: 'mixed-seat',
        );
        final mixedId = _paymentId('A');
        final mixedResults = await Future.wait([
          _pay(mixedId, mixed, cash: 300, wallet: 100),
          _pay(mixedId, mixed, cash: 300, wallet: 100),
          _pay(mixedId, mixed, cash: 300, wallet: 100),
        ]);
        expect(mixedResults.where((result) => result.created), hasLength(1));
        expect(
          mixedResults.where(
            (result) =>
                result.outcome == FeePaymentCreateOutcome.alreadyCommitted,
          ),
          hasLength(2),
        );
        for (final result in mixedResults) {
          expect(result.cashAmount, 300);
          expect(result.walletUsed, 100);
          expect(result.remainingPending, 600);
        }
        var stored = await _studentData(library, mixed.id);
        expect(stored['pendingFee'], 600);
        expect(stored['totalPaid'], 300);
        expect(stored['advanceBalance'], 100);
        var seat = await library.collection('seats').doc('mixed-seat').get();
        expect(seat.data()?['pendingFee'], 600);

        await expectLater(
          _pay(mixedId, mixed, cash: 301, wallet: 100),
          throwsA(isA<FeePaymentIdempotencyConflictException>()),
        );
        await expectLater(
          _pay(mixedId, mixed, cash: 300, wallet: 101),
          throwsA(isA<FeePaymentIdempotencyConflictException>()),
        );
        await expectLater(
          _pay(
            mixedId,
            mixed,
            cash: 300,
            wallet: 100,
            allowAdvance: true,
          ),
          throwsA(isA<FeePaymentIdempotencyConflictException>()),
        );

        final walletOnly = await _seedStudent(
          library: library,
          ownerUid: ownerUid,
          id: 'wallet-student',
          pending: 200,
          totalPaid: 0,
          advance: 200,
          dueDate: todayText,
          seatDocId: 'wallet-seat',
        );
        await expectLater(
          _pay(mixedId, walletOnly, cash: 300, wallet: 100),
          throwsA(isA<FeePaymentIdempotencyConflictException>()),
        );
        final walletResult = await _pay(
          _paymentId('B'),
          walletOnly,
          cash: 0,
          wallet: 200,
        );
        expect(walletResult.created, isTrue);
        stored = await _studentData(library, walletOnly.id);
        expect(stored['pendingFee'], 0);
        expect(stored['totalPaid'], 0);
        expect(stored['advanceBalance'], 0);
        expect(
            stored['dueDate'], _dateText(today.add(const Duration(days: 30))));
        seat = await library.collection('seats').doc('wallet-seat').get();
        expect(seat.data()?['status'], 'paid');

        final advance = await _seedStudent(
          library: library,
          ownerUid: ownerUid,
          id: 'advance-student',
          pending: 0,
          totalPaid: 0,
          advance: 0,
          dueDate: futureText,
        );
        final advanceResult = await _pay(
          _paymentId('C'),
          advance,
          cash: 150,
          wallet: 0,
          allowAdvance: true,
        );
        expect(advanceResult.created, isTrue);
        stored = await _studentData(library, advance.id);
        expect(stored['pendingFee'], 0);
        expect(stored['totalPaid'], 150);
        expect(stored['advanceBalance'], 150);
        expect(stored['dueDate'], futureText);

        final separate = await _seedStudent(
          library: library,
          ownerUid: ownerUid,
          id: 'separate-student',
          pending: 400,
          totalPaid: 0,
          advance: 0,
          dueDate: futureText,
        );
        expect(
          (await _pay(_paymentId('D'), separate, cash: 100)).created,
          isTrue,
        );
        expect(
          (await _pay(_paymentId('E'), separate, cash: 100)).created,
          isTrue,
        );
        stored = await _studentData(library, separate.id);
        expect(stored['pendingFee'], 200);
        expect(stored['totalPaid'], 200);

        await expectLater(
          _pay(_paymentId('F'), mixed, cash: 700),
          throwsA(isA<Exception>()),
        );
        expect(
          (await library
                  .collection('fee_transactions')
                  .doc(_paymentId('F'))
                  .get())
              .exists,
          isFalse,
        );

        final walletLimit = await _seedStudent(
          library: library,
          ownerUid: ownerUid,
          id: 'wallet-limit-student',
          pending: 500,
          totalPaid: 0,
          advance: 50,
          dueDate: futureText,
        );
        final walletLimitResult = await _pay(
          _paymentId('G'),
          walletLimit,
          cash: 0,
          wallet: 100,
        );
        expect(walletLimitResult.walletUsed, 50);
        expect(walletLimitResult.remainingPending, 450);
        stored = await _studentData(library, walletLimit.id);
        expect(stored['advanceBalance'], 0);
        expect(stored['pendingFee'], 450);

        final overpayment = await _seedStudent(
          library: library,
          ownerUid: ownerUid,
          id: 'overpayment-student',
          pending: 500,
          totalPaid: 100,
          advance: 0,
          dueDate: futureText,
          feeAmount: 500,
        );
        final overpaymentId = _paymentId('I');
        final overpaymentResult = await _pay(
          overpaymentId,
          overpayment,
          cash: 700,
          allowAdvance: true,
        );
        expect(overpaymentResult.created, isTrue);
        stored = await _studentData(library, overpayment.id);
        expect(stored['pendingFee'], 0);
        expect(stored['totalPaid'], 800);
        expect(stored['advanceBalance'], 200);
        final overpaymentTransaction = await library
            .collection('fee_transactions')
            .doc(overpaymentId)
            .get();
        expect(overpaymentTransaction.data()?['cashAmount'], 700);
        expect(overpaymentTransaction.data()?['totalAppliedToPending'], 500);
        expect(overpaymentTransaction.data()?['addedToAdvance'], 200);
        final overpaymentReplay = await _pay(
          overpaymentId,
          overpayment,
          cash: 700,
          allowAdvance: true,
        );
        expect(
          overpaymentReplay.outcome,
          FeePaymentCreateOutcome.alreadyCommitted,
        );
        stored = await _studentData(library, overpayment.id);
        expect(stored['totalPaid'], 800);
        expect(stored['advanceBalance'], 200);

        final demo = await _seedStudent(
          library: library,
          ownerUid: ownerUid,
          id: 'demo-student',
          pending: 0,
          totalPaid: 0,
          advance: 0,
          dueDate: futureText,
          studentType: 'demo',
        );
        await expectLater(
          _pay(_paymentId('H'), demo, cash: 100),
          throwsA(isA<Exception>()),
        );
        expect(
          (await library
                  .collection('fee_transactions')
                  .doc(_paymentId('H'))
                  .get())
              .exists,
          isFalse,
        );

        final transactions = await library.collection('fee_transactions').get();
        expect(transactions.docs, hasLength(transactionsBefore + 7));
        final logs = await library
            .collection('activity_logs')
            .where('module', isEqualTo: 'fee_transactions')
            .get();
        expect(logs.docs, hasLength(logsBefore + 7));

        final dashboard =
            await library.collection('dashboard_stats').doc('current').get();
        expect(dashboard.data()?['revenue'], revenueBefore + 1350);
        expect(dashboard.data()?['earning'], earningBefore + 1350);
        expect(dashboard.data()?['pending'], pendingBefore - 1350);
      },
    );

    testWidgets(
      'persisted caller identity survives uncertain committed response',
      (tester) async {
        final student = await _seedStudent(
          library: library,
          ownerUid: ownerUid,
          id: 'caller-lifecycle-student',
          pending: 500,
          totalPaid: 0,
          advance: 0,
          dueDate: _dateText(DateTime.now().add(const Duration(days: 10))),
        );
        final dashboardBefore =
            await library.collection('dashboard_stats').doc('current').get();
        final revenueBefore =
            (dashboardBefore.data()?['revenue'] as num).toDouble();
        final earningBefore =
            (dashboardBefore.data()?['earning'] as num).toDouble();
        final pendingBefore =
            (dashboardBefore.data()?['pending'] as num).toDouble();

        final firstPendingService = PendingFeeSubmissionService();
        final firstCoordinator = FeePaymentSubmissionCoordinator(
          pendingSubmissions: firstPendingService,
        );
        late String committedPaymentId;
        await expectLater(
          firstCoordinator.submit(
            ownerUid: ownerUid,
            libraryId: libraryId,
            studentId: student.id,
            requestedCashAmount: 200,
            requestedWalletAmount: 0,
            allowAdvance: false,
            submitPayment: (paymentId) async {
              committedPaymentId = paymentId;
              await _pay(paymentId, student, cash: 200);
              throw TimeoutException('simulated uncertain response');
            },
          ),
          throwsA(isA<TimeoutException>()),
        );
        expect(
          (await firstPendingService.read(
            ownerUid: ownerUid,
            libraryId: libraryId,
            studentId: student.id,
          ))
              ?.paymentId,
          committedPaymentId,
        );

        final reconstructedPendingService = PendingFeeSubmissionService();
        final reconstructedCoordinator = FeePaymentSubmissionCoordinator(
          pendingSubmissions: reconstructedPendingService,
        );
        final replay = await reconstructedCoordinator.submit(
          ownerUid: ownerUid,
          libraryId: libraryId,
          studentId: student.id,
          requestedCashAmount: 200,
          requestedWalletAmount: 0,
          allowAdvance: false,
          submitPayment: (paymentId) {
            expect(paymentId, committedPaymentId);
            return _pay(paymentId, student, cash: 200);
          },
        );
        expect(replay.outcome, FeePaymentCreateOutcome.alreadyCommitted);
        expect(
          await reconstructedPendingService.read(
            ownerUid: ownerUid,
            libraryId: libraryId,
            studentId: student.id,
          ),
          isNull,
        );

        final stored = await _studentData(library, student.id);
        expect(stored['pendingFee'], 300);
        expect(stored['totalPaid'], 200);
        final transaction = await library
            .collection('fee_transactions')
            .doc(committedPaymentId)
            .get();
        expect(transaction.exists, isTrue);
        final logs = await library
            .collection('activity_logs')
            .where('recordId', isEqualTo: committedPaymentId)
            .get();
        expect(logs.docs, hasLength(1));

        final dashboardAfter =
            await library.collection('dashboard_stats').doc('current').get();
        expect(dashboardAfter.data()?['revenue'], revenueBefore + 200);
        expect(dashboardAfter.data()?['earning'], earningBefore + 200);
        expect(dashboardAfter.data()?['pending'], pendingBefore - 200);
      },
    );

    testWidgets(
      'confirmed sequential 200, 200, 100 payments never leave stale pending',
      (tester) async {
        final student = await _seedStudent(
          library: library,
          ownerUid: ownerUid,
          id: 'raman-sequential-student',
          pending: 500,
          totalPaid: 0,
          advance: 0,
          feeAmount: 500,
          dueDate: _dateText(DateTime.now().add(const Duration(days: 10))),
        );
        final dashboardBefore =
            await library.collection('dashboard_stats').doc('current').get();
        final revenueBefore =
            (dashboardBefore.data()?['revenue'] as num).toDouble();
        final earningBefore =
            (dashboardBefore.data()?['earning'] as num).toDouble();
        final pendingBefore =
            (dashboardBefore.data()?['pending'] as num).toDouble();
        final pendingService = PendingFeeSubmissionService();
        final coordinator = FeePaymentSubmissionCoordinator(
          pendingSubmissions: pendingService,
        );
        final paymentIds = <String>[];

        for (final amount in <double>[200, 200, 100]) {
          final result = await coordinator.submit(
            ownerUid: ownerUid,
            libraryId: libraryId,
            studentId: student.id,
            requestedCashAmount: amount,
            requestedWalletAmount: 0,
            allowAdvance: false,
            submitPayment: (paymentId) =>
                _pay(paymentId, student, cash: amount),
            lookupCommittedPayment:
                FirestoreService.instance.getFeeTransactionById,
          );
          paymentIds.add(result.feeTransactionId);
          expect(
            await pendingService.read(
              ownerUid: ownerUid,
              libraryId: libraryId,
              studentId: student.id,
            ),
            isNull,
          );
          final stateAfterPayment = await _studentData(library, student.id);
          debugPrint(
            'SEQUENTIAL_PAYMENT amount=$amount '
            'paymentId=${result.feeTransactionId} pendingStore=cleared '
            'totalPaid=${stateAfterPayment['totalPaid']} '
            'pendingFee=${stateAfterPayment['pendingFee']}',
          );
        }

        expect(paymentIds.toSet(), hasLength(3));
        final stored = await _studentData(library, student.id);
        expect(stored['totalPaid'], 500);
        expect(stored['pendingFee'], 0);
        final transactions = await library
            .collection('fee_transactions')
            .where('studentId', isEqualTo: student.id)
            .get();
        expect(transactions.docs, hasLength(3));
        final logs = await library
            .collection('activity_logs')
            .where('module', isEqualTo: 'fee_transactions')
            .get();
        expect(
          logs.docs.where(
            (doc) => paymentIds.contains(doc.data()['recordId']),
          ),
          hasLength(3),
        );
        final dashboardAfter =
            await library.collection('dashboard_stats').doc('current').get();
        expect(dashboardAfter.data()?['revenue'], revenueBefore + 500);
        expect(dashboardAfter.data()?['earning'], earningBefore + 500);
        expect(dashboardAfter.data()?['pending'], pendingBefore - 500);
        debugPrint(
          'SEQUENTIAL_SUMMARY paymentIds=$paymentIds '
          'transactions=${transactions.docs.length} activityLogs=3 '
          'totalPaid=${stored['totalPaid']} pendingFee=${stored['pendingFee']} '
          'dashboardRevenueDelta=500 dashboardEarningDelta=500 '
          'dashboardPendingDelta=-500',
        );
      },
    );
  });
}

Future<FeePaymentCreateResult> _pay(
  String paymentId,
  StudentModel student, {
  required double cash,
  double wallet = 0,
  bool allowAdvance = false,
}) {
  return FirestoreService.instance.addFee(
    paymentId: paymentId,
    student: student,
    amount: cash,
    walletAmountToUse: wallet,
    allowAdvance: allowAdvance,
  );
}

Future<StudentModel> _seedStudent({
  required DocumentReference<Map<String, dynamic>> library,
  required String ownerUid,
  required String id,
  required double pending,
  required double totalPaid,
  required double advance,
  required String dueDate,
  double feeAmount = 1000,
  double? currentCycleFee,
  DateTime? nextDueDate,
  String seatDocId = '',
  String studentType = 'booked',
}) async {
  final data = <String, dynamic>{
    'ownerUid': ownerUid,
    'libraryId': 'default_library',
    'studentName': 'Test $id',
    'fatherName': 'Test Parent',
    'phoneNumber': '9999999999',
    'studentType': studentType,
    'feeAmount': feeAmount,
    'currentCycleFee': currentCycleFee ?? feeAmount,
    'pendingFee': pending,
    'totalPaid': totalPaid,
    'paidFee': totalPaid,
    'advanceBalance': advance,
    'validityDays': 30,
    'dueDate': dueDate,
    'nextDueDate': Timestamp.fromDate(nextDueDate ?? DateTime.now()),
    'isPending': pending > 0,
    'isDeleted': false,
    'seatDocId': seatDocId,
    'seatId': seatDocId,
    'createdAt': FieldValue.serverTimestamp(),
    'updatedAt': FieldValue.serverTimestamp(),
  };
  await library.collection('students').doc(id).set(data);
  if (seatDocId.isNotEmpty) {
    await library.collection('seats').doc(seatDocId).set({
      'ownerUid': ownerUid,
      'libraryId': 'default_library',
      'studentId': id,
      'pendingFee': pending,
      'paidFee': totalPaid,
      'status': pending > 0 ? 'pending' : 'paid',
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }
  final snapshot = await library.collection('students').doc(id).get();
  return StudentModel.fromMap(snapshot.id, snapshot.data()!);
}

Future<Map<String, dynamic>> _studentData(
  DocumentReference<Map<String, dynamic>> library,
  String studentId,
) async {
  final snapshot = await library.collection('students').doc(studentId).get();
  return snapshot.data()!;
}

Future<void> _waitForActiveSubscription({
  required FirebaseFirestore firestore,
  required String ownerUid,
}) async {
  final ref = firestore
      .collection('users')
      .doc(ownerUid)
      .collection('subscription')
      .doc('current');
  Object? lastError;
  for (var attempt = 0; attempt < 50; attempt++) {
    try {
      final snapshot = await ref.get(const GetOptions(source: Source.server));
      if (snapshot.data()?['status'] == 'active') return;
    } catch (error) {
      lastError = error;
    }
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
  throw StateError(
    'Local emulator subscription fixture was not available. Last error: '
    '$lastError',
  );
}

void _requireLocalEmulatorHost({
  required String name,
  required String host,
}) {
  const allowedHosts = <String>{
    '127.0.0.1',
    'localhost',
    '10.0.2.2',
    '127.0.0.2',
  };
  if (host.isEmpty) {
    throw StateError('$name emulator host must be configured explicitly.');
  }
  if (!allowedHosts.contains(host)) {
    throw StateError('$name emulator host is not an approved local address.');
  }
}

void _expectFinancialStudentStateUnchanged(
  Map<String, dynamic> before,
  Map<String, dynamic> after,
) {
  for (final field in <String>[
    'pendingFee',
    'pendingAmount',
    'totalPending',
    'advanceBalance',
    'totalPaid',
    'paidFee',
    'dueDate',
    'dueDateKey',
    'lastFeeTransactionId',
  ]) {
    expect(after[field], before[field], reason: 'Student field changed: $field');
  }
}

void _expectFinancialSeatStateUnchanged(
  Map<String, dynamic> before,
  Map<String, dynamic> after,
) {
  for (final field in <String>[
    'pendingFee',
    'totalPending',
    'paidFee',
    'status',
    'feeStatus',
  ]) {
    expect(after[field], before[field], reason: 'Seat field changed: $field');
  }
}

void _expectFinancialDashboardStateUnchanged(
  Map<String, dynamic> before,
  Map<String, dynamic> after,
) {
  for (final field in <String>['revenue', 'earning', 'pending']) {
    expect(
      after[field],
      before[field],
      reason: 'Dashboard field changed: $field',
    );
  }
}

String _paymentId(String character) => List.filled(20, character).join();

String _dateText(DateTime date) => '${date.day.toString().padLeft(2, '0')}/'
    '${date.month.toString().padLeft(2, '0')}/'
    '${date.year}';

String _dateKey(DateTime date) => '${date.year}-'
    '${date.month.toString().padLeft(2, '0')}-'
    '${date.day.toString().padLeft(2, '0')}';
