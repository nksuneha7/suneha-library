import 'dart:async';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import 'local_subscription_cache_service.dart';
import 'owner_session_debug_log.dart';

enum OwnerSetupStatus {
  loading,
  confirmed,
  pending,
  blocked,
  noVerifiedCache,
  authenticatedOfflineWithVerifiedCache,
}

enum OwnerSetupConnectivity {
  online,
  networkUnavailable,
  serverUnavailable,
}

class OwnerSetupDecision {
  const OwnerSetupDecision({
    required this.status,
    required this.connectivity,
    this.accountStatus = '',
  });

  final OwnerSetupStatus status;
  final OwnerSetupConnectivity connectivity;
  final String accountStatus;

  bool get opensDashboard =>
      status == OwnerSetupStatus.confirmed ||
      status == OwnerSetupStatus.authenticatedOfflineWithVerifiedCache;

  bool get shouldRefreshInBackground =>
      status == OwnerSetupStatus.authenticatedOfflineWithVerifiedCache;
}

class OwnerSetupRecord {
  const OwnerSetupRecord({
    required this.exists,
    required this.ownerUid,
    required this.setupComplete,
    required this.accountStatus,
    required this.lastVerifiedAt,
    this.hasPendingWrites = false,
  });

  final bool exists;
  final String ownerUid;
  final bool setupComplete;
  final String accountStatus;
  final DateTime? lastVerifiedAt;
  final bool hasPendingWrites;

  bool isIdentityValidFor(String uid) {
    return exists &&
        uid.isNotEmpty &&
        ownerUid == uid &&
        lastVerifiedAt != null;
  }

  bool get isBlocked =>
      const {'blocked', 'disabled', 'rejected'}.contains(accountStatus);
}

abstract interface class OwnerSetupRemoteDataSource {
  Future<OwnerSetupRecord> readServer(String uid);

  Future<OwnerSetupRecord> readCache(String uid);
}

abstract interface class OwnerSetupCacheDataSource {
  Future<LocalSubscriptionCache> read();

  Future<void> save({
    required String ownerUid,
    required String setupState,
    required bool setupConfirmed,
    required bool libraryBootstrapComplete,
    required String accountStatus,
    required DateTime? setupLastVerifiedAt,
  });
}

abstract interface class OwnerSetupResolver {
  Future<OwnerSetupDecision> resolve(String uid);
}

class OwnerSetupConfirmationService implements OwnerSetupResolver {
  OwnerSetupConfirmationService({
    required OwnerSetupRemoteDataSource remote,
    required OwnerSetupCacheDataSource cache,
    required String? Function() currentUid,
    this.serverTimeout = const Duration(seconds: 3),
  })  : _remote = remote,
        _cache = cache,
        _currentUid = currentUid;

  static final OwnerSetupConfirmationService instance =
      OwnerSetupConfirmationService(
    remote: _FirebaseOwnerSetupRemoteDataSource(),
    cache: _LocalOwnerSetupCacheDataSource(),
    currentUid: () => FirebaseAuth.instance.currentUser?.uid,
  );

  final Duration serverTimeout;
  final OwnerSetupRemoteDataSource _remote;
  final OwnerSetupCacheDataSource _cache;
  final String? Function() _currentUid;
  Future<OwnerSetupDecision>? _inFlight;
  String? _inFlightUid;

  @override
  Future<OwnerSetupDecision> resolve(String uid) {
    final active = _inFlight;
    if (active != null && _inFlightUid == uid) return active;

    late final Future<OwnerSetupDecision> tracked;
    tracked = _resolve(uid).whenComplete(() {
      if (identical(_inFlight, tracked)) {
        _inFlight = null;
        _inFlightUid = null;
      }
    });
    _inFlight = tracked;
    _inFlightUid = uid;
    return tracked;
  }

