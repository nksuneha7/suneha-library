import 'package:flutter/material.dart';

import '../../../../services/friendly_error_message.dart';
import '../controllers/app_control_controller.dart';
import '../models/app_settings_model.dart';

class ProfileControlsScreen extends StatefulWidget {
  const ProfileControlsScreen({
    super.key,
    this.settingsStream,
    this.onUpdate,
  });

  final Stream<AppSettingsModel>? settingsStream;
  final Future<void> Function(AppSettingsModel settings)? onUpdate;

  @override
  State<ProfileControlsScreen> createState() => _ProfileControlsScreenState();
}

class _ProfileControlsScreenState extends State<ProfileControlsScreen> {
  AppControlController? _controller;

  AppControlController get _productionController =>
      _controller ??= AppControlController();

  Future<void> _save(
    AppSettingsModel settings,
    OwnerProfileControls controls,
  ) async {
    try {
      final updated = settings.copyWith(ownerProfile: controls);
      final override = widget.onUpdate;
      if (override != null) {
        await override(updated);
      } else {
        await _productionController.updateSettings(updated);
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Owner Profile controls updated.')),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            friendlyErrorMessage(
              error,
              fallback: 'Profile controls could not be updated.',
            ),
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<AppSettingsModel>(
      stream: widget.settingsStream ?? _productionController.watchSettings(),
      builder: (context, snapshot) {
        if (!snapshot.hasData &&
            snapshot.connectionState == ConnectionState.waiting) {
          return const Scaffold(
            backgroundColor: Color(0xfff7f5fb),
            body: Center(child: CircularProgressIndicator()),
          );
        }
        if (snapshot.hasError && !snapshot.hasData) {
          return const Scaffold(
            backgroundColor: Color(0xfff7f5fb),
            body: Center(child: Text('Profile controls could not be loaded.')),
          );
        }
        final settings = snapshot.data ?? AppSettingsModel.empty();
        return _ProfileControlsForm(
          settings: settings,
          onSave: (controls) => _save(settings, controls),
        );
      },
    );
  }
}

class _ProfileControlsForm extends StatefulWidget {
  const _ProfileControlsForm({
    required this.settings,
    required this.onSave,
  });

  final AppSettingsModel settings;
  final Future<void> Function(OwnerProfileControls controls) onSave;

  @override
  State<_ProfileControlsForm> createState() => _ProfileControlsFormState();
}

class _ProfileControlsFormState extends State<_ProfileControlsForm> {
  late OwnerProfileControls _controls;
  late final TextEditingController _store;
  late final TextEditingController _share;
  late final TextEditingController _privacy;
  late final TextEditingController _terms;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _controls = widget.settings.ownerProfile;
    _store = TextEditingController(text: _controls.playStoreUrl);
    _share = TextEditingController(text: _controls.shareUrl);
    _privacy = TextEditingController(text: _controls.privacyPolicyUrl);
    _terms = TextEditingController(text: _controls.termsUrl);
  }

