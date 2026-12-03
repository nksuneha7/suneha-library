import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../services/first_free_plan_service.dart';
import '../services/friendly_error_message.dart';
import '../services/local_subscription_cache_service.dart';
import '../services/notification_service.dart';
import '../services/signup_bootstrap_exception.dart';
import '../services/trusted_time_service.dart';
import 'library_step_three_screen.dart';
import 'package:cloud_functions/cloud_functions.dart';

class LibraryStepTwoScreen extends StatefulWidget {
  final String libraryName;
  final String libraryOwnerName;
  final String country;
  final String state;
  final String district;
  final String village;
  final bool resumeExistingAccount;
  final String initialOwnerName;
  final String initialPhone;
  final String initialEmail;
  final String initialUsername;

  const LibraryStepTwoScreen({
    super.key,
    required this.libraryName,
    required this.libraryOwnerName,
    required this.country,
    required this.state,
    required this.district,
    required this.village,
    this.resumeExistingAccount = false,
    this.initialOwnerName = '',
    this.initialPhone = '',
    this.initialEmail = '',
    this.initialUsername = '',
  });

  @override
  State<LibraryStepTwoScreen> createState() => _LibraryStepTwoScreenState();
}

class _LibraryStepTwoScreenState extends State<LibraryStepTwoScreen> {
  final _formKey = GlobalKey<FormState>();

  final ownerNameController = TextEditingController();
  final phoneController = TextEditingController();
  final emailController = TextEditingController();
  final passwordController = TextEditingController();
  final confirmPasswordController = TextEditingController();

  final ownerFocus = FocusNode();
  final phoneFocus = FocusNode();
  final emailFocus = FocusNode();

  final passwordFocus = FocusNode();
  final confirmPasswordFocus = FocusNode();

  bool loading = false;
  bool obscurePassword = true;
  bool obscureConfirmPassword = true;

  static const String libraryId = 'default_library';

  @override
  void initState() {
    super.initState();

    ownerNameController.text =
    widget.initialOwnerName.isNotEmpty
        ? widget.initialOwnerName
        : widget.libraryOwnerName;

    phoneController.text = widget.initialPhone;

    emailController.text =
    widget.initialEmail.isNotEmpty
        ? widget.initialEmail
        : (FirebaseAuth.instance.currentUser?.email ?? '');


  }

  @override
  void dispose() {
    ownerNameController.dispose();
    phoneController.dispose();
    emailController.dispose();
    passwordController.dispose();
    confirmPasswordController.dispose();

    ownerFocus.dispose();
    phoneFocus.dispose();
    emailFocus.dispose();
    passwordFocus.dispose();
    confirmPasswordFocus.dispose();

    super.dispose();
  }

  void showMsg(String msg, {Color color = const Color(0xffef4444)}) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          msg,
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        backgroundColor: color,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  String? requiredValidator(String? value, String fieldName) {
    if (value == null || value.trim().isEmpty) {
      return 'Please enter $fieldName';
    }
    return null;
  }

  String? phoneValidator(String? value) {
    final phone = value?.trim() ?? '';
    if (phone.isEmpty) return 'Please enter phone number';

    final clean = phone.replaceAll(RegExp(r'[^0-9]'), '');
    if (clean.length < 10) {
      return 'Please enter valid phone number';
    }

    return null;
  }

  String? emailValidator(String? value) {
    final email = value?.trim() ?? '';
    if (email.isEmpty) return 'Please enter email address';

    final emailRegex = RegExp(r'^[\w\.-]+@[\w\.-]+\.\w+$');
    if (!emailRegex.hasMatch(email)) {
      return 'Please enter valid email address';
    }

    return null;
  }



  String? passwordValidator(String? value) {
    if (widget.resumeExistingAccount) {
      return null;
    }

    final password = value ?? '';

    if (password.isEmpty) return 'Please enter password';

    if (password.length < 6) {
      return 'Password must be at least 6 characters';
    }

    return null;
  }

  String? confirmPasswordValidator(String? value) {
    if (widget.resumeExistingAccount) {
      return null;
    }

    final confirm = value ?? '';

    if (confirm.isEmpty) return 'Please confirm password';

    if (confirm != passwordController.text) {
      return 'Password and confirm password must match';
    }

    return null;
  }

