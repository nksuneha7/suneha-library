import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my123/models/student_model.dart';
import 'package:my123/screens/pending_fee_screen.dart';
import 'package:my123/services/firestore_service.dart';
import 'package:my123/services/owner_data_change_notifier.dart';

StudentModel _makePendingStudent(
  String id, {
  double pending = 500,
  DateTime? sortTime,
}) {
  return StudentModel.empty().copyWith(
    id: id,
    studentName: 'Student $id',
    fatherName: 'Father $id',
    phoneNumber: '9876543210',
    seatId: 'S-$id',
    studentType: 'Seat Booked',
    feeAmount: pending,
    currentCycleFee: pending,
    pendingFeeAmount: pending,
    isPending: pending > 0,
    dueDate: '01/12/2026',
    joinDate: '01/11/2026',
    validityDays: 30,
    sortTime: sortTime ?? DateTime(2026, 12, 1),
  );
}

void main() {
  tearDown(() {
    OwnerDataChangeNotifier.instance.clearRuntimeSession();
  });

  testWidgets('awaits due processing before initial pending query completes',
      (tester) async {
    final dueCompleted = Completer<void>();
    var duePromoted = false;
    var loadCallsBeforeDueDone = 0;

    final pendingList = <StudentModel>[];
    final trustedTimeController = StreamController<void>.broadcast();
    addTearDown(trustedTimeController.close);

    await tester.pumpWidget(
      MaterialApp(
        home: PendingFeeScreen(
          currentOwnerUidProvider: () => 'owner-1',
          trustedTimeChangesStream: trustedTimeController.stream,
          isTrustedTimeVerifiedProvider: () => true,
          trustedNowUtcProvider: () => DateTime.utc(2026, 12, 1, 8),
          processDueStudentsFn: () async {
            await dueCompleted.future;
            duePromoted = true;
            pendingList
              ..clear()
              ..add(_makePendingStudent('due-today', pending: 600));
            return 1;
          },
          loadPendingPageFn: ({int limit = 25, startAfter}) async {
            if (!duePromoted) loadCallsBeforeDueDone++;
            return FirestorePage<StudentModel>(
              items: List<StudentModel>.from(pendingList),
              lastDocument: null,
              hasMore: false,
            );
          },
          loadPendingCountFn: () async => pendingList.length,
          loadPendingAmountFn: () async =>
              pendingList.fold<double>(0, (sum, s) => sum + s.pendingFee),
        ),
      ),
    );

    await tester.pump();
    expect(loadCallsBeforeDueDone, 0);

    dueCompleted.complete();
    await tester.pumpAndSettle();

    expect(find.text('Student due-today'), findsOneWidget);
    expect(find.text('No pending fee students'), findsNothing);
  });

  testWidgets('reloads on dueCyclesProcessed only for matching ownerUid',
      (tester) async {
    final pendingList = <StudentModel>[];
    var pageLoads = 0;
    final trustedTimeController = StreamController<void>.broadcast();
    addTearDown(trustedTimeController.close);

    await tester.pumpWidget(
      MaterialApp(
        home: PendingFeeScreen(
          currentOwnerUidProvider: () => 'owner-1',
          trustedTimeChangesStream: trustedTimeController.stream,
          isTrustedTimeVerifiedProvider: () => true,
          trustedNowUtcProvider: () => DateTime.utc(2026, 12, 1, 8),
          processDueStudentsFn: () async => 0,
          loadPendingPageFn: ({int limit = 25, startAfter}) async {
            pageLoads++;
            return FirestorePage<StudentModel>(
              items: List<StudentModel>.from(pendingList),
              lastDocument: null,
              hasMore: false,
            );
          },
          loadPendingCountFn: () async => pendingList.length,
          loadPendingAmountFn: () async =>
              pendingList.fold<double>(0, (sum, s) => sum + s.pendingFee),
        ),
      ),
    );

    await tester.pumpAndSettle();
    expect(pageLoads, 1);
    expect(find.text('No pending fee students'), findsOneWidget);

    // Event for another owner must be ignored.
    pendingList.add(_makePendingStudent('cross-owner', pending: 700));
    OwnerDataChangeNotifier.instance.notifyDueCyclesProcessed(
      ownerUid: 'owner-2',
      processedCount: 1,
    );
    await tester.pumpAndSettle();
    expect(pageLoads, 1);
    expect(find.text('Student cross-owner'), findsNothing);

    // Event for the active owner refreshes Pay Fee immediately without relogin.
    OwnerDataChangeNotifier.instance.notifyDueCyclesProcessed(
      ownerUid: 'owner-1',
      processedCount: 1,
    );
    await tester.pumpAndSettle();
    expect(pageLoads, 2);
    expect(find.text('Student cross-owner'), findsOneWidget);
  });

  testWidgets('tab activation signal silently refreshes Pay Fee list',
      (tester) async {
    final refreshSignal = ValueNotifier<int>(0);
    addTearDown(refreshSignal.dispose);
    var pageLoads = 0;
    final pendingList = <StudentModel>[
      _makePendingStudent(
        'initial-1',
        pending: 500,
        sortTime: DateTime(2026, 12, 1, 9),
      ),
    ];
    final trustedTimeController = StreamController<void>.broadcast();
    addTearDown(trustedTimeController.close);

    await tester.pumpWidget(
      MaterialApp(
        home: PendingFeeScreen(
          refreshSignal: refreshSignal,
          currentOwnerUidProvider: () => 'owner-1',
          trustedTimeChangesStream: trustedTimeController.stream,
          isTrustedTimeVerifiedProvider: () => true,
          trustedNowUtcProvider: () => DateTime.utc(2026, 12, 1, 8),
          processDueStudentsFn: () async => 0,
          loadPendingPageFn: ({int limit = 25, startAfter}) async {
            pageLoads++;
            return FirestorePage<StudentModel>(
              items: List<StudentModel>.from(pendingList),
              lastDocument: null,
              hasMore: false,
            );
          },
          loadPendingCountFn: () async => pendingList.length,
          loadPendingAmountFn: () async =>
              pendingList.fold<double>(0, (sum, s) => sum + s.pendingFee),
        ),
      ),
    );

    await tester.pumpAndSettle();
    expect(pageLoads, 1);
    expect(find.text('Student initial-1'), findsOneWidget);
    expect(find.text('Student later-due'), findsNothing);

    pendingList.add(
      _makePendingStudent(
        'later-due',
        pending: 800,
        sortTime: DateTime(2026, 12, 1, 10),
      ),
    );
    refreshSignal.value++;
    await tester.pumpAndSettle();

    expect(pageLoads, 2);
    expect(find.text('Student later-due'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Student initial-1'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Student initial-1'), findsOneWidget);
  });

  testWidgets('retries due processing once trusted time recovers after offline start',
      (tester) async {
    var failFirstDueCheck = true;
    var trustedVerified = false;
    final pendingList = <StudentModel>[];
    final trustedTimeController = StreamController<void>.broadcast();
    addTearDown(trustedTimeController.close);

    await tester.pumpWidget(
      MaterialApp(
        home: PendingFeeScreen(
          currentOwnerUidProvider: () => 'owner-1',
          trustedTimeChangesStream: trustedTimeController.stream,
          isTrustedTimeVerifiedProvider: () => trustedVerified,
          trustedNowUtcProvider: () =>
              trustedVerified ? DateTime.utc(2026, 12, 1, 8) : null,
          processDueStudentsFn: () async {
            if (failFirstDueCheck) {
              failFirstDueCheck = false;
              throw Exception('Offline');
            }
            pendingList
              ..clear()
              ..add(_makePendingStudent('recovered-1', pending: 650));
            return 1;
          },
          loadPendingPageFn: ({int limit = 25, startAfter}) async {
            return FirestorePage<StudentModel>(
              items: List<StudentModel>.from(pendingList),
              lastDocument: null,
              hasMore: false,
            );
          },
          loadPendingCountFn: () async => pendingList.length,
          loadPendingAmountFn: () async =>
              pendingList.fold<double>(0, (sum, s) => sum + s.pendingFee),
        ),
      ),
    );

    await tester.pumpAndSettle();
    expect(find.text('No pending fee students'), findsOneWidget);

    trustedVerified = true;
    trustedTimeController.add(null);
    await tester.pumpAndSettle();

    expect(find.text('Student recovered-1'), findsOneWidget);
  });

  testWidgets('auto-loads next page when scrolling near bottom',
      (tester) async {
    final page1 = List<StudentModel>.generate(
      25,
      (i) => _makePendingStudent(
        'p1-$i',
        pending: 1000 - i.toDouble(),
        sortTime: DateTime(2026, 12, 1, 23 - (i % 12), 59 - i),
      ),
    );
    final page2 = <StudentModel>[
      _makePendingStudent(
        'p2-extra',
        pending: 300,
        sortTime: DateTime(2026, 11, 1),
      ),
    ];
    var callCount = 0;
    final trustedTimeController = StreamController<void>.broadcast();
    addTearDown(trustedTimeController.close);

    await tester.pumpWidget(
      MaterialApp(
        home: PendingFeeScreen(
          currentOwnerUidProvider: () => 'owner-1',
          trustedTimeChangesStream: trustedTimeController.stream,
          isTrustedTimeVerifiedProvider: () => true,
          trustedNowUtcProvider: () => DateTime.utc(2026, 12, 1, 8),
          processDueStudentsFn: () async => 0,
          loadPendingPageFn: ({int limit = 25, startAfter}) async {
            callCount++;
            if (callCount == 1) {
              return FirestorePage<StudentModel>(
                items: page1,
                lastDocument: null,
                hasMore: true,
              );
            }
            return FirestorePage<StudentModel>(
              items: page2,
              lastDocument: null,
              hasMore: false,
            );
          },
          loadPendingCountFn: () async => 26,
          loadPendingAmountFn: () async => 25000,
        ),
      ),
    );

    await tester.pumpAndSettle();
    expect(callCount, 1);

    await tester.scrollUntilVisible(
      find.text('Student p2-extra'),
      500,
      scrollable: find.byType(Scrollable).first,
      maxScrolls: 40,
    );
    await tester.pumpAndSettle();

    expect(callCount, 2);
    expect(find.text('Student p2-extra'), findsOneWidget);
  });

  testWidgets(
      'tab activation on empty Pay Fee never shows full-screen spinner and pull-to-refresh syncs manually',
      (tester) async {
    final refreshSignal = ValueNotifier<int>(0);
    addTearDown(refreshSignal.dispose);
    final trustedTimeController = StreamController<void>.broadcast();
    addTearDown(trustedTimeController.close);

    final pendingList = <StudentModel>[];
    var dueRuns = 0;
    var pageLoads = 0;
    Completer<FirestorePage<StudentModel>>? delayedPageCompleter;

    await tester.pumpWidget(
      MaterialApp(
        home: PendingFeeScreen(
          refreshSignal: refreshSignal,
          currentOwnerUidProvider: () => 'owner-1',
          trustedTimeChangesStream: trustedTimeController.stream,
          isTrustedTimeVerifiedProvider: () => true,
          trustedNowUtcProvider: () => DateTime.utc(2026, 12, 1, 8),
          processDueStudentsFn: () async {
            dueRuns++;
            if (dueRuns >= 3 && pendingList.isEmpty) {
              pendingList.add(_makePendingStudent('pulled-1', pending: 550));
              OwnerDataChangeNotifier.instance.notifyDueCyclesProcessed(
                ownerUid: 'owner-1',
                processedCount: 1,
              );
              return 1;
            }
            return 0;
          },
          loadPendingPageFn: ({int limit = 25, startAfter}) async {
            pageLoads++;
            final completer = delayedPageCompleter;
            if (completer != null && !completer.isCompleted) {
              return completer.future;
            }
            return FirestorePage<StudentModel>(
              items: List<StudentModel>.from(pendingList),
              lastDocument: null,
              hasMore: false,
            );
          },
          loadPendingCountFn: () async => pendingList.length,
          loadPendingAmountFn: () async =>
              pendingList.fold<double>(0, (sum, s) => sum + s.pendingFee),
        ),
      ),
    );

    await tester.pumpAndSettle();
    expect(dueRuns, 1);
    expect(pageLoads, 1);
    expect(find.text('No pending fee students'), findsOneWidget);

    // Tab switch while empty starts background sync WITHOUT replacing UI with spinner.
    delayedPageCompleter = Completer<FirestorePage<StudentModel>>();
    refreshSignal.value++;
    await tester.pump();
    await tester.pump();

    expect(find.text('No pending fee students'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);

    delayedPageCompleter.complete(
      const FirestorePage<StudentModel>(
        items: <StudentModel>[],
        lastDocument: null,
        hasMore: false,
      ),
    );
    await tester.pumpAndSettle();
    expect(dueRuns, 2);
    expect(pageLoads, 2);

    // Manual pull-to-refresh works even when list is empty and runs due processor + reload.
    await tester.drag(find.byType(ListView), const Offset(0, 320));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();

    expect(dueRuns, 3);
    expect(pageLoads, 3);
    expect(find.text('Student pulled-1'), findsOneWidget);
  });
}
