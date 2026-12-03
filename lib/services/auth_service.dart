import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:flutter/foundation.dart';

import '../super_admin/data/firebase/super_admin_auth_service.dart';
import 'first_free_plan_service.dart';
import 'friendly_error_message.dart';
import 'device_registration_service.dart';
import 'device_login_diagnostics.dart';
import 'device_aware_sign_out_coordinator.dart';
import 'explicit_login_device_verification.dart';
import 'explicit_login_device_verification_store.dart';
import 'local_subscription_cache_service.dart';
import 'owner_session_debug_log.dart';
import 'owner_session_lifecycle_service.dart';
import 'owner_phone_normalization.dart';
import 'phone_password_login_coordinator.dart';
import 'trusted_time_service.dart';
import 'owner_authorization_session.dart';
import 'firebase_owner_session_transport.dart';

class AuthService {
  AuthService._();
  static final AuthService instance = AuthService._();

  final FirebaseAuth _auth = FirebaseAuth.instance;
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseFunctions _functions = FirebaseFunctions.instance;
  final GoogleSignIn _googleSignIn = GoogleSignIn();
  final PhonePasswordLoginCoordinator<UserCredential> _phoneLoginCoordinator =
      PhonePasswordLoginCoordinator<UserCredential>();
  final ExplicitLoginDeviceVerificationStore _explicitLoginStore =
      ExplicitLoginDeviceVerificationStore();
  Future<void>? _explicitLoginCompletion;
  String? _explicitLoginCompletionUid;
  String? _postSignOutMessage;

  final OwnerAuthorizationSession authorizationSession =
      OwnerAuthorizationSession(FirebaseOwnerSessionTransport());

  Future<Map<String, dynamic>> _registerExplicitOwnerDevice() async {
    if (!ownerAuthorizationRuntimeEnabled) {
      return DeviceRegistrationService.instance.registerCurrentDevice();
    }
    await authorizationSession.complete(FirebaseOwnerSessionTransport.newOperationId());
    return <String, dynamic>{'authorized': authorizationSession.usable};
  }

  Future<void> reauthorizeOwnerAfterRenewal() async {
    if (!ownerAuthorizationRuntimeEnabled) throw StateError('Session rollout disabled.');
    authorizationSession.invalidate();
    await _explicitLoginDevice.begin();
    // The backend rereads the authoritative subscription and device capacity.
    // A client purchase notification never sets the scope or skips activation.
    await _explicitLoginDevice.verify();
  }

  late final ExplicitLoginDeviceVerification _explicitLoginDevice =
      ExplicitLoginDeviceVerification(
    currentUid: () => _auth.currentUser?.uid,
    register: _registerExplicitOwnerDevice,
    readPending: _explicitLoginStore.read,
    writePending: _explicitLoginStore.write,
    clearPending: _explicitLoginStore.clear,
    signOut: _auth.signOut,
    keepAuthenticatedOnError: (error) =>
        error is DeviceRegistrationException && error.isLimitReached,
  );

  bool get requiresExplicitLoginDeviceVerification =>
      _explicitLoginDevice.isRequired;

  Future<Map<String, dynamic>> verifyExplicitLoginDevice({
    bool retry = false,
    bool keepAuthenticatedOnFailure = false,
  }) =>
      _explicitLoginDevice.verify(
        retry: retry,
        keepAuthenticatedOnFailure: keepAuthenticatedOnFailure,
      );

  Future<void> cancelPendingExplicitLogin() =>
      _explicitLoginDevice.abortAuthenticatedSession();

  String? takePostSignOutMessage() {
    final message = _postSignOutMessage;
    DeviceLoginDiagnostics.instance.record('login_message', 'consumed',
        messagePresent: message?.isNotEmpty == true);
    _postSignOutMessage = null;
    return message;
  }

  Future<void> recoverPendingExplicitLogin() =>
      _completeExplicitLoginAfterAuthentication();

  User? get currentUser => _auth.currentUser;

  bool _isEmail(String value) => value.contains('@');

  bool _isLikelyPhone(String value) {
    return isLikelyOwnerPhone(value);
  }

  String normalizePhone(String value) {
    return normalizeOwnerPhone(value);
  }

