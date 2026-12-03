import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import 'owner_session_debug_log.dart';

typedef TrustedElapsedProvider = Duration Function();

class TrustedUtcClock {
  TrustedUtcClock({
    required DateTime serverUtcAtSync,
    required this.ownerUid,
    required this.elapsedProvider,
    this.freshness = const Duration(hours: 24),
  }) : serverUtcAtSync = serverUtcAtSync.toUtc();

  final DateTime serverUtcAtSync;
  final String ownerUid;
  final TrustedElapsedProvider elapsedProvider;
  final Duration freshness;

  Duration get elapsed => elapsedProvider();

  bool isVerifiedFor(String? uid) {
    final value = elapsed;
    return uid != null &&
        uid.isNotEmpty &&
        uid == ownerUid &&
        !value.isNegative &&
        value <= freshness;
  }

  DateTime? nowUtcFor(String? uid) {
    if (!isVerifiedFor(uid)) return null;
    return serverUtcAtSync.add(elapsed).toUtc();
  }
}

class TrustedTimeRuntimeState {
  TrustedUtcClock? _clock;

  bool isVerifiedFor(String? uid) => _clock?.isVerifiedFor(uid) ?? false;

  DateTime? nowUtcFor(String? uid) => _clock?.nowUtcFor(uid);

  void setClock(TrustedUtcClock clock) {
    _clock = clock;
  }

  void clear() {
    _clock = null;
  }
}

class TrustedTimeRefreshDeduplicator {
  Future<DateTime>? _inFlight;
  String? _inFlightOwnerUid;

  Future<DateTime> run(
    String ownerUid,
    Future<DateTime> Function() operation,
  ) {
    final inFlight = _inFlight;
    if (inFlight != null && _inFlightOwnerUid == ownerUid) return inFlight;
    late final Future<DateTime> tracked;
    tracked = operation().whenComplete(() {
      if (identical(_inFlight, tracked)) {
        _inFlight = null;
        _inFlightOwnerUid = null;
      }
    });
    _inFlight = tracked;
    _inFlightOwnerUid = ownerUid;
    return tracked;
  }

  void clear() {
    _inFlight = null;
    _inFlightOwnerUid = null;
  }
}

class TrustedTimeUnavailableException implements Exception {
  const TrustedTimeUnavailableException();

  String get message =>
      'Internet connection is required to verify subscription time.';

  @override
  String toString() => message;
}

class TrustedTimeService {
  TrustedTimeService._();

  static final TrustedTimeService instance = TrustedTimeService._();

  static const Duration freshness = Duration(hours: 24);
  static const Duration _retryInterval = Duration(minutes: 1);

  final FirebaseAuth _auth = FirebaseAuth.instance;
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final StreamController<void> _changes = StreamController<void>.broadcast();

  final TrustedTimeRuntimeState _runtime = TrustedTimeRuntimeState();
  final TrustedTimeRefreshDeduplicator _refreshes =
      TrustedTimeRefreshDeduplicator();
  StreamSubscription<User?>? _authSubscription;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>?
      _networkSubscription;
  Timer? _networkRecoveryTimer;
  bool _networkWasFromCache = false;

  Stream<void> get changes => _changes.stream;

  bool get isVerified => _runtime.isVerifiedFor(_auth.currentUser?.uid);

  DateTime? get nowUtc => _runtime.nowUtcFor(_auth.currentUser?.uid);

  void start() {
    _authSubscription ??= _auth.authStateChanges().listen((user) {
      if (user == null || !_runtime.isVerifiedFor(user.uid)) {
        clear();
      }
      if (user != null) {
        _bindNetworkRecovery(user.uid);
        unawaited(refresh().catchError((_) => DateTime.utc(1970)));
      } else {
        unawaited(_networkSubscription?.cancel());
        _networkSubscription = null;
      }
    });
    _networkRecoveryTimer ??= Timer.periodic(_retryInterval, (_) {
      if (_auth.currentUser != null && !isVerified) {
        unawaited(refresh().catchError((_) => DateTime.utc(1970)));
      }
    });
  }

  void clear() {
    ownerSessionDebugLog(
      operation: 'trusted_time',
      state: 'cancelled',
      uid: _auth.currentUser?.uid,
      generation: OwnerSessionDebugContext.generation,
    );
    _runtime.clear();
    _refreshes.clear();
    _changes.add(null);
  }

  void _bindNetworkRecovery(String uid) {
    unawaited(_networkSubscription?.cancel());
    _networkWasFromCache = false;
    _networkSubscription = _firestore
        .collection('users')
        .doc(uid)
        .collection('internal')
        .doc('trusted_time')
        .snapshots(includeMetadataChanges: true)
        .listen((snapshot) {
      if (_auth.currentUser?.uid != uid) return;
      final fromCache = snapshot.metadata.isFromCache;
      final networkRestored = _networkWasFromCache && !fromCache;
      _networkWasFromCache = fromCache;
      if (networkRestored) {
        unawaited(refresh().catchError((_) => DateTime.utc(1970)));
      }
    }, onError: (_) {
      _networkWasFromCache = true;
    });
  }

  Future<DateTime> ensureFreshUtc() async {
    final current = nowUtc;
    if (current != null) return current;
    return refresh();
  }

  Future<DateTime> requireFreshUtc() async {
    try {
      return await ensureFreshUtc();
    } catch (_) {
      throw const TrustedTimeUnavailableException();
    }
  }

  Future<DateTime> refresh() {
    final uid = _auth.currentUser?.uid;
    if (uid == null || uid.isEmpty) {
      clear();
      return Future<DateTime>.error(
        const TrustedTimeUnavailableException(),
      );
    }
    return _refreshes.run(uid, () async {
      ownerSessionDebugLog(
        operation: 'trusted_time_refresh',
        state: 'start',
        uid: uid,
        generation: OwnerSessionDebugContext.generation,
      );
      try {
        final value = await _refreshInternal(uid);
        ownerSessionDebugLog(
          operation: 'trusted_time_refresh',
          state: 'end',
          uid: uid,
          generation: OwnerSessionDebugContext.generation,
        );
        return value;
      } catch (error) {
        ownerSessionDebugLog(
          operation: 'trusted_time_refresh',
          state: 'error',
          uid: uid,
          generation: OwnerSessionDebugContext.generation,
          error: error,
        );
        rethrow;
      }
    });
  }

  Future<DateTime> _refreshInternal(String uid) async {
    if (_auth.currentUser?.uid != uid) {
      throw const TrustedTimeUnavailableException();
    }

    final ref = _firestore
        .collection('users')
        .doc(uid)
        .collection('internal')
        .doc('trusted_time');
    await ref
        .set({
          'ownerUid': uid,
          'serverTime': FieldValue.serverTimestamp(),
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true))
        .timeout(const Duration(seconds: 10));

    final snapshot = await ref
        .get(const GetOptions(source: Source.server))
        .timeout(const Duration(seconds: 10));
    final value = snapshot.data()?['serverTime'];
    if (value is! Timestamp || _auth.currentUser?.uid != uid) {
      throw const TrustedTimeUnavailableException();
    }

    final stopwatch = Stopwatch()..start();
    final clock = TrustedUtcClock(
      serverUtcAtSync: value.toDate(),
      ownerUid: uid,
      elapsedProvider: () => stopwatch.elapsed,
      freshness: freshness,
    );
    _runtime.setClock(clock);
    _changes.add(null);
    return clock.nowUtcFor(uid)!;
  }
}
