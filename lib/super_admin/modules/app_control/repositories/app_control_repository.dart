import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../../../core/constants/admin_firestore_paths.dart';
import '../models/app_settings_model.dart';

class AppControlRepository {
  AppControlRepository({
    FirebaseFirestore? firestore,
    FirebaseAuth? auth,
  })  : _firestore = firestore ?? FirebaseFirestore.instance,
        _auth = auth ?? FirebaseAuth.instance;

  final FirebaseFirestore _firestore;
  final FirebaseAuth _auth;

  Stream<AppSettingsModel> watchSettings() {
    return _firestore
        .collection(AdminFirestorePaths.appConfig)
        .doc('global')
        .snapshots()
        .map((doc) => AppSettingsModel.fromMap(doc.data() ?? {}));
  }

  Future<void> updateSettings(AppSettingsModel settings) async {
    final adminUid = _auth.currentUser?.uid ?? '';
    final batch = _firestore.batch();
    final configRef =
        _firestore.collection(AdminFirestorePaths.appConfig).doc('global');
    final logRef = _firestore.collection(AdminFirestorePaths.adminLogs).doc();
    final data = settings.toMap();

    batch.set(
      configRef,
      {
        ...data,
        'updatedAt': FieldValue.serverTimestamp(),
      },
      SetOptions(merge: true),
    );

    batch.set(logRef, {
      'adminUid': adminUid,
      'action': 'update_app_config',
      'targetType': 'app_config',
      'targetId': 'global',
      'oldValue': {},
      'newValue': data,
      'createdAt': FieldValue.serverTimestamp(),
    });

    await batch.commit();
  }
}
