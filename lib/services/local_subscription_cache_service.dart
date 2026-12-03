import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import 'local_subscription_cache_store.dart';
import 'owner_session_debug_log.dart';
import 'trusted_time_service.dart';

class LocalSubscriptionCache {
  static const int currentSchemaVersion = 2;
  static const int currentSetupSchemaVersion = 1;
  static const Duration trustedTimeFreshness = Duration(hours: 24);

  final int schemaVersion;
  final String ownerUid;
  final String planId;
  final String subscriptionStatus;
  final bool isActive;
  final DateTime? expiryDate;
  final DateTime? lastSyncedAt;
  final DateTime? trustedServerTimeAtSync;
  final DateTime? localWallClockAtSync;
  final int setupSchemaVersion;
  final String setupState;
  final bool setupConfirmed;
  final bool libraryBootstrapComplete;
  final String accountStatus;
  final DateTime? setupLastVerifiedAt;

  const LocalSubscriptionCache({
    required this.schemaVersion,
    required this.ownerUid,
    required this.planId,
    required this.subscriptionStatus,
    required this.isActive,
    required this.expiryDate,
    required this.lastSyncedAt,
    required this.trustedServerTimeAtSync,
    required this.localWallClockAtSync,
    this.setupSchemaVersion = 0,
    this.setupState = 'unknown',
    this.setupConfirmed = false,
    this.libraryBootstrapComplete = false,
    this.accountStatus = '',
    this.setupLastVerifiedAt,
  });

  factory LocalSubscriptionCache.empty() {
    return const LocalSubscriptionCache(
      schemaVersion: currentSchemaVersion,
      ownerUid: '',
      planId: '',
      subscriptionStatus: 'none',
      isActive: false,
      expiryDate: null,
      lastSyncedAt: null,
      trustedServerTimeAtSync: null,
      localWallClockAtSync: null,
      setupSchemaVersion: 0,
      setupState: 'unknown',
      setupConfirmed: false,
      libraryBootstrapComplete: false,
      accountStatus: '',
      setupLastVerifiedAt: null,
    );
  }

  factory LocalSubscriptionCache.fromMap(Map<String, dynamic> map) {
    final status = (map['subscriptionStatus'] ?? map['status'] ?? 'none')
        .toString()
        .trim()
        .toLowerCase();
    return LocalSubscriptionCache(
      schemaVersion: _toInt(map['schemaVersion']),
      ownerUid: (map['ownerUid'] ?? '').toString().trim(),
      planId: (map['planId'] ?? '').toString().trim(),
      subscriptionStatus: status,
      isActive: map['isActive'] == true,
      expiryDate: _toDate(map['expiryDate'] ?? map['endDate']),
      lastSyncedAt: _toDate(map['lastSyncedAt']),
      trustedServerTimeAtSync: _toDate(map['trustedServerTimeAtSync']),
      localWallClockAtSync: _toDate(map['localWallClockAtSync']),
      setupSchemaVersion: _toIntOrZero(map['setupSchemaVersion']),
      setupState:
          (map['setupState'] ?? 'unknown').toString().trim().toLowerCase(),
      setupConfirmed: map['setupConfirmed'] == true,
      libraryBootstrapComplete: map['libraryBootstrapComplete'] == true,
      accountStatus:
          (map['accountStatus'] ?? '').toString().trim().toLowerCase(),
      setupLastVerifiedAt: _toDate(map['setupLastVerifiedAt']),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'schemaVersion': schemaVersion,
      'ownerUid': ownerUid,
      'planId': planId,
      'subscriptionStatus': subscriptionStatus,
      'isActive': isActive,
      'expiryDate': expiryDate?.toIso8601String(),
      'lastSyncedAt': lastSyncedAt?.toIso8601String(),
      'trustedServerTimeAtSync': trustedServerTimeAtSync?.toIso8601String(),
      'localWallClockAtSync': localWallClockAtSync?.toIso8601String(),
      'setupSchemaVersion': setupSchemaVersion,
      'setupState': setupState,
      'setupConfirmed': setupConfirmed,
      'libraryBootstrapComplete': libraryBootstrapComplete,
      'accountStatus': accountStatus,
      'setupLastVerifiedAt': setupLastVerifiedAt?.toIso8601String(),
    };
  }

