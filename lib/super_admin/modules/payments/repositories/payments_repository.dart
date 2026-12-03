import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../../../core/constants/admin_firestore_paths.dart';
import '../models/admin_payment_model.dart';

class PaymentsRepository {
  PaymentsRepository({
    FirebaseFirestore? firestore,
    FirebaseAuth? auth,
  })  : _firestore = firestore ?? FirebaseFirestore.instance,
        _auth = auth ?? FirebaseAuth.instance;

  final FirebaseFirestore _firestore;
  final FirebaseAuth _auth;

  Stream<List<AdminPaymentModel>> watchPayments({
    String? status,
    int limit = 50,
  }) {
    Query<Map<String, dynamic>> query =
        _firestore.collection(AdminFirestorePaths.payments);

    if (status != null && status.trim().isNotEmpty) {
      query = query.where('status', isEqualTo: status);
    }

    return query
        .orderBy('createdAt', descending: true)
        .limit(limit)
        .snapshots()
        .map(
          (snapshot) => parsePaymentDocuments(
            snapshot.docs.map(
              (doc) => PaymentDocumentData(doc.id, doc.data()),
            ),
          ).payments,
        );
  }

  Future<AdminPaymentPage> getPaymentsPage({
    String? status,
    int limit = 25,
    DocumentSnapshot<Map<String, dynamic>>? startAfter,
  }) async {
    Query<Map<String, dynamic>> query =
        _firestore.collection(AdminFirestorePaths.payments);

    if (status != null && status.trim().isNotEmpty) {
      query = query.where('status', isEqualTo: status);
    }

    query = query.orderBy('createdAt', descending: true).limit(limit);

    if (startAfter != null) {
      query = query.startAfterDocument(startAfter);
    }

    final snapshot = await query.get();
    final parsed = parsePaymentDocuments(
      snapshot.docs.map(
        (doc) => PaymentDocumentData(doc.id, doc.data()),
      ),
    );

    return AdminPaymentPage(
      payments: parsed.payments,
      lastDocument: snapshot.docs.isEmpty ? startAfter : snapshot.docs.last,
      hasMore: snapshot.docs.length == limit,
      malformedDocumentCount: parsed.malformedDocumentCount,
    );
  }

  Future<AdminPaymentSummary> getPaymentSummary({String? status}) async {
    Query<Map<String, dynamic>> baseQuery =
        _firestore.collection(AdminFirestorePaths.payments);

    if (status != null && status.trim().isNotEmpty) {
      baseQuery = baseQuery.where('status', isEqualTo: status);
    }

    final paymentsSnapshot = await baseQuery.count().get();
    final cleanStatus = status?.trim();
    final hasStatusFilter = cleanStatus != null && cleanStatus.isNotEmpty;
    final pending = hasStatusFilter
        ? (cleanStatus == 'pending' ? paymentsSnapshot.count ?? 0 : 0)
        : (await _firestore
                    .collection(AdminFirestorePaths.payments)
                    .where('status', isEqualTo: 'pending')
                    .count()
                    .get())
                .count ??
            0;
    final failed = hasStatusFilter
        ? (cleanStatus == 'failed' ? paymentsSnapshot.count ?? 0 : 0)
        : (await _firestore
                    .collection(AdminFirestorePaths.payments)
                    .where('status', isEqualTo: 'failed')
                    .count()
                    .get())
                .count ??
            0;

    double visibleRevenue = 0;
    if (!hasStatusFilter || cleanStatus == 'paid') {
      final revenueQuery = hasStatusFilter
          ? baseQuery
          : _firestore
              .collection(AdminFirestorePaths.payments)
              .where('status', isEqualTo: 'paid');
      final revenueSnapshot =
          await revenueQuery.aggregate(sum('finalAmount')).get();

      visibleRevenue = revenueSnapshot.getSum('finalAmount') ?? 0;
    }

    return AdminPaymentSummary(
      visibleRevenue: visibleRevenue,
      payments: paymentsSnapshot.count ?? 0,
      pending: pending,
      failed: failed,
    );
  }

  Future<void> addManualPayment(PaymentWriteRequest request) async {
    final adminUid = _auth.currentUser?.uid ?? '';
    final batch = _firestore.batch();
    final paymentRef = _firestore.collection(AdminFirestorePaths.payments).doc();
    final logRef = _firestore.collection(AdminFirestorePaths.adminLogs).doc();
    final invoiceNo = 'INV-${DateTime.now().millisecondsSinceEpoch}';

    final data = {
      'invoiceNo': invoiceNo,
      'ownerUid': request.ownerUid,
      'subscriptionId': request.subscriptionId,
      'planId': request.planId,
      'amount': request.amount,
      'discount': request.discount,
      'finalAmount': request.finalAmount,
      'method': request.method,
      'transactionId': request.transactionId,
      'receiptUrl': '',
      'status': request.status,
      'paidAt': Timestamp.fromDate(request.paidAt),
      'addedBy': adminUid,
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    };

    batch.set(paymentRef, data);

    if (request.subscriptionId.trim().isNotEmpty) {
      batch.set(
        _firestore
            .collection(AdminFirestorePaths.subscriptions)
            .doc(request.subscriptionId.trim()),
        {
          'paymentStatus': request.status,
          'updatedAt': FieldValue.serverTimestamp(),
        },
        SetOptions(merge: true),
      );
    }

    if (request.ownerUid.trim().isNotEmpty) {
      batch.set(
        _firestore
            .collection(AdminFirestorePaths.users)
            .doc(request.ownerUid.trim())
            .collection('subscription_summary')
            .doc('current'),
        {
          'lastPaymentId': paymentRef.id,
          'updatedAt': FieldValue.serverTimestamp(),
        },
        SetOptions(merge: true),
      );
    }

    batch.set(logRef, {
      'adminUid': adminUid,
      'action': 'add_manual_payment',
      'targetType': 'payment',
      'targetId': paymentRef.id,
      'oldValue': {},
      'newValue': data,
      'createdAt': FieldValue.serverTimestamp(),
    });

    await batch.commit();
  }
}
