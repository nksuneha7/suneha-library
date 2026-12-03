import 'package:firebase_auth/firebase_auth.dart';

import 'local_subscription_cache_service.dart';

typedef CurrentUidProvider = String? Function();
typedef RuntimeWriteAuthorizer = bool Function(String? uid);
typedef ServerRefreshRunner = Future<void> Function(String uid);

class SubscriptionExpiredException implements Exception {
  const SubscriptionExpiredException();

  String get message => 'Subscription expired. Please renew your plan.';

  @override
  String toString() => message;
}

class SubscriptionRevalidationRequiredException implements Exception {
  const SubscriptionRevalidationRequiredException();

  String get message =>
      'Internet connection is required to verify subscription time.';

  @override
  String toString() => message;
}

class SubscriptionWriteGuard {
  SubscriptionWriteGuard({
    required this.currentUidProvider,
    required this.runtimeWriteAuthorizer,
    required this.serverRefreshRunner,
  });

  final CurrentUidProvider currentUidProvider;
  final RuntimeWriteAuthorizer runtimeWriteAuthorizer;
  final ServerRefreshRunner serverRefreshRunner;
  Future<void>? _refreshInFlight;
  String? _refreshInFlightUid;

  /// Blocks writes before Firestore can queue them offline.
  Future<void> ensureWriteAllowed() async {
    final uid = currentUidProvider();
    if (uid == null || uid.isEmpty) {
      throw const SubscriptionRevalidationRequiredException();
    }
    if (runtimeWriteAuthorizer(uid)) {
      return;
    }

    var refreshFailed = false;
    try {
      await _refreshOnce(uid);
      if (currentUidProvider() != uid) {
        throw const SubscriptionRevalidationRequiredException();
      }
      if (runtimeWriteAuthorizer(uid)) {
        return;
      }
    } catch (_) {
      refreshFailed = true;
      // Offline mode must not queue writes unless the trusted local cache can
      // prove current-process server validation with monotonic runtime time.
    }

    if (refreshFailed) {
      throw const SubscriptionRevalidationRequiredException();
    }

    throw const SubscriptionExpiredException();
  }

  void clearRuntimeSession() {
    _refreshInFlight = null;
    _refreshInFlightUid = null;
  }

  Future<void> _refreshOnce(String uid) {
    final inFlight = _refreshInFlight;
    if (inFlight != null && _refreshInFlightUid == uid) return inFlight;

    late final Future<void> tracked;
    tracked = serverRefreshRunner(uid).whenComplete(() {
      if (identical(_refreshInFlight, tracked)) {
        _refreshInFlight = null;
        _refreshInFlightUid = null;
      }
    });
    _refreshInFlight = tracked;
    _refreshInFlightUid = uid;
    return tracked;
  }
}

class SubscriptionWriteGuardService {
  SubscriptionWriteGuardService._()
      : _guard = SubscriptionWriteGuard(
          currentUidProvider: () => FirebaseAuth.instance.currentUser?.uid,
          runtimeWriteAuthorizer:
              LocalSubscriptionCacheService.instance.allowsProtectedWritesFor,
          serverRefreshRunner: (_) =>
              LocalSubscriptionCacheService.instance.refreshFromServer().then(
                    (_) {},
                  ),
        );

  static final SubscriptionWriteGuardService instance =
      SubscriptionWriteGuardService._();

  final SubscriptionWriteGuard _guard;

  Future<void> ensureWriteAllowed() => _guard.ensureWriteAllowed();

  void clearRuntimeSession() => _guard.clearRuntimeSession();
}