  bool hasVerifiedSetupFor(String authenticatedUid) {
    return hasAuthoritativeSetupStateFor(authenticatedUid) &&
        setupState == 'confirmed' &&
        setupConfirmed &&
        libraryBootstrapComplete &&
        !_blockedAccountStatuses.contains(accountStatus);
  }

  bool hasAuthoritativeSetupStateFor(String authenticatedUid) {
    return authenticatedUid.isNotEmpty &&
        ownerUid == authenticatedUid &&
        setupSchemaVersion == currentSetupSchemaVersion &&
        setupLastVerifiedAt != null;
  }

  LocalSubscriptionCache copyWithSetup({
    required String ownerUid,
    required String setupState,
    required bool setupConfirmed,
    required bool libraryBootstrapComplete,
    required String accountStatus,
    required DateTime? setupLastVerifiedAt,
  }) {
    return LocalSubscriptionCache(
      schemaVersion: schemaVersion,
      ownerUid: ownerUid,
      planId: planId,
      subscriptionStatus: subscriptionStatus,
      isActive: isActive,
      expiryDate: expiryDate,
      lastSyncedAt: lastSyncedAt,
      trustedServerTimeAtSync: trustedServerTimeAtSync,
      localWallClockAtSync: localWallClockAtSync,
      setupSchemaVersion: currentSetupSchemaVersion,
      setupState: setupState,
      setupConfirmed: setupConfirmed,
      libraryBootstrapComplete: libraryBootstrapComplete,
      accountStatus: accountStatus,
      setupLastVerifiedAt: setupLastVerifiedAt,
    );
  }

  /// Persisted cache is only a UI hint. It must never authorize protected writes.
  bool get allowsWrites => false;

  /// Persisted cache is only a UI hint. Runtime server validation is required.
  bool allowsWritesFor(String? authenticatedUid, {DateTime? localNow}) {
    return false;
  }

  bool isTrustedStateStaleOrSuspicious(String? authenticatedUid) {
    return true;
  }

  static DateTime? _toDate(dynamic value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    return DateTime.tryParse(value?.toString() ?? '');
  }

  static int _toInt(dynamic value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '') ?? 1;
  }

  static int _toIntOrZero(dynamic value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '') ?? 0;
  }
}

typedef MonotonicElapsedProvider = Duration Function();

class TrustedSubscriptionRuntimeSession {
  final int schemaVersion;
  final String ownerUid;
  final String subscriptionStatus;
  final DateTime? expiryDate;
  final DateTime trustedServerTimeAtRuntimeSync;
  final MonotonicElapsedProvider elapsedProvider;

  const TrustedSubscriptionRuntimeSession({
    required this.schemaVersion,
    required this.ownerUid,
    required this.subscriptionStatus,
    required this.expiryDate,
    required this.trustedServerTimeAtRuntimeSync,
    required this.elapsedProvider,
  });

  factory TrustedSubscriptionRuntimeSession.fromCache({
    required LocalSubscriptionCache cache,
    required MonotonicElapsedProvider elapsedProvider,
  }) {
    final trustedTime = cache.trustedServerTimeAtSync;
    if (trustedTime == null) {
      throw StateError('Trusted server time is required.');
    }
    return TrustedSubscriptionRuntimeSession(
      schemaVersion: cache.schemaVersion,
      ownerUid: cache.ownerUid,
      subscriptionStatus: cache.subscriptionStatus,
      expiryDate: cache.expiryDate,
      trustedServerTimeAtRuntimeSync: trustedTime,
      elapsedProvider: elapsedProvider,
    );
  }

  bool allowsWritesFor(String? authenticatedUid) {
    if (authenticatedUid == null || authenticatedUid.isEmpty) return false;
    if (ownerUid != authenticatedUid) return false;
    if (schemaVersion < currentSchemaVersion) return false;
    if (!_writeEligibleStatuses.contains(subscriptionStatus)) return false;
    if (expiryDate == null) return false;

    final localElapsed = elapsedProvider();
    if (localElapsed.isNegative) return false;
    if (localElapsed > trustedTimeFreshness) return false;

    final trustedEffectiveTime =
        trustedServerTimeAtRuntimeSync.add(localElapsed);
    return trustedEffectiveTime.isBefore(expiryDate!);
  }

