import 'dart:async';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../../services/safe_firestore_write_service.dart';
import '../../services/library_branding_service.dart';
import 'owner_profile_model.dart';

abstract class OwnerProfileActions {
  Future<void> updateProfile({
    required String ownerName,
    required String libraryName,
    required String phone,
    required String publicUserId,
    required String country,
    required String state,
    required String district,
    required String town,
  });

  Future<void> updatePhoto(String photoBase64);

  Future<String> updateLibraryLogo(String filePath);

  Future<void> removeLibraryLogo();

  Future<void> updateNotifications(bool enabled);

  Future<void> updateWalletAutoPay(bool enabled);

  Future<void> updateShowFeeReceiptAfterPayment(bool enabled);
}

class OwnerProfileRepository implements OwnerProfileActions {
  OwnerProfileRepository({
    FirebaseFirestore? firestore,
    FirebaseAuth? auth,
    FirebaseFunctions? functions,
  })  : _firestore = firestore ?? FirebaseFirestore.instance,
        _auth = auth ?? FirebaseAuth.instance,
        _functions = functions ?? FirebaseFunctions.instance;

  final FirebaseFirestore _firestore;
  final FirebaseAuth _auth;
  final FirebaseFunctions _functions;

  Stream<OwnerProfileModel> watchCurrentProfile() {
    final authUser = _auth.currentUser;
    if (authUser == null) {
      return Stream.error(StateError('No authenticated owner.'));
    }
    final uid = authUser.uid;
    final owner = _firestore.collection('users').doc(uid);

    final roomsRef = owner
        .collection('libraries')
        .doc('default_library')
        .collection('rooms');

    final devicesRef = owner.collection('devices');

    final refs = <DocumentReference<Map<String, dynamic>>>[
      owner,
      owner.collection('profile').doc('main'),
      owner.collection('libraries').doc('default_library'),
      owner
          .collection('libraries')
          .doc('default_library')
          .collection('dashboard_stats')
          .doc('current'),
      owner.collection('subscription').doc('current'),
    ];
    final controller = StreamController<OwnerProfileModel>.broadcast();
    final latest = List<Map<String, dynamic>?>.filled(refs.length, null);
    final received = List<bool>.filled(refs.length, false);
    final subscriptions =
        <StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>>[];
    StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>?
        planSubscription;
    Map<String, dynamic> plan = const {};
    String planId = '';
    bool planReady = true;

    int roomsUsed = 0;
    bool roomsReady = false;

    StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? roomsSubscription;

    int devicesUsed = 0;
    bool devicesReady = false;

    StreamSubscription<QuerySnapshot<Map<String, dynamic>>>?
        devicesSubscription;

    void emit() {
      if (received.any((value) => !value) ||
          !planReady ||
          !roomsReady ||
          !devicesReady ||
          controller.isClosed) {
        return;
      }
      controller.add(
        OwnerProfileModel.fromSources(
          uid: uid,
          authEmail: authUser.email ?? '',
          authEmailVerified: authUser.emailVerified,
          user: latest[0] ?? const {},
          profile: latest[1] ?? const {},
          library: latest[2] ?? const {},
          stats: latest[3] ?? const {},
          subscription: latest[4] ?? const {},
          roomsUsed: roomsUsed,
          devicesUsed: devicesUsed,
          plan: plan,
        ),
      );
    }

    void bindLegacyPlan(Map<String, dynamic> subscription) {
      if (!subscriptionNeedsPlanFallback(subscription)) {
        planId = '';
        plan = const {};
        planReady = true;
        unawaited(planSubscription?.cancel());
        planSubscription = null;
        emit();
        return;
      }
      final nextPlanId = (subscription['planId'] ?? '').toString().trim();
      if (planSubscription != null && planId == nextPlanId) {
        emit();
        return;
      }
      planId = nextPlanId;
      plan = const {};
      planReady = false;
      unawaited(planSubscription?.cancel());
      planSubscription =
          _firestore.collection('plans').doc(nextPlanId).snapshots().listen(
        (snapshot) {
          if (planId != nextPlanId) return;
          plan = {
            'id': snapshot.id,
            ...?snapshot.data(),
          };
          planReady = true;
          emit();
        },
        onError: (Object error, StackTrace stackTrace) {
          if (planId != nextPlanId) return;
          planReady = true;
          controller.addError(error, stackTrace);
        },
      );
    }

    controller.onListen = () {
      for (var index = 0; index < refs.length; index++) {
        subscriptions.add(
          refs[index].snapshots().listen(
            (snapshot) {
              latest[index] = snapshot.data() ?? const {};
              received[index] = true;
              if (index == 4) {
                bindLegacyPlan(latest[index] ?? const {});
              } else {
                emit();
              }
            },
            onError: controller.addError,
          ),
        );

        devicesSubscription = devicesRef.snapshots().listen(
          (snapshot) {
            devicesUsed = snapshot.docs.length;
            devicesReady = true;
            emit();
          },
          onError: (Object error, StackTrace stackTrace) {
            devicesReady = true;
            controller.addError(error, stackTrace);
          },
        );
      }

      roomsSubscription = roomsRef.snapshots().listen(
        (snapshot) {
          roomsUsed = snapshot.docs.length;
          roomsReady = true;
          emit();
        },
        onError: (Object error, StackTrace stackTrace) {
          roomsReady = true;
          controller.addError(error, stackTrace);
        },
      );
    };
    controller.onCancel = () async {
      for (final subscription in subscriptions) {
        await subscription.cancel();
      }
      await planSubscription?.cancel();
      await roomsSubscription?.cancel();
      await devicesSubscription?.cancel();
    };
    return controller.stream;
  }

