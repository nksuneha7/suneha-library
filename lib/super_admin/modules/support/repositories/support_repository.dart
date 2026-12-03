import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../../../core/constants/admin_firestore_paths.dart';
import '../models/support_ticket_model.dart';

class SupportRepository {
  SupportRepository({
    FirebaseFirestore? firestore,
    FirebaseAuth? auth,
  })  : _firestore = firestore ?? FirebaseFirestore.instance,
        _auth = auth ?? FirebaseAuth.instance;

  final FirebaseFirestore _firestore;
  final FirebaseAuth _auth;

  Stream<List<SupportTicketModel>> watchTickets({
    String? status,
    int limit = 50,
  }) {
    Query<Map<String, dynamic>> query =
        _firestore.collection(AdminFirestorePaths.supportTickets);

    if (status != null && status.trim().isNotEmpty) {
      query = query.where('status', isEqualTo: status);
    }

    return query
        .orderBy('createdAt', descending: true)
        .limit(limit)
        .snapshots()
        .map(
          (snapshot) => snapshot.docs
              .map((doc) => SupportTicketModel.fromMap(doc.id, doc.data()))
              .toList(growable: false),
        );
  }

  Future<void> updateTicket({
    required String ticketId,
    required String status,
    required String priority,
    required String adminReply,
  }) async {
    final adminUid = _auth.currentUser?.uid ?? '';
    final batch = _firestore.batch();
    final ticketRef =
        _firestore.collection(AdminFirestorePaths.supportTickets).doc(ticketId);
    final logRef = _firestore.collection(AdminFirestorePaths.adminLogs).doc();

    final data = {
      'status': status,
      'priority': priority,
      'adminReply': adminReply.trim(),
      'updatedAt': FieldValue.serverTimestamp(),
    };

    batch.set(ticketRef, data, SetOptions(merge: true));
    batch.set(logRef, {
      'adminUid': adminUid,
      'action': 'update_support_ticket',
      'targetType': 'support_ticket',
      'targetId': ticketId,
      'oldValue': {},
      'newValue': data,
      'createdAt': FieldValue.serverTimestamp(),
    });

    await batch.commit();
  }
}
