import 'package:flutter/material.dart';

import '../../../../services/friendly_error_message.dart';
import '../controllers/app_control_controller.dart';
import '../models/app_settings_model.dart';

class AppControlScreen extends StatefulWidget {
  const AppControlScreen({super.key});

  @override
  State<AppControlScreen> createState() => _AppControlScreenState();
}

class _AppControlScreenState extends State<AppControlScreen> {
  final AppControlController _controller = AppControlController();

  Future<void> _update(AppSettingsModel settings) async {
    try {
      await _controller.updateSettings(settings);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('App control updated.')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(friendlyErrorMessage(e, fallback: 'App control update failed.')),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<AppSettingsModel>(
      stream: _controller.watchSettings(),
      builder: (context, snapshot) {
        final settings = snapshot.data ?? AppSettingsModel.empty();

        return _AppControlForm(
          settings: settings,
          onSubmit: _update,
        );
      },
    );
  }
}

class _AppControlForm extends StatefulWidget {
  final AppSettingsModel settings;
  final Future<void> Function(AppSettingsModel settings) onSubmit;

  const _AppControlForm({
    required this.settings,
    required this.onSubmit,
  });

  @override
  State<_AppControlForm> createState() => _AppControlFormState();
}

class _AppControlFormState extends State<_AppControlForm> {
  late final TextEditingController _maintenanceController;
  late final TextEditingController _minVersionController;
  late final TextEditingController _latestVersionController;
  late final TextEditingController _noticeTitleController;
  late final TextEditingController _noticeMessageController;
  late final TextEditingController _supportPhoneController;
  late final TextEditingController _supportEmailController;

  late bool _maintenanceMode;
  late bool _forceUpdate;
  late bool _allowNewRegistrations;
  late bool _supportTicketsEnabled;
  late bool _whatsappRemindersEnabled;
  late bool _backupRequired;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    _setLocalState(widget.settings);
    _maintenanceController =
        TextEditingController(text: widget.settings.maintenanceMessage);
    _minVersionController =
        TextEditingController(text: widget.settings.minAppVersion);
    _latestVersionController =
        TextEditingController(text: widget.settings.latestAppVersion);
    _noticeTitleController =
        TextEditingController(text: widget.settings.noticeTitle);
    _noticeMessageController =
        TextEditingController(text: widget.settings.noticeMessage);
    _supportPhoneController =
        TextEditingController(text: widget.settings.supportPhone);
    _supportEmailController =
        TextEditingController(text: widget.settings.supportEmail);
  }