  CollectionReference<Map<String, dynamic>> get _usersRef =>
      _firestore.collection('users');

  Future<String> _reservePhoneAlias(String phone) async {
    final result = await _functions
        .httpsCallable('reserveOwnerPhoneLogin')
        .call(<String, dynamic>{'phone': normalizePhone(phone)});
    final data = Map<String, dynamic>.from(result.data as Map);
    return (data['canonicalPhone'] ?? '').toString();
  }

  Future<UserCredential?> signInWithGoogle() async {
    _phoneLoginCoordinator.invalidate();
    final GoogleSignInAccount? googleUser = await _googleSignIn.signIn();
    if (googleUser == null) return null;

    final GoogleSignInAuthentication googleAuth =
        await googleUser.authentication;

    final credential = GoogleAuthProvider.credential(
      accessToken: googleAuth.accessToken,
      idToken: googleAuth.idToken,
    );

    return _runExplicitLogin('google', () async {
      final result = await _auth.signInWithCredential(credential);
      final user = result.user;
      if (user != null) DeviceLoginDiagnostics.instance.observeOwner(user.uid);

      if (user != null) {
        final ownerRef = _usersRef.doc(user.uid);
        final ownerDoc = await ownerRef.get(
          const GetOptions(source: Source.server),
        );

        if (!ownerDoc.exists) {
          await ownerRef.set({
            'uid': user.uid,
            'ownerName': user.displayName ?? '',
            'libraryOwnerName': user.displayName ?? '',
            'email': user.email ?? '',
            'emailLower': (user.email ?? '').toLowerCase(),
            'emailVerified': true,
            'phoneVerified': false,
            'createdAt': FieldValue.serverTimestamp(),
            'updatedAt': FieldValue.serverTimestamp(),
          });
        }

        await _completeExplicitLoginAfterAuthentication();
      }

      return result;
    });
  }

  Future<UserCredential> createLibraryAccount({
    required String libraryName,
    required String libraryOwnerName,
    required String country,
    required String state,
    required String district,
    required String town,
    required String ownerName,
    required String phone,
    required String email,
    required String userId,
    required String password,
  }) async {
    final normalizedEmail = email.trim().toLowerCase();
    final normalizedPhone = normalizePhone(phone);
    final trimmedUserId = userId.trim();

    final currentUser = _auth.currentUser;
    final UserCredential credential;
    final User? user;
    if (currentUser != null &&
        (currentUser.email ?? '').trim().toLowerCase() == normalizedEmail) {
      credential = _CurrentUserCredential(currentUser);
      user = currentUser;
    } else {
      credential = await _auth.createUserWithEmailAndPassword(
        email: normalizedEmail,
        password: password,
      );
      user = credential.user;
    }
    if (user == null) {
      throw FirebaseAuthException(
        code: 'user-null',
        message: 'Account could not be created.',
      );
    }

    await user.updateDisplayName(ownerName.trim());
    final reservedPhone = await _reservePhoneAlias(normalizedPhone);
    if (reservedPhone.isEmpty) {
      throw FirebaseException(
        plugin: 'cloud_functions',
        code: 'phone-reservation-failed',
        message: 'Phone number could not be reserved.',
      );
    }

    final batch = _firestore.batch();
    batch.set(
        _usersRef.doc(user.uid),
        {
          'uid': user.uid,
          'libraryName': libraryName.trim(),
          'libraryOwnerName': libraryOwnerName.trim(),
          'ownerName': ownerName.trim(),
          'email': normalizedEmail,
          'emailLower': normalizedEmail,
          'phone': phone.trim(),
          'phoneNormalized': reservedPhone,
          'userId': trimmedUserId,
          'userIdLower': trimmedUserId.toLowerCase(),
          'address': {
            'country': country.trim(),
            'state': state.trim(),
            'district': district.trim(),
            'town': town.trim(),
          },
          'emailVerified': true,
          'phoneVerified': false,
          'isLibrarySetupComplete': false,
          'createdAt': FieldValue.serverTimestamp(),
          'updatedAt': FieldValue.serverTimestamp(),
        },
        SetOptions(merge: true));
    await FirstFreePlanService.instance.initializeFirstFreeSubscription(
      uid: user.uid,
    );
    await batch.commit();
    await LocalSubscriptionCacheService.instance.refreshFromServer();
    await _usersRef.doc(user.uid).set({
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));

    return credential;
  }