  Future<OwnerSetupDecision> _resolve(String uid) async {
    if (uid.isEmpty || _currentUid() != uid) {
      ownerSessionDebugLog(
        operation: 'setup_resolve_guard',
        state: 'end',
        target: 'initial_uid_check',
        uid: uid,
        generation: OwnerSessionDebugContext.generation,
        details: <String, Object?>{
          'uidEmpty': uid.isEmpty,
          'currentUidMatches': _currentUid() == uid,
        },
      );
      return const OwnerSetupDecision(
        status: OwnerSetupStatus.noVerifiedCache,
        connectivity: OwnerSetupConnectivity.online,
      );
    }

    try {
      final record = await _readAuthoritativeRecord(uid);
      if (_currentUid() != uid) {
        ownerSessionDebugLog(
          operation: 'setup_resolve_guard',
          state: 'end',
          target: 'post_read_uid_check',
          uid: uid,
          generation: OwnerSessionDebugContext.generation,
          details: <String, Object?>{
            'currentUidMatches': false,
          },
        );
        return const OwnerSetupDecision(
          status: OwnerSetupStatus.noVerifiedCache,
          connectivity: OwnerSetupConnectivity.online,
        );
      }
      return _acceptAuthoritativeRecord(uid, record);
    } catch (error) {
      final connectivity = _connectivityFor(error);
      if (_isAuthorizationFailure(error)) {
        return OwnerSetupDecision(
          status: OwnerSetupStatus.noVerifiedCache,
          connectivity: connectivity,
        );
      }
      return _resolveOffline(uid, connectivity);
    }
  }

  Future<OwnerSetupRecord> _readAuthoritativeRecord(String uid) async {
    const maxAttempts = 2;
    for (var attempt = 1; attempt <= maxAttempts; attempt++) {
      if (_currentUid() != uid) {
        throw StateError('Authenticated owner changed during setup check.');
      }
      ownerSessionDebugLog(
        operation: 'setup_profile_read_$attempt',
        state: 'start',
        uid: uid,
        generation: OwnerSessionDebugContext.generation,
      );
      try {
        final record = await _remote.readServer(uid).timeout(serverTimeout);
        ownerSessionDebugLog(
          operation: 'setup_profile_read_$attempt',
          state: 'end',
          uid: uid,
          generation: OwnerSessionDebugContext.generation,
        );
        return record;
      } catch (error, stackTrace) {
        ownerSessionDebugLog(
          operation: 'setup_profile_read_$attempt',
          state: 'error',
          target: '_remote.readServer',
          uid: uid,
          generation: OwnerSessionDebugContext.generation,
          error: error,
          stackTrace: stackTrace,
        );
        final canRetry = attempt < maxAttempts &&
            _currentUid() == uid &&
            _isRetryableColdStartFailure(error);
        if (!canRetry) rethrow;
      }
    }
    throw StateError('Setup verification exhausted all server attempts.');
  }

  Future<OwnerSetupDecision> _acceptAuthoritativeRecord(
    String uid,
    OwnerSetupRecord record,
  ) async {
    ownerSessionDebugLog(
      operation: 'setup_record_validation',
      state: 'end',
      target: 'authoritative_record',
      uid: uid,
      generation: OwnerSessionDebugContext.generation,
      details: <String, Object?>{
        'exists': record.exists,
        'ownerUidMatches': record.ownerUid == uid,
        'setupComplete': record.setupComplete,
        'accountStatus': record.accountStatus,
        'hasLastVerifiedAt': record.lastVerifiedAt != null,
        'hasPendingWrites': record.hasPendingWrites,
        'identityValid': record.isIdentityValidFor(uid),
        'isBlocked': record.isBlocked,
      },
    );
    if (!record.exists) {
      await _saveRecordBestEffort(uid, record, state: 'pending');
      return const OwnerSetupDecision(
        status: OwnerSetupStatus.pending,
        connectivity: OwnerSetupConnectivity.online,
      );
    }

    if (!record.isIdentityValidFor(uid)) {
      return const OwnerSetupDecision(
        status: OwnerSetupStatus.noVerifiedCache,
        connectivity: OwnerSetupConnectivity.online,
      );
    }

    if (record.isBlocked) {
      await _saveRecordBestEffort(uid, record, state: 'blocked');
      return OwnerSetupDecision(
        status: OwnerSetupStatus.blocked,
        connectivity: OwnerSetupConnectivity.online,
        accountStatus: record.accountStatus,
      );
    }

    if (!record.setupComplete) {
      await _saveRecordBestEffort(uid, record, state: 'pending');
      return const OwnerSetupDecision(
        status: OwnerSetupStatus.pending,
        connectivity: OwnerSetupConnectivity.online,
      );
    }

    await _saveRecordBestEffort(uid, record, state: 'confirmed');
    return const OwnerSetupDecision(
      status: OwnerSetupStatus.confirmed,
      connectivity: OwnerSetupConnectivity.online,
    );
  }

