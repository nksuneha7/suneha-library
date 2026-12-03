import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';

class FirstFreePlanService {
  FirstFreePlanService._();

  static final FirstFreePlanService instance = FirstFreePlanService._();

  Future<void> initializeFirstFreeSubscription({required String uid}) async {
    if (FirebaseAuth.instance.currentUser?.uid != uid) {
      throw StateError('The authenticated owner has changed. Please retry.');
    }
    // The backend derives the owner from Auth and all terms from the plan.
    await FirebaseFunctions.instance
        .httpsCallable('initializeFirstFreeSubscription')
        .call();
  }
}
