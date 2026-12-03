import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:my123/services/local_subscription_cache_service.dart';
import 'package:my123/services/subscription_write_guard_service.dart';

void main() {
  const uid = 'owner-123';
  final trustedAt = DateTime.utc(2026, 7, 15, 8);

  LocalSubscriptionCache cache({
    String ownerUid = uid,
    int schemaVersion = LocalSubscriptionCache.currentSchemaVersion,
    String status = 'active',
    DateTime? expiryDate,
    DateTime? trustedServerTimeAtSync,
    bool omitTrustedTime = false,
  }) {
    return LocalSubscriptionCache(
      schemaVersion: schemaVersion,
      ownerUid: ownerUid,
      planId: 'plan-basic',
      subscriptionStatus: status,
      isActive: true,
      expiryDate: expiryDate ?? trustedAt.add(const Duration(days: 1)),
      lastSyncedAt:
          omitTrustedTime ? null : trustedServerTimeAtSync ?? trustedAt,
      trustedServerTimeAtSync:
          omitTrustedTime ? null : trustedServerTimeAtSync ?? trustedAt,
      localWallClockAtSync: null,
    );
  }

  TrustedSubscriptionRuntimeSession runtimeSession({
    String ownerUid = uid,
    int schemaVersion = LocalSubscriptionCache.currentSchemaVersion,
    String status = 'active',
    DateTime? expiryDate,
    Duration elapsed = Duration.zero,
  }) {
    return TrustedSubscriptionRuntimeSession(
      schemaVersion: schemaVersion,
      ownerUid: ownerUid,
      subscriptionStatus: status,
      expiryDate: expiryDate ?? trustedAt.add(const Duration(days: 1)),
      trustedServerTimeAtRuntimeSync: trustedAt,
      elapsedProvider: () => elapsed,
    );
  }

  test('persisted cache never authorizes protected writes after restart', () {
    final subject = cache();

    expect(subject.allowsWritesFor(uid), isFalse);
    expect(subject.allowsWrites, isFalse);
  });

  test('runtime monotonic session allows a valid subscription', () {
    final subject = runtimeSession(elapsed: const Duration(minutes: 30));

    expect(subject.allowsWritesFor(uid), isTrue);
  });

  test('runtime monotonic session denies an expired subscription', () {
    final subject = runtimeSession(
      expiryDate: trustedAt.add(const Duration(minutes: 10)),
      elapsed: const Duration(minutes: 11),
    );

    expect(subject.allowsWritesFor(uid), isFalse);
  });

  test('changing wall clock backward cannot extend runtime authorization', () {
    final subject = runtimeSession(
      expiryDate: trustedAt.add(const Duration(minutes: 10)),
      elapsed: const Duration(minutes: 11),
    );

    expect(subject.allowsWritesFor(uid), isFalse);
  });

  test('changing wall clock forward cannot expire runtime authorization early',
      () {
    final subject = runtimeSession(
      expiryDate: trustedAt.add(const Duration(days: 1)),
      elapsed: const Duration(minutes: 5),
    );

    expect(subject.allowsWritesFor(uid), isTrue);
  });

  test('runtime session older than freshness window denies writes', () {
    final subject = runtimeSession(elapsed: const Duration(hours: 25));

    expect(subject.allowsWritesFor(uid), isFalse);
  });

  test('UID mismatch denies access', () {
    final subject = runtimeSession(ownerUid: 'other-owner');

    expect(subject.allowsWritesFor(uid), isFalse);
  });

  test('legacy cache denies writes', () {
    final subject = cache(schemaVersion: 1);

    expect(subject.allowsWritesFor(uid), isFalse);
  });

  test('legacy runtime schema denies writes', () {
    final subject = runtimeSession(schemaVersion: 1);

    expect(subject.allowsWritesFor(uid), isFalse);
  });

  test('non-write-eligible runtime status denies writes', () {
    final subject = runtimeSession(status: 'expired');

    expect(subject.allowsWritesFor(uid), isFalse);
  });

  test('missing trusted time cannot create a runtime session', () {
    final subject = cache(omitTrustedTime: true);

    expect(
      () => TrustedSubscriptionRuntimeSession.fromCache(
        cache: subject,
        elapsedProvider: () => Duration.zero,
      ),
      throwsStateError,
    );
  });

  test('guard allows a valid runtime session without a second refresh',
      () async {
    var refreshCount = 0;
    final guard = SubscriptionWriteGuard(
      currentUidProvider: () => uid,
      runtimeWriteAuthorizer: (_) => true,
      serverRefreshRunner: (_) async => refreshCount++,
    );

    await guard.ensureWriteAllowed();

    expect(refreshCount, 0);
  });

  test('guard refreshes when runtime session is absent', () async {
    var refreshCount = 0;
    var allowed = false;
    final guard = SubscriptionWriteGuard(
      currentUidProvider: () => uid,
      runtimeWriteAuthorizer: (_) => allowed,
      serverRefreshRunner: (_) async {
        refreshCount++;
        allowed = true;
      },
    );

    await guard.ensureWriteAllowed();

    expect(refreshCount, 1);
  });

  test('guard denies when refresh fails', () async {
    final guard = SubscriptionWriteGuard(
      currentUidProvider: () => uid,
      runtimeWriteAuthorizer: (_) => false,
      serverRefreshRunner: (_) async => throw StateError('offline'),
    );

    await expectLater(
      guard.ensureWriteAllowed(),
      throwsA(isA<SubscriptionRevalidationRequiredException>()),
    );
  });

  test('guard deduplicates concurrent refresh calls', () async {
    var refreshCount = 0;
    var allowed = false;
    final completer = Completer<void>();
    final guard = SubscriptionWriteGuard(
      currentUidProvider: () => uid,
      runtimeWriteAuthorizer: (_) => allowed,
      serverRefreshRunner: (_) {
        refreshCount++;
        return completer.future.then((_) {
          allowed = true;
        });
      },
    );

    final first = guard.ensureWriteAllowed();
    final second = guard.ensureWriteAllowed();
    completer.complete();
    await Future.wait([first, second]);

    expect(refreshCount, 1);
  });

  test('guard never reuses an Owner A refresh for Owner B', () async {
    String? currentUid = 'owner-a';
    final allowedUids = <String>{};
    final ownerARefresh = Completer<void>();
    var ownerARefreshes = 0;
    var ownerBRefreshes = 0;
    final guard = SubscriptionWriteGuard(
      currentUidProvider: () => currentUid,
      runtimeWriteAuthorizer: allowedUids.contains,
      serverRefreshRunner: (uid) {
        if (uid == 'owner-a') {
          ownerARefreshes++;
          return ownerARefresh.future.then((_) => allowedUids.add(uid));
        }
        ownerBRefreshes++;
        allowedUids.add(uid);
        return Future<void>.value();
      },
    );

    final staleOwnerARequest = guard.ensureWriteAllowed();
    currentUid = 'owner-b';
    await guard.ensureWriteAllowed();

    expect(ownerARefreshes, 1);
    expect(ownerBRefreshes, 1);
    expect(allowedUids, contains('owner-b'));

    ownerARefresh.complete();
    await expectLater(
      staleOwnerARequest,
      throwsA(isA<SubscriptionRevalidationRequiredException>()),
    );
  });

  test('logout invalidates an in-flight guard refresh', () async {
    String? currentUid = 'owner-a';
    final firstRefresh = Completer<void>();
    var refreshes = 0;
    final guard = SubscriptionWriteGuard(
      currentUidProvider: () => currentUid,
      runtimeWriteAuthorizer: (uid) => uid == 'owner-b',
      serverRefreshRunner: (uid) {
        refreshes++;
        return uid == 'owner-a' ? firstRefresh.future : Future<void>.value();
      },
    );

    final staleRequest = guard.ensureWriteAllowed();
    currentUid = null;
    guard.clearRuntimeSession();
    currentUid = 'owner-b';
    await guard.ensureWriteAllowed();

    expect(refreshes, 1);
    firstRefresh.complete();
    await expectLater(
      staleRequest,
      throwsA(isA<SubscriptionRevalidationRequiredException>()),
    );
  });
}
