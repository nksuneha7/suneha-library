import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import 'owner_session_debug_log.dart';
import 'trusted_time_service.dart';

class SubscriptionAccessState {
  final bool isLoaded;
  final bool isReadOnly;
  final bool hasActiveAccess;
  final String status;
  final String planName;
  final DateTime? endDate;
  final bool isTimeVerified;
  final DateTime? trustedNowUtc;

  const SubscriptionAccessState({
    required this.isLoaded,
    required this.isReadOnly,
    required this.hasActiveAccess,
    required this.status,
    required this.planName,
    required this.endDate,
    required this.isTimeVerified,
    required this.trustedNowUtc,
  });

  factory SubscriptionAccessState.loading() {
    return const SubscriptionAccessState(
      isLoaded: false,
      isReadOnly: true,
      hasActiveAccess: false,
      status: 'none',
      planName: '',
      endDate: null,
      isTimeVerified: false,
      trustedNowUtc: null,
    );
  }

  factory SubscriptionAccessState.readOnly() {
    return const SubscriptionAccessState(
      isLoaded: true,
      isReadOnly: true,
      hasActiveAccess: false,
      status: 'none',
      planName: '',
      endDate: null,
      isTimeVerified: false,
      trustedNowUtc: null,
    );
  }

  factory SubscriptionAccessState.fromMap(
    Map<String, dynamic> map, {
    required DateTime? trustedNowUtc,
  }) {
    final status = (map['status'] ?? 'none').toString().trim().toLowerCase();
    final endDate = _toDate(map['endDate'])?.toUtc();
    final activeStatus = status == 'active' || status == 'trial';
    final verified = trustedNowUtc != null;
    final dateValid =
        verified && endDate != null && trustedNowUtc.isBefore(endDate);
    final hasAccess = activeStatus && dateValid;

    return SubscriptionAccessState(
      isLoaded: true,
      isReadOnly: !hasAccess,
      hasActiveAccess: hasAccess,
      status: status,
      planName: (map['planName'] ?? '').toString().trim(),
      endDate: endDate,
      isTimeVerified: verified,
      trustedNowUtc: trustedNowUtc?.toUtc(),
    );
  }
}

class SubscriptionAccessService {
  SubscriptionAccessService._();

  static final SubscriptionAccessService instance =
      SubscriptionAccessService._();

  final FirebaseAuth _auth = FirebaseAuth.instance;
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  Stream<SubscriptionAccessState> watchAccess() {
    final uid = _auth.currentUser?.uid;
    if (uid == null || uid.isEmpty) {
      return Stream.value(SubscriptionAccessState.readOnly());
    }

    final controller = StreamController<SubscriptionAccessState>();
    Map<String, dynamic>? latestData;
    StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? docSubscription;
    StreamSubscription<void>? timeSubscription;
    Timer? tick;
    var emittedInitialState = false;
    var receivedDocument = false;
    var initialTimeResolved = TrustedTimeService.instance.nowUtc != null;

    void logInitialEmission() {
      if (emittedInitialState) return;
      emittedInitialState = true;
      ownerSessionDebugLog(
        operation: 'subscription_listener',
        state: 'end',
        uid: uid,
        generation: OwnerSessionDebugContext.generation,
      );
    }

    void emit() {
      // A time refresh is not a subscription result. Wait for both initial
      // inputs so startup cannot briefly mount a read-only navigation shell.
      if (!receivedDocument || !initialTimeResolved) return;
      final data = latestData;
      if (data == null || data.isEmpty) {
        controller.add(SubscriptionAccessState.readOnly());
        logInitialEmission();
        return;
      }
      controller.add(
        SubscriptionAccessState.fromMap(
          data,
          trustedNowUtc: TrustedTimeService.instance.nowUtc,
        ),
      );
      logInitialEmission();
    }

    controller.onListen = () {
      ownerSessionDebugLog(
        operation: 'subscription_listener',
        state: 'start',
        uid: uid,
        generation: OwnerSessionDebugContext.generation,
      );
      docSubscription = _firestore
          .collection('users')
          .doc(uid)
          .collection('subscription')
          .doc('current')
          .snapshots()
          .listen((doc) {
        receivedDocument = true;
        latestData = doc.data();
        emit();
      }, onError: controller.addError);
      timeSubscription = TrustedTimeService.instance.changes.listen((_) {
        if (TrustedTimeService.instance.nowUtc != null) {
          initialTimeResolved = true;
        }
        emit();
      });
      tick = Timer.periodic(const Duration(minutes: 1), (_) => emit());
      unawaited(
        TrustedTimeService.instance
            .ensureFreshUtc()
            .timeout(const Duration(seconds: 3))
            .then((_) {
          initialTimeResolved = true;
          emit();
        }).catchError((_) {
          initialTimeResolved = true;
          emit();
        }),
      );
    };
    controller.onCancel = () async {
      ownerSessionDebugLog(
        operation: 'subscription_listener',
        state: 'cancelled',
        uid: uid,
        generation: OwnerSessionDebugContext.generation,
      );
      tick?.cancel();
      await docSubscription?.cancel();
      await timeSubscription?.cancel();
    };
    return controller.stream;
  }
}

DateTime? _toDate(dynamic value) {
  if (value is Timestamp) return value.toDate();
  if (value is DateTime) return value;
  return DateTime.tryParse(value?.toString() ?? '');
}
