import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

class FirestoreBootstrapService {
  FirestoreBootstrapService._();

  static bool _initialized = false;

  /// Configures Firestore cache once so app startup does not repeat setup work.
  static Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;

    final firestore = FirebaseFirestore.instance;
    try {
      firestore.settings = const Settings(
        persistenceEnabled: true,
        cacheSizeBytes: Settings.CACHE_SIZE_UNLIMITED,
      );
    } catch (error) {
      if (kDebugMode) {
        debugPrint('Firestore settings already initialized: $error');
      }
    }
  }
}