  static bool _isTransientFunctionsCode(String code) => const {
        'deadline-exceeded',
        'unavailable',
        'internal',
      }.contains(code);

  Future<HttpsCallableResult<dynamic>> _callPhonePasswordLogin({
    required String phone,
    required String password,
  }) async {
    Future<HttpsCallableResult<dynamic>> invoke() {
      return _functions
          .httpsCallable(
            'loginOwnerWithPhonePassword',
            options: HttpsCallableOptions(
              timeout: const Duration(seconds: 25),
            ),
          )
          .call(<String, dynamic>{
        'phone': phone,
        'password': password,
      }).timeout(const Duration(seconds: 28));
    }

    try {
      return await invoke();
    } on TimeoutException catch (error) {
      DeviceLoginDiagnostics.instance.record(
        'phone_login',
        'retrying_after_timeout',
        error: error,
        code: 'deadline-exceeded',
      );
      await Future<void>.delayed(const Duration(seconds: 2));
      return invoke();
    } on FirebaseFunctionsException catch (error) {
      if (!_isTransientFunctionsCode(error.code)) rethrow;
      DeviceLoginDiagnostics.instance.record(
        'phone_login',
        'retrying_after_transient_error',
        error: error,
        code: error.code,
      );
      await Future<void>.delayed(const Duration(seconds: 2));
      return invoke();
    }
  }

  Future<UserCredential> loginWithAnyId({
    required String loginId,
    required String password,
  }) async {
    final input = loginId.trim();
    _phoneLoginCoordinator.invalidate();

    if (input.isEmpty) {
      throw FirebaseAuthException(
        code: 'empty-login',
        message: 'Please enter your email, phone, or username.',
      );
    }

    if (!_isEmail(input) && !_isLikelyPhone(input)) {
      throw FirebaseAuthException(
        code: 'email-login-required',
        message:
            'Please sign in with your email address or phone number. Username login requires secure server lookup.',
      );
    }

    return _runExplicitLogin(_isEmail(input) ? 'email' : 'phone', () async {
      late final UserCredential credential;
      if (_isEmail(input)) {
        credential = await _auth
            .signInWithEmailAndPassword(
              email: input.toLowerCase(),
              password: password,
            )
            .timeout(const Duration(seconds: 25));
      } else {
        try {
          credential = await _phoneLoginCoordinator.login(
            phone: normalizePhone(input),
            password: password,
            requestCustomToken: (phone, password) async {
              final response = await _callPhonePasswordLogin(
                phone: phone,
                password: password,
              );
              final data = Map<String, dynamic>.from(response.data as Map);
              final customToken = (data['customToken'] ?? '').toString();
              if (customToken.isEmpty) {
                throw FirebaseAuthException(
                  code: 'invalid-phone-credential',
                  message: 'Invalid phone number or password.',
                );
              }
              return customToken;
            },
            signInWithCustomToken: (token) => _auth
                .signInWithCustomToken(token)
                .timeout(const Duration(seconds: 25)),
          );
        } on TimeoutException {
          throw FirebaseAuthException(
            code: 'network-request-failed',
            message: 'Request timed out. Please try again.',
          );
        } on FirebaseFunctionsException catch (error) {
          if (error.code == 'resource-exhausted') {
            throw FirebaseAuthException(
              code: 'too-many-requests',
              message: 'Too many login attempts. Please try again later.',
            );
          }
          if (error.code == 'unavailable' ||
              error.code == 'deadline-exceeded' ||
              error.code == 'permission-denied') {
            rethrow;
          }
          if (error.code == 'internal') {
            throw FirebaseAuthException(
              code: 'network-request-failed',
              message: 'Service is temporarily unavailable. Please try again.',
            );
          }
          throw FirebaseAuthException(
            code: 'invalid-phone-credential',
            message: 'Invalid phone number or password.',
          );
        } on StalePhoneLoginException {
          throw FirebaseAuthException(
            code: 'stale-login',
            message: 'A newer login attempt has started.',
          );
        }
      }

      final user = credential.user;
      if (user != null) DeviceLoginDiagnostics.instance.observeOwner(user.uid);
      if (user == null) {
        throw FirebaseAuthException(
          code: 'user-null',
          message: 'Login failed.',
        );
      }

      await user.reload().timeout(const Duration(seconds: 10));
      if (_auth.currentUser == null) {
        throw FirebaseAuthException(
          code: 'user-null',
          message: 'Login failed.',
        );
      }

      await _completeExplicitLoginAfterAuthentication();
      return credential;
    });
  }

