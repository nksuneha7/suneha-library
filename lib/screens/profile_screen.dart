import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../services/canonical_entitlement.dart';
import '../services/auth_service.dart';
import '../services/friendly_error_message.dart';
import '../services/person_photo_crop_service.dart';
import '../services/user_app_control_service.dart';
import 'profile/owner_profile_model.dart';
import 'profile/owner_profile_repository.dart';
import 'profile/profile_detail_screens.dart';
import 'profile/profile_settings_screen.dart';
import 'profile/subscription_plan_details_screen.dart';
import 'subscription/subscription_plan_screen.dart';
import 'subscription/user_subscription_screen.dart';
import 'subscription_access_gate.dart';
import 'support/help_support_screen.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({
    super.key,
    this.repository,
    this.actions,
    this.profileStream,
    this.configStream,
    this.onLogout,
  });

  final OwnerProfileRepository? repository;
  final OwnerProfileActions? actions;
  final Stream<OwnerProfileModel>? profileStream;
  final Stream<UserAppControlConfig>? configStream;
  final Future<void> Function()? onLogout;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  OwnerProfileRepository? _repository;
  late final OwnerProfileActions _actions;
  late Stream<OwnerProfileModel> _profileStream;
  bool _uploadingPhoto = false;

  @override
  void initState() {
    super.initState();
    _repository = widget.repository;
    if (_repository == null && widget.profileStream == null) {
      _repository = OwnerProfileRepository();
    }
    _actions = widget.actions ?? _repository!;
    _profileStream = widget.profileStream ?? _repository!.watchCurrentProfile();
  }

  void _retry() {
    if (widget.profileStream != null) return;
    setState(() => _profileStream = _repository!.watchCurrentProfile());
  }

  void _open(Widget screen) {
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));
  }

  Future<void> _pickPhoto() async {
    if (_uploadingPhoto) return;
    try {
      final file = await PersonPhotoCropService.instance.pickAndCrop(
        context: context,
        source: ImageSource.gallery,
        maxOutputSize: 1000,
        outputQuality: 70,
      );
      if (file == null) return;
      setState(() => _uploadingPhoto = true);
      final bytes = await file.readAsBytes();
      await _actions.updatePhoto(base64Encode(bytes));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Profile photo updated.')),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            friendlyErrorMessage(error, fallback: 'Photo update failed.'),
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _uploadingPhoto = false);
    }
  }

  Future<void> _logout() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Logout?'),
        content: const Text('You will need to sign in again.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Logout'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await (widget.onLogout?.call() ?? AuthService.instance.signOut());
  }

  @override
  Widget build(BuildContext context) {
    final configStream =
        widget.configStream ?? UserAppControlService.instance.watchConfig();
    return StreamBuilder<UserAppControlConfig>(
      stream: configStream,
      initialData: UserAppControlConfig.empty(),
      builder: (context, configSnapshot) {
        final config =
            (configSnapshot.data ?? UserAppControlConfig.empty()).ownerProfile;
        return StreamBuilder<OwnerProfileModel>(
          stream: _profileStream,
          builder: (context, profileSnapshot) {
            if (!profileSnapshot.hasData &&
                profileSnapshot.connectionState == ConnectionState.waiting) {
              return const _ProfileLoadingState();
            }
            if (!profileSnapshot.hasData) {
              return _ProfileErrorState(
                message: friendlyErrorMessage(
                  profileSnapshot.error ?? StateError('Profile unavailable'),
                  fallback: 'Profile could not be loaded.',
                ),
                onRetry: widget.profileStream == null ? _retry : null,
              );
            }
            return _ProfileContent(
              profile: profileSnapshot.data!,
              profileStream: _profileStream,
              config: config,
              repository: _actions,
              uploadingPhoto: _uploadingPhoto,
              onPhotoTap: _pickPhoto,
              onLogout: _logout,
              open: _open,
            );
          },
        );
      },
    );
  }
}