  static int get currentSchemaVersion =>
      LocalSubscriptionCache.currentSchemaVersion;

  static Duration get trustedTimeFreshness =>
      LocalSubscriptionCache.trustedTimeFreshness;
}

const _writeEligibleStatuses = {'active', 'trial'};
const _blockedAccountStatuses = {'blocked', 'disabled', 'rejected'};

class LocalSubscriptionCacheService {
  LocalSubscriptionCacheService._();

  static final LocalSubscriptionCacheService instance =
      LocalSubscriptionCacheService._();

  final FirebaseAuth _auth = FirebaseAuth.instance;
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final LocalSubscriptionCacheStore _store = LocalSubscriptionCacheStore();

  LocalSubscriptionCache? _memoryCache;
  Future<LocalSubscriptionCache>? _refreshInFlight;
  String? _refreshInFlightUid;
  StreamSubscription<User?>? _authSubscription;
  String? _lastAuthenticatedUid;

  void start() {
    _authSubscription ??= _auth.authStateChanges().listen((user) {
      final nextUid = user?.uid;
      final shouldClear = shouldClearLocalCacheForAuthTransition(
        previousUid: _lastAuthenticatedUid,
        nextUid: nextUid,
      );
      _lastAuthenticatedUid = nextUid;
      if (shouldClear) {
        ownerSessionDebugLog(
          operation: 'subscription_cache',
          state: 'cancelled',
          uid: nextUid,
          generation: OwnerSessionDebugContext.generation,
        );
        _clearSubscriptionRuntimeSession();
        unawaited(_store.clear().catchError((_) {}));
      }
    });
  }

  Future<LocalSubscriptionCache> read() async {
    final uid = _auth.currentUser?.uid;
    if (_memoryCache != null) {
      if (_memoryCache!.ownerUid.isEmpty || _memoryCache!.ownerUid == uid) {
        return _memoryCache!;
      }
      await clear();
      return LocalSubscriptionCache.empty();
    }

    final raw = await _store.read();
    if (raw == null) {
      _memoryCache = LocalSubscriptionCache.empty();
      return _memoryCache!;
    }

    try {
      final map = Map<String, dynamic>.from(jsonDecode(raw));
      final cache = LocalSubscriptionCache.fromMap(map);
      if (cache.ownerUid.isNotEmpty && cache.ownerUid != uid) {
        await clear();
        return LocalSubscriptionCache.empty();
      }
      _memoryCache = cache;
      return _memoryCache!;
    } catch (_) {
      await clear();
      return LocalSubscriptionCache.empty();
    }
  }

  Future<void> save(LocalSubscriptionCache cache) async {
    _memoryCache = cache;
    await _store.write(jsonEncode(cache.toMap()));
  }

  Future<void> saveSetupState({
    required String ownerUid,
    required String setupState,
    required bool setupConfirmed,
    required bool libraryBootstrapComplete,
    required String accountStatus,
    required DateTime? setupLastVerifiedAt,
  }) async {
    if (ownerUid.isEmpty || _auth.currentUser?.uid != ownerUid) return;
    final current = await read();
    if (_auth.currentUser?.uid != ownerUid) return;
    if (current.ownerUid.isNotEmpty && current.ownerUid != ownerUid) {
      await clear();
      return;
    }
    await save(
      current.copyWithSetup(
        ownerUid: ownerUid,
        setupState: setupState,
        setupConfirmed: setupConfirmed,
        libraryBootstrapComplete: libraryBootstrapComplete,
        accountStatus: accountStatus,
        setupLastVerifiedAt: setupLastVerifiedAt,
      ),
    );
  }

