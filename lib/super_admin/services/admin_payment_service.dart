import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/payment_model.dart';
import 'admin_log_service.dart';

class AdminPaymentService {
  AdminPaymentService._();

  static final AdminPaymentService instance = AdminPaymentService._();

  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  Stream<List<PaymentModel>> paymentsStream({String? status}) {
    Query<Map<String, dynamic>> query = _firestore.collection('payments');
    if (status != null) query = query.where('status', isEqualTo: status);
    return query.orderBy('createdAt', descending: true).limit(50).snapshots().map(
          (snapshot) => snapshot.docs
              .map((doc) => PaymentModel.fromMap(doc.id, doc.data()))
              .toList(),
        );
  }

  Future<void> addManualPayment(Map<String, dynamic> data) async {
    final doc = _firestore.collection('payments').doc();
    await doc.set({
      ...data,
      'id': doc.id,
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });

    await AdminLogService.instance.log(
      action: 'add_manual_payment',
      targetType: 'payment',
      targetId: doc.id,
      newValue: data,
    );
  }
}
