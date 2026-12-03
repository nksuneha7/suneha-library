import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import 'device_login_diagnostics.dart';

class OwnerSessionDebugContext {
  static String? uid;
  static int generation = -1;

  static void update({required String? currentUid, required int currentGeneration}) {
    uid = currentUid;
    generation = currentGeneration;
  }
}

void ownerSessionDebugLog({
  required String operation,
  required String state,
  required String? uid,
  required int generation,
  String? target,
  bool? mounted,
  Object? error,
  StackTrace? stackTrace,
  Map<String, Object?>? details,
}) {
  if (!kDebugMode) return;

  final firebaseError = error is FirebaseException ? error : null;
  // Route existing session diagnostics through the same privacy-safe sink.
  // Raw UIDs, targets, arbitrary details, messages and stacks can contain PII.
  DeviceLoginDiagnostics.instance.record(operation, state,
      generation: generation,
      mounted: mounted,
      error: error,
      code: firebaseError?.code);
}
