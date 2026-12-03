import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/app_config_model.dart';
import 'admin_log_service.dart';

class AdminConfigService {
  AdminConfigService._();

  static final AdminConfigService instance = AdminConfigService._();

  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  Stream<AppConfigModel> configStream() {
    return _firestore.collection('app_config').doc('global').snapshots().map(
          (doc) => AppConfigModel.fromMap(doc.data() ?? {}),
        );
  }

  Future<void> updateConfig(Map<String, dynamic> data) async {
    await _firestore.collection('app_config').doc('global').set(
      {...data, 'updatedAt': FieldValue.serverTimestamp()},
      SetOptions(merge: true),
    );

    await AdminLogService.instance.log(
      action: 'update_app_config',
      targetType: 'app_config',
      targetId: 'global',
      newValue: data,
    );
  }
}
