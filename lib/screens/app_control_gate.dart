import 'dart:async';

import '../widgets/startup_dashboard_skeleton.dart';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../services/owner_session_debug_log.dart';
import '../services/user_app_control_service.dart';
import 'login_screen.dart';

class UserAppControlScope extends InheritedWidget {
  const UserAppControlScope({
    super.key,
    required this.config,
    required super.child,
  });

  final UserAppControlConfig config;

  static UserAppControlConfig of(BuildContext context) {
    return context
            .dependOnInheritedWidgetOfExactType<UserAppControlScope>()
            ?.config ??
        UserAppControlConfig.empty();
  }

  @override
  bool updateShouldNotify(covariant UserAppControlScope oldWidget) {
    return oldWidget.config != config;
  }
}

class AppControlGate extends StatefulWidget {
  final Widget child;
  final Stream<UserAppControlConfig>? configStream;
  final Stream<UserAppControlConfig> Function()? configStreamFactory;
  final bool Function(UserAppControlConfig config)? shouldForceUpdate;
  final String? sessionUid;
  final int sessionGeneration;
  final Duration initialLoadTimeout;

  const AppControlGate({
    super.key,
    required this.child,
    this.configStream,
    this.configStreamFactory,
    this.shouldForceUpdate,
    this.sessionUid,
    this.sessionGeneration = -1,
    this.initialLoadTimeout = const Duration(seconds: 10),
  }) : assert(configStream == null || configStreamFactory == null);

  @override
  State<AppControlGate> createState() => _AppControlGateState();
}

class _AppControlGateState extends State<AppControlGate> {
  int _refreshToken = 0;
  UserAppControlConfig? _lastSuccessfulConfig;
  late Stream<UserAppControlConfig> _configStream;
  ConnectionState? _lastConnectionState;
  bool? _lastHasError;

  @override
  void initState() {
    super.initState();
    _bindConfigStream();
  }

  @override
  void didUpdateWidget(covariant AppControlGate oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.sessionUid != widget.sessionUid ||
        oldWidget.configStream != widget.configStream ||
        oldWidget.configStreamFactory != widget.configStreamFactory) {
      ownerSessionDebugLog(
        operation: 'app_control.listener',
        state: 'cancelled',
        uid: oldWidget.sessionUid,
        generation: oldWidget.sessionGeneration,
        mounted: mounted,
      );
      _lastSuccessfulConfig = null;
      _bindConfigStream();
    }
  }

  @override
  void dispose() {
    ownerSessionDebugLog(
      operation: 'app_control.listener',
      state: 'cancelled',
      uid: widget.sessionUid,
      generation: widget.sessionGeneration,
      mounted: mounted,
    );
    super.dispose();
  }

  void _bindConfigStream() {
    final source = widget.configStream ??
        widget.configStreamFactory?.call() ??
        UserAppControlService.instance.watchConfig();
    _configStream = source.timeout(
      widget.initialLoadTimeout,
      onTimeout: (sink) {
        if (_lastSuccessfulConfig != null) return;
        sink.addError(
          TimeoutException('App Control did not emit an initial value.'),
        );
        sink.close();
      },
    );
    _lastConnectionState = null;
    _lastHasError = null;
    ownerSessionDebugLog(
      operation: 'app_control.listener',
      state: 'start',
      uid: widget.sessionUid,
      generation: widget.sessionGeneration,
      mounted: mounted,
    );
  }

  void _refresh() {
    _bindConfigStream();
    setState(() => _refreshToken++);
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<UserAppControlConfig>(
      key: ValueKey(_refreshToken),
      stream: _configStream,
      builder: (context, snapshot) {
        if (_lastConnectionState != snapshot.connectionState ||
            _lastHasError != snapshot.hasError) {
          _lastConnectionState = snapshot.connectionState;
          _lastHasError = snapshot.hasError;
          ownerSessionDebugLog(
            operation: 'app_control.loading',
            state: snapshot.hasError
                ? 'error'
                : snapshot.connectionState == ConnectionState.waiting
                    ? 'start'
                    : 'end',
            uid: widget.sessionUid,
            generation: widget.sessionGeneration,
            mounted: mounted,
            error: snapshot.error,
          );
        }
        if (snapshot.hasData) {
          _lastSuccessfulConfig = snapshot.data;
        }
        if (snapshot.connectionState == ConnectionState.waiting &&
            _lastSuccessfulConfig == null) {
          return const StartupDashboardSkeleton();
        }

        if (snapshot.hasError && _lastSuccessfulConfig == null) {
          return _ControlStateScreen(
            icon: Icons.cloud_off_rounded,
            title: 'App control could not be loaded',
            message:
                'Settings could not be loaded. Please check your internet connection and try again.',
            primaryLabel: 'Retry',
            onPrimaryTap: _refresh,
            supportPhone: '',
            supportEmail: '',
          );
        }

        final config = snapshot.data ??
            _lastSuccessfulConfig ??
            UserAppControlConfig.empty();

        if (config.maintenanceMode) {
          return _ControlStateScreen(
            icon: Icons.construction_rounded,
            title: 'Maintenance is in progress',
            message: config.maintenanceMessage.isEmpty
                ? 'The app is temporarily in maintenance mode. Please try again later.'
                : config.maintenanceMessage,
            primaryLabel: 'Refresh',
            onPrimaryTap: _refresh,
            supportPhone: config.supportPhone,
            supportEmail: config.supportEmail,
          );
        }

        final updateRequired = widget.shouldForceUpdate?.call(config) ??
            UserAppControlService.instance.shouldForceUpdate(config);
        if (updateRequired) {
          return _ControlStateScreen(
            icon: Icons.system_update_rounded,
            title: 'Update required',
            message:
                'Please install the latest version to continue using the app.',
            detail: config.latestAppVersion.isEmpty
                ? 'Current version: ${UserAppControlService.currentAppVersion}'
                : 'Latest version: ${config.latestAppVersion}',
            primaryLabel: 'Check Again',
            onPrimaryTap: _refresh,
            supportPhone: config.supportPhone,
            supportEmail: config.supportEmail,
          );
        }

        return UserAppControlScope(
          config: config,
          child: widget.child,
        );
      },
    );
  }
}

