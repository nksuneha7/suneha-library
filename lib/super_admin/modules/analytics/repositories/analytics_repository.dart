import 'package:cloud_firestore/cloud_firestore.dart';

import '../../../core/constants/admin_firestore_paths.dart';
import '../models/analytics_model.dart';

class AnalyticsRepository {
  AnalyticsRepository({
    FirebaseFirestore? firestore,
  }) : _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _firestore;

  Stream<AnalyticsModel> watchAnalytics() {
    return _firestore
        .collection(AdminFirestorePaths.systemStats)
        .doc('global')
        .snapshots()
        .map((doc) => AnalyticsModel.fromMap(doc.data() ?? {}));
  }
}