  @override
  void didUpdateWidget(covariant _AppControlForm oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.settings != widget.settings && !_isSaving) {
      _setLocalState(widget.settings);
      _maintenanceController.text = widget.settings.maintenanceMessage;
      _minVersionController.text = widget.settings.minAppVersion;
      _latestVersionController.text = widget.settings.latestAppVersion;
      _noticeTitleController.text = widget.settings.noticeTitle;
      _noticeMessageController.text = widget.settings.noticeMessage;
      _supportPhoneController.text = widget.settings.supportPhone;
      _supportEmailController.text = widget.settings.supportEmail;
    }
  }

  void _setLocalState(AppSettingsModel settings) {
    _maintenanceMode = settings.maintenanceMode;
    _forceUpdate = settings.forceUpdate;
    _allowNewRegistrations = settings.allowNewRegistrations;
    _supportTicketsEnabled = settings.supportTicketsEnabled;
    _whatsappRemindersEnabled = settings.whatsappRemindersEnabled;
    _backupRequired = settings.backupRequired;
  }

  @override
  void dispose() {
    _maintenanceController.dispose();
    _minVersionController.dispose();
    _latestVersionController.dispose();
    _noticeTitleController.dispose();
    _noticeMessageController.dispose();
    _supportPhoneController.dispose();
    _supportEmailController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_isSaving) return;
    setState(() => _isSaving = true);

    try {
      await widget.onSubmit(
        widget.settings.copyWith(
          maintenanceMode: _maintenanceMode,
          forceUpdate: _forceUpdate,
          maintenanceMessage: _maintenanceController.text,
          minAppVersion: _minVersionController.text,
          latestAppVersion: _latestVersionController.text,
          noticeTitle: _noticeTitleController.text,
          noticeMessage: _noticeMessageController.text,
          supportPhone: _supportPhoneController.text,
          supportEmail: _supportEmailController.text,
          allowNewRegistrations: _allowNewRegistrations,
          supportTicketsEnabled: _supportTicketsEnabled,
          whatsappRemindersEnabled: _whatsappRemindersEnabled,
          backupRequired: _backupRequired,
        ),
      );
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final padding = width < 390 ? 16.0 : 20.0;

    return Scaffold(
      backgroundColor: const Color(0xfff4f9ff),
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: EdgeInsets.fromLTRB(padding, 18, padding, 120),
          children: [
            const _HeaderBlock(),
            const SizedBox(height: 16),
            _StatusGrid(
              maintenanceMode: _maintenanceMode,
              forceUpdate: _forceUpdate,
              allowNewRegistrations: _allowNewRegistrations,
              supportTicketsEnabled: _supportTicketsEnabled,
            ),
            const SizedBox(height: 16),
            _SectionCard(
              title: 'Emergency Controls',
              subtitle: 'Use these only when the app needs immediate action.',
              icon: Icons.security_rounded,
              child: Column(
                children: [
                  _ControlTile(
                    icon: Icons.construction_rounded,
                    title: 'Maintenance Mode',
                    subtitle: 'Temporarily restrict owner app access.',
                    value: _maintenanceMode,
                    danger: true,
                    onChanged: (value) {
                      setState(() => _maintenanceMode = value);
                    },
                  ),
                  const SizedBox(height: 10),
                  _ControlTile(
                    icon: Icons.system_update_rounded,
                    title: 'Force Update',
                    subtitle: 'Require users to install the latest version.',
                    value: _forceUpdate,
                    danger: true,
                    onChanged: (value) {
                      setState(() => _forceUpdate = value);
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            _SectionCard(
              title: 'Access Policy',
              subtitle: 'Control onboarding, reminders and support features.',
              icon: Icons.admin_panel_settings_rounded,
              child: Column(
                children: [
                  _ControlTile(
                    icon: Icons.person_add_alt_1_rounded,
                    title: 'New Registrations',
                    subtitle: 'Allow new library owners to sign up.',
                    value: _allowNewRegistrations,
                    onChanged: (value) {
                      setState(() => _allowNewRegistrations = value);
                    },
                  ),
                  const SizedBox(height: 10),
                  _ControlTile(
                    icon: Icons.support_agent_rounded,
                    title: 'Support Tickets',
                    subtitle: 'Allow owners to create support tickets.',
                    value: _supportTicketsEnabled,
                    onChanged: (value) {
                      setState(() => _supportTicketsEnabled = value);
                    },
                  ),
                  const SizedBox(height: 10),
                  _ControlTile(
                    icon: Icons.chat_rounded,
                    title: 'WhatsApp Reminders',
                    subtitle: 'Allow fee and renewal reminder actions.',
                    value: _whatsappRemindersEnabled,
                    onChanged: (value) {
                      setState(() => _whatsappRemindersEnabled = value);
                    },
                  ),
                  const SizedBox(height: 10),
                  _ControlTile(
                    icon: Icons.cloud_upload_rounded,
                    title: 'Backup Attention',
                    subtitle: 'Mark backup as needing admin review.',
                    value: _backupRequired,
                    onChanged: (value) {
                      setState(() => _backupRequired = value);
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            _SectionCard(
              title: 'Version Rules',
              subtitle: 'These values are used by force update checks.',
              icon: Icons.verified_rounded,
              child: _ResponsiveFields(
                children: [
                  _AppField(
                    controller: _minVersionController,
                    label: 'Minimum App Version',
                    icon: Icons.gpp_maybe_rounded,
                  ),
                  _AppField(
                    controller: _latestVersionController,
                    label: 'Latest App Version',
                    icon: Icons.new_releases_rounded,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            _SectionCard(
              title: 'Notice Center',
              subtitle: 'Shown to owners inside the library app.',
              icon: Icons.campaign_rounded,
              child: Column(
                children: [
                  _AppField(
                    controller: _noticeTitleController,
                    label: 'Notice Title',
                    icon: Icons.title_rounded,
                  ),
                  const SizedBox(height: 12),
                  _AppField(
                    controller: _noticeMessageController,
                    label: 'Notice Message',
                    icon: Icons.notes_rounded,
                    maxLines: 3,
                  ),
                  const SizedBox(height: 12),
                  AnimatedBuilder(
                    animation: Listenable.merge(
                      [_noticeTitleController, _noticeMessageController],
                    ),
                    builder: (context, _) {
                      return _NoticePreview(
                        title: _noticeTitleController.text,
                        message: _noticeMessageController.text,
                      );
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            _SectionCard(
              title: 'Support Contact',
              subtitle: 'Displayed in owner support and locked screens.',
              icon: Icons.contact_support_rounded,
              child: _ResponsiveFields(
                children: [
                  _AppField(
                    controller: _supportPhoneController,
                    label: 'Support Phone',
                    icon: Icons.phone_rounded,
                    keyboardType: TextInputType.phone,
                  ),
                  _AppField(
                    controller: _supportEmailController,
                    label: 'Support Email',
                    icon: Icons.email_rounded,
                    keyboardType: TextInputType.emailAddress,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            _SaveButton(
              isSaving: _isSaving,
              onPressed: _save,
            ),
          ],
        ),
      ),
    );
  }
}

class _HeaderBlock extends StatelessWidget {
  const _HeaderBlock();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xffe0f2fe), Color(0xffeff6ff)],
        ),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: const Color(0xffbfdbfe)),
      ),
      child: Row(
        children: [
          Container(
            width: 54,
            height: 54,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(18),
            ),
            child: const Icon(
              Icons.tune_rounded,
              color: Color(0xff2563eb),
              size: 28,
            ),
          ),
          const SizedBox(width: 14),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'App Control',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Color(0xff0f172a),
                    fontSize: 26,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                SizedBox(height: 4),
                Text(
                  'Maintenance, update, notice and support controls.',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Color(0xff64748b),
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    height: 1.25,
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

class _StatusGrid extends StatelessWidget {
  final bool maintenanceMode;
  final bool forceUpdate;
  final bool allowNewRegistrations;
  final bool supportTicketsEnabled;

  const _StatusGrid({
    required this.maintenanceMode,
    required this.forceUpdate,
    required this.allowNewRegistrations,
    required this.supportTicketsEnabled,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final spacing = constraints.maxWidth < 370 ? 8.0 : 10.0;
        final columns = constraints.maxWidth >= 420 ? 4 : 2;
        final width =
            (constraints.maxWidth - spacing * (columns - 1)) / columns;

        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: [
            _StatusChip(
              width: width,
              title: 'App Access',
              value: maintenanceMode ? 'Limited' : 'Open',
              icon: Icons.lock_open_rounded,
              color: maintenanceMode
                  ? const Color(0xffef4444)
                  : const Color(0xff16a34a),
            ),
            _StatusChip(
              width: width,
              title: 'Update',
              value: forceUpdate ? 'Forced' : 'Normal',
              icon: Icons.system_update_rounded,
              color: forceUpdate
                  ? const Color(0xfff97316)
                  : const Color(0xff2563eb),
            ),
            _StatusChip(
              width: width,
              title: 'Signup',
              value: allowNewRegistrations ? 'Enabled' : 'Closed',
              icon: Icons.person_add_alt_1_rounded,
              color: allowNewRegistrations
                  ? const Color(0xff0ea5e9)
                  : const Color(0xff64748b),
            ),
            _StatusChip(
              width: width,
              title: 'Support',
              value: supportTicketsEnabled ? 'Online' : 'Paused',
              icon: Icons.support_agent_rounded,
              color: supportTicketsEnabled
                  ? const Color(0xff7c3aed)
                  : const Color(0xff64748b),
            ),
          ],
        );
      },
    );
  }
}

class _StatusChip extends StatelessWidget {
  final double width;
  final String title;
  final String value;
  final IconData icon;
  final Color color;

  const _StatusChip({
    required this.width,
    required this.title,
    required this.value,
    required this.icon,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: _cardDecoration(color),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(icon, color: color, size: 20),
            ),
            const SizedBox(width: 9),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Color(0xff64748b),
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Color(0xff0f172a),
                      fontSize: 14,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  final String title;
  final String subtitle;
  final IconData icon;
  final Widget child;

  const _SectionCard({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: _cardDecoration(const Color(0xff2563eb)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: const Color(0xffdbeafe),
                  borderRadius: BorderRadius.circular(15),
                ),
                child: Icon(icon, color: const Color(0xff2563eb), size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Color(0xff0f172a),
                        fontSize: 18,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Color(0xff64748b),
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        height: 1.25,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          child,
        ],
      ),
    );
  }
}

class _ControlTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final bool value;
  final bool danger;
  final ValueChanged<bool> onChanged;

  const _ControlTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
    this.danger = false,
  });

  @override
  Widget build(BuildContext context) {
    final color = danger ? const Color(0xffef4444) : const Color(0xff2563eb);

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xfff8fbff),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xffdbeafe)),
      ),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(15),
            ),
            child: Icon(icon, color: color, size: 22),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xff0f172a),
                    fontSize: 15,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  subtitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xff64748b),
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    height: 1.25,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Switch(
            value: value,
            activeThumbColor: Colors.white,
            activeTrackColor: color,
            inactiveTrackColor: const Color(0xffcbd5e1),
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }
}

class _ResponsiveFields extends StatelessWidget {
  final List<Widget> children;

  const _ResponsiveFields({required this.children});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final twoColumns = constraints.maxWidth >= 620;
        final gap = twoColumns ? 12.0 : 0.0;
        final width = twoColumns
            ? (constraints.maxWidth - gap) / 2
            : constraints.maxWidth;

        return Wrap(
          spacing: gap,
          runSpacing: 12,
          children: [
            for (final child in children) SizedBox(width: width, child: child),
          ],
        );
      },
    );
  }
}

class _AppField extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final IconData icon;
  final int maxLines;
  final TextInputType? keyboardType;

  const _AppField({
    required this.controller,
    required this.label,
    required this.icon,
    this.maxLines = 1,
    this.keyboardType,
  });

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      maxLines: maxLines,
      keyboardType: keyboardType,
      style: const TextStyle(
        color: Color(0xff0f172a),
        fontWeight: FontWeight.w800,
      ),
      decoration: InputDecoration(
        labelText: label,
        prefixIcon: Icon(icon, color: const Color(0xff2563eb)),
        filled: true,
        fillColor: const Color(0xfff8fbff),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: Color(0xffcfe5ff)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: Color(0xffdbeafe)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: Color(0xff2563eb), width: 1.5),
        ),
      ),
    );
  }
}

