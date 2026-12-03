import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:my123/services/dashboard_load_coordinator.dart';
import 'package:my123/services/owner_session_lifecycle_service.dart';

void main() {
  test('Owner B load is not blocked by Owner A maintenance', () async {
    var activeUid = 'owner-a';
    var generation = 0;
    final ownerAMaintenance = Completer<void>();
    final coordinator = DashboardLoadCoordinator<String>();
    final ownerA = OwnerSessionToken(uid: activeUid, generation: generation);
    final ownerAData = Completer<String>();

    final staleLoad = coordinator.load(
      session: ownerA,
      isCurrentSession: (token) =>
          token.uid == activeUid && token.generation == generation,
      runMaintenance: () => ownerAMaintenance.future,
      loadData: () => ownerAData.future,
    );

    activeUid = 'owner-b';
    generation++;
    final ownerB = OwnerSessionToken(uid: activeUid, generation: generation);
    final ownerBResult = await coordinator.load(
      session: ownerB,
      isCurrentSession: (token) =>
          token.uid == activeUid && token.generation == generation,
      loadData: () async => 'Owner B',
    );

    expect(ownerBResult.status, DashboardLoadStatus.loaded);
    expect(ownerBResult.data, 'Owner B');

    ownerAData.complete('Owner A');
    expect((await staleLoad).status, DashboardLoadStatus.stale);
    ownerAMaintenance.complete();
  });

  test('delayed Owner A result is ignored after Owner B becomes active',
      () async {
    var activeUid = 'owner-a';
    var generation = 0;
    final coordinator = DashboardLoadCoordinator<String>();
    final delayed = Completer<String>();
    final ownerA = OwnerSessionToken(uid: activeUid, generation: generation);
    final resultFuture = coordinator.load(
      session: ownerA,
      isCurrentSession: (token) =>
          token.uid == activeUid && token.generation == generation,
      loadData: () => delayed.future,
    );

    activeUid = 'owner-b';
    generation++;
    delayed.complete('Owner A secret');

    expect((await resultFuture).status, DashboardLoadStatus.stale);
  });

  test('failure reaches a recoverable terminal result', () async {
    const session = OwnerSessionToken(uid: 'owner-a', generation: 0);
    final coordinator = DashboardLoadCoordinator<String>();

    final result = await coordinator.load(
      session: session,
      isCurrentSession: (_) => true,
      loadData: () async => throw StateError('offline'),
    );

    expect(result.status, DashboardLoadStatus.failed);
    expect(result.error, isA<StateError>());
  });

  test('slightly delayed valid startup data loads without an automatic retry',
      () async {
    const session = OwnerSessionToken(uid: 'owner-a', generation: 0);
    final coordinator = DashboardLoadCoordinator<String>();
    final delayedData = Completer<String>();
    var attempts = 0;

    final pending = coordinator.load(
      session: session,
      isCurrentSession: (_) => true,
      loadData: () {
        attempts++;
        return delayedData.future;
      },
    );

    await Future<void>.delayed(Duration.zero);
    expect(attempts, 1);

    delayedData.complete('loaded');
    final result = await pending;

    expect(result.status, DashboardLoadStatus.loaded);
    expect(result.data, 'loaded');
    expect(attempts, 1);
  });

  test('security failure is terminal and is not automatically retried',
      () async {
    const session = OwnerSessionToken(uid: 'owner-a', generation: 0);
    final coordinator = DashboardLoadCoordinator<String>();
    var attempts = 0;

    final result = await coordinator.load(
      session: session,
      isCurrentSession: (_) => true,
      loadData: () async {
        attempts++;
        throw StateError('permission-denied');
      },
    );

    expect(result.status, DashboardLoadStatus.failed);
    expect(result.error, isA<StateError>());
    expect(attempts, 1);
  });

  test('retry succeeds after a failed load', () async {
    const session = OwnerSessionToken(uid: 'owner-a', generation: 0);
    final coordinator = DashboardLoadCoordinator<String>();
    var attempts = 0;

    Future<String> load() async {
      attempts++;
      if (attempts == 1) throw StateError('offline');
      return 'loaded';
    }

    final first = await coordinator.load(
      session: session,
      isCurrentSession: (_) => true,
      loadData: load,
    );
    final retry = await coordinator.load(
      session: session,
      isCurrentSession: (_) => true,
      loadData: load,
    );

    expect(first.status, DashboardLoadStatus.failed);
    expect(retry.status, DashboardLoadStatus.loaded);
    expect(retry.data, 'loaded');
  });

  test('one request invokes Dashboard data initialization exactly once',
      () async {
    const session = OwnerSessionToken(uid: 'owner-b', generation: 2);
    final coordinator = DashboardLoadCoordinator<String>();
    var calls = 0;

    await coordinator.load(
      session: session,
      isCurrentSession: (_) => true,
      loadData: () async {
        calls++;
        return 'Owner B';
      },
    );

    expect(calls, 1);
  });

  test('subscription maintenance failure does not hide Dashboard data',
      () async {
    const session = OwnerSessionToken(uid: 'owner-b', generation: 2);
    final coordinator = DashboardLoadCoordinator<String>();
    final maintenanceReported = Completer<Object>();

    final result = await coordinator.load(
      session: session,
      isCurrentSession: (_) => true,
      runMaintenance: () async => throw StateError('subscription expired'),
      onMaintenanceError: (error, _) => maintenanceReported.complete(error),
      loadData: () async => 'Owner B',
    );

    expect(result.status, DashboardLoadStatus.loaded);
    expect(await maintenanceReported.future, isA<StateError>());
  });

  test('disposing invalidates a pending request', () async {
    const session = OwnerSessionToken(uid: 'owner-a', generation: 0);
    final coordinator = DashboardLoadCoordinator<String>();
    final delayed = Completer<String>();
    final pending = coordinator.load(
      session: session,
      isCurrentSession: (_) => true,
      loadData: () => delayed.future,
    );

    coordinator.dispose();
    delayed.complete('stale');

    expect((await pending).status, DashboardLoadStatus.stale);
  });
}
