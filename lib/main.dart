import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'firebase_options.dart';
import 'screens/splash_screen.dart';
import 'services/firestore_bootstrap_service.dart';
import 'services/firestore_service.dart';
import 'services/local_subscription_cache_service.dart';
import 'services/notification_service.dart';
import 'services/owner_session_lifecycle_service.dart';
import 'services/trusted_time_service.dart';
import 'services/crash_reporting/crash_firestore_mirror.dart';
import 'services/crash_reporting/crash_reporting_service.dart';
import 'services/crash_reporting/crash_route_observer.dart';
import 'services/crash_reporting/firebase_crashlytics_adapter.dart';

const bool _useFirebaseEmulators = bool.fromEnvironment(
  'USE_FIREBASE_EMULATORS',
  defaultValue: false,
);

const String _firebaseEmulatorHost = String.fromEnvironment(
  'FIREBASE_EMULATOR_HOST',
  defaultValue: '10.0.2.2',
);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );

  /*
   * Emulator connection must happen immediately after Firebase.initializeApp()
   * and before services start using Auth / Firestore / Functions.
   *
   * kDebugMode prevents a release build from accidentally using local
   * emulators even if a dart-define is supplied by mistake.
   */
  if (kDebugMode && _useFirebaseEmulators) {
    await FirebaseAuth.instance.useAuthEmulator(
      _firebaseEmulatorHost,
      9099,
      automaticHostMapping: false,
    );

    FirebaseFirestore.instance.useFirestoreEmulator(
      _firebaseEmulatorHost,
      8080,
      automaticHostMapping: false,
    );

    FirebaseFunctions.instance.useFunctionsEmulator(
      _firebaseEmulatorHost,
      5001,
      automaticHostMapping: false,
    );

    debugPrint(
      'LOCAL FIREBASE EMULATORS ENABLED '
          '($_firebaseEmulatorHost)',
    );
  }

  /*
   * During emulator testing we do not send crashes to production
   * Firebase Crashlytics.
   *
   * CrashFirestoreMirror remains enabled and will use the local
   * Firestore emulator because Firestore was configured above.
   */
  final crashReporting = CrashReportingService(
    sinks: [
      if (!(kDebugMode && _useFirebaseEmulators))
        FirebaseCrashlyticsAdapter(),
      CrashFirestoreMirror(),
    ],
    auth: FirebaseAuth.instance,
    activeLibraryId: () => FirestoreService.instance.libraryId,
  );

  CrashReportingService.configure(crashReporting);
  await crashReporting.initialize();

  await FirestoreBootstrapService.initialize();

  OwnerSessionLifecycleService.instance.start();
  TrustedTimeService.instance.start();
  LocalSubscriptionCacheService.instance.start();

  await NotificationService.instance.initialize();
  unawaited(NotificationService.instance.requestPermission());

  unawaited(
    LocalSubscriptionCacheService.instance
        .refreshFromServer()
        .catchError(
          (_) => LocalSubscriptionCacheService.instance.read(),
    ),
  );

  runApp(const SunehaLibApp());
}

class SunehaLibApp extends StatefulWidget {
  const SunehaLibApp({super.key});

  @override
  State<SunehaLibApp> createState() => _SunehaLibAppState();
}

class _SunehaLibAppState extends State<SunehaLibApp>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(
      AppLifecycleState state,
      ) {
    if (state == AppLifecycleState.resumed &&
        FirebaseAuth.instance.currentUser != null) {
      unawaited(
        TrustedTimeService.instance
            .refresh()
            .then(
              (_) =>
              LocalSubscriptionCacheService.instance
                  .refreshFromServer(),
        )
            .catchError(
              (_) =>
              LocalSubscriptionCacheService.instance.read(),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Suneha Lib',
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xff6d28d9),
        ),
        scaffoldBackgroundColor: const Color(
          0xfff8f5ff,
        ),
      ),
      home: const SplashScreen(),
      navigatorObservers: [
        CrashRouteObserver(
          CrashReportingService.instance,
        ),
      ],
    );
  }
}