class _NoticePreview extends StatelessWidget {
  final String title;
  final String message;

  const _NoticePreview({
    required this.title,
    required this.message,
  });

  @override
  Widget build(BuildContext context) {
    final cleanTitle = title.trim().isEmpty ? 'Notice preview' : title.trim();
    final cleanMessage = message.trim().isEmpty
        ? 'Your notice message will appear here for library owners.'
        : message.trim();

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xffeff6ff), Color(0xfff8fbff)],
        ),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xffbfdbfe)),
      ),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: const Color(0xffdbeafe),
              borderRadius: BorderRadius.circular(14),
            ),
            child: const Icon(
              Icons.notifications_active_rounded,
              color: Color(0xff2563eb),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  cleanTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xff0f172a),
                    fontSize: 14,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  cleanMessage,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xff64748b),
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    height: 1.25,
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

class _SaveButton extends StatelessWidget {
  final bool isSaving;
  final VoidCallback onPressed;

  const _SaveButton({
    required this.isSaving,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 56,
      child: FilledButton.icon(
        onPressed: isSaving ? null : onPressed,
        style: FilledButton.styleFrom(
          backgroundColor: const Color(0xff2563eb),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
          ),
        ),
        icon: isSaving
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.white,
                ),
              )
            : const Icon(Icons.save_rounded),
        label: Text(
          isSaving ? 'Saving...' : 'Save App Control',
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
        ),
      ),
    );
  }
}

BoxDecoration _cardDecoration(Color color) {
  return BoxDecoration(
    color: Colors.white,
    borderRadius: BorderRadius.circular(24),
    border: Border.all(color: color.withValues(alpha: 0.14)),
    boxShadow: [
      BoxShadow(
        blurRadius: 18,
        offset: const Offset(0, 8),
        color: Colors.black.withValues(alpha: 0.05),
      ),
    ],
  );
}