  Future<T> _runExplicitLogin<T>(
      String provider, Future<T> Function() operation) async {
    final diagnostic = DeviceLoginDiagnostics.instance.begin(provider);
    return DeviceLoginDiagnostics.instance.trace(() async {
      _postSignOutMessage = null;
      await _explicitLoginDevice.begin();
      try {
        final result = await operation();
        DeviceLoginDiagnostics.instance.record('explicit_login', 'completed');
        return result;
      } catch (error, stackTrace) {
        DeviceLoginDiagnostics.instance.record('explicit_login', 'failed',
            error: error,
            code: error is FirebaseException
                ? error.code
                : (error is DeviceRegistrationException ? error.code : null),
            reason: error is DeviceRegistrationException ? error.reason : null);
        final keepAuthenticated =
            error is DeviceRegistrationException && error.isLimitReached;
        if (_explicitLoginDevice.isRequired && !keepAuthenticated) {
          if (_auth.currentUser != null) {
            _postSignOutMessage ??= friendlyErrorMessage(
              error,
              fallback: 'Login could not be completed. Please try again.',
            );
          }
          try {
            await _explicitLoginDevice.abortAuthenticatedSession();
          } catch (_) {
            // The pending marker remains when sign-out fails, so restart is safe.
          }
        }
        Error.throwWithStackTrace(error, stackTrace);
      }
    }, context: diagnostic);
  }

  Future<void> _completeExplicitLoginAfterAuthentication() {
    final uid = _auth.currentUser?.uid.trim() ?? '';
    DeviceLoginDiagnostics.instance.observeOwner(uid);
    final active = _explicitLoginCompletion;
    if (active != null && _explicitLoginCompletionUid == uid) {
      DeviceLoginDiagnostics.instance
          .record('login_completion', 'inflight_reused');
      return active;
    }

    late final Future<void> tracked;
    tracked = DeviceLoginDiagnostics.instance
        .trace(() => _runExplicitLoginCompletion(uid))
        .whenComplete(() {
      if (identical(_explicitLoginCompletion, tracked)) {
        _explicitLoginCompletion = null;
        _explicitLoginCompletionUid = null;
      }
    });
    _explicitLoginCompletion = tracked;
    _explicitLoginCompletionUid = uid;
    return tracked;
  }

