import 'dart:convert';
import 'dart:math';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/services.dart';

import 'owner_authorization_session.dart';

/// No Firebase access occurs while the release gate is disabled. Emulator tests
/// use a fake OwnerSessionTransport, not live credentials or production users.
class FirebaseOwnerSessionTransport implements OwnerSessionTransport {
  static const _channel = MethodChannel('suneha/installation_proof_v1');

  static String newOperationId() => base64UrlEncode(
          List<int>.generate(24, (_) => Random.secure().nextInt(256)))
      .replaceAll('=', '');

  void _enabled() {
    if (!ownerAuthorizationRuntimeEnabled) {
      throw StateError('Session rollout disabled.');
    }
  }

  @override
  String? get currentUid => FirebaseAuth.instance.currentUser?.uid;

  @override
  Future<String> publicKey() async {
    _enabled();
    final key = await _channel.invokeMethod<String>('publicKey');
    if (key == null || key.isEmpty) {
      throw StateError('Installation key unavailable.');
    }
    return key;
  }

  @override
  Future<String> sign(String encodedPayload) async {
    _enabled();
    final signature =
        await _channel.invokeMethod<String>('sign', encodedPayload);
    if (signature == null || signature.isEmpty) {
      throw StateError('Installation proof unavailable.');
    }
    return signature;
  }

  @override
  Future<Map<String, dynamic>> call(
      String operation, Map<String, dynamic> data) async {
    _enabled();
    final result = await FirebaseFunctions.instance
        .httpsCallable('ownerAuthorizationSession')
        .call(<String, dynamic>{'operation': operation, 'input': data});
    return Map<String, dynamic>.from(result.data as Map);
  }

  @override
  Future<void> exchange(String customToken) async {
    _enabled();
    final auth = FirebaseAuth.instance;
    final uid = auth.currentUser?.uid;
    if (uid == null) throw StateError('Authentication required.');
    final credential = await auth.signInWithCustomToken(customToken);
    if (credential.user?.uid != uid || auth.currentUser?.uid != uid) {
      // Deliberately raw Auth sign-out: never remove a device as compensation.
      await auth.signOut();
      throw StateError('Owner identity changed.');
    }
  }

  @override
  Future<Map<String, dynamic>> refreshedClaims() async {
    _enabled();
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) throw StateError('Authentication required.');
    final token = await user.getIdTokenResult(true);
    return Map<String, dynamic>.from(token.claims ?? const {});
  }
}