  @override
  void didUpdateWidget(covariant _ProfileControlsForm oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_saving && oldWidget.settings != widget.settings) {
      _controls = widget.settings.ownerProfile;
      _store.text = _controls.playStoreUrl;
      _share.text = _controls.shareUrl;
      _privacy.text = _controls.privacyPolicyUrl;
      _terms.text = _controls.termsUrl;
    }
  }

  @override
  void dispose() {
    _store.dispose();
    _share.dispose();
    _privacy.dispose();
    _terms.dispose();
    super.dispose();
  }

  void _set(OwnerProfileControls value) => setState(() => _controls = value);

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await widget.onSave(
        _controls.copyWith(
          playStoreUrl: _store.text,
          shareUrl: _share.text,
          privacyPolicyUrl: _privacy.text,
          termsUrl: _terms.text,
        ),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xfff7f5fb),
      body: SafeArea(
        bottom: false,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final padding = constraints.maxWidth < 390 ? 14.0 : 20.0;
            return ListView(
              padding: EdgeInsets.fromLTRB(padding, 18, padding, 110),
              children: [
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 850),
                    child: Column(
                      children: [
                        const _Header(),
                        const SizedBox(height: 16),
                        _ControlSection(
                          title: 'Profile Overview',
                          subtitle:
                              'Control premium sections shown on the owner '
                              'Profile home.',
                          icon: Icons.account_circle_rounded,
                          children: [
                            _toggle(
                              'Quick actions',
                              'Show the working shortcut grid.',
                              Icons.grid_view_rounded,
                              _controls.quickActions,
                              (value) => _set(
                                _controls.copyWith(quickActions: value),
                              ),
                            ),
                            _toggle(
                              'Upgrade plan CTA',
                              'Show plan exploration when applicable.',
                              Icons.rocket_launch_rounded,
                              _controls.upgradePlan,
                              (value) => _set(
                                _controls.copyWith(upgradePlan: value),
                              ),
                            ),
                            _toggle(
                              'Library health',
                              'Show only verified live status signals.',
                              Icons.monitor_heart_rounded,
                              _controls.libraryHealth,
                              (value) => _set(
                                _controls.copyWith(libraryHealth: value),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        _ControlSection(
                          title: 'Account Features',
                          subtitle:
                              'Unavailable backend features remain in a safe '
                              'empty or not-configured state.',
                          icon: Icons.manage_accounts_rounded,
                          children: [
                            _toggle(
                              'Connected devices',
                              'Use real owner device records only.',
                              Icons.devices_rounded,
                              _controls.connectedDevices,
                              (value) => _set(
                                _controls.copyWith(connectedDevices: value),
                              ),
                            ),
                            _toggle(
                              'Invoices',
                              'Show owner billing-history capability state.',
                              Icons.receipt_long_rounded,
                              _controls.invoices,
                              (value) => _set(
                                _controls.copyWith(invoices: value),
                              ),
                            ),
                            _toggle(
                              'Notification settings',
                              'Allow owners to save notification preference.',
                              Icons.notifications_rounded,
                              _controls.notifications,
                              (value) => _set(
                                _controls.copyWith(notifications: value),
                              ),
                            ),
                            _toggle(
                              'Theme option',
                              'Show current theme capability state.',
                              Icons.dark_mode_rounded,
                              _controls.theme,
                              (value) => _set(_controls.copyWith(theme: value)),
                            ),
                            _toggle(
                              'Language option',
                              'Show current localization capability state.',
                              Icons.language_rounded,
                              _controls.language,
                              (value) =>
                                  _set(_controls.copyWith(language: value)),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        _ControlSection(
                          title: 'Support & App Information',
                          subtitle:
                              'Choose which verified support and app-info '
                              'options owners can see.',
                          icon: Icons.support_agent_rounded,
                          children: [
                            _toggle(
                              'Help & Support',
                              'Open the existing support center.',
                              Icons.support_agent_rounded,
                              _controls.helpSupport,
                              (value) => _set(
                                _controls.copyWith(helpSupport: value),
                              ),
                            ),
                            _toggle(
                              'FAQ',
                              'Open the existing in-app FAQ.',
                              Icons.quiz_rounded,
                              _controls.faq,
                              (value) => _set(_controls.copyWith(faq: value)),
                            ),
                            _toggle(
                              'Changelog',
                              'Show installed version and release-note status.',
                              Icons.tune_rounded,
                              _controls.changelog,
                              (value) => _set(
                                _controls.copyWith(changelog: value),
                              ),
                            ),
                            _toggle(
                              'About',
                              'Show real installed app information.',
                              Icons.info_rounded,
                              _controls.about,
                              (value) => _set(_controls.copyWith(about: value)),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        _ControlSection(
                          title: 'External Links',
                          subtitle:
                              'Rows appear only when enabled and supplied with '
                              'a valid HTTP or HTTPS URL.',
                          icon: Icons.link_rounded,
                          children: [
                            _toggle(
                              'Rate Us',
                              'Open the configured Play Store page.',
                              Icons.star_rounded,
                              _controls.rateUs,
                              (value) =>
                                  _set(_controls.copyWith(rateUs: value)),
                            ),
                            _urlField(_store, 'Play Store URL'),
                            _toggle(
                              'Share App',
                              'Open the configured sharing destination.',
                              Icons.share_rounded,
                              _controls.shareApp,
                              (value) =>
                                  _set(_controls.copyWith(shareApp: value)),
                            ),
                            _urlField(_share, 'Share URL'),
                            _toggle(
                              'Privacy Policy',
                              'Open the configured privacy policy.',
                              Icons.privacy_tip_rounded,
                              _controls.privacyPolicy,
                              (value) => _set(
                                _controls.copyWith(privacyPolicy: value),
                              ),
                            ),
                            _urlField(_privacy, 'Privacy Policy URL'),
                            _toggle(
                              'Terms & Conditions',
                              'Open the configured terms.',
                              Icons.description_rounded,
                              _controls.termsAndConditions,
                              (value) => _set(
                                _controls.copyWith(
                                  termsAndConditions: value,
                                ),
                              ),
                            ),
                            _urlField(_terms, 'Terms URL'),
                          ],
                        ),
                        const SizedBox(height: 20),
                        SizedBox(
                          width: double.infinity,
                          height: 56,
                          child: FilledButton.icon(
                            key: const Key('save-profile-controls'),
                            onPressed: _saving ? null : _save,
                            style: FilledButton.styleFrom(
                              backgroundColor: const Color(0xff6d28d9),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(18),
                              ),
                            ),
                            icon: _saving
                                ? const SizedBox.square(
                                    dimension: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  )
                                : const Icon(Icons.save_rounded),
                            label: Text(
                              _saving ? 'Saving...' : 'Save Profile Controls',
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _toggle(
    String title,
    String subtitle,
    IconData icon,
    bool value,
    ValueChanged<bool> onChanged,
  ) {
    return SwitchListTile.adaptive(
      contentPadding: EdgeInsets.zero,
      secondary: Icon(icon, color: const Color(0xff6d28d9)),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w900)),
      subtitle: Text(subtitle),
      value: value,
      onChanged: onChanged,
    );
  }

  Widget _urlField(TextEditingController controller, String label) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(42, 0, 0, 12),
      child: TextField(
        controller: controller,
        keyboardType: TextInputType.url,
        decoration: InputDecoration(
          labelText: label,
          hintText: 'https://',
          filled: true,
          fillColor: const Color(0xfffaf8ff),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(15),
            borderSide: BorderSide.none,
          ),
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(19),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xffede9fe), Color(0xfff5f3ff)],
        ),
        borderRadius: BorderRadius.circular(25),
        border: Border.all(color: const Color(0xffddd6fe)),
      ),
      child: const Row(
        children: [
          CircleAvatar(
            radius: 27,
            backgroundColor: Colors.white,
            child: Icon(
              Icons.manage_accounts_rounded,
              color: Color(0xff6d28d9),
              size: 29,
            ),
          ),
          SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Owner Profile Controls',
                  style: TextStyle(fontSize: 23, fontWeight: FontWeight.w900),
                ),
                SizedBox(height: 4),
                Text(
                  'Manage owner Profile visibility from one central config.',
                  style: TextStyle(
                    color: Color(0xff64748b),
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ControlSection extends StatelessWidget {
  const _ControlSection({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.children,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(17),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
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
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: const Color(0xff6d28d9)),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            style: const TextStyle(color: Color(0xff64748b), height: 1.3),
          ),
          const SizedBox(height: 10),
          ...children,
        ],
      ),
    );
  }
}