class _ProfileContent extends StatelessWidget {
  const _ProfileContent({
    required this.profile,
    required this.profileStream,
    required this.config,
    required this.repository,
    required this.uploadingPhoto,
    required this.onPhotoTap,
    required this.onLogout,
    required this.open,
  });

  final OwnerProfileModel profile;
  final Stream<OwnerProfileModel> profileStream;
  final OwnerProfileFeatureConfig config;
  final OwnerProfileActions repository;
  final bool uploadingPhoto;
  final VoidCallback onPhotoTap;
  final VoidCallback onLogout;
  final ValueChanged<Widget> open;

  @override
  Widget build(BuildContext context) {
    final access = SubscriptionAccessScope.of(context);

    return Scaffold(
      backgroundColor: const Color(0xfff6f7fb),
      body: SafeArea(
        bottom: false,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final screenWidth = constraints.maxWidth;

            final horizontalPadding =
                (screenWidth * 0.04).clamp(12.0, 24.0).toDouble();

            final navigationHeight = screenWidth < 380 ? 78.0 : 84.0;

            final bottomClearance =
                navigationHeight + MediaQuery.paddingOf(context).bottom + 18;

            return SingleChildScrollView(
              key: const Key('owner-profile-scroll'),
              physics: const BouncingScrollPhysics(),
              padding: EdgeInsets.fromLTRB(
                horizontalPadding,
                0,
                horizontalPadding,
                bottomClearance,
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxWidth: 760,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _ProfileHero(
                        profile: profile,
                        uploadingPhoto: uploadingPhoto,
                        onPhotoTap: onPhotoTap,
                        onEdit: () => open(
                          EditOwnerProfileScreen(
                            profile: profile,
                            repository: repository,
                          ),
                        ),
                        onSettings: () => open(
                          ProfileSettingsScreen(
                            profile: profile,
                            profileStream: profileStream,
                            config: config,
                            repository: repository,
                          ),
                        ),
                        onNotifications: config.notifications
                            ? () => open(
                                  NotificationSettingsScreen(
                                    enabled: profile.notificationsEnabled,
                                    repository: repository,
                                  ),
                                )
                            : null,
                      ),
                      const SizedBox(height: 12),
                      _SubscriptionCard(
                        profile: profile,
                        trustedNowUtc: access.trustedNowUtc,
                        timeVerified: access.isTimeVerified,
                        onView: () => open(
                          SubscriptionPlanDetailsScreen(
                            initialProfile: profile,
                            profileStream: profileStream,
                            showUpgradeAction: config.upgradePlan,
                          ),
                        ),
                      ),
                      if (config.quickActions) ...[
                        const SizedBox(height: 12),
                        _QuickActions(
                          actions: [
                            _QuickAction(
                              'Subscription & Billing',
                              Icons.credit_card_rounded,
                              const Color(0xff2563eb),
                              () => open(
                                const UserSubscriptionScreen(),
                              ),
                            ),
                            if (config.upgradePlan)
                              _QuickAction(
                                profile.hasActivePlan
                                    ? 'Renew Plan'
                                    : 'Upgrade Plan',
                                Icons.rocket_launch_rounded,
                                const Color(0xff7c3aed),
                                () => open(
                                  const SubscriptionPlanScreen(),
                                ),
                              ),
                            if (config.helpSupport)
                              _QuickAction(
                                'Help & Support',
                                Icons.support_agent_rounded,
                                const Color(0xfff97316),
                                () => open(
                                  const HelpSupportScreen(),
                                ),
                              ),
                            _QuickAction(
                              'Profile Settings',
                              Icons.settings_rounded,
                              const Color(0xff64748b),
                              () => open(
                                ProfileSettingsScreen(
                                  profile: profile,
                                  profileStream: profileStream,
                                  config: config,
                                  repository: repository,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                      if (config.libraryHealth) ...[
                        const SizedBox(height: 12),
                        _LibraryHealthCard(
                          timeVerified: access.isTimeVerified,
                        ),
                      ],
                      if (config.connectedDevices) ...[
                        const SizedBox(height: 12),
                        _LinkCard(
                          key: const Key(
                            'profile-connected-devices',
                          ),
                          icon: Icons.devices_rounded,
                          color: const Color(0xff6d28d9),
                          title: 'Connected Devices',
                          subtitle: 'View real registered device records',
                          onTap: () => open(
                            const OwnerDevicesScreen(),
                          ),
                        ),
                      ],
                      if (config.helpSupport) ...[
                        const SizedBox(height: 12),
                        _LinkCard(
                          key: const Key('profile-help'),
                          icon: Icons.chat_bubble_outline_rounded,
                          color: const Color(0xff7c3aed),
                          title: 'Need help?',
                          subtitle:
                              'Get support and answers to common questions',
                          onTap: () => open(
                            const HelpSupportScreen(),
                          ),
                        ),
                      ],
                      const SizedBox(height: 12),
                      _LogoutCard(onTap: onLogout),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _ProfileHero extends StatelessWidget {
  const _ProfileHero({
    required this.profile,
    required this.uploadingPhoto,
    required this.onPhotoTap,
    required this.onEdit,
    required this.onSettings,
    required this.onNotifications,
  });

  final OwnerProfileModel profile;
  final bool uploadingPhoto;
  final VoidCallback onPhotoTap;
  final VoidCallback onEdit;
  final VoidCallback onSettings;
  final VoidCallback? onNotifications;

  @override
  Widget build(BuildContext context) {
    final bytes = profile.photoBytes;

    return Container(
      key: const Key('profile-hero'),
      width: double.infinity,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xff4f39d7),
            Color(0xff7135e5),
            Color(0xff3430b8),
          ],
        ),
        borderRadius: BorderRadius.circular(28),
        boxShadow: [
          BoxShadow(
            color: const Color(0xff5b21b6).withValues(alpha: 0.16),
            blurRadius: 24,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final innerPadding =
              (constraints.maxWidth * 0.045).clamp(14.0, 20.0).toDouble();

          final stacked = constraints.maxWidth < 310;

          final avatarSize =
              (constraints.maxWidth * 0.25).clamp(76.0, 90.0).toDouble();

          final avatar = _Avatar(
            bytes: bytes,
            uploading: uploadingPhoto,
            onTap: onPhotoTap,
            size: avatarSize,
          );

          final details = _HeroDetails(
            profile: profile,
            onEdit: onEdit,
            alignStart: !stacked,
          );

          return Padding(
            padding: EdgeInsets.fromLTRB(
              innerPadding,
              12,
              innerPadding,
              24,
            ),
            child: Column(
              children: [
                Align(
                  alignment: Alignment.centerRight,
                  child: Wrap(
                    spacing: 6,
                    children: [
                      if (onNotifications != null)
                        _HeroIconButton(
                          key: const Key(
                            'profile-notifications',
                          ),
                          icon: Icons.notifications_none_rounded,
                          onTap: onNotifications!,
                        ),
                      _HeroIconButton(
                        key: const Key('profile-settings'),
                        icon: Icons.settings_outlined,
                        onTap: onSettings,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 6),
                if (stacked)
                  Column(
                    children: [
                      avatar,
                      const SizedBox(height: 12),
                      details,
                    ],
                  )
                else
                  Row(
                    key: const Key(
                      'profile-hero-horizontal',
                    ),
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      avatar,
                      const SizedBox(width: 16),
                      Expanded(child: details),
                    ],
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _HeroDetails extends StatelessWidget {
  const _HeroDetails({
    required this.profile,
    required this.onEdit,
    required this.alignStart,
  });

  final OwnerProfileModel profile;
  final VoidCallback onEdit;
  final bool alignStart;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Column(
      crossAxisAlignment:
          alignStart ? CrossAxisAlignment.start : CrossAxisAlignment.center,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                profile.displayOwnerName,
                textAlign: alignStart ? TextAlign.start : TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleLarge?.copyWith(
                  color: Colors.white,
                  fontWeight: FontWeight.w900,
                  height: 1.08,
                ),
              ),
            ),
            if (profile.isVerified) ...[
              const SizedBox(width: 6),
              const Icon(
                Icons.verified_rounded,
                color: Color(0xffede9fe),
                size: 20,
              ),
            ],
          ],
        ),
        const SizedBox(height: 4),
        Text(
          'Library Owner',
          textAlign: alignStart ? TextAlign.start : TextAlign.center,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: const Color(0xffede9fe),
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 7,
          runSpacing: 7,
          alignment: alignStart ? WrapAlignment.start : WrapAlignment.center,
          children: [
            _HeroTag(
              icon: Icons.apartment_rounded,
              label: profile.displayLibraryName,
              foreground: Colors.white,
              background: Colors.white.withValues(alpha: 0.14),
            ),
            if (profile.planName.isNotEmpty)
              _HeroTag(
                label: formatPlanDisplayName(profile.planName),
                foreground: const Color(0xff5b21b6),
                background: Colors.white,
              ),
          ],
        ),
        const SizedBox(height: 12),
        FilledButton.icon(
          key: const Key('profile-edit-button'),
          onPressed: onEdit,
          style: FilledButton.styleFrom(
            foregroundColor: const Color(0xff5b21b6),
            backgroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 11,
            ),
            visualDensity: VisualDensity.compact,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
          ),
          icon: const Icon(
            Icons.edit_outlined,
            size: 17,
          ),
          label: const Text(
            'Edit Profile',
            style: TextStyle(
              fontWeight: FontWeight.w900,
            ),
          ),
        ),
      ],
    );
  }
}

class _HeroTag extends StatelessWidget {
  const _HeroTag({
    required this.label,
    required this.foreground,
    required this.background,
    this.icon,
  });

  final String label;
  final Color foreground;
  final Color background;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final dynamicMaxWidth = (MediaQuery.sizeOf(context).width * 0.58)
        .clamp(150.0, 280.0)
        .toDouble();

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: dynamicMaxWidth,
      ),
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: 10,
          vertical: 6,
        ),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(
                icon,
                color: foreground,
                size: 15,
              ),
              const SizedBox(width: 5),
            ],
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: foreground,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Avatar extends StatelessWidget {
  const _Avatar({
    required this.bytes,
    required this.uploading,
    required this.onTap,
    required this.size,
  });

  final Uint8List? bytes;
  final bool uploading;
  final VoidCallback onTap;
  final double size;

  @override
  Widget build(BuildContext context) {
    final actionSize = (size * 0.38).clamp(30.0, 35.0).toDouble();

    return Stack(
      clipBehavior: Clip.none,
      children: [
        Container(
          width: size,
          height: size,
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: Colors.white,
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.12),
                blurRadius: 14,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: ClipOval(
            child: bytes == null
                ? ColoredBox(
                    color: const Color(0xffede9fe),
                    child: Icon(
                      Icons.person_rounded,
                      size: size * 0.52,
                      color: const Color(0xff7c3aed),
                    ),
                  )
                : Image.memory(
                    bytes!,
                    fit: BoxFit.cover,
                  ),
          ),
        ),
        Positioned(
          right: -2,
          bottom: 1,
          child: Material(
            color: const Color(0xff8b5cf6),
            shape: const CircleBorder(),
            elevation: 2,
            child: InkWell(
              key: const Key('profile-photo-action'),
              customBorder: const CircleBorder(),
              onTap: uploading ? null : onTap,
              child: SizedBox(
                width: actionSize,
                height: actionSize,
                child: uploading
                    ? Padding(
                        padding: EdgeInsets.all(
                          actionSize * 0.27,
                        ),
                        child: const CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : Icon(
                        Icons.photo_camera_outlined,
                        color: Colors.white,
                        size: actionSize * 0.52,
                      ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _SubscriptionCard extends StatelessWidget {
  const _SubscriptionCard({
    required this.profile,
    required this.trustedNowUtc,
    required this.timeVerified,
    required this.onView,
  });

  final OwnerProfileModel profile;
  final DateTime? trustedNowUtc;
  final bool timeVerified;
  final VoidCallback onView;

  @override
  Widget build(BuildContext context) {
    final remaining = trustedRemainingDays(
      profile.subscriptionEndDate,
      timeVerified ? trustedNowUtc : null,
    );

    final remainingLabel = trustedRemainingLabel(
      profile.subscriptionEndDate,
      timeVerified ? trustedNowUtc : null,
    );

    final expiryValue = profile.subscriptionEndDate == null
        ? 'Not configured'
        : !timeVerified
            ? 'Verification pending'
            : remainingLabel ?? 'Not configured';

    final expiryColor =
        remaining == 0 ? const Color(0xffdc2626) : const Color(0xff15803d);

    final expenseUsageNow = timeVerified ? trustedNowUtc : null;

    final expensesUsed = profile.expensesUsedFor(expenseUsageNow);

    final textScale = MediaQuery.textScalerOf(context).scale(1);

    return _PremiumCard(
      key: const Key('subscription-overview'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final stacked = constraints.maxWidth < 280 || textScale > 1.5;

              final title = Text(
                'Subscription',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w900,
                      color: const Color(0xff172033),
                    ),
              );

              final detailsButton = TextButton.icon(
                key: const Key(
                  'subscription-view-details',
                ),
                onPressed: onView,
                iconAlignment: IconAlignment.end,
                icon: const Icon(
                  Icons.chevron_right_rounded,
                  size: 18,
                ),
                label: const Text(
                  'View Details',
                ),
              );

              if (stacked) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    title,
                    detailsButton,
                  ],
                );
              }

              return Row(
                children: [
                  Expanded(child: title),
                  detailsButton,
                ],
              );
            },
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(13),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [
                  Color(0xfffaf7ff),
                  Color(0xfff4fbf7),
                ],
              ),
              borderRadius: BorderRadius.circular(17),
              border: Border.all(
                color: const Color(0xffeee9f7),
              ),
            ),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final stacked = constraints.maxWidth < 320 || textScale > 1.35;

                final plan = _MetricText(
                  label: 'Current Plan',
                  value: formatPlanDisplayName(
                    profile.displayPlanName,
                  ),
                  color: const Color(0xff6d28d9),
                );

                final expiry = _MetricText(
                  label: profile.isTrial ? 'Trial ends in' : 'Expires in',
                  value: expiryValue,
                  color: expiryColor,
                );

                if (stacked) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      plan,
                      const SizedBox(height: 12),
                      expiry,
                    ],
                  );
                }

                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: plan),
                    const SizedBox(width: 14),
                    Expanded(child: expiry),
                  ],
                );
              },
            ),
          ),
          const SizedBox(height: 12),
          _UsageLine(
            label: 'Students used',
            current: profile.studentsUsed,
            limit: profile.resolvedStudentLimit,
            progress: profile.studentUsage,
            color: const Color(0xff7c3aed),
          ),
          const SizedBox(height: 10),
          _UsageLine(
            label: 'Seats used',
            current: profile.seatsUsed,
            limit: profile.resolvedSeatLimit,
            progress: profile.seatUsage,
            color: const Color(0xff16a34a),
          ),
          const SizedBox(height: 10),
          _UsageLine(
            label: 'Rooms used',
            current: profile.roomsUsed,
            limit: profile.resolvedRoomLimit,
            progress: profile.roomUsage,
            color: const Color(0xff2563eb),
          ),
          const SizedBox(height: 10),
          _UsageLine(
            label: 'Devices used',
            current: profile.devicesUsed,
            limit: profile.resolvedDeviceLimit,
            progress: profile.deviceUsage,
            color: const Color(0xff0891b2),
          ),
          const SizedBox(height: 10),
          _UsageLine(
            label: 'Expenses this month',
            current: expensesUsed,
            limit: profile.resolvedExpenseLimit,
            progress: profile.expenseUsageFor(
              expenseUsageNow,
            ),
            color: const Color(0xfff97316),
          ),
          LayoutBuilder(
  builder: (context, constraints) {
    // Phones: always 2 cards per row.
    // Large screens/tablets: 4 cards per row.
    final int columns =
        constraints.maxWidth >= 620 ? 4 : 2;

    final double gap =
        constraints.maxWidth < 330 ? 6.0 : 8.0;

    final double width =
        (constraints.maxWidth - gap * (columns - 1)) /
            columns;

              return Wrap(
                spacing: gap,
                runSpacing: gap,
                children: [
                  _StatBox(
                    width: width,
                    icon: Icons.event_available_rounded,
                    label: 'Valid until',
                    value: formatProfileDate(
                      profile.subscriptionEndDate,
                    ),
                  ),
                  _StatBox(
                    width: width,
                    icon: Icons.groups_rounded,
                    label: 'Students used',
                    value: '${profile.studentsUsed}',
                  ),
                  _StatBox(
                    width: width,
                    icon: Icons.chair_alt_rounded,
                    label: 'Seats used',
                    value: '${profile.seatsUsed}',
                  ),
                  _StatBox(
                    width: width,
                    icon: Icons.receipt_long_rounded,
                    label: 'Expenses used',
                    value: '$expensesUsed',
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _UsageLine extends StatelessWidget {
  const _UsageLine({
    required this.label,
    required this.current,
    required this.limit,
    required this.progress,
    required this.color,
  });

  final String label;
  final int current;
  final PlanLimit? limit;
  final double? progress;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final value = limit == null
        ? '$current · Not configured'
        : limit!.unlimited
            ? '$current · Unlimited'
            : '$current / ${limit!.value}';

    final limitReached = limit != null &&
        !limit!.unlimited &&
        limit!.value > 0 &&
        current >= limit!.value;

    final safeProgress = (progress ?? 0).clamp(0.0, 1.0).toDouble();

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.045),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: color.withValues(alpha: 0.10),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final textScale = MediaQuery.textScalerOf(context).scale(1);

              final stacked = constraints.maxWidth < 250 || textScale > 1.4;

              final labelWidget = Wrap(
                spacing: 7,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    label,
                    style: const TextStyle(
                      color: Color(0xff475569),
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  if (limitReached) const _LimitReachedBadge(),
                ],
              );

              final valueWidget = Text(
                value,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Color(0xff172033),
                  fontWeight: FontWeight.w900,
                ),
              );

              if (stacked) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    labelWidget,
                    const SizedBox(height: 5),
                    valueWidget,
                  ],
                );
              }

              return Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(child: labelWidget),
                  const SizedBox(width: 8),
                  Flexible(
                    child: valueWidget,
                  ),
                ],
              );
            },
          ),
          if (limit != null && !limit!.unlimited) ...[
            const SizedBox(height: 9),
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                value: safeProgress,
                minHeight: 7,
                color: limitReached ? const Color(0xffdc2626) : color,
                backgroundColor: const Color(0xffe9e7ef),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _LimitReachedBadge extends StatelessWidget {
  const _LimitReachedBadge();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: 7,
        vertical: 3,
      ),
      decoration: BoxDecoration(
        color: const Color(0xffffe4e6),
        borderRadius: BorderRadius.circular(999),
      ),
      child: const Text(
        'Limit reached',
        style: TextStyle(
          color: Color(0xffbe123c),
          fontSize: 9.5,
          fontWeight: FontWeight.w900,
        ),
      ),
    );
  }
}

class _StatBox extends StatelessWidget {
  const _StatBox({
    required this.width,
    required this.icon,
    required this.label,
    required this.value,
  });

  final double width;
  final IconData icon;
  final String label;
  final String value;

  @override
Widget build(BuildContext context) {
  final compact = width < 140;

  return SizedBox(
    width: width,
    child: Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 6 : 9,
        vertical: compact ? 10 : 12,
      ),
      decoration: BoxDecoration(
        color: const Color(0xfffafafe),
        borderRadius: BorderRadius.circular(15),
        border: Border.all(
          color: const Color(0xfff0edf6),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: EdgeInsets.all(compact ? 6 : 7),
            decoration: BoxDecoration(
              color: const Color(0xffede9fe),
              borderRadius: BorderRadius.circular(11),
            ),
            child: Icon(
              icon,
              color: const Color(0xff7c3aed),
              size: compact ? 18 : 19,
            ),
          ),
          const SizedBox(height: 7),
          Text(
            label,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: compact ? 9.5 : 10,
              height: 1.15,
              color: const Color(0xff64748b),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: compact ? 11 : 12,
              height: 1.15,
              color: const Color(0xff172033),
              fontWeight: FontWeight.w900,
            ),
          ),
        ],
      ),
    ),
  );
}
}