  Future<void> _runExplicitLoginCompletion(String uid) async {
    final pending =
        await _explicitLoginDevice.restorePendingForCurrentSession();
    DeviceLoginDiagnostics.instance.record(
        'login_completion', 'pending_checked',
        pending: pending, ownerMatches: _auth.currentUser?.uid == uid);
    if (!pending) return;
    if (uid.isEmpty || _auth.currentUser?.uid != uid) {
      await _explicitLoginDevice.abortAuthenticatedSession();
      return;
    }

    try {
      final isSuperAdmin =
          await SuperAdminAuthService.instance.isCurrentUserSuperAdmin();
      if (isSuperAdmin) {
        DeviceRegistrationService.instance.markExemptFromRevocation();
        DeviceLoginDiagnostics.instance.record(
            'login_completion', 'registration_skipped',
            classification: 'super_admin');
        await TrustedTimeService.instance.refresh();
        await _explicitLoginDevice.completeWithoutVerification();
        return;
      }

      final owner = await _usersRef
          .doc(uid)
          .get(const GetOptions(source: Source.server))
          .timeout(const Duration(seconds: 10));
      if (_auth.currentUser?.uid != uid) {
        throw StateError('Authenticated owner changed during login.');
      }
      final ownerData = owner.data();
      final status = (ownerData?['status'] ?? '').toString().toLowerCase();
      final setupComplete = ownerData?['isLibrarySetupComplete'] == true;
      if (!setupComplete ||
          const {'blocked', 'disabled', 'rejected'}.contains(status)) {
        DeviceRegistrationService.instance.markExemptFromRevocation();
        DeviceLoginDiagnostics.instance.record(
            'login_completion', 'registration_skipped',
            classification: 'incomplete_or_restricted');
        await _explicitLoginDevice.completeWithoutVerification();
        return;
      }

      final subscription =
          await LocalSubscriptionCacheService.instance.refreshFromServer();
      if (_auth.currentUser?.uid != uid) {
        throw StateError('Authenticated owner changed during login.');
      }
      final eligible =
          LocalSubscriptionCacheService.instance.allowsProtectedWritesFor(uid);
      if (kDebugMode) {
        final trustedNow = TrustedTimeService.instance.nowUtc;
        DeviceLoginDiagnostics.instance.record(
            'subscription_eligibility', 'resolved',
            classification: subscription.subscriptionStatus,
            eligible: eligible,
            schemaVersion: subscription.schemaVersion,
            ownerMatches: subscription.ownerUid == uid,
            timeVerified: trustedNow != null,
            expiryPresent: subscription.expiryDate != null,
            unexpired: subscription.expiryDate != null &&
                trustedNow != null &&
                trustedNow.isBefore(subscription.expiryDate!.toUtc()));
      }
      if (!eligible && !ownerAuthorizationRuntimeEnabled) {
        // Subscription expired ya inactive hai — device register mat karo aur
        // DeviceRevocationGate ke baad bhi is device ko revoked treat mat karo.
        // User read-only mode me app use kar sakta hai aur renewal screen pe
        // ja sakta hai. Gate khud subscription check se exempt rahega.
        DeviceRegistrationService.instance.markExemptFromRevocation();
        DeviceLoginDiagnostics.instance.record(
            'login_completion', 'registration_skipped',
            classification: 'read_only');
        await _explicitLoginDevice.completeWithoutVerification();
        return;
      }

      try {
        await _explicitLoginDevice.verify(keepAuthenticatedOnFailure: true);
      } catch (error) {
        // Keep session alive during transient cold-start/timeout failures so
        // retry can run without signing the user out first.
        final isTransient = error is DeviceRegistrationException &&
            !error.isLimitReached &&
            (error.code == 'deadline-exceeded' ||
                error.reason == 'cold-start-timeout' ||
                error.code == 'unavailable');
        if (!isTransient || _auth.currentUser?.uid != uid) {
          rethrow;
        }
        DeviceLoginDiagnostics.instance.record(
            'login_completion', 'retrying_after_transient_error',
            error: error, code: error.code, reason: error.reason);
        await Future<void>.delayed(const Duration(seconds: 2));
        if (_auth.currentUser?.uid != uid) {
          throw StateError('Authenticated owner changed during login.');
        }
        await _explicitLoginDevice.verify(retry: true);
      }
    } catch (error, stackTrace) {
      DeviceLoginDiagnostics.instance.record('login_completion', 'failed',
          error: error,
          code: error is FirebaseException
              ? error.code
              : (error is DeviceRegistrationException ? error.code : null),
          reason: error is DeviceRegistrationException ? error.reason : null);
      final keepAuthenticated =
          error is DeviceRegistrationException && error.isLimitReached;
      if (_explicitLoginDevice.isRequired && !keepAuthenticated) {
        if (_auth.currentUser != null) {
          _postSignOutMessage ??= friendlyErrorMessage(
            error,
            fallback: 'Login could not be completed. Please try again.',
          );
        }
        try {
          await _explicitLoginDevice.abortAuthenticatedSession();
        } catch (_) {
          // The durable marker continues blocking this session on restart.
        }
      }
      Error.throwWithStackTrace(error, stackTrace);
    }
  }

