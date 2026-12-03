import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';

import 'local_subscription_cache_service.dart';
import 'owner_data_change_notifier.dart';
import 'owner_session_debug_log.dart';
import 'subscription_write_guard_service.dart';

class OwnerSessionToken {
  const OwnerSessionToken({
    required this.uid,
    required this.generation,
  });

  final String? uid;
  final int generation;
}

typedef OwnerSessionTransition = void Function(
  String? previousUid,
  String? nextUid,
);

class OwnerSessionRuntime {
  OwnerSessionRuntime({
    String? initialUid,
    OwnerSessionTransition? onTransition,
  })  : _uid = initialUid,
        _onTransition = onTransition;

  String? _uid;
  int _generation = 0;
  final OwnerSessionTransition? _onTransition;

  OwnerSessionToken get current =>
      OwnerSessionToken(uid: _uid, generation: _generation);

  OwnerSessionToken synchronize(String? uid) {
    if (_uid != uid) {
      final previousUid = _uid;
      _uid = uid;
      _generation++;
      _onTransition?.call(previousUid, uid);
    }
    return OwnerSessionToken(uid: _uid, generation: _generation);
  }

  bool isCurrent(OwnerSessionToken token, String? authenticatedUid) {
    return token.uid == authenticatedUid &&
        token.uid == _uid &&
        token.generation == _generation;
  }
}

class OwnerSessionLifecycleService {
  OwnerSessionLifecycleService._() {
    _runtime = OwnerSessionRuntime(
      initialUid: _auth.currentUser?.uid,
      onTransition: (previousUid, nextUid) {
        if (shouldClearOwnerRuntimeForAuthTransition(
          previousUid: previousUid,
          nextUid: nextUid,
        )) {
          _clearOwnerRuntimeState();
        }
      },
    );
  }

  static final OwnerSessionLifecycleService instance =
      OwnerSessionLifecycleService._();

  final FirebaseAuth _auth = FirebaseAuth.instance;
  late final OwnerSessionRuntime _runtime;
  StreamSubscription<User?>? _authSubscription;

  void start() {
    final initial = _runtime.synchronize(_auth.currentUser?.uid);
    OwnerSessionDebugContext.update(
      currentUid: initial.uid,
      currentGeneration: initial.generation,
    );
    ownerSessionDebugLog(
      operation: 'auth_state',
      state: 'end',
      uid: initial.uid,
      generation: initial.generation,
    );
    _authSubscription ??= _auth.authStateChanges().listen((user) {
      final token = _runtime.synchronize(user?.uid);
      OwnerSessionDebugContext.update(
        currentUid: token.uid,
        currentGeneration: token.generation,
      );
      ownerSessionDebugLog(
        operation: 'auth_state',
        state: 'end',
        uid: token.uid,
        generation: token.generation,
      );
    });
  }

  OwnerSessionToken captureCurrent() {
    return _runtime.synchronize(_auth.currentUser?.uid);
  }

  bool isCurrent(OwnerSessionToken token) {
    return _runtime.isCurrent(token, _auth.currentUser?.uid);
  }

  void prepareForSignOut() {
    final previous = captureCurrent();
    ownerSessionDebugLog(
      operation: 'auth_sign_out',
      state: 'start',
      uid: previous.uid,
      generation: previous.generation,
    );
    final signedOut = _runtime.synchronize(null);
    OwnerSessionDebugContext.update(
      currentUid: signedOut.uid,
      currentGeneration: signedOut.generation,
    );
    ownerSessionDebugLog(
      operation: 'auth_sign_out',
      state: 'cancelled',
      uid: previous.uid,
      generation: signedOut.generation,
    );
  }

  void _clearOwnerRuntimeState() {
    final token = _runtime.current;
    ownerSessionDebugLog(
      operation: 'owner_runtime',
      state: 'cancelled',
      uid: token.uid,
      generation: token.generation,
    );
    LocalSubscriptionCacheService.instance.clearRuntimeSession();
    SubscriptionWriteGuardService.instance.clearRuntimeSession();
    OwnerDataChangeNotifier.instance.clearRuntimeSession();
  }
}

bool shouldClearOwnerRuntimeForAuthTransition({
  required String? previousUid,
  required String? nextUid,
}) {
  return previousUid != null || nextUid == null;
}
