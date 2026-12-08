import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../services/auth_service.dart';
import '../../services/friendly_error_message.dart';
import '../../services/user_app_control_service.dart';
import '../sheets_screen.dart';
import '../shifts/shift_screen.dart';
import '../subscription/subscription_plan_screen.dart';
import '../subscription/user_subscription_screen.dart';
import '../support/faq_screen.dart';
import '../support/help_support_screen.dart';
import 'owner_profile_model.dart';
import 'owner_profile_repository.dart';
import 'profile_detail_screens.dart';
import 'subscription_plan_details_screen.dart';
import 'account_deletion_screen.dart';
import 'app_control_screen.dart';

class ProfileSettingsScreen extends StatelessWidget {
  const ProfileSettingsScreen({
    super.key,
    required this.profile,
    this.profileStream,
    required this.config,
    required this.repository,
  });

  final OwnerProfileModel profile;
  final Stream<OwnerProfileModel>? profileStream;
  final OwnerProfileFeatureConfig config;
  final OwnerProfileActions repository;

  void _open(BuildContext context, Widget page) {
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
  }

  Future<void> _openUrl(BuildContext context, String value) async {
    final uri = Uri.tryParse(value.trim());
    if (uri == null ||
        !{'https', 'http'}.contains(uri.scheme) ||
        uri.host.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('This link is not configured.')),
      );
      return;
    }
    final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!opened && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('This link could not be opened.')),
      );
    }
  }

  Future<void> _logout(BuildContext context) async {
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
    if (confirmed == true) await AuthService.instance.signOut();
  }

  @override
  Widget build(BuildContext context) {
    final groups = <_SettingsGroup>[
      _SettingsGroup(
        title: 'LIBRARY INFORMATION',
        rows: [
          _SettingsRow(
            keyName: 'library-information',
            icon: Icons.apartment_rounded,
            color: const Color(0xff7c3aed),
            title: 'Library Information',
            subtitle: 'View your saved library details',
            onTap: () => _open(
              context,
              ProfileInformationScreen(
                title: 'Library Information',
                subtitle: 'Your saved library details',
                items: [
                  ProfileInformationItem(
                    label: 'Library name',
                    value: profile.displayLibraryName,
                    icon: Icons.local_library_rounded,
                  ),
                  ProfileInformationItem(
                    label: 'Library ID',
                    value: profile.displayLibraryCode,
                    icon: Icons.tag_rounded,
                  ),
                  ProfileInformationItem(
                    label: 'Owner',
                    value: profile.displayOwnerName,
                    icon: Icons.person_rounded,
                  ),
                  ProfileInformationItem(
                    label: 'Address',
                    value: profile.displayAddress,
                    icon: Icons.location_on_rounded,
                  ),
                ],
              ),
            ),
          ),
          _SettingsRow(
            keyName: 'edit-library-profile',
            icon: Icons.edit_rounded,
            color: const Color(0xff7c3aed),
            title: 'Edit Library Profile',
            subtitle: 'Update name, address and contact information',
            onTap: () => _open(
              context,
              EditOwnerProfileScreen(
                profile: profile,
                repository: repository,
              ),
            ),
          ),
          _SettingsRow(
            keyName: 'rooms-seats',
            icon: Icons.chair_alt_rounded,
            color: const Color(0xff7c3aed),
            title: 'Rooms & Seats',
            subtitle: 'Manage rooms, seats and capacity',
            onTap: () => _open(context, const SheetsScreen()),
          ),
          _SettingsRow(
            keyName: 'shifts',
            icon: Icons.alarm_rounded,
            color: const Color(0xff7c3aed),
            title: 'Shifts',
            subtitle: 'Manage library shifts and timings',
            onTap: () => _open(context, const ShiftScreen()),
          ),
        ],
      ),
      _SettingsGroup(
        title: 'ACCOUNT & CONTACT',
        rows: [
          _valueRow(
            'mobile-number',
            Icons.phone_rounded,
            'Mobile Number',
            profile.displayPhone,
          ),
          _valueRow(
            'email-address',
            Icons.email_rounded,
            'Email Address',
            profile.displayEmail,
          ),
          _valueRow(
            'library-id',
            Icons.tag_rounded,
            'Library ID',
            profile.displayLibraryCode,
          ),
          _valueRow(
            'user-id',
            Icons.badge_rounded,
            'User ID',
            profile.displayUserId,
          ),
        ],
      ),
      _SettingsGroup(
        title: 'SUBSCRIPTION & BILLING',
        rows: [
          _SettingsRow(
            keyName: 'current-plan',
            icon: Icons.workspace_premium_rounded,
            color: const Color(0xff2563eb),
            title: 'Current Plan',
            subtitle: formatPlanDisplayName(profile.displayPlanName),
            onTap: () => _open(
              context,
              SubscriptionPlanDetailsScreen(
                initialProfile: profile,
                profileStream: profileStream,
                showUpgradeAction: config.upgradePlan,
              ),
            ),
          ),
          _SettingsRow(
            keyName: 'subscription-billing',
            icon: Icons.credit_card_rounded,
            color: const Color(0xff16a34a),
            title: 'Subscription & Billing',
            subtitle: 'Manage your plan and subscription requests',
            onTap: () => _open(context, const UserSubscriptionScreen()),
          ),
          if (config.invoices)
            _SettingsRow(
              keyName: 'invoices',
              icon: Icons.receipt_long_rounded,
              color: const Color(0xff2563eb),
              title: 'Invoices',
              subtitle: 'Payment history for your owner account',
              onTap: () => _open(
                context,
                const CapabilityStateScreen(
                  title: 'Invoices',
                  message: 'Owner invoice access is not enabled by the current '
                      'backend permissions.',
                  icon: Icons.receipt_long_rounded,
                ),
              ),
            ),
          if (config.upgradePlan)
            _SettingsRow(
              keyName: 'upgrade-plan',
              icon: Icons.trending_up_rounded,
              color: const Color(0xff16a34a),
              title: 'Upgrade Plan',
              subtitle: 'View available subscription plans',
              onTap: () => _open(context, const SubscriptionPlanScreen()),
            ),
        ],
      ),
      _SettingsGroup(
        title: 'APP CONTROL',
        rows: [
          _SettingsRow(
            keyName: 'app-control',
            icon: Icons.tune_rounded,
            color: const Color(0xff7c3aed),
            title: 'App Control',
            subtitle: 'Configure payment and receipt behavior',
            onTap: () => _open(
              context,
              AppControlScreen(
                profile: profile,
                profileStream: profileStream,
                repository: repository,
              ),
            ),
          ),
        ],
      ),
      _SettingsGroup(
        title: 'SECURITY & PRIVACY',
        rows: [
          _SettingsRow(
            keyName: 'security-privacy',
            icon: Icons.verified_user_rounded,
            color: const Color(0xff7c3aed),
            title: 'Security & Privacy',
            subtitle: 'Review account verification and password access',
            onTap: () => _open(
              context,
              SecurityPrivacyScreen(profile: profile),
            ),
          ),
          if (config.connectedDevices)
            _SettingsRow(
              keyName: 'connected-devices',
              icon: Icons.devices_rounded,
              color: const Color(0xff16a34a),
              title: 'Connected Devices',
              subtitle: 'View registered device records',
              onTap: () => _open(context, const OwnerDevicesScreen()),
            ),
          _SettingsRow(
            keyName: 'delete-account',
            icon: Icons.delete_forever_rounded,
            color: const Color(0xffdc2626),
            title: 'Delete Account',
            subtitle: 'Request permanent deletion of your account',
            onTap: () => _open(
              context,
              const AccountDeletionScreen(),
            ),
          ),
        ],
      ),
      if (config.notifications || config.theme || config.language)
        _SettingsGroup(
          title: 'PREFERENCES',
          rows: [
            if (config.notifications)
              _SettingsRow(
                keyName: 'notification-settings',
                icon: Icons.notifications_rounded,
                color: const Color(0xff7c3aed),
                title: 'Notification Settings',
                subtitle: profile.notificationsEnabled ? 'Enabled' : 'Disabled',
                onTap: () => _open(
                  context,
                  NotificationSettingsScreen(
                    enabled: profile.notificationsEnabled,
                    repository: repository,
                  ),
                ),
              ),
            if (config.theme)
              _unsupportedRow(
                context,
                'theme',
                Icons.dark_mode_rounded,
                'Theme',
                'Theme selection is not configured in this app build.',
              ),
            if (config.language)
              _unsupportedRow(
                context,
                'language',
                Icons.language_rounded,
                'Language',
                'Additional app languages are not configured in this build.',
              ),
          ],
        ),
      if (_supportRows(context).isNotEmpty)
        _SettingsGroup(
          title: 'SUPPORT & LEGAL',
          rows: _supportRows(context),
        ),
    ];

    return Scaffold(
      backgroundColor: const Color(0xfff7f5fb),
      appBar: AppBar(
        backgroundColor: const Color(0xff6d28d9),
        foregroundColor: Colors.white,
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Profile Settings',
              style: TextStyle(fontWeight: FontWeight.w900),
            ),
            Text(
              'Manage your account and library details',
              style: TextStyle(fontSize: 11, color: Color(0xffede9fe)),
            ),
          ],
        ),
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final padding = constraints.maxWidth < 390 ? 14.0 : 20.0;
          return ListView(
            padding: EdgeInsets.fromLTRB(padding, 18, padding, 30),
            children: [
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 800),
                  child: Column(
                    children: [
                      for (final group in groups) ...[
                        _GroupCard(group: group),
                        const SizedBox(height: 18),
                      ],
                      _LogoutCard(onTap: () => _logout(context)),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  _SettingsRow _valueRow(
    String key,
    IconData icon,
    String title,
    String value,
  ) {
    return _SettingsRow(
      keyName: key,
      icon: icon,
      color: const Color(0xff7c3aed),
      title: title,
      subtitle: value,
      onTap: () {},
      showChevron: false,
    );
  }

  _SettingsRow _unsupportedRow(
    BuildContext context,
    String key,
    IconData icon,
    String title,
    String message,
  ) {
    return _SettingsRow(
      keyName: key,
      icon: icon,
      color: const Color(0xff64748b),
      title: title,
      subtitle: 'Not configured',
      onTap: () => _open(
        context,
        CapabilityStateScreen(title: title, message: message, icon: icon),
      ),
    );
  }

  List<_SettingsRow> _supportRows(BuildContext context) {
    return [
      if (config.helpSupport)
        _SettingsRow(
          keyName: 'help-support',
          icon: Icons.support_agent_rounded,
          color: const Color(0xff7c3aed),
          title: 'Help & Support',
          subtitle: 'Get help and contact support',
          onTap: () => _open(context, const HelpSupportScreen()),
        ),
      if (config.faq)
        _SettingsRow(
          keyName: 'faq',
          icon: Icons.info_rounded,
          color: const Color(0xff7c3aed),
          title: 'FAQ',
          subtitle: 'Frequently asked questions',
          onTap: () => _open(context, const FaqScreen()),
        ),
      if (config.canRate)
        _SettingsRow(
          keyName: 'rate-us',
          icon: Icons.star_rounded,
          color: const Color(0xffffa726),
          title: 'Rate Us',
          subtitle: 'Rate Suneha Library on the app store',
          onTap: () => _openUrl(context, config.playStoreUrl),
        ),
      if (config.canShare)
        _SettingsRow(
          keyName: 'share-app',
          icon: Icons.share_rounded,
          color: const Color(0xff7c3aed),
          title: 'Share App',
          subtitle: 'Open the configured app sharing link',
          onTap: () => _openUrl(context, config.shareUrl),
        ),
      if (config.canOpenPrivacy)
        _SettingsRow(
          keyName: 'privacy-policy',
          icon: Icons.privacy_tip_rounded,
          color: const Color(0xff7c3aed),
          title: 'Privacy Policy',
          subtitle: 'Read the configured privacy policy',
          onTap: () => _openUrl(context, config.privacyPolicyUrl),
        ),
      if (config.canOpenTerms)
        _SettingsRow(
          keyName: 'terms',
          icon: Icons.description_rounded,
          color: const Color(0xff7c3aed),
          title: 'Terms & Conditions',
          subtitle: 'Read the configured terms and conditions',
          onTap: () => _openUrl(context, config.termsUrl),
        ),
      if (config.changelog)
        _SettingsRow(
          keyName: 'changelog',
          icon: Icons.tune_rounded,
          color: const Color(0xff7c3aed),
          title: 'Changelog',
          subtitle: 'Installed version and release-note status',
          onTap: () => _open(
            context,
            const AppInformationScreen(
              title: 'Changelog',
              changelog: true,
            ),
          ),
        ),
      if (config.about)
        _SettingsRow(
          keyName: 'about',
          icon: Icons.info_outline_rounded,
          color: const Color(0xff7c3aed),
          title: 'About Suneha Library',
          subtitle: 'Real installed app version information',
          onTap: () => _open(
            context,
            const AppInformationScreen(title: 'About Suneha Library'),
          ),
        ),
    ];
  }
}

class _SettingsGroup {
  const _SettingsGroup({required this.title, required this.rows});

  final String title;
  final List<_SettingsRow> rows;
}

class _SettingsRow {
  const _SettingsRow({
    required this.keyName,
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.showChevron = true,
    this.switchValue,
    this.onSwitchChanged,
  });

  final String keyName;
  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final bool showChevron;
  final bool? switchValue;
  final Future<void> Function(bool enabled)? onSwitchChanged;
}

class _GroupCard extends StatelessWidget {
  const _GroupCard({required this.group});

  final _SettingsGroup group;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 12, bottom: 9),
          child: Text(
            group.title,
            style: const TextStyle(
              color: Color(0xff6d28d9),
              fontSize: 12,
              fontWeight: FontWeight.w900,
            ),
          ),
        ),
        Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: const Color(0xffeee9f8)),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.045),
                blurRadius: 18,
                offset: const Offset(0, 7),
              ),
            ],
          ),
          child: Column(
            children: [
              for (var index = 0; index < group.rows.length; index++) ...[
                _SettingsTile(row: group.rows[index]),
                if (index != group.rows.length - 1)
                  const Divider(height: 1, indent: 70),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _SettingsTile extends StatefulWidget {
  const _SettingsTile({required this.row});

  final _SettingsRow row;

  @override
  State<_SettingsTile> createState() => _SettingsTileState();
}

class _SettingsTileState extends State<_SettingsTile> {
  late bool _switchValue = widget.row.switchValue ?? false;
  bool _saving = false;

  @override
  void didUpdateWidget(covariant _SettingsTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_saving &&
        oldWidget.row.switchValue != widget.row.switchValue &&
        widget.row.switchValue != null) {
      _switchValue = widget.row.switchValue!;
    }
  }

  Future<void> _updateSwitch(bool value) async {
    final update = widget.row.onSwitchChanged;
    if (update == null || _saving) return;
    final previousValue = _switchValue;
    setState(() {
      _switchValue = value;
      _saving = true;
    });
    try {
      await update(value);
    } catch (error) {
      if (!mounted) return;
      setState(() => _switchValue = previousValue);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            friendlyErrorMessage(
              error,
              fallback: 'Auto-pay setting could not be updated.',
            ),
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final row = widget.row;
    return ListTile(
      key: Key('profile-setting-${row.keyName}'),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
      leading: Container(
        width: 42,
        height: 42,
        decoration: BoxDecoration(
          color: row.color.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(15),
        ),
        child: Icon(row.icon, color: row.color, size: 22),
      ),
      title: Text(
        row.title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 14),
      ),
      subtitle: Text(
        row.subtitle,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 11.5, color: Color(0xff64748b)),
      ),
      trailing: row.switchValue != null
          ? Switch.adaptive(
              key: Key('profile-setting-${row.keyName}-switch'),
              value: _switchValue,
              onChanged: _saving ? null : _updateSwitch,
            )
          : row.showChevron
              ? const Icon(Icons.chevron_right_rounded)
              : null,
      onTap: row.switchValue == null ? row.onTap : null,
    );
  }
}

class _LogoutCard extends StatelessWidget {
  const _LogoutCard({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xfffff1f2),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0xffffd4d8)),
      ),
      child: ListTile(
        key: const Key('profile-settings-logout'),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
        leading: const Icon(Icons.logout_rounded, color: Color(0xffef4444)),
        title: const Text(
          'Logout',
          style: TextStyle(
            color: Color(0xffe11d48),
            fontWeight: FontWeight.w900,
          ),
        ),
        subtitle: const Text('Sign out from your account'),
        trailing: const Icon(
          Icons.chevron_right_rounded,
          color: Color(0xffef4444),
        ),
        onTap: onTap,
      ),
    );
  }
}
