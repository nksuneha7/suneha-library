import 'package:cloud_firestore/cloud_firestore.dart';

import '../../../core/constants/admin_firestore_paths.dart';
import '../models/log_model.dart';

class LogsRepository {
  LogsRepository({
    FirebaseFirestore? firestore,
  }) : _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _firestore;

  Stream<List<LogModel>> watchLogs({
    String? targetType,
    int limit = 100,
  }) {
    Query<Map<String, dynamic>> query =
        _firestore.collection(AdminFirestorePaths.adminLogs);

    if (targetType != null && targetType.trim().isNotEmpty) {
      query = query.where('targetType', isEqualTo: targetType);
    }

    return query
        .orderBy('createdAt', descending: true)
        .limit(limit)
        .snapshots()
        .map(
          (snapshot) => snapshot.docs
              .map((doc) => LogModel.fromMap(doc.id, doc.data()))
              .toList(growable: false),
        );
  }
}