  InputDecoration inputStyle({
    required String label,
    required IconData icon,
    String? hint,
    Widget? suffixIcon,
  }) {
    return InputDecoration(
      labelText: label,
      hintText: hint,
      prefixIcon: Icon(icon, color: const Color(0xff7c3aed)),
      suffixIcon: suffixIcon,
      filled: true,
      fillColor: const Color(0xfff8fafc),
      contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 18),
      labelStyle: const TextStyle(
        color: Color(0xff6b7280),
        fontWeight: FontWeight.w600,
      ),
      hintStyle: const TextStyle(
        color: Color(0xff9ca3af),
        fontWeight: FontWeight.w500,
      ),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(20),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(20),
        borderSide: const BorderSide(
          color: Color(0xffe5e7eb),
          width: 1.2,
        ),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(20),
        borderSide: const BorderSide(color: Color(0xff7c3aed), width: 1.5),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(20),
        borderSide: const BorderSide(color: Color(0xffef4444), width: 1.2),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(20),
        borderSide: const BorderSide(color: Color(0xffef4444), width: 1.5),
      ),
    );
  }

  Widget _fieldGap() => const SizedBox(height: 14);

  Widget _stepBadge() {
    return Column(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(30),
            gradient: const LinearGradient(
              colors: [Color(0xff6d28d9), Color(0xffec4899)],
            ),
            boxShadow: const [
              BoxShadow(
                color: Color(0x337c3aed),
                blurRadius: 12,
                offset: Offset(0, 6),
              ),
            ],
          ),
          child: const Text(
            'Step 2 of 3',
            style: TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w900,
              fontSize: 15,
            ),
          ),
        ),
        const SizedBox(height: 14),
        ClipRRect(
          borderRadius: BorderRadius.circular(20),
          child: LinearProgressIndicator(
            value: 2 / 3,
            minHeight: 7,
            backgroundColor: const Color(0xffede9fe),
            valueColor: const AlwaysStoppedAnimation(Color(0xff7c3aed)),
          ),
        ),
      ],
    );
  }

  Widget _sectionTitle({
    required String title,
    required IconData icon,
  }) {
    return Row(
      children: [
        CircleAvatar(
          radius: 18,
          backgroundColor: const Color(0xffede9fe),
          child: Icon(icon, color: const Color(0xff7c3aed), size: 20),
        ),
        const SizedBox(width: 10),
        Text(
          title,
          style: const TextStyle(
            color: Color(0xff111827),
            fontSize: 18,
            fontWeight: FontWeight.w900,
          ),
        ),
      ],
    );
  }

  Future<void> createAccount() async {
    if (loading) return;
    if (!_formKey.currentState!.validate()) return;

    final ownerName = ownerNameController.text.trim();
    final phone = phoneController.text.trim();
    final email = emailController.text.trim();
    final password = passwordController.text.trim();

    setState(() => loading = true);

    try {
      await FirebaseFirestore.instance.enableNetwork();

      final currentUser = FirebaseAuth.instance.currentUser;
      final User user;
      if (currentUser != null) {
        final currentEmail = (currentUser.email ?? '').trim().toLowerCase();
        if (currentEmail.isNotEmpty && currentEmail != email.toLowerCase()) {
          throw FirebaseAuthException(
            code: 'partial-signup-different-user',
            message:
                'Another account is already signed in. Please sign out and try again.',
          );
        }
        user = currentUser;
      } else {
        final userCredential = await FirebaseAuth.instance
            .createUserWithEmailAndPassword(
              email: email,
              password: password,
            )
            .timeout(const Duration(seconds: 60));
        final createdUser = userCredential.user;
        if (createdUser == null) {
          throw FirebaseAuthException(
            code: 'user-null',
            message: 'Account could not be created.',
          );
        }
        user = createdUser;
      }

      final uid = user.uid;

// ----------------------------------------------------
// AUTO USER ID / USERNAME
// Backend automatically creates:
// SUN00001, SUN00002, SUN00003...
// Existing owner's username is never changed.
// ----------------------------------------------------
      final callable = FirebaseFunctions.instance.httpsCallable(
        'ensureOwnerUsername',
      );

      final result = await callable.call().timeout(
        const Duration(seconds: 60),
      );

      final resultData = Map<String, dynamic>.from(
        result.data as Map,
      );

      final username =
      (resultData['username'] ?? '').toString().trim();

      if (username.isEmpty) {
        throw FirebaseException(
          plugin: 'cloud_functions',
          code: 'username-not-generated',
          message: 'User ID could not be generated.',
        );
      }

      final usernameLower = username.toLowerCase();

      final phoneReservation = await FirebaseFunctions.instance
          .httpsCallable('reserveOwnerPhoneLogin')
          .call(<String, dynamic>{'phone': phone})
          .timeout(const Duration(seconds: 60));
      final phoneReservationData = Map<String, dynamic>.from(
        phoneReservation.data as Map,
      );
      final normalizedPhone =
          (phoneReservationData['canonicalPhone'] ?? '').toString().trim();
      if (normalizedPhone.isEmpty) {
        throw FirebaseException(
          plugin: 'cloud_functions',
          code: 'phone-reservation-failed',
          message: 'Phone number could not be reserved.',
        );
      }

      final now = FieldValue.serverTimestamp();

      final ownerDoc = FirebaseFirestore.instance.collection('users').doc(uid);
      // ----------------------------------------------------------
// RECOVERABLE SETUP DRAFT
// ----------------------------------------------------------
// Firebase Authentication account ban chuka hai.
// Ab minimum setup data save kar dete hain.
//
// Agar iske baad app close/crash/network fail ho jaye,
// next login par isi data se Step 2 resume ho jayega.
//
// IMPORTANT:
// Password kabhi Firestore me save nahi karna.
// ----------------------------------------------------------

      final ownerSnapshot = await ownerDoc.get(
        const GetOptions(source: Source.server),
      );
      if (!ownerSnapshot.exists) {
        await ownerDoc.set({
          'uid': uid,

          'libraryName': widget.libraryName,
          'libraryOwnerName': widget.libraryOwnerName,
          'ownerName': ownerName,

          'country': widget.country,
          'state': widget.state,
          'district': widget.district,
          'village': widget.village,
          'town': widget.village,

          'phone': phone,
          'phoneNormalized': normalizedPhone,

          'email': email,
          'emailLower': email.toLowerCase(),

          'username': username,
          'usernameLower': usernameLower,

          'isLibrarySetupComplete': false,

          'createdAt': FieldValue.serverTimestamp(),
          'updatedAt': FieldValue.serverTimestamp(),
        });
      }

      final profileDoc = ownerDoc.collection('profile').doc('main');

      final libraryDoc = ownerDoc.collection('libraries').doc(libraryId);

      final librarySnapshot = await libraryDoc.get();
      final isNewLibrary = !librarySnapshot.exists;

      final dashboardStatsDoc =
          libraryDoc.collection('dashboard_stats').doc('current');

      final userData = {
        'uid': uid,
        'libraryName': widget.libraryName,
        'libraryOwnerName': widget.libraryOwnerName,
        'ownerName': ownerName,
        'country': widget.country,
        'state': widget.state,
        'district': widget.district,
        'village': widget.village,
        'town': widget.village,
        'phone': phone,
        'phoneNormalized': normalizedPhone,
        'email': email,
        'emailLower': email.toLowerCase(),
        'username': username,
        'usernameLower': usernameLower,
        'userId': username,
        'userIdLower': usernameLower,
        'isLibrarySetupComplete': true,
        'createdAt': now,
        'updatedAt': now,
      };

      final profileData = {
        'uid': uid,
        'libraryName': widget.libraryName,
        'libraryOwnerName': widget.libraryOwnerName,
        'ownerName': ownerName,
        'phone': phone,
        'phoneNormalized': normalizedPhone,
        'email': email,
        'emailLower': email.toLowerCase(),
        'username': username,
        'usernameLower': usernameLower,
        'userId': username,
        'userIdLower': usernameLower,

        'address': {
          'country': widget.country,
          'state': widget.state,
          'district': widget.district,
          'village': widget.village,
          'town': widget.village,
        },
        'isLibrarySetupComplete': true,
        'createdAt': now,
        'updatedAt': now,
      };

      final libraryData = {
        'libraryId': libraryId,
        'ownerUid': uid,
        'libraryName': widget.libraryName,
        'libraryOwnerName': widget.libraryOwnerName,
        'ownerName': ownerName,
        'country': widget.country,
        'state': widget.state,
        'district': widget.district,
        'village': widget.village,

        // createdAt sirf first creation par.
        if (isNewLibrary) 'createdAt': now,

        'updatedAt': now,
      };
      final batch = FirebaseFirestore.instance.batch();

      batch.set(ownerDoc, userData, SetOptions(merge: true));
      batch.set(profileDoc, profileData, SetOptions(merge: true));
      batch.set(libraryDoc, libraryData, SetOptions(merge: true));
      batch.set(
        dashboardStatsDoc,
        {
          'libraryName': widget.libraryName,
          'ownerName': ownerName,
          'studentCount': FieldValue.increment(0),
          'totalStudents': FieldValue.increment(0),
          'activeStudents': FieldValue.increment(0),
          'newStudents': FieldValue.increment(0),
          'totalSeats': FieldValue.increment(0),
          'availableSeats': FieldValue.increment(0),
          'totalFee': FieldValue.increment(0),
          'revenue': FieldValue.increment(0),
          'pending': FieldValue.increment(0),
          'expenses': FieldValue.increment(0),
          'earning': FieldValue.increment(0),
          'updatedAt': now,
        },
        SetOptions(merge: true),
      );
      await FirstFreePlanService.instance.initializeFirstFreeSubscription(
        uid: uid,
      );

      // ----------------------------------------------------------
// VERIFY FIRST-FREE SUBSCRIPTION BEFORE FINAL SETUP BATCH
// ----------------------------------------------------------
final subscriptionRef =
    ownerDoc.collection('subscription').doc('current');

final subscriptionSnapshot = await subscriptionRef.get(
  const GetOptions(source: Source.server),
);

if (!subscriptionSnapshot.exists) {
  throw SignupBootstrapException(
    failingMethod: 'verifyFirstFreeSubscription',
    firestorePath: 'users/$uid/subscription/current',
    message:
        'Trial subscription was not created. Please check the active first-free trial plan.',
  );
}

final subscriptionData =
    subscriptionSnapshot.data() ?? <String, dynamic>{};

final subscriptionStatus =
    (subscriptionData['status'] ?? '').toString().trim();

final subscriptionEndDate = subscriptionData['endDate'];

debugPrint(
  'SETUP SUBSCRIPTION CHECK: '
  'status=$subscriptionStatus, '
  'endDate=$subscriptionEndDate',
);

if (subscriptionStatus != 'trial' &&
    subscriptionStatus != 'active') {
  throw SignupBootstrapException(
    failingMethod: 'verifyFirstFreeSubscription',
    firestorePath: 'users/$uid/subscription/current',
    message:
        'Subscription is not active. Current status: $subscriptionStatus',
  );
}

if (subscriptionEndDate is! Timestamp) {
  throw SignupBootstrapException(
    failingMethod: 'verifyFirstFreeSubscription',
    firestorePath: 'users/$uid/subscription/current',
    message:
        'Subscription expiry date is missing or invalid.',
  );
}

if (!subscriptionEndDate.toDate().isAfter(DateTime.now())) {
  throw const SignupBootstrapException(
    failingMethod: 'verifyFirstFreeSubscription',
    message:
        'The trial subscription has already expired.',
  );
}

      await batch.commit().timeout(
        const Duration(seconds: 60),
      );

      unawaited(
        TrustedTimeService.instance
            .refresh()
            .catchError((_) => DateTime.utc(1970)),
      );

// Server setup already complete ho chuka hai.
// Local cache refresh fail hone par account ko incomplete
// nahi rehna chahiye.
      try {
        await LocalSubscriptionCacheService.instance
            .refreshFromServer();
      } catch (e) {
        debugPrint(
          'Subscription cache refresh after setup failed: $e',
        );
      }

      if (!mounted) return;

      setState(() => loading = false);

      unawaited(NotificationService.instance.showAccountCreated());

      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (_) => LibraryStepThreeScreen(
            libraryName: widget.libraryName,
            ownerName: ownerName,
          ),
        ),
      );
    } on FirebaseAuthException catch (e) {
      if (mounted) setState(() => loading = false);

      if (e.code == 'email-already-in-use') {
        final currentUser = FirebaseAuth.instance.currentUser;
        final currentEmail = (currentUser?.email ?? '').trim().toLowerCase();
        if (currentUser != null && currentEmail == email.toLowerCase()) {
          showMsg(
              'Account exists. Press Finish Setup again to complete setup.');
        } else {
          showMsg('This email is already in use.');
        }
      } else if (e.code == 'weak-password') {
        showMsg('Password is too weak');
      } else if (e.code == 'invalid-email') {
        showMsg('Invalid email address');
      } else if (e.code == 'network-request-failed') {
  debugPrint(
    'Firebase Auth network error: '
    'code=${e.code}, message=${e.message}',
  );

  showMsg(
    'Unable to connect to the server. '
    'Please check your mobile data or Wi-Fi and try again.',
  );
} else {
        showMsg(friendlyErrorMessage(e, fallback: 'Account creation failed.'));
      }
    } on FirebaseException catch (e) {
      if (mounted) setState(() => loading = false);
      showMsg(friendlyErrorMessage(e, fallback: 'Account creation failed.'));
    } on SignupBootstrapException catch (e) {
      if (mounted) setState(() => loading = false);
      debugPrint(e.diagnosticMessage);
      showMsg(friendlyErrorMessage(e, fallback: 'Setup confirmation failed.'));
   } on TimeoutException {
  if (mounted) setState(() => loading = false);

  showMsg(
    'The server is taking too long to respond. '
    'Please try again.',
  );
} catch (e) {
      if (mounted) setState(() => loading = false);
      showMsg(friendlyErrorMessage(e, fallback: 'Account creation failed.'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.of(context).size.width;
    final horizontalPadding = width > 700 ? width * .18 : 18.0;

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Create Library',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        centerTitle: true,
        backgroundColor: const Color(0xff6d28d9),
        foregroundColor: Colors.white,
        elevation: 0,
      ),
      body: Container(
        width: double.infinity,
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [
              Color(0xffede9fe),
              Color(0xfffdf2f8),
              Color(0xfff8fafc),
            ],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
        ),
        child: SafeArea(
          child: SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: EdgeInsets.fromLTRB(
              horizontalPadding,
              22,
              horizontalPadding,
              28,
            ),
            child: Container(
              padding: EdgeInsets.all(width < 360 ? 18 : 24),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: .94),
                borderRadius: BorderRadius.circular(30),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x18000000),
                    blurRadius: 24,
                    offset: Offset(0, 12),
                  ),
                ],
              ),
              child: Form(
                key: _formKey,
                child: Column(
                  children: [
                    _stepBadge(),
                    const SizedBox(height: 22),
                    const Text(
                      'Owner Login Details',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Color(0xff111827),
                        fontSize: 30,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Set up contact and login access',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Color(0xff6b7280),
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 26),
                    _sectionTitle(
                      title: 'Contact Details',
                      icon: Icons.contact_phone_rounded,
                    ),
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: ownerNameController,
                      focusNode: ownerFocus,
                      textInputAction: TextInputAction.next,
                      textCapitalization: TextCapitalization.words,
                      validator: (value) =>
                          requiredValidator(value, 'owner name'),
                      onFieldSubmitted: (_) {
                        FocusScope.of(context).requestFocus(phoneFocus);
                      },
                      decoration: inputStyle(
                        label: 'Owner Name *',
                        icon: Icons.person_rounded,
                        hint: 'Example: Ajit Kumar',
                      ),
                    ),
                    _fieldGap(),
                    TextFormField(
                      controller: phoneController,
                      focusNode: phoneFocus,
                      keyboardType: TextInputType.phone,
                      textInputAction: TextInputAction.next,
                      validator: phoneValidator,
                      onFieldSubmitted: (_) {
                        FocusScope.of(context).requestFocus(emailFocus);
                      },
                      decoration: inputStyle(
                        label: 'Phone Number *',
                        icon: Icons.phone_rounded,
                        hint: 'Example: 9999999999',
                      ),
                    ),
                    _fieldGap(),
                    TextFormField(
                      controller: emailController,
                      focusNode: emailFocus,
                      keyboardType: TextInputType.emailAddress,
                      textInputAction: TextInputAction.next,
                      validator: emailValidator,
                      onFieldSubmitted: (_) {
                        FocusScope.of(context).requestFocus(passwordFocus);
                      },
                      decoration: inputStyle(
                        label: 'Email Address *',
                        icon: Icons.email_rounded,
                        hint: 'Example: owner@gmail.com',
                      ),
                    ),
                    const SizedBox(height: 24),
                    _sectionTitle(
                      title: 'Login Details',
                      icon: Icons.lock_rounded,
                    ),
                    const SizedBox(height: 14),

                    TextFormField(
                      controller: passwordController,
                      focusNode: passwordFocus,
                      obscureText: obscurePassword,
                      textInputAction: TextInputAction.next,
                      validator: passwordValidator,
                      onFieldSubmitted: (_) {
                        FocusScope.of(context)
                            .requestFocus(confirmPasswordFocus);
                      },
                      decoration: inputStyle(
                        label: 'Password *',
                        icon: Icons.lock_rounded,
                        hint: 'Minimum 6 characters',
                        suffixIcon: IconButton(
                          onPressed: () {
                            setState(() {
                              obscurePassword = !obscurePassword;
                            });
                          },
                          icon: Icon(
                            obscurePassword
                                ? Icons.visibility_rounded
                                : Icons.visibility_off_rounded,
                            color: const Color(0xff4b5563),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    const Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        'Use at least 6 characters for a secure password.',
                        style: TextStyle(
                          color: Color(0xff6b7280),
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    _fieldGap(),
                    TextFormField(
                      controller: confirmPasswordController,
                      focusNode: confirmPasswordFocus,
                      obscureText: obscureConfirmPassword,
                      textInputAction: TextInputAction.done,
                      validator: confirmPasswordValidator,
                      onFieldSubmitted: (_) {
                        if (!loading) createAccount();
                      },
                      decoration: inputStyle(
                        label: 'Confirm Password *',
                        icon: Icons.lock_person_rounded,
                        hint: 'Re-enter password',
                        suffixIcon: IconButton(
                          onPressed: () {
                            setState(() {
                              obscureConfirmPassword = !obscureConfirmPassword;
                            });
                          },
                          icon: Icon(
                            obscureConfirmPassword
                                ? Icons.visibility_rounded
                                : Icons.visibility_off_rounded,
                            color: const Color(0xff4b5563),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 26),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: const Color(0xfff5f3ff),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: const Color(0xffddd6fe)),
                      ),
                      child: const Row(
                        children: [
                          Icon(
                            Icons.security_rounded,
                            color: Color(0xff7c3aed),
                          ),
                          SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Your login details will be used to access your library dashboard securely.',
                              style: TextStyle(
                                color: Color(0xff4c1d95),
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 24),
                    Row(
                      children: [
                        Expanded(
                          child: SizedBox(
                            height: 58,
                            child: OutlinedButton(
                              onPressed:
                                  loading ? null : () => Navigator.pop(context),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: const Color(0xff6d28d9),
                                side: const BorderSide(
                                  color: Color(0xffc4b5fd),
                                  width: 1.4,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(20),
                                ),
                              ),
                              child: const Text(
                                'Back',
                                style: TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: SizedBox(
                            height: 58,
                            child: ElevatedButton.icon(
                              onPressed: loading ? null : createAccount,
                              icon: loading
                                  ? const SizedBox(
                                      height: 18,
                                      width: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2.2,
                                        color: Colors.white,
                                      ),
                                    )
                                  : const Icon(Icons.check_circle_rounded),
                              label: Text(
                                loading ? 'Creating...' : 'Finish Setup',
                                style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xff6d28d9),
                                foregroundColor: Colors.white,
                                elevation: 10,
                                shadowColor: const Color(0x557c3aed),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(20),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
