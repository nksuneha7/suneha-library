import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../services/auth_service.dart';
import '../services/device_login_diagnostics.dart';
import '../services/friendly_error_message.dart';
import '../services/notification_service.dart';
import '../services/owner_session_debug_log.dart';
import '../services/owner_session_lifecycle_service.dart';
import 'auth_gate.dart';
import 'create_library_screen.dart';
import 'forgot_password_screen.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({
    super.key,
    this.initialMessage,
  });

  final String? initialMessage;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();

  final TextEditingController loginIdController = TextEditingController();
  final TextEditingController passwordController = TextEditingController();

  final FocusNode loginFocus = FocusNode();
  final FocusNode passwordFocus = FocusNode();

  bool loading = false;
  bool obscurePassword = true;

  @override
  void initState() {
    super.initState();
    final message = widget.initialMessage?.trim() ?? '';
    DeviceLoginDiagnostics.instance
        .record('login_screen', 'mounted', messagePresent: message.isNotEmpty);
    if (message.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => showMsg(message));
    }
  }

  @override
  void dispose() {
    DeviceLoginDiagnostics.instance.record('login_screen', 'disposed');
    loginIdController.dispose();
    passwordController.dispose();
    loginFocus.dispose();
    passwordFocus.dispose();
    super.dispose();
  }

  void showMsg(
    String msg, {
    Color color = const Color(0xffef4444),
  }) {
    DeviceLoginDiagnostics.instance.record(
        'login_message', mounted ? 'display_requested' : 'dropped_unmounted',
        mounted: mounted);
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

  String? loginValidator(String? value) {
    if (value == null || value.trim().isEmpty) {
      return 'Please enter email, phone, or username';
    }
    return null;
  }

  String? passwordValidator(String? value) {
    if (value == null || value.trim().isEmpty) {
      return 'Please enter password';
    }

    if (value.trim().length < 6) {
      return 'Password must be at least 6 characters';
    }

    return null;
  }

  InputDecoration fieldStyle({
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
        borderSide: const BorderSide(
          color: Color(0xff7c3aed),
          width: 1.6,
        ),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(20),
        borderSide: const BorderSide(
          color: Color(0xffef4444),
          width: 1.2,
        ),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(20),
        borderSide: const BorderSide(
          color: Color(0xffef4444),
          width: 1.5,
        ),
      ),
    );
  }

  Future<void> login() async {
    if (!_formKey.currentState!.validate()) return;

    final loginId = loginIdController.text.trim();
    final password = passwordController.text.trim();

    setState(() => loading = true);
    DeviceLoginTrace? diagnostic;

    try {
      final login = AuthService.instance.loginWithAnyId(
        loginId: loginId,
        password: password,
      );
      diagnostic = DeviceLoginDiagnostics.instance.current;
      await login;

      unawaited(NotificationService.instance.showLoginSuccess());

      if (!mounted) return;
      showMsg(
        'Login successful',
        color: const Color(0xff16a34a),
      );

      final session = OwnerSessionLifecycleService.instance.captureCurrent();
      ownerSessionDebugLog(
        operation: 'navigation_route_replacement',
        state: 'start',
        uid: session.uid,
        generation: session.generation,
        mounted: mounted,
      );
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const AuthGate()),
        (_) => false,
      );
      ownerSessionDebugLog(
        operation: 'navigation_route_replacement',
        state: 'end',
        uid: session.uid,
        generation: session.generation,
        mounted: mounted,
      );
    } on FirebaseAuthException catch (e) {
      DeviceLoginDiagnostics.instance.record('login_screen', 'login_failed',
          trace: diagnostic, mounted: mounted, error: e, code: e.code);
      showMsg(friendlyErrorMessage(e, fallback: 'Login failed.'));
    } catch (e) {
      DeviceLoginDiagnostics.instance.record('login_screen', 'login_failed',
          trace: diagnostic, mounted: mounted, error: e);
      showMsg(friendlyErrorMessage(e, fallback: 'Login failed.'));
    }

    if (mounted) {
      setState(() => loading = false);
    }
  }

  Widget _topIcon() {
    return Container(
      height: 108,
      width: 108,
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: const Color(0x1f6d28d9),
        border: Border.all(
          color: const Color(0x457c3aed),
          width: 1.4,
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x381A0758),
            blurRadius: 24,
            offset: Offset(0, 12),
          ),
        ],
      ),
      child: ClipOval(
        child: Container(
          color: const Color(0xff1A0758),
          padding: const EdgeInsets.all(10),
          child: Image.asset(
            'assets/sunehalibicon.png',
            fit: BoxFit.contain,
            errorBuilder: (_, __, ___) => const Icon(
              Icons.local_library_rounded,
              color: Colors.white,
              size: 42,
            ),
          ),
        ),
      ),
    );
  }

  Widget _mainButton() {
    return SizedBox(
      width: double.infinity,
      height: 58,
      child: ElevatedButton.icon(
        onPressed: loading ? null : login,
        icon: loading
            ? const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(
                  color: Colors.white,
                  strokeWidth: 2.4,
                ),
              )
            : const Icon(Icons.login_rounded),
        label: Text(
          loading ? 'Signing in...' : 'Sign In',
          style: const TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w900,
          ),
        ),
        style: ElevatedButton.styleFrom(
          backgroundColor: const Color(0xff6d28d9),
          foregroundColor: Colors.white,
          elevation: 10,
          shadowColor: const Color(0x556d28d9),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
        ),
      ),
    );
  }

  Widget _createAccountRow() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        const Text(
          'Don’t have an account?',
          style: TextStyle(
            color: Color(0xff374151),
            fontSize: 15,
            fontWeight: FontWeight.w600,
          ),
        ),
        TextButton(
          onPressed: loading
              ? null
              : () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => const CreateLibraryScreen(),
                    ),
                  );
                },
          child: const Text(
            'Create Library',
            style: TextStyle(
              color: Color(0xff6d28d9),
              fontSize: 15,
              fontWeight: FontWeight.w900,
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.of(context).size.width;
    final horizontalPadding = width > 700 ? width * .20 : 18.0;

    return Scaffold(
      body: Container(
        width: double.infinity,
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [
              Color(0xfff5f3ff),
              Color(0xfffff7ed),
              Color(0xfffdf2f8),
            ],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
        ),
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: EdgeInsets.fromLTRB(
                horizontalPadding,
                22,
                horizontalPadding,
                28,
              ),
              child: Container(
                constraints: const BoxConstraints(maxWidth: 430),
                padding: EdgeInsets.all(width < 360 ? 20 : 26),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(32),
                  border: Border.all(
                    color: const Color(0xffe9d5ff),
                    width: 1.2,
                  ),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x18000000),
                      blurRadius: 26,
                      offset: Offset(0, 14),
                    ),
                  ],
                ),
                child: Form(
                  key: _formKey,
                  child: Column(
                    children: [
                      _topIcon(),
                      const SizedBox(height: 22),
                      const Text(
                        'Welcome Back',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 30,
                          fontWeight: FontWeight.w900,
                          color: Color(0xff111827),
                        ),
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'Sign in to manage your library',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: Color(0xff6b7280),
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 28),
                      TextFormField(
                        controller: loginIdController,
                        focusNode: loginFocus,
                        textInputAction: TextInputAction.next,
                        keyboardType: TextInputType.emailAddress,
                        validator: loginValidator,
                        onFieldSubmitted: (_) {
                          FocusScope.of(context).requestFocus(passwordFocus);
                        },
                        decoration: fieldStyle(
                          label: 'Email / Phone / Username',
                          icon: Icons.person_outline_rounded,
                          hint: 'Enter your login ID',
                        ),
                      ),
                      const SizedBox(height: 15),
                      TextFormField(
                        controller: passwordController,
                        focusNode: passwordFocus,
                        obscureText: obscurePassword,
                        textInputAction: TextInputAction.done,
                        validator: passwordValidator,
                        onFieldSubmitted: (_) {
                          if (!loading) {
                            login();
                          }
                        },
                        decoration: fieldStyle(
                          label: 'Password',
                          icon: Icons.lock_outline_rounded,
                          hint: 'Enter your password',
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
                      const SizedBox(height: 10),
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton(
                          onPressed: loading
                              ? null
                              : () {
                                  Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (_) =>
                                          const ForgotPasswordScreen(),
                                    ),
                                  );
                                },
                          child: const Text(
                            'Forgot Password?',
                            style: TextStyle(
                              color: Color(0xff6d28d9),
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      _mainButton(),
                      const SizedBox(height: 24),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(13),
                        decoration: BoxDecoration(
                          color: const Color(0xfff5f3ff),
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(
                            color: const Color(0xffddd6fe),
                          ),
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
                                'Your data is protected and accessible only to your account.',
                                style: TextStyle(
                                  color: Color(0xff4c1d95),
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 18),
                      _createAccountRow(),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
