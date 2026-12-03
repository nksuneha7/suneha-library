import 'dart:async';
import 'dart:io';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my123/services/local_subscription_cache_service.dart';
import 'package:my123/services/owner_setup_confirmation_service.dart';

void main() {
  const uid = 'owner-123';
  final verifiedAt = DateTime.utc(2026, 7, 29, 8);

  OwnerSetupRecord record({
    bool exists = true,
    String ownerUid = uid,
    bool setupComplete = true,
    String accountStatus = 'active',
    DateTime? lastVerifiedAt,
    bool hasPendingWrites = false,
  }) {
    return OwnerSetupRecord(
      exists: exists,
      ownerUid: ownerUid,
      setupComplete: setupComplete,
      accountStatus: accountStatus,
      lastVerifiedAt: lastVerifiedAt ?? verifiedAt,
      hasPendingWrites: hasPendingWrites,
    );
  }

  LocalSubscriptionCache cache({
    String ownerUid = uid,
    int setupSchemaVersion = LocalSubscriptionCache.currentSetupSchemaVersion,
    String setupState = 'confirmed',
    bool setupConfirmed = true,
    bool bootstrapComplete = true,
    String accountStatus = 'active',
    DateTime? setupLastVerifiedAt,
  }) {
    return LocalSubscriptionCache.empty().copyWithSetup(
      ownerUid: ownerUid,
      setupState: setupState,
      setupConfirmed: setupConfirmed,
      libraryBootstrapComplete: bootstrapComplete,
      accountStatus: accountStatus,
      setupLastVerifiedAt: setupLastVerifiedAt ?? verifiedAt,
    );
  }

  test('slow server uses verified same-owner cache within decision timeout',
      () async {
    final remote = _CompleterRemote(Completer<OwnerSetupRecord>());
    final local = _FakeCache(cache());
    final service = OwnerSetupConfirmationService(
      remote: remote,
      cache: local,
      currentUid: () => uid,
      serverTimeout: const Duration(milliseconds: 10),
    );
    final decision = await service.resolve(uid);
    expect(decision.status,
        OwnerSetupStatus.authenticatedOfflineWithVerifiedCache);
    expect(decision.shouldRefreshInBackground, isTrue);
    expect(remote.serverReads, 1);
    expect(local.saveCount, 0);
  });

  test('slow server never admits blocked, missing, or other-owner cache',
      () async {
    for (final cached in [
      cache(setupState: 'blocked', accountStatus: 'blocked'),
      LocalSubscriptionCache.empty(),
      cache(ownerUid: 'another-owner'),
    ]) {
      final service = OwnerSetupConfirmationService(
        remote: _CompleterRemote(Completer<OwnerSetupRecord>()),
        cache: _FakeCache(cached),
        currentUid: () => uid,
        serverTimeout: const Duration(milliseconds: 10),
      );
      final decision = await service.resolve(uid);
      expect(decision.opensDashboard, isFalse);
      expect(
          decision.status,
          cached.accountStatus == 'blocked'
              ? OwnerSetupStatus.blocked
              : OwnerSetupStatus.noVerifiedCache);
    }
  });

  test('authoritative confirmed user opens dashboard and saves cache',
      () async {
    final remote = _FakeRemote(server: record());
    final local = _FakeCache(LocalSubscriptionCache.empty());
    final service = OwnerSetupConfirmationService(
      remote: remote,
      cache: local,
      currentUid: () => uid,
    );

    final decision = await service.resolve(uid);

    expect(decision.status, OwnerSetupStatus.confirmed);
    expect(decision.opensDashboard, isTrue);
    expect(local.value.hasVerifiedSetupFor(uid), isTrue);
  });

  test('cold-start transient server failure retries without manual Retry',
      () async {
    final remote = _SequencedRemote([
      FirebaseException(
        plugin: 'cloud_firestore',
        code: 'internal',
      ),
      record(),
    ], cached: record(exists: false));
    final service = OwnerSetupConfirmationService(
      remote: remote,
      cache: _FakeCache(LocalSubscriptionCache.empty()),
      currentUid: () => uid,
    );

    final decision = await service.resolve(uid);

    expect(decision.status, OwnerSetupStatus.confirmed);
    expect(decision.opensDashboard, isTrue);
    expect(remote.serverReads, 2);
  });

  test('two transient failures retain the existing error decision', () async {
    final remote = _SequencedRemote([
      FirebaseException(plugin: 'cloud_firestore', code: 'unavailable'),
      FirebaseException(plugin: 'cloud_firestore', code: 'unavailable'),
    ], cached: record(exists: false));
    final service = OwnerSetupConfirmationService(
      remote: remote,
      cache: _FakeCache(LocalSubscriptionCache.empty()),
      currentUid: () => uid,
    );

    final decision = await service.resolve(uid);

    expect(decision.status, OwnerSetupStatus.noVerifiedCache);
    expect(decision.opensDashboard, isFalse);
    expect(remote.serverReads, 2);
  });

  test('UID change during retry rejects the stale authoritative result',
      () async {
    var currentUid = uid;
    final remote = _RetryCompleterRemote();
    final local = _FakeCache(LocalSubscriptionCache.empty());
    final service = OwnerSetupConfirmationService(
      remote: remote,
      cache: local,
      currentUid: () => currentUid,
    );

    final pending = service.resolve(uid);
    for (var turn = 0; turn < 5 && remote.serverReads < 2; turn++) {
      await Future<void>.delayed(Duration.zero);
    }
    expect(remote.serverReads, 2);
    currentUid = 'owner-b';
    remote.second.complete(record());

    final decision = await pending;
    expect(decision.status, OwnerSetupStatus.noVerifiedCache);
    expect(decision.opensDashboard, isFalse);
    expect(local.saveCount, 0);
  });

  test('local cache failure cannot reject authoritative confirmation',
      () async {
    final local = _FakeCache(
      LocalSubscriptionCache.empty(),
      saveError: StateError('cache busy'),
    );
    final service = OwnerSetupConfirmationService(
      remote: _FakeRemote(server: record()),
      cache: local,
      currentUid: () => uid,
    );

    final decision = await service.resolve(uid);

    expect(decision.status, OwnerSetupStatus.confirmed);
    expect(decision.opensDashboard, isTrue);
    expect(local.saveCount, 1);
  });

  test('local cache failure cannot weaken authoritative blocked status',
      () async {
    final service = OwnerSetupConfirmationService(
      remote: _FakeRemote(server: record(accountStatus: 'blocked')),
      cache: _FakeCache(
        LocalSubscriptionCache.empty(),
        saveError: StateError('cache busy'),
      ),
      currentUid: () => uid,
    );

    final decision = await service.resolve(uid);

    expect(decision.status, OwnerSetupStatus.blocked);
    expect(decision.opensDashboard, isFalse);
  });

  test('network unavailable uses verified cache without becoming pending',
      () async {
    final remote = _FakeRemote(serverError: const SocketException('offline'));
    final local = _FakeCache(cache());
    final service = OwnerSetupConfirmationService(
      remote: remote,
      cache: local,
      currentUid: () => uid,
    );

    final decision = await service.resolve(uid);

    expect(
      decision.status,
      OwnerSetupStatus.authenticatedOfflineWithVerifiedCache,
    );
    expect(decision.connectivity, OwnerSetupConnectivity.networkUnavailable);
    expect(decision.status, isNot(OwnerSetupStatus.pending));
    expect(decision.opensDashboard, isTrue);
  });

  test('server timeout does not overwrite confirmed local state', () async {
    final original = cache();
    final remote = _FakeRemote(serverError: TimeoutException('timeout'));
    final local = _FakeCache(original);
    final service = OwnerSetupConfirmationService(
      remote: remote,
      cache: local,
      currentUid: () => uid,
    );

    await service.resolve(uid);

    expect(local.saveCount, 0);
    expect(identical(local.value, original), isTrue);
  });

  test('permission denied cannot fall back to a confirmed cache', () async {
    final remote = _FakeRemote(
      serverError: FirebaseException(
        plugin: 'cloud_firestore',
        code: 'permission-denied',
      ),
    );
    final service = OwnerSetupConfirmationService(
      remote: remote,
      cache: _FakeCache(cache()),
      currentUid: () => uid,
    );

    final decision = await service.resolve(uid);

    expect(decision.status, OwnerSetupStatus.noVerifiedCache);
    expect(decision.opensDashboard, isFalse);
    expect(remote.serverReads, 1);
  });

  test('non-transient Firebase failures are never automatically retried',
      () async {
    for (final code in const {
      'unauthenticated',
      'invalid-argument',
      'data-loss',
      'failed-precondition',
      'unknown',
    }) {
      final remote = _FakeRemote(
        serverError: FirebaseException(
          plugin: 'cloud_firestore',
          code: code,
        ),
      );
      final service = OwnerSetupConfirmationService(
        remote: remote,
        cache: _FakeCache(LocalSubscriptionCache.empty()),
        currentUid: () => uid,
      );

      final decision = await service.resolve(uid);

      expect(decision.opensDashboard, isFalse, reason: code);
      expect(remote.serverReads, 1, reason: code);
    }
  });

  test('authoritative missing profile is final and is not retried', () async {
    final remote = _FakeRemote(server: record(exists: false));
    final service = OwnerSetupConfirmationService(
      remote: remote,
      cache: _FakeCache(LocalSubscriptionCache.empty()),
      currentUid: () => uid,
    );

    final decision = await service.resolve(uid);

    expect(decision.status, OwnerSetupStatus.pending);
    expect(decision.opensDashboard, isFalse);
    expect(remote.serverReads, 1);
  });

  test('first login without verified cache requires internet', () async {
    final remote = _FakeRemote(
      serverError: const SocketException('offline'),
      cacheError: StateError('cache miss'),
    );
    final service = OwnerSetupConfirmationService(
      remote: remote,
      cache: _FakeCache(LocalSubscriptionCache.empty()),
      currentUid: () => uid,
    );

    final decision = await service.resolve(uid);

    expect(decision.status, OwnerSetupStatus.noVerifiedCache);
    expect(decision.connectivity, OwnerSetupConnectivity.networkUnavailable);
    expect(decision.opensDashboard, isFalse);
  });

  test('UID mismatch never reuses another owner cache', () async {
    final remote = _FakeRemote(
      serverError: const SocketException('offline'),
      cache: record(ownerUid: 'other-owner'),
    );
    final service = OwnerSetupConfirmationService(
      remote: remote,
      cache: _FakeCache(cache(ownerUid: 'other-owner')),
      currentUid: () => uid,
    );

    final decision = await service.resolve(uid);

    expect(decision.status, OwnerSetupStatus.noVerifiedCache);
    expect(decision.opensDashboard, isFalse);
  });

  test('server-confirmed pending setup stays pending', () async {
    final service = OwnerSetupConfirmationService(
      remote: _FakeRemote(server: record(setupComplete: false)),
      cache: _FakeCache(cache()),
      currentUid: () => uid,
    );

    final decision = await service.resolve(uid);

    expect(decision.status, OwnerSetupStatus.pending);
    expect(decision.opensDashboard, isFalse);
  });

  test('server-confirmed blocked account never opens dashboard', () async {
    final service = OwnerSetupConfirmationService(
      remote: _FakeRemote(server: record(accountStatus: 'blocked')),
      cache: _FakeCache(cache()),
      currentUid: () => uid,
    );

    final decision = await service.resolve(uid);

    expect(decision.status, OwnerSetupStatus.blocked);
    expect(decision.opensDashboard, isFalse);
  });

  test('persisted blocked state outranks an older active Firestore cache',
      () async {
    final service = OwnerSetupConfirmationService(
      remote: _FakeRemote(
        serverError: const SocketException('offline'),
        cache: record(),
      ),
      cache: _FakeCache(
        cache(
          setupState: 'blocked',
          setupConfirmed: false,
          bootstrapComplete: false,
          accountStatus: 'blocked',
        ),
      ),
      currentUid: () => uid,
    );

    final decision = await service.resolve(uid);

    expect(decision.status, OwnerSetupStatus.blocked);
    expect(decision.opensDashboard, isFalse);
  });

  test('persisted pending state cannot become confirmed from older cache',
      () async {
    final service = OwnerSetupConfirmationService(
      remote: _FakeRemote(
        serverError: const SocketException('offline'),
        cache: record(),
      ),
      cache: _FakeCache(
        cache(
          setupState: 'pending',
          setupConfirmed: false,
          bootstrapComplete: false,
        ),
      ),
      currentUid: () => uid,
    );

    final decision = await service.resolve(uid);

    expect(decision.status, OwnerSetupStatus.pending);
    expect(decision.opensDashboard, isFalse);
  });

  test('internet restoration refreshes cached state authoritatively', () async {
    final remote = _SequencedRemote([
      const SocketException('offline'),
      record(),
    ], cached: record());
    final service = OwnerSetupConfirmationService(
      remote: remote,
      cache: _FakeCache(cache()),
      currentUid: () => uid,
    );

    final offline = await service.resolve(uid);
    final restored = await service.resolve(uid);

    expect(
      offline.status,
      OwnerSetupStatus.authenticatedOfflineWithVerifiedCache,
    );
    expect(restored.status, OwnerSetupStatus.confirmed);
    expect(remote.serverReads, 2);
  });

  test('failed background refresh never erases valid cache', () async {
    final original = cache();
    final local = _FakeCache(original);
    final service = OwnerSetupConfirmationService(
      remote: _FakeRemote(
        serverError: StateError('server down'),
        cacheError: StateError('cache unavailable'),
      ),
      cache: local,
      currentUid: () => uid,
    );

    final decision = await service.resolve(uid);

    expect(decision.opensDashboard, isTrue);
    expect(local.saveCount, 0);
    expect(identical(local.value, original), isTrue);
  });

  test('pending Firestore writes cannot create verified setup cache', () async {
    final service = OwnerSetupConfirmationService(
      remote: _FakeRemote(
        serverError: const SocketException('offline'),
        cache: record(hasPendingWrites: true),
      ),
      cache: _FakeCache(LocalSubscriptionCache.empty()),
      currentUid: () => uid,
    );

    final decision = await service.resolve(uid);

    expect(decision.status, OwnerSetupStatus.noVerifiedCache);
  });

  test('malformed setup cache fails safely', () async {
    final malformed = LocalSubscriptionCache(
      schemaVersion: LocalSubscriptionCache.currentSchemaVersion,
      ownerUid: uid,
      planId: '',
      subscriptionStatus: 'none',
      isActive: false,
      expiryDate: null,
      lastSyncedAt: null,
      trustedServerTimeAtSync: null,
      localWallClockAtSync: null,
      setupSchemaVersion: 0,
      setupState: 'confirmed',
      setupConfirmed: true,
      libraryBootstrapComplete: true,
      accountStatus: 'active',
      setupLastVerifiedAt: verifiedAt,
    );
    final service = OwnerSetupConfirmationService(
      remote: _FakeRemote(
        serverError: const SocketException('offline'),
        cacheError: StateError('cache miss'),
      ),
      cache: _FakeCache(malformed),
      currentUid: () => uid,
    );

    expect(
      (await service.resolve(uid)).status,
      OwnerSetupStatus.noVerifiedCache,
    );
  });

  test('concurrent refresh requests are deduplicated', () async {
    final completer = Completer<OwnerSetupRecord>();
    final remote = _CompleterRemote(completer);
    final service = OwnerSetupConfirmationService(
      remote: remote,
      cache: _FakeCache(LocalSubscriptionCache.empty()),
      currentUid: () => uid,
    );

    final first = service.resolve(uid);
    final second = service.resolve(uid);
    expect(identical(first, second), isTrue);
    completer.complete(record());
    await Future.wait([first, second]);

    expect(remote.serverReads, 1);
  });

  test('account switch rejects stale authoritative response', () async {
    var currentUid = uid;
    final completer = Completer<OwnerSetupRecord>();
    final local = _FakeCache(LocalSubscriptionCache.empty());
    final service = OwnerSetupConfirmationService(
      remote: _CompleterRemote(completer),
      cache: local,
      currentUid: () => currentUid,
    );

    final pending = service.resolve(uid);
    currentUid = 'other-owner';
    completer.complete(record());
    final decision = await pending;

    expect(decision.status, OwnerSetupStatus.noVerifiedCache);
    expect(local.saveCount, 0);
  });

  test('logout and account switch require setup cache clearing', () {
    expect(
      shouldClearLocalCacheForAuthTransition(
        previousUid: uid,
        nextUid: null,
      ),
      isTrue,
    );
    expect(
      shouldClearLocalCacheForAuthTransition(
        previousUid: uid,
        nextUid: 'other-owner',
      ),
      isTrue,
    );
    expect(
      shouldClearLocalCacheForAuthTransition(
        previousUid: uid,
        nextUid: uid,
      ),
      isFalse,
    );
  });
}