  Future<OwnerSetupDecision> _resolveOffline(
    String uid,
    OwnerSetupConnectivity connectivity,
  ) async {
    if (_currentUid() != uid) {
      return OwnerSetupDecision(
        status: OwnerSetupStatus.noVerifiedCache,
        connectivity: connectivity,
      );
    }

    final persisted = await _cache.read();
    if (_currentUid() != uid) {
      return OwnerSetupDecision(
        status: OwnerSetupStatus.noVerifiedCache,
        connectivity: connectivity,
      );
    }
    if (persisted.hasVerifiedSetupFor(uid)) {
      return OwnerSetupDecision(
        status: OwnerSetupStatus.authenticatedOfflineWithVerifiedCache,
        connectivity: connectivity,
        accountStatus: persisted.accountStatus,
      );
    }
    if (persisted.hasAuthoritativeSetupStateFor(uid) &&
        (persisted.setupState == 'blocked' ||
            const {'blocked', 'disabled', 'rejected'}
                .contains(persisted.accountStatus))) {
      return OwnerSetupDecision(
        status: OwnerSetupStatus.blocked,
        connectivity: connectivity,
        accountStatus: persisted.accountStatus,
      );
    }
    if (persisted.hasAuthoritativeSetupStateFor(uid) &&
        persisted.setupState == 'pending') {
      return OwnerSetupDecision(
        status: OwnerSetupStatus.pending,
        connectivity: connectivity,
        accountStatus: persisted.accountStatus,
      );
    }

    try {
      final cachedRecord = await _remote.readCache(uid);
      if (_currentUid() != uid ||
          cachedRecord.hasPendingWrites ||
          !cachedRecord.isIdentityValidFor(uid)) {
        return OwnerSetupDecision(
          status: OwnerSetupStatus.noVerifiedCache,
          connectivity: connectivity,
        );
      }

      if (cachedRecord.isBlocked) {
        await _saveRecord(uid, cachedRecord, state: 'blocked');
        return OwnerSetupDecision(
          status: OwnerSetupStatus.blocked,
          connectivity: connectivity,
          accountStatus: cachedRecord.accountStatus,
        );
      }
      if (!cachedRecord.setupComplete) {
        await _saveRecord(uid, cachedRecord, state: 'pending');
        return OwnerSetupDecision(
          status: OwnerSetupStatus.pending,
          connectivity: connectivity,
        );
      }

      await _saveRecord(uid, cachedRecord, state: 'confirmed');
      return OwnerSetupDecision(
        status: OwnerSetupStatus.authenticatedOfflineWithVerifiedCache,
        connectivity: connectivity,
        accountStatus: cachedRecord.accountStatus,
      );
    } catch (_) {
      return OwnerSetupDecision(
        status: OwnerSetupStatus.noVerifiedCache,
        connectivity: connectivity,
      );
    }
  }