  @override
  Future<void> updateProfile({
    required String ownerName,
    required String libraryName,
    required String phone,
    required String publicUserId,
    required String country,
    required String state,
    required String district,
    required String town,
  }) async {
    final uid = _requiredUid;
    await _functions.httpsCallable('updateOwnerLoginPhone').call(
      <String, dynamic>{'phone': phone.trim()},
    );
    final owner = _firestore.collection('users').doc(uid);
    final profile = owner.collection('profile').doc('main');
    final library = owner.collection('libraries').doc('default_library');
    final data = <String, dynamic>{
      'ownerName': ownerName.trim(),
      'libraryOwnerName': ownerName.trim(),
      'libraryName': libraryName.trim(),
      'userId': publicUserId.trim(),
      'address': {
        'country': country.trim(),
        'state': state.trim(),
        'district': district.trim(),
        'town': town.trim(),
      },
      'updatedAt': FieldValue.serverTimestamp(),
    };
    final batch = _firestore.batch()
      ..set(owner, data, SetOptions(merge: true))
      ..set(profile, data, SetOptions(merge: true))
      ..set(library, data, SetOptions(merge: true));
    await SafeFirestoreWriteService.instance.commitGuardedBatch(batch);
  }

  @override
  Future<void> updatePhoto(String photoBase64) async {
    final uid = _requiredUid;
    final owner = _firestore.collection('users').doc(uid);
    final profile = owner.collection('profile').doc('main');
    final data = {
      'profilePhotoBase64': photoBase64,
      'updatedAt': FieldValue.serverTimestamp(),
    };
    final batch = _firestore.batch()
      ..set(owner, data, SetOptions(merge: true))
      ..set(profile, data, SetOptions(merge: true));
    await SafeFirestoreWriteService.instance.commitGuardedBatch(batch);
  }

  @override
  Future<String> updateLibraryLogo(String filePath) {
    return LibraryBrandingService().uploadLogo(File(filePath));
  }

  @override
  Future<void> removeLibraryLogo() {
    return LibraryBrandingService().removeLogo();
  }

  @override
  Future<void> updateNotifications(bool enabled) async {
    final owner = _firestore.collection('users').doc(_requiredUid);
    await SafeFirestoreWriteService.instance.update(owner, {
      'appNotificationEnabled': enabled,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  @override
  Future<void> updateWalletAutoPay(bool enabled) async {
    final library = _firestore
        .collection('users')
        .doc(_requiredUid)
        .collection('libraries')
        .doc('default_library');
    await SafeFirestoreWriteService.instance.update(library, {
      'walletAutoPayEnabled': enabled,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  @override
  Future<void> updateShowFeeReceiptAfterPayment(bool enabled) async {
    final library = _firestore
        .collection('users')
        .doc(_requiredUid)
        .collection('libraries')
        .doc('default_library');
    await SafeFirestoreWriteService.instance.update(library, {
      'showFeeReceiptAfterPayment': enabled,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  String get _requiredUid {
    final uid = _auth.currentUser?.uid;
    if (uid == null || uid.isEmpty) {
      throw StateError('No authenticated owner.');
    }
    return uid;
  }
}

bool subscriptionNeedsPlanFallback(Map<String, dynamic> subscription) {
  if (subscription['entitlementSnapshot'] is Map) return false;
  return (subscription['planId'] ?? '').toString().trim().isNotEmpty;
}
