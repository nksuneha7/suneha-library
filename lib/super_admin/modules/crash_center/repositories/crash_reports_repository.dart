import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../../../../services/crash_reporting/crash_report_payload.dart';
import '../models/crash_center_models.dart';

abstract interface class CrashReportsRepository {
  Future<CrashReportPage> getPage({
    required CrashReportFilter filter,
    Object? cursor,
    int limit = 25,
  });

  Future<CrashCenterCounts> getCounts();
  Future<int> getFingerprintCount(String fingerprint);
  Future<void> updateWorkflow(String reportId, CrashWorkflowUpdate update);
}

class FirestoreCrashReportsRepository implements CrashReportsRepository {
  FirestoreCrashReportsRepository(
      {FirebaseFirestore? firestore, FirebaseAuth? auth})
      : _firestore = firestore ?? FirebaseFirestore.instance,
        _auth = auth ?? FirebaseAuth.instance;

  final FirebaseFirestore _firestore;
  final FirebaseAuth _auth;

  CollectionReference<Map<String, dynamic>> get _reports =>
      _firestore.collection('crash_reports');

  @override
  Future<CrashReportPage> getPage({
    required CrashReportFilter filter,
    Object? cursor,
    int limit = 25,
  }) async {
    Query<Map<String, dynamic>> query = _reports;
    if (filter.status != null) {
      query = query.where('status', isEqualTo: filter.status!.value);
    }
    if (filter.fatal != null) {
      query = query.where('fatal', isEqualTo: filter.fatal);
    }
    if (filter.from != null) {
      query = query.where('receivedAt', isGreaterThanOrEqualTo: filter.from);
    }
    query = query.orderBy('receivedAt', descending: true).limit(limit);
    if (cursor is DocumentSnapshot<Map<String, dynamic>>) {
      query = query.startAfterDocument(cursor);
    }
    final snapshot = await query.get(const GetOptions(source: Source.server));
    final reports = <CrashReportRecord>[];
    for (final doc in snapshot.docs) {
      try {
        reports.add(CrashReportRecord.fromMap(doc.id, doc.data()));
      } on FormatException {
        // A malformed legacy document must not break the entire admin page.
      }
    }
    return CrashReportPage(
      reports: reports,
      cursor: snapshot.docs.isEmpty ? cursor : snapshot.docs.last,
      hasMore: snapshot.docs.length == limit,
    );
  }

  @override
  Future<CrashCenterCounts> getCounts() async {
    final since = DateTime.now().toUtc().subtract(const Duration(hours: 24));
    final values = await Future.wait([
      _reports.count().get(),
      _reports.where('status', isEqualTo: 'open').count().get(),
      _reports.where('fatal', isEqualTo: true).count().get(),
      _reports.where('status', isEqualTo: 'resolved').count().get(),
      _reports.where('receivedAt', isGreaterThanOrEqualTo: since).count().get(),
    ]);
    return CrashCenterCounts(
      total: values[0].count ?? 0,
      open: values[1].count ?? 0,
      fatal: values[2].count ?? 0,
      resolved: values[3].count ?? 0,
      last24Hours: values[4].count ?? 0,
    );
  }

  @override
  Future<int> getFingerprintCount(String fingerprint) async {
    final snapshot = await _reports
        .where('fingerprint', isEqualTo: fingerprint)
        .count()
        .get();
    return snapshot.count ?? 0;
  }

  @override
  Future<void> updateWorkflow(
      String reportId, CrashWorkflowUpdate update) async {
    final adminUid = _auth.currentUser?.uid;
    if (adminUid == null) {
      throw StateError('Super Admin authentication is required.');
    }
    final ref = _reports.doc(reportId);
    await _firestore.runTransaction((transaction) async {
      final snapshot = await transaction.get(ref);
      if (!snapshot.exists) {
        throw StateError('Crash report no longer exists.');
      }
      final current = snapshot.data()?['updatedAt'];
      final currentDate = current is Timestamp ? current.toDate() : null;
      if (update.expectedUpdatedAt != null &&
          currentDate != update.expectedUpdatedAt) {
        throw StateError('This report changed. Refresh before saving again.');
      }
      final resolved = update.status == CrashReportStatus.resolved;
      final trimmedNote = update.adminNote.trim();
      final safeNote = trimmedNote.length <= 2000
          ? trimmedNote
          : trimmedNote.substring(0, 2000);
      transaction.update(ref, {
        'status': update.status.value,
        'adminNote': safeNote,
        'resolvedAt': resolved ? FieldValue.serverTimestamp() : null,
        'resolvedBy': resolved ? adminUid : '',
        'updatedAt': FieldValue.serverTimestamp(),
      });
    });
  }
}