class _QuickActions extends StatelessWidget {
  const _QuickActions({
    required this.actions,
  });

  final List<_QuickAction> actions;

  @override
  Widget build(BuildContext context) {
    return _PremiumCard(
      key: const Key('profile-quick-actions'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Quick Actions',
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w900,
                  color: const Color(0xff172033),
                ),
          ),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, constraints) {
              final int columns;

              if (constraints.maxWidth >= 700) {
                columns = 4;
              } else if (constraints.maxWidth >= 500) {
                columns = 3;
              } else {
                columns = 2;
              }

              const gap = 10.0;

              final itemWidth =
                  (constraints.maxWidth - gap * (columns - 1)) / columns;

              return Wrap(
                spacing: gap,
                runSpacing: gap,
                children: [
                  for (final action in actions)
                    SizedBox(
                      width: itemWidth,
                      child: Material(
                        color: const Color(0xfffafafe),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(17),
                          side: const BorderSide(
                            color: Color(0xffefedf5),
                          ),
                        ),
                        child: InkWell(
                          key: Key(
                            'profile-action-${action.label.toLowerCase().replaceAll(' ', '-')}',
                          ),
                          borderRadius: BorderRadius.circular(17),
                          onTap: action.onTap,
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Container(
                                  padding: const EdgeInsets.all(
                                    10,
                                  ),
                                  decoration: BoxDecoration(
                                    color: action.color.withValues(
                                      alpha: 0.10,
                                    ),
                                    borderRadius: BorderRadius.circular(
                                      13,
                                    ),
                                  ),
                                  child: Icon(
                                    action.icon,
                                    color: action.color,
                                    size: 22,
                                  ),
                                ),
                                const SizedBox(height: 10),
                                Text(
                                  action.label,
                                  maxLines: 3,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Color(0xff263244),
                                    fontWeight: FontWeight.w800,
                                    height: 1.2,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _QuickAction {
  const _QuickAction(this.label, this.icon, this.color, this.onTap);
  final String label;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;
}

class _LibraryHealthCard extends StatelessWidget {
  const _LibraryHealthCard({required this.timeVerified});
  final bool timeVerified;

  @override
  Widget build(BuildContext context) {
    return _PremiumCard(
      key: const Key('profile-library-health'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Library Health',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 5),
          const Text(
            'Live status from the current authenticated session.',
            style: TextStyle(color: Color(0xff64748b), fontSize: 12),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              const _HealthChip(
                label: 'Profile data',
                value: 'Connected',
                good: true,
              ),
              _HealthChip(
                label: 'Trusted time',
                value: timeVerified ? 'Verified' : 'Pending',
                good: timeVerified,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _HealthChip extends StatelessWidget {
  const _HealthChip({
    required this.label,
    required this.value,
    required this.good,
  });
  final String label;
  final String value;
  final bool good;

  @override
  Widget build(BuildContext context) {
    final color = good ? const Color(0xff16a34a) : const Color(0xffd97706);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(fontSize: 10)),
          const SizedBox(height: 3),
          Text(
            value,
            style: TextStyle(color: color, fontWeight: FontWeight.w900),
          ),
        ],
      ),
    );
  }
}

class _LinkCard extends StatelessWidget {
  const _LinkCard({
    super.key,
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return _PremiumCard(
      child: ListTile(
        contentPadding: EdgeInsets.zero,
        horizontalTitleGap: 12,
        leading: Container(
          padding: const EdgeInsets.all(11),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Icon(
            icon,
            color: color,
            size: 22,
          ),
        ),
        title: Text(
          title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            color: Color(0xff172033),
            fontWeight: FontWeight.w900,
          ),
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 3),
          child: Text(
            subtitle,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Color(0xff64748b),
              height: 1.3,
            ),
          ),
        ),
        trailing: const Icon(
          Icons.chevron_right_rounded,
          color: Color(0xff64748b),
        ),
        onTap: onTap,
      ),
    );
  }
}

class _LogoutCard extends StatelessWidget {
  const _LogoutCard({
    required this.onTap,
  });

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: const Color(0xffffd6da),
        ),
      ),
      child: ListTile(
        key: const Key('profile-logout'),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 15,
          vertical: 5,
        ),
        leading: Container(
          padding: const EdgeInsets.all(9),
          decoration: BoxDecoration(
            color: const Color(0xfffff1f2),
            borderRadius: BorderRadius.circular(12),
          ),
          child: const Icon(
            Icons.logout_rounded,
            color: Color(0xffe11d48),
            size: 21,
          ),
        ),
        title: const Text(
          'Logout',
          style: TextStyle(
            color: Color(0xffbe123c),
            fontWeight: FontWeight.w900,
          ),
        ),
        subtitle: const Text(
          'Sign out from your account',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: const Icon(
          Icons.chevron_right_rounded,
          color: Color(0xffe11d48),
        ),
        onTap: onTap,
      ),
    );
  }
}

class _PremiumCard extends StatelessWidget {
  const _PremiumCard({
    super.key,
    required this.child,
  });

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(21),
        border: Border.all(
          color: const Color(0xffeceaf2),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.035),
            blurRadius: 18,
            offset: const Offset(0, 7),
          ),
        ],
      ),
      child: child,
    );
  }
}