class _ControlStateScreen extends StatelessWidget {
  final IconData icon;
  final String title;
  final String message;
  final String? detail;
  final String primaryLabel;
  final VoidCallback onPrimaryTap;
  final String supportPhone;
  final String supportEmail;

  const _ControlStateScreen({
    required this.icon,
    required this.title,
    required this.message,
    required this.primaryLabel,
    required this.onPrimaryTap,
    required this.supportPhone,
    required this.supportEmail,
    this.detail,
  });

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final isSmall = width < 370;

    return Scaffold(
      backgroundColor: const Color(0xfff4f9ff),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: EdgeInsets.all(isSmall ? 18 : 24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Container(
                padding: EdgeInsets.all(isSmall ? 20 : 24),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(28),
                  border: Border.all(color: const Color(0xffbfdbfe)),
                  boxShadow: [
                    BoxShadow(
                      blurRadius: 24,
                      offset: const Offset(0, 12),
                      color: Colors.black.withValues(alpha: 0.08),
                    ),
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 78,
                      height: 78,
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [Color(0xff60a5fa), Color(0xff2563eb)],
                        ),
                        borderRadius: BorderRadius.circular(26),
                      ),
                      child: Icon(icon, color: Colors.white, size: 40),
                    ),
                    const SizedBox(height: 20),
                    Text(
                      title,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: const Color(0xff0f172a),
                        fontSize: isSmall ? 23 : 27,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      message,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Color(0xff64748b),
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        height: 1.45,
                      ),
                    ),
                    if (detail != null && detail!.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0xffeff6ff),
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Text(
                          detail!,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Color(0xff1d4ed8),
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 22),
                    SizedBox(
                      width: double.infinity,
                      height: 54,
                      child: FilledButton.icon(
                        onPressed: onPrimaryTap,
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xff2563eb),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(18),
                          ),
                        ),
                        icon: const Icon(Icons.refresh_rounded),
                        label: Text(
                          primaryLabel,
                          style: const TextStyle(fontWeight: FontWeight.w900),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextButton.icon(
                      onPressed: () async {
                        await FirebaseAuth.instance.signOut();
                        if (!context.mounted) return;
                        Navigator.of(context).pushAndRemoveUntil(
                          MaterialPageRoute(
                              builder: (_) => const LoginScreen()),
                          (_) => false,
                        );
                      },
                      icon: const Icon(Icons.logout_rounded),
                      label: const Text('Logout'),
                    ),
                    if (supportPhone.isNotEmpty || supportEmail.isNotEmpty) ...[
                      const Divider(height: 24),
                      _SupportLine(
                        icon: Icons.phone_rounded,
                        text: supportPhone,
                      ),
                      _SupportLine(
                        icon: Icons.email_rounded,
                        text: supportEmail,
                      ),
                    ],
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

class _SupportLine extends StatelessWidget {
  final IconData icon;
  final String text;

  const _SupportLine({
    required this.icon,
    required this.text,
  });

  @override
  Widget build(BuildContext context) {
    if (text.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        children: [
          Icon(icon, color: const Color(0xff2563eb), size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Color(0xff334155),
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