  Future<void> _saveRecord(
    String uid,
    OwnerSetupRecord record, {
    required String state,
  }) async {
    if (_currentUid() != uid) return;
    try {
      await _cache.save(
        ownerUid: uid,
        setupState: state,
        setupConfirmed: state == 'confirmed',
        libraryBootstrapComplete: state == 'confirmed' && record.setupComplete,
        accountStatus: record.accountStatus,
        setupLastVerifiedAt: record.lastVerifiedAt,
      );
    } catch (error, stackTrace) {
      ownerSessionDebugLog(
        operation: 'setup_cache_save',
        state: 'error',
        target: '_cache.save',
        uid: uid,
        generation: OwnerSessionDebugContext.generation,
        error: error,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  Future<void> _saveRecordBestEffort(
    String uid,
    OwnerSetupRecord record, {
    required String state,
  }) async {
    try {
      await _saveRecord(uid, record, state: state);
    } catch (_) {
      // _saveRecord logs the source failure; best-effort persistence stays best-effort.
    }
  }
}

class _FirebaseOwnerSetupRemoteDataSource
    implements OwnerSetupRemoteDataSource {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  @override
  Future<OwnerSetupRecord> readServer(String uid) {
    return _read(uid, Source.server);
  }

  @override
  Future<OwnerSetupRecord> readCache(String uid) {
    return _read(uid, Source.cache);
  }

  Future<OwnerSetupRecord> _read(String uid, Source source) async {
    final snapshot = await _firestore
        .collection('users')
        .doc(uid)
        .get(GetOptions(source: source));
    final data = snapshot.data();
    return OwnerSetupRecord(
      exists: snapshot.exists && data != null,
      ownerUid: (data?['uid'] ?? '').toString().trim(),
      setupComplete: data?['isLibrarySetupComplete'] == true,
      accountStatus:
          (data?['status'] ?? 'active').toString().trim().toLowerCase(),
      lastVerifiedAt: _toDate(data?['updatedAt']),
      hasPendingWrites: snapshot.metadata.hasPendingWrites,
    );
  }
}

class _LocalOwnerSetupCacheDataSource implements OwnerSetupCacheDataSource {
  final LocalSubscriptionCacheService _service =
      LocalSubscriptionCacheService.instance;

  @override
  Future<LocalSubscriptionCache> read() => _service.read();

  @override
  Future<void> save({
    required String ownerUid,
    required String setupState,
    required bool setupConfirmed,
    required bool libraryBootstrapComplete,
    required String accountStatus,
    required DateTime? setupLastVerifiedAt,
  }) {
    return _service.saveSetupState(
      ownerUid: ownerUid,
      setupState: setupState,
      setupConfirmed: setupConfirmed,
      libraryBootstrapComplete: libraryBootstrapComplete,
      accountStatus: accountStatus,
      setupLastVerifiedAt: setupLastVerifiedAt,
    );
  }
}

OwnerSetupConnectivity _connectivityFor(Object error) {
  if (error is TimeoutException || error is SocketException) {
    return OwnerSetupConnectivity.networkUnavailable;
  }
  if (error is FirebaseException) {
    if (const {
      'unavailable',
      'deadline-exceeded',
      'cancelled',
      'network-request-failed',
    }.contains(error.code)) {
      return OwnerSetupConnectivity.networkUnavailable;
    }
  }
  return OwnerSetupConnectivity.serverUnavailable;
}

bool _isAuthorizationFailure(Object error) {
  return error is FirebaseException &&
      const {'permission-denied', 'unauthenticated'}.contains(error.code);
}

bool _isRetryableColdStartFailure(Object error) {
  return error is FirebaseException &&
      const {
        'cancelled',
        'deadline-exceeded',
        'internal',
        'network-request-failed',
        'unavailable',
      }.contains(error.code);
}

DateTime? _toDate(dynamic value) {
  if (value is Timestamp) return value.toDate().toUtc();
  if (value is DateTime) return value.toUtc();
  return DateTime.tryParse(value?.toString() ?? '')?.toUtc();
}
