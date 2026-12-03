import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';

import 'crash_report_payload.dart';
import 'crash_report_sink.dart';

class CrashFirestoreMirror implements CrashReportSink {
  CrashFirestoreMirror({FirebaseFirestore? firestore})
      : _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _firestore;

  @override
  Future<void> record(CrashReportPayload payload) async {
    if (payload.ownerUid.isEmpty || !payload.isValid) return;
    final data = payload.toMap();
    data['receivedAt'] = FieldValue.serverTimestamp();
    data['updatedAt'] = FieldValue.serverTimestamp();
    data['resolvedAt'] = null;
    final id = _eventId(payload.fingerprint);
    await _firestore.collection('crash_reports').doc(id).set(data);
  }

  String _eventId(String fingerprint) {
    final random = Random.secure();
    final suffix =
        List.generate(16, (_) => random.nextInt(16).toRadixString(16)).join();
    return '${fingerprint.substring(0, 16)}_$suffix';
  }
}