  bool allowsProtectedWritesFor(String? authenticatedUid) {
    final cache = _memoryCache;
    final trustedNow = TrustedTimeService.instance.nowUtc;
    if (cache == null || trustedNow == null) return false;
    if (authenticatedUid == null || authenticatedUid.isEmpty) return false;
    if (cache.ownerUid != authenticatedUid) return false;
    if (cache.schemaVersion < LocalSubscriptionCache.currentSchemaVersion) {
      return false;
    }
    if (!_writeEligibleStatuses.contains(cache.subscriptionStatus)) {
      return false;
    }
    final expiry = cache.expiryDate?.toUtc();
    return expiry != null && trustedNow.isBefore(expiry);
  }

  void clearRuntimeSession() {
    _clearSubscriptionRuntimeSession();
    TrustedTimeService.instance.clear();
  }

  void _clearSubscriptionRuntimeSession() {
    _memoryCache = null;
    _refreshInFlight = null;
    _refreshInFlightUid = null;
  }

  Future<void> clear() async {
    clearRuntimeSession();
    await _store.clear();
  }

  /// Refreshes trusted local state from Firestore after login, launch or approval.
  Future<LocalSubscriptionCache> refreshFromServer() {
    final uid = _auth.currentUser?.uid;
    final inFlight = _refreshInFlight;
    if (inFlight != null && _refreshInFlightUid == uid) return inFlight;

    ownerSessionDebugLog(
      operation: 'subscription_refresh',
      state: 'start',
      uid: uid,
      generation: OwnerSessionDebugContext.generation,
    );
    Future<LocalSubscriptionCache> runRefresh() async {
      try {
        final value = await _refreshFromServerInternal(uid);
        ownerSessionDebugLog(
          operation: 'subscription_refresh',
          state: 'end',
          uid: uid,
          generation: OwnerSessionDebugContext.generation,
        );
        return value;
      } catch (error) {
        ownerSessionDebugLog(
          operation: 'subscription_refresh',
          state: 'error',
          uid: uid,
          generation: OwnerSessionDebugContext.generation,
          error: error,
        );
        rethrow;
      }
    }

    late final Future<LocalSubscriptionCache> tracked;
    tracked = runRefresh().whenComplete(() {
      if (identical(_refreshInFlight, tracked)) {
        _refreshInFlight = null;
        _refreshInFlightUid = null;
      }
    });
    _refreshInFlight = tracked;
    _refreshInFlightUid = uid;
    return tracked;
  }

  Future<LocalSubscriptionCache> _refreshFromServerInternal(String? uid) async {
    if (uid == null || uid.isEmpty) {
      await clear();
      return LocalSubscriptionCache.empty();
    }

    final trustedServerTime =
        await TrustedTimeService.instance.ensureFreshUtc();
    if (_auth.currentUser?.uid != uid) {
      return LocalSubscriptionCache.empty();
    }

    final doc = await _firestore
        .collection('users')
        .doc(uid)
        .collection('subscription')
        .doc('current')
        .get(const GetOptions(source: Source.server))
        .timeout(const Duration(seconds: 10));

    if (_auth.currentUser?.uid != uid) {
      return LocalSubscriptionCache.empty();
    }

    final data = doc.data();
    final existing = await read();
    final cache = LocalSubscriptionCache.fromMap({
      if (data != null) ...data,
      'schemaVersion': LocalSubscriptionCache.currentSchemaVersion,
      'ownerUid': uid,
      'lastSyncedAt': trustedServerTime,
      'trustedServerTimeAtSync': trustedServerTime,
      'localWallClockAtSync': null,
      if (existing.ownerUid == uid) ...{
        'setupSchemaVersion': existing.setupSchemaVersion,
        'setupState': existing.setupState,
        'setupConfirmed': existing.setupConfirmed,
        'libraryBootstrapComplete': existing.libraryBootstrapComplete,
        'accountStatus': existing.accountStatus,
        'setupLastVerifiedAt': existing.setupLastVerifiedAt,
      },
    });
    if (_auth.currentUser?.uid != uid) {
      return LocalSubscriptionCache.empty();
    }
    await save(cache);
    if (_auth.currentUser?.uid != uid) {
      return LocalSubscriptionCache.empty();
    }
    return cache;
  }
}

bool shouldClearLocalCacheForAuthTransition({
  required String? previousUid,
  required String? nextUid,
}) {
  return nextUid == null || (previousUid != null && previousUid != nextUid);
}