class _FakeRemote implements OwnerSetupRemoteDataSource {
  _FakeRemote({
    this.server,
    this.cache,
    this.serverError,
    this.cacheError,
  });

  final OwnerSetupRecord? server;
  final OwnerSetupRecord? cache;
  final Object? serverError;
  final Object? cacheError;
  int serverReads = 0;

  @override
  Future<OwnerSetupRecord> readServer(String uid) async {
    serverReads++;
    if (serverError != null) throw serverError!;
    return server!;
  }

  @override
  Future<OwnerSetupRecord> readCache(String uid) async {
    if (cacheError != null) throw cacheError!;
    return cache!;
  }
}

class _SequencedRemote implements OwnerSetupRemoteDataSource {
  _SequencedRemote(this.results, {required this.cached});

  final List<Object> results;
  final OwnerSetupRecord cached;
  int serverReads = 0;

  @override
  Future<OwnerSetupRecord> readServer(String uid) async {
    final result = results[serverReads++];
    if (result is OwnerSetupRecord) return result;
    throw result;
  }

  @override
  Future<OwnerSetupRecord> readCache(String uid) async => cached;
}

class _CompleterRemote implements OwnerSetupRemoteDataSource {
  _CompleterRemote(this.completer);

  final Completer<OwnerSetupRecord> completer;
  int serverReads = 0;