  Future<void> sendEmailVerificationLink() async {
    final user = _auth.currentUser;
    if (user == null) {
      throw FirebaseAuthException(
        code: 'not-logged-in',
        message: 'Please log in to continue.',
      );
    }

    await user.sendEmailVerification();
  }

  Future<bool> reloadAndCheckEmailVerified() async {
    final user = _auth.currentUser;
    if (user == null) return false;

    await user.reload();
    final refreshedUser = _auth.currentUser;

    final isVerified = refreshedUser?.emailVerified ?? false;

    await _usersRef.doc(user.uid).set({
      'emailVerified': isVerified,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));

    return isVerified;
  }

  Future<void> updateLibraryVerificationStatus({
    bool? emailVerified,
    bool? phoneVerified,
    bool? isLibrarySetupComplete,
  }) async {
    final user = _auth.currentUser;
    if (user == null) return;

    await _usersRef.doc(user.uid).set({
      if (emailVerified != null) 'emailVerified': emailVerified,
      if (phoneVerified != null) 'phoneVerified': phoneVerified,
      if (isLibrarySetupComplete != null)
        'isLibrarySetupComplete': isLibrarySetupComplete,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  Future<void> updateEmailVerifiedStatusFromAuth() async {
    final user = _auth.currentUser;
    if (user == null) return;

    await user.reload();
    final refreshedUser = _auth.currentUser;
    final isVerified = refreshedUser?.emailVerified ?? false;

    await _usersRef.doc(user.uid).set({
      'emailVerified': isVerified,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  Future<void> sendPasswordResetEmail(String loginId) async {
    final input = loginId.trim();

    if (input.isEmpty) {
      throw FirebaseAuthException(
        code: 'empty-login',
        message: 'Please enter your email address.',
      );
    }

    String emailToUse = '';

    if (_isEmail(input)) {
      emailToUse = input.toLowerCase();
    } else {
      throw FirebaseAuthException(
        code: 'email-login-required',
        message:
            'Please use your email address to reset your password. Phone and username lookup require secure server support.',
      );
    }

    await _auth.sendPasswordResetEmail(email: emailToUse);
  }

  Future<void> updatePasswordAfterOtp(String newPassword) async {
    final user = _auth.currentUser;
    if (user == null) {
      throw FirebaseAuthException(
        code: 'not-logged-in',
        message: 'Login failed.',
      );
    }

    await user.updatePassword(newPassword);
  }

  Future<void> signOut() async {
    DeviceLoginDiagnostics.instance.record('logout', 'normal_requested');
    _phoneLoginCoordinator.invalidate();
    final session = OwnerSessionLifecycleService.instance.captureCurrent();
    ownerSessionDebugLog(
      operation: 'auth_sign_out',
      state: 'start',
      uid: session.uid,
      generation: session.generation,
    );
    await DeviceLoginDiagnostics.instance
        .trace(() => DeviceAwareSignOutCoordinator(
              removeCurrentDevice: () =>
                  _removeCurrentDeviceForSignOut(session),
              finishLocalSignOut: () => _finishLocalSignOut(session),
            ).normalSignOut());
  }

  Future<void> signOutRevokedDevice() async {
    DeviceLoginDiagnostics.instance
        .record('logout', 'revoked_requested', messagePresent: true);
    _phoneLoginCoordinator.invalidate();
    _postSignOutMessage =
        'This device is no longer registered with your account. Please sign in again to continue.';
    final session = OwnerSessionLifecycleService.instance.captureCurrent();
    ownerSessionDebugLog(
      operation: 'revoked_device_sign_out',
      state: 'start',
      uid: session.uid,
      generation: session.generation,
    );
    await DeviceLoginDiagnostics.instance
        .trace(() => DeviceAwareSignOutCoordinator(
              removeCurrentDevice: () =>
                  _removeCurrentDeviceForSignOut(session),
              finishLocalSignOut: () => _finishLocalSignOut(
                session,
                operation: 'revoked_device_sign_out',
              ),
            ).revokedDeviceSignOut());
  }

  Future<void> signOutInvalidSession() async {
    DeviceLoginDiagnostics.instance
        .record('logout', 'invalid_session_requested', messagePresent: false);
    _phoneLoginCoordinator.invalidate();
    final session = OwnerSessionLifecycleService.instance.captureCurrent();
    ownerSessionDebugLog(
      operation: 'invalid_session_sign_out',
      state: 'start',
      uid: session.uid,
      generation: session.generation,
    );
    await DeviceLoginDiagnostics.instance
        .trace(() => DeviceAwareSignOutCoordinator(
              removeCurrentDevice: () =>
                  _removeCurrentDeviceForSignOut(session),
              finishLocalSignOut: () => _finishLocalSignOut(
                session,
                operation: 'invalid_session_sign_out',
              ),
            ).revokedDeviceSignOut());
  }

  Future<void> _removeCurrentDeviceForSignOut(
    OwnerSessionToken session,
  ) async {
    DeviceLoginDiagnostics.instance.record('logout_device_removal', 'started',
        sessionCurrent:
            OwnerSessionLifecycleService.instance.isCurrent(session));
    try {
      await DeviceRegistrationService.instance.removeCurrentDevice();
      DeviceLoginDiagnostics.instance.record(
          'logout_device_removal', 'completed',
          sessionCurrent:
              OwnerSessionLifecycleService.instance.isCurrent(session));
    } catch (error, stackTrace) {
      ownerSessionDebugLog(
        operation: 'device_release_before_sign_out',
        state: 'error',
        uid: session.uid,
        generation: session.generation,
        error: error,
      );
      Error.throwWithStackTrace(error, stackTrace);
    }
  }

  Future<void> _finishLocalSignOut(
    OwnerSessionToken session, {
    String operation = 'auth_sign_out',
  }) async {
    final diagnostic = DeviceLoginDiagnostics.instance.current;
    DeviceLoginDiagnostics.instance.record('logout_cleanup', 'started',
        trace: diagnostic,
        sessionCurrent:
            OwnerSessionLifecycleService.instance.isCurrent(session));
    Object? firstError;
    StackTrace? firstStack;
    var firebaseSignedOut = false;

    void remember(Object error, StackTrace stackTrace) {
      firstError ??= error;
      firstStack ??= stackTrace;
    }

    OwnerSessionLifecycleService.instance.prepareForSignOut();
    LocalSubscriptionCacheService.instance.clearRuntimeSession();
    DeviceRegistrationService.instance.clearRevocationExemption();

    try {
      await LocalSubscriptionCacheService.instance.clear();
    } catch (error, stackTrace) {
      remember(error, stackTrace);
    }

    try {
      await _googleSignIn.signOut();
    } catch (error, stackTrace) {
      remember(error, stackTrace);
    }

    try {
      DeviceLoginDiagnostics.instance.record('firebase_sign_out', 'started',
          trace: diagnostic,
          sessionCurrent:
              OwnerSessionLifecycleService.instance.isCurrent(session));
      await _auth.signOut();
      firebaseSignedOut = true;
      DeviceLoginDiagnostics.instance
          .record('firebase_sign_out', 'completed', trace: diagnostic);
    } catch (error, stackTrace) {
      remember(error, stackTrace);
    }

    if (firebaseSignedOut) {
      try {
        await _explicitLoginDevice.completeWithoutVerification();
      } catch (error, stackTrace) {
        remember(error, stackTrace);
      }
    }

    if (firstError != null && firstStack != null) {
      DeviceLoginDiagnostics.instance.record('logout_cleanup', 'failed',
          trace: diagnostic, error: firstError);
      ownerSessionDebugLog(
        operation: operation,
        state: 'error',
        uid: session.uid,
        generation: session.generation,
        error: firstError,
      );
      Error.throwWithStackTrace(firstError!, firstStack!);
    }
    DeviceLoginDiagnostics.instance
        .record('logout_cleanup', 'completed', trace: diagnostic);
    ownerSessionDebugLog(
      operation: operation,
      state: 'end',
      uid: session.uid,
      generation: session.generation,
    );
  }
}

class _CurrentUserCredential implements UserCredential {
  _CurrentUserCredential(this._user);

  final User _user;

  @override
  AdditionalUserInfo? get additionalUserInfo => null;

  @override
  AuthCredential? get credential => null;

  @override
  User? get user => _user;
}