class _MetricText extends StatelessWidget {
  const _MetricText({
    required this.label,
    required this.value,
    required this.color,
  });
  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(fontSize: 11, color: Color(0xff64748b)),
        ),
        const SizedBox(height: 4),
        Text(
          value,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: color, fontWeight: FontWeight.w900),
        ),
      ],
    );
  }
}

class _HeroIconButton extends StatelessWidget {
  const _HeroIconButton({
    super.key,
    required this.icon,
    required this.onTap,
  });
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white.withValues(alpha: 0.14),
      shape: const CircleBorder(),
      child: IconButton(
        onPressed: onTap,
        icon: Icon(icon, color: Colors.white),
      ),
    );
  }
}

class _ProfileLoadingState extends StatelessWidget {
  const _ProfileLoadingState();

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      backgroundColor: Color(0xfff7f5fb),
      body: Center(child: CircularProgressIndicator()),
    );
  }
}

class _ProfileErrorState extends StatelessWidget {
  const _ProfileErrorState({required this.message, required this.onRetry});
  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xfff7f5fb),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.cloud_off_rounded,
                  size: 52,
                  color: Color(0xff7c3aed),
                ),
                const SizedBox(height: 14),
                const Text(
                  'Profile unavailable',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900),
                ),
                const SizedBox(height: 7),
                Text(message, textAlign: TextAlign.center),
                if (onRetry != null) ...[
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    onPressed: onRetry,
                    icon: const Icon(Icons.refresh_rounded),
                    label: const Text('Retry'),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