  @override
  Future<OwnerSetupRecord> readServer(String uid) {
    serverReads++;
    return completer.future;
  }

  @override
  Future<OwnerSetupRecord> readCache(String uid) {
    throw UnimplementedError();
  }
}

class _RetryCompleterRemote implements OwnerSetupRemoteDataSource {
  final Completer<OwnerSetupRecord> second = Completer<OwnerSetupRecord>();
  int serverReads = 0;

  @override
  Future<OwnerSetupRecord> readServer(String uid) {
    serverReads++;
    if (serverReads == 1) {
      throw FirebaseException(
        plugin: 'cloud_firestore',
        code: 'internal',
      );
    }
    return second.future;
  }

  @override
  Future<OwnerSetupRecord> readCache(String uid) {
    throw UnimplementedError();
  }
}

class _FakeCache implements OwnerSetupCacheDataSource {
  _FakeCache(this.value, {this.saveError});

  LocalSubscriptionCache value;
  final Object? saveError;
  int saveCount = 0;

  @override
  Future<LocalSubscriptionCache> read() async => value;

  @override
  Future<void> save({
    required String ownerUid,
    required String setupState,
    required bool setupConfirmed,
    required bool libraryBootstrapComplete,
    required String accountStatus,
    required DateTime? setupLastVerifiedAt,
  }) async {
    saveCount++;
    if (saveError != null) throw saveError!;
    value = value.copyWithSetup(
      ownerUid: ownerUid,
      setupState: setupState,
      setupConfirmed: setupConfirmed,
      libraryBootstrapComplete: libraryBootstrapComplete,
      accountStatus: accountStatus,
      setupLastVerifiedAt: setupLastVerifiedAt,
    );
  }
}
