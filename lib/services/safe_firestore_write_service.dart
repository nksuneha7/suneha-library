import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import 'subscription_write_guard_service.dart';

class SafeFirestoreWriteService {
  SafeFirestoreWriteService._();

  static final SafeFirestoreWriteService instance =
      SafeFirestoreWriteService._();

  Future<void> create(
    DocumentReference<Map<String, dynamic>> ref,
    Map<String, dynamic> data, {
    SetOptions? options,
  }) async {
    await SubscriptionWriteGuardService.instance.ensureWriteAllowed();
    await ref.set(data, options);
  }

  Future<void> updateChangedFields(
    DocumentReference<Map<String, dynamic>> ref, {
    required Map<String, dynamic> existingData,
    required Map<String, dynamic> modifiedData,
  }) async {
    await SubscriptionWriteGuardService.instance.ensureWriteAllowed();
    final changedFields = diffChangedFields(existingData, modifiedData);
    if (changedFields.isEmpty) return;
    await ref.update(changedFields);
  }

  Future<void> update(
    DocumentReference<Map<String, dynamic>> ref,
    Map<String, dynamic> data,
  ) async {
    await SubscriptionWriteGuardService.instance.ensureWriteAllowed();
    await ref.update(data);
  }

  Future<void> delete(DocumentReference<Map<String, dynamic>> ref) async {
    await SubscriptionWriteGuardService.instance.ensureWriteAllowed();
    await ref.delete();
  }

  Future<T> runGuardedTransaction<T>(
    FirebaseFirestore firestore,
    TransactionHandler<T> handler, {
    Duration timeout = const Duration(seconds: 30),
    int maxAttempts = 5,
  }) async {
    await SubscriptionWriteGuardService.instance.ensureWriteAllowed();
    return firestore.runTransaction(
      handler,
      timeout: timeout,
      maxAttempts: maxAttempts,
    );
  }

  Future<void> commitGuardedBatch(WriteBatch batch) async {
    await SubscriptionWriteGuardService.instance.ensureWriteAllowed();
    await batch.commit();
  }

  Map<String, dynamic> diffChangedFields(
    Map<String, dynamic> existingData,
    Map<String, dynamic> modifiedData,
  ) {
    final changed = <String, dynamic>{};
    for (final entry in modifiedData.entries) {
      if (!_valueEquals(existingData[entry.key], entry.value)) {
        changed[entry.key] = entry.value;
      }
    }
    return changed;
  }

  bool _valueEquals(dynamic left, dynamic right) {
    if (left is Timestamp && right is Timestamp) {
      return left.seconds == right.seconds && left.nanoseconds == right.nanoseconds;
    }
    return mapEquals({'value': left}, {'value': right});
  }
}
