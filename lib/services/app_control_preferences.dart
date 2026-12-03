import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

bool showFeeReceiptAfterPaymentFromLibrary(
  Map<String, dynamic>? libraryData,
) {
  return libraryData?['showFeeReceiptAfterPayment'] != false;
}

class AppControlPreferences {
  AppControlPreferences({
    FirebaseFirestore? firestore,
    FirebaseAuth? auth,
  })  : _firestore = firestore ?? FirebaseFirestore.instance,
        _auth = auth ?? FirebaseAuth.instance;

  static final AppControlPreferences instance = AppControlPreferences();

  final FirebaseFirestore _firestore;
  final FirebaseAuth _auth;

  Future<bool> loadShowFeeReceiptAfterPayment() async {
    final uid = _auth.currentUser?.uid;
    if (uid == null || uid.isEmpty) return true;

    try {
      final snapshot = await _firestore
          .collection('users')
          .doc(uid)
          .collection('libraries')
          .doc('default_library')
          .get();
      return showFeeReceiptAfterPaymentFromLibrary(snapshot.data());
    } catch (_) {
      return true;
    }
  }
}
