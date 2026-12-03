import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../../../../services/user_app_control_service.dart';
import '../../../core/constants/admin_firestore_paths.dart';

abstract interface class SubscriptionWarningSettingsDataSource {
  Stream<UserAppControlConfig> watchSettings();

  Future<void> updateWarningDays(int days);
}

class SubscriptionWarningSettingsRepository
    implements SubscriptionWarningSettingsDataSource {
  SubscriptionWarningSettingsRepository({
    FirebaseFirestore? firestore,
    FirebaseAuth? auth,
    UserAppControlService? configService,
  })  : _firestore = firestore ?? FirebaseFirestore.instance,
        _auth = auth ?? FirebaseAuth.instance,
        _configService = configService ?? UserAppControlService.instance;

  final FirebaseFirestore _firestore;
  final FirebaseAuth _auth;
  final UserAppControlService _configService;

  @override
  Stream<UserAppControlConfig> watchSettings() {
    return _configService.watchConfig();
  }

  @override
  Future<void> updateWarningDays(int days) async {
    if (days < 1 || days > 30) {
      throw RangeError.range(days, 1, 30, 'days');
    }
    final adminUid = _auth.currentUser?.uid ?? '';
    if (adminUid.isEmpty) {
      throw StateError('An authenticated Super Admin is required.');
    }

    final batch = _firestore.batch();
    final configRef =
        _firestore.collection(AdminFirestorePaths.appConfig).doc('global');
    final logRef = _firestore.collection(AdminFirestorePaths.adminLogs).doc();

    batch.set(
      configRef,
      {
        'subscriptionExpiryWarningDays': days,
        'updatedAt': FieldValue.serverTimestamp(),
        'updatedByUid': adminUid,
      },
      SetOptions(merge: true),
    );
    batch.set(logRef, {
      'adminUid': adminUid,
      'action': 'update_subscription_expiry_warning_days',
      'targetType': 'app_config',
      'targetId': 'global',
      'newValue': {'subscriptionExpiryWarningDays': days},
      'createdAt': FieldValue.serverTimestamp(),
    });

    await batch.commit();
  }
}
