import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../services/auth_service.dart';
import '../../services/friendly_error_message.dart';
import '../../services/student_app_directory_service.dart';
import '../../services/student_photo_service.dart';
import 'owner_profile_model.dart';
import 'owner_profile_repository.dart';

class ProfileInformationScreen extends StatelessWidget {
  const ProfileInformationScreen({
    super.key,
    required this.title,
    required this.subtitle,
    required this.items,
  });

  final String title;
  final String subtitle;
  final List<ProfileInformationItem> items;

  @override
  Widget build(BuildContext context) {
    return _ProfilePage(
      title: title,
      subtitle: subtitle,
      child: _DetailCard(
        child: Column(
          children: [
            for (var index = 0; index < items.length; index++) ...[
              _InformationRow(item: items[index]),
              if (index != items.length - 1) const Divider(height: 1),
            ],
          ],
        ),
      ),
    );
  }
}

class ProfileInformationItem {
  const ProfileInformationItem({
    required this.label,
    required this.value,
    required this.icon,
  });

  final String label;
  final String value;
  final IconData icon;
}

class EditOwnerProfileScreen extends StatefulWidget {
  const EditOwnerProfileScreen({
    super.key,
    required this.profile,
    required this.repository,
  });

  final OwnerProfileModel profile;
  final OwnerProfileActions repository;

  @override
  State<EditOwnerProfileScreen> createState() => _EditOwnerProfileScreenState();
}

class _EditOwnerProfileScreenState extends State<EditOwnerProfileScreen> {
  late final TextEditingController _owner;
  late final TextEditingController _library;
  late final TextEditingController _phone;
  late final TextEditingController _libraryCode;
  late final TextEditingController _userId;
  late final TextEditingController _country;
  late final TextEditingController _state;
  late final TextEditingController _district;
  late final TextEditingController _town;
  bool _saving = false;
  bool _updatingLogo = false;
  late String _logoUrl;

  @override
  void initState() {
    super.initState();
    final profile = widget.profile;
    _owner = TextEditingController(text: profile.ownerName);
    _library = TextEditingController(text: profile.libraryName);
    _phone = TextEditingController(text: profile.phone);
    _libraryCode = TextEditingController(
      text: profile.libraryCode.isNotEmpty
          ? profile.libraryCode
          : profile.publicUserId,
    );
    _userId = TextEditingController(text: profile.publicUserId);
    _country = TextEditingController(text: profile.country);
    _state = TextEditingController(text: profile.state);
    _district = TextEditingController(text: profile.district);
    _town = TextEditingController(text: profile.town);
    _logoUrl = profile.logoUrl;
  }

  @override
  void dispose() {
    for (final controller in [
      _owner,
      _library,
      _phone,
      _libraryCode,
      _userId,
      _country,
      _state,
      _district,
      _town,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    final cleanOwner = _owner.text.trim();
    final cleanLibrary = _library.text.trim();
    final cleanCode = _libraryCode.text.trim();
    if (cleanOwner.length < 2) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter owner full name.')),
      );
      return;
    }
    if (cleanLibrary.length < 2) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter library name.')),
      );
      return;
    }
    final codeError = StudentAppSetupConfig.validateLibraryCode(cleanCode);
    if (codeError != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(codeError)),
      );
      return;
    }

    setState(() => _saving = true);
    try {
      await widget.repository.updateProfile(
        ownerName: cleanOwner,
        libraryName: cleanLibrary,
        phone: _phone.text.trim(),
        publicUserId: _userId.text.trim(),
        libraryCode: cleanCode,
        country: _country.text.trim(),
        state: _state.text.trim(),
        district: _district.text.trim(),
        town: _town.text.trim(),
      );
      if (!mounted) return;
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Profile updated.')),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            friendlyErrorMessage(error, fallback: 'Profile update failed.'),
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _pickLibraryLogo() async {
    if (_updatingLogo) return;
    final picked = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      imageQuality: 70,
      maxWidth: 1000,
      maxHeight: 1000,
    );
    if (picked == null) return;

    File? prepared;
    setState(() => _updatingLogo = true);
    try {
      prepared = await StudentPhotoService.instance.prepareForUpload(
        File(picked.path),
      );
      final logoUrl = await widget.repository.updateLibraryLogo(prepared.path);
      if (!mounted) return;
      setState(() => _logoUrl = logoUrl);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Library logo updated.')),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            friendlyErrorMessage(
              error,
              fallback: 'Library logo upload failed.',
            ),
          ),
        ),
      );
    } finally {
      if (prepared != null && prepared.path != picked.path) {
        try {
          await prepared.delete();
        } catch (_) {}
      }
      if (mounted) setState(() => _updatingLogo = false);
    }
  }

  Future<void> _removeLibraryLogo() async {
    if (_updatingLogo || _logoUrl.isEmpty) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remove library logo?'),
        content: const Text(
          'Receipts will use the library initials until a new logo is added.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _updatingLogo = true);
    try {
      await widget.repository.removeLibraryLogo();
      if (!mounted) return;
      setState(() => _logoUrl = '');
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Library logo removed.')),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            friendlyErrorMessage(
              error,
              fallback: 'Library logo could not be removed.',
            ),
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _updatingLogo = false);
    }
  }

  Widget _libraryLogoCard() {
    final libraryName = _library.text.trim();
    final initial = libraryName.isEmpty ? 'L' : libraryName[0].toUpperCase();
    final fallback = Center(
      child: Text(
        initial,
        style: const TextStyle(
          color: Color(0xff6d28d9),
          fontSize: 28,
          fontWeight: FontWeight.w900,
        ),
      ),
    );

    return _DetailCard(
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(18),
            child: Container(
              key: const Key('library-logo-preview'),
              width: 72,
              height: 72,
              color: const Color(0xffede9fe),
              child: _logoUrl.isEmpty
                  ? fallback
                  : Image.network(
                      _logoUrl,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => fallback,
                    ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Library logo',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Used as library branding on fee receipts.',
                  style: TextStyle(color: Color(0xff64748b), fontSize: 12),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.icon(
                      key: const Key('library-logo-picker'),
                      onPressed: _updatingLogo ? null : _pickLibraryLogo,
                      icon: _updatingLogo
                          ? const SizedBox.square(
                              dimension: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.add_photo_alternate_rounded),
                      label: Text(_logoUrl.isEmpty ? 'Add logo' : 'Replace'),
                    ),
                    if (_logoUrl.isNotEmpty)
                      TextButton.icon(
                        key: const Key('library-logo-remove'),
                        onPressed: _updatingLogo ? null : _removeLibraryLogo,
                        icon: const Icon(Icons.delete_outline_rounded),
                        label: const Text('Remove'),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return _ProfilePage(
      title: 'Edit Library Profile',
      subtitle: 'Update your owner and library details',
      child: Column(
        children: [
          _libraryLogoCard(),
          const SizedBox(height: 14),
          _DetailCard(
            child: Column(
              children: [
                _field(_owner, 'Owner full name', Icons.person_rounded),
                _field(_library, 'Library name', Icons.apartment_rounded),
                _field(
                  _libraryCode,
                  'Library ID',
                  Icons.tag_rounded,
                  fieldKey: const Key('edit-library-code-field'),
                  helperText:
                      'Shown in Student App (3–24 letters, numbers, - or _).',
                ),
                _field(
                  _phone,
                  'Mobile number',
                  Icons.phone_rounded,
                  keyboard: TextInputType.phone,
                ),
                _field(
                  _userId,
                  'Owner Login ID',
                  Icons.badge_rounded,
                  readOnly: true,
                  helperText:
                      'Used for owner account login and cannot be changed.',
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          _DetailCard(
            child: Column(
              children: [
                _field(_town, 'Town / Village', Icons.home_rounded),
                _field(_district, 'District', Icons.location_city_rounded),
                _field(_state, 'State', Icons.map_rounded),
                _field(_country, 'Country', Icons.public_rounded),
              ],
            ),
          ),
          const SizedBox(height: 18),
          SizedBox(
            width: double.infinity,
            height: 54,
            child: FilledButton.icon(
              key: const Key('save-owner-profile'),
              onPressed: _saving ? null : _save,
              icon: _saving
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.save_rounded),
              label: Text(_saving ? 'Saving...' : 'Save Profile'),
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xff6d28d9),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _field(
    TextEditingController controller,
    String label,
    IconData icon, {
    Key? fieldKey,
    TextInputType? keyboard,
    bool readOnly = false,
    String? helperText,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextField(
        key: fieldKey,
        controller: controller,
        keyboardType: keyboard,
        readOnly: readOnly,
        decoration: InputDecoration(
          labelText: label,
          helperText: helperText,
          helperMaxLines: 2,
          prefixIcon: Icon(icon, color: const Color(0xff6d28d9)),
          filled: true,
          fillColor: const Color(0xfffaf8ff),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16),
            borderSide: BorderSide.none,
          ),
        ),
      ),
    );
  }
}

class NotificationSettingsScreen extends StatefulWidget {
  const NotificationSettingsScreen({
    super.key,
    required this.enabled,
    required this.repository,
  });

  final bool enabled;
  final OwnerProfileActions repository;

  @override
  State<NotificationSettingsScreen> createState() =>
      _NotificationSettingsScreenState();
}

class _NotificationSettingsScreenState
    extends State<NotificationSettingsScreen> {
  late bool _enabled;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _enabled = widget.enabled;
  }

  Future<void> _change(bool value) async {
    if (_saving) return;
    final previous = _enabled;
    setState(() {
      _enabled = value;
      _saving = true;
    });
    try {
      await widget.repository.updateNotifications(value);
    } catch (error) {
      if (!mounted) return;
      setState(() => _enabled = previous);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            friendlyErrorMessage(
              error,
              fallback: 'Notification preference could not be saved.',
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
    return _ProfilePage(
      title: 'Notification Settings',
      subtitle: 'Manage notifications for your owner account',
      child: _DetailCard(
        child: SwitchListTile.adaptive(
          key: const Key('owner-notification-switch'),
          contentPadding: EdgeInsets.zero,
          secondary: const _RoundIcon(
            icon: Icons.notifications_rounded,
            color: Color(0xff6d28d9),
          ),
          title: const Text(
            'App notifications',
            style: TextStyle(fontWeight: FontWeight.w900),
          ),
          subtitle: Text(
            _saving
                ? 'Saving preference...'
                : 'Receive supported alerts and updates in the app.',
          ),
          value: _enabled,
          onChanged: _saving ? null : _change,
        ),
      ),
    );
  }
}

class OwnerDevicesScreen extends StatelessWidget {
  const OwnerDevicesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) {
      return const CapabilityStateScreen(
        title: 'Connected Devices',
        message: 'Sign in again to view connected devices.',
        icon: Icons.devices_rounded,
      );
    }
    final stream = FirebaseFirestore.instance
        .collection('users')
        .doc(uid)
        .collection('devices')
        .orderBy('lastSeenAt', descending: true)
        .snapshots();
    return _ProfilePage(
      title: 'Connected Devices',
      subtitle: 'Devices registered to your owner account',
      child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: stream,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting &&
              !snapshot.hasData) {
            return const _LoadingCard();
          }
          if (snapshot.hasError) {
            return const _MessageCard(
              icon: Icons.cloud_off_rounded,
              title: 'Devices could not be loaded',
              message: 'Check your connection and try again.',
            );
          }
          final docs = snapshot.data?.docs ?? const [];
          if (docs.isEmpty) {
            return const _MessageCard(
              icon: Icons.devices_other_rounded,
              title: 'No registered devices',
              message:
                  'No device session records are available for this account.',
            );
          }
          return _DetailCard(
            child: Column(
              children: [
                for (var index = 0; index < docs.length; index++) ...[
                  _DeviceRow(data: docs[index].data()),
                  if (index != docs.length - 1) const Divider(height: 1),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}

class SecurityPrivacyScreen extends StatelessWidget {
  const SecurityPrivacyScreen({
    super.key,
    required this.profile,
  });

  final OwnerProfileModel profile;

  Future<void> _resetPassword(BuildContext context) async {
    final email = FirebaseAuth.instance.currentUser?.email?.trim() ?? '';
    if (email.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No verified email is available.')),
      );
      return;
    }
    try {
      await AuthService.instance.sendPasswordResetEmail(email);
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Password reset email sent.')),
      );
    } catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            friendlyErrorMessage(error, fallback: 'Reset email failed.'),
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return _ProfilePage(
      title: 'Security & Privacy',
      subtitle: 'Review account verification and password access',
      child: Column(
        children: [
          ProfileInformationScreen(
            title: '',
            subtitle: '',
            items: [
              ProfileInformationItem(
                label: 'Email verification',
                value: profile.emailVerified ? 'Verified' : 'Not verified',
                icon: Icons.mark_email_read_rounded,
              ),
              ProfileInformationItem(
                label: 'Phone verification',
                value: profile.phoneVerified ? 'Verified' : 'Not verified',
                icon: Icons.verified_user_rounded,
              ),
            ],
          ).childOnly,
          const SizedBox(height: 14),
          _DetailCard(
            child: ListTile(
              key: const Key('change-password-row'),
              contentPadding: EdgeInsets.zero,
              leading: const _RoundIcon(
                icon: Icons.key_rounded,
                color: Color(0xff16a34a),
              ),
              title: const Text(
                'Change Password',
                style: TextStyle(fontWeight: FontWeight.w900),
              ),
              subtitle: const Text('Send a secure reset link to your email'),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => _resetPassword(context),
            ),
          ),
        ],
      ),
    );
  }
}

extension on ProfileInformationScreen {
  Widget get childOnly => _DetailCard(
        child: Column(
          children: [
            for (var index = 0; index < items.length; index++) ...[
              _InformationRow(item: items[index]),
              if (index != items.length - 1) const Divider(height: 1),
            ],
          ],
        ),
      );
}

class AppInformationScreen extends StatelessWidget {
  const AppInformationScreen({
    super.key,
    required this.title,
    this.changelog = false,
  });

  final String title;
  final bool changelog;

  @override
  Widget build(BuildContext context) {
    return _ProfilePage(
      title: title,
      subtitle: changelog
          ? 'Version information and release notes'
          : 'Application information',
      child: FutureBuilder<PackageInfo>(
        future: PackageInfo.fromPlatform(),
        builder: (context, snapshot) {
          if (!snapshot.hasData) return const _LoadingCard();
          final info = snapshot.data!;
          return _DetailCard(
            child: Column(
              children: [
                const Icon(
                  Icons.local_library_rounded,
                  size: 54,
                  color: Color(0xff6d28d9),
                ),
                const SizedBox(height: 12),
                Text(
                  info.appName,
                  style: const TextStyle(
                    fontSize: 21,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Version ${info.version} (${info.buildNumber})',
                  style: const TextStyle(color: Color(0xff64748b)),
                ),
                if (changelog) ...[
                  const SizedBox(height: 18),
                  const Divider(),
                  const SizedBox(height: 12),
                  const Text(
                    'Release notes are not configured for this installed '
                    'version.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Color(0xff64748b), height: 1.4),
                  ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}

class CapabilityStateScreen extends StatelessWidget {
  const CapabilityStateScreen({
    super.key,
    required this.title,
    required this.message,
    required this.icon,
  });

  final String title;
  final String message;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return _ProfilePage(
      title: title,
      subtitle: 'Account setting',
      child: _MessageCard(
        icon: icon,
        title: 'Not configured',
        message: message,
      ),
    );
  }
}

class _DeviceRow extends StatelessWidget {
  const _DeviceRow({required this.data});

  final Map<String, dynamic> data;

  @override
  Widget build(BuildContext context) {
    String text(dynamic value, String fallback) {
      final result = value?.toString().trim() ?? '';
      return result.isEmpty ? fallback : result;
    }

    final name = text(
      data['deviceName'] ?? data['model'],
      'Registered device',
    );
    final platform = text(data['platform'], 'Platform not recorded');
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: const _RoundIcon(
        icon: Icons.smartphone_rounded,
        color: Color(0xff6d28d9),
      ),
      title: Text(name, style: const TextStyle(fontWeight: FontWeight.w900)),
      subtitle: Text(platform),
    );
  }
}

class _InformationRow extends StatelessWidget {
  const _InformationRow({required this.item});

  final ProfileInformationItem item;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(vertical: 4),
      leading: _RoundIcon(icon: item.icon, color: const Color(0xff6d28d9)),
      title: Text(
        item.label,
        style: const TextStyle(fontWeight: FontWeight.w800),
      ),
      subtitle: Text(item.value),
    );
  }
}

class _ProfilePage extends StatelessWidget {
  const _ProfilePage({
    required this.title,
    required this.subtitle,
    required this.child,
  });

  final String title;
  final String subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xfff7f5fb),
      appBar: AppBar(
        backgroundColor: const Color(0xff6d28d9),
        foregroundColor: Colors.white,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: const TextStyle(fontWeight: FontWeight.w900)),
            if (subtitle.isNotEmpty)
              Text(
                subtitle,
                style: const TextStyle(fontSize: 11, color: Color(0xffede9fe)),
              ),
          ],
        ),
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final horizontal = constraints.maxWidth < 390 ? 14.0 : 20.0;
          return SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(horizontal, 18, horizontal, 32),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 760),
                child: child,
              ),
            ),
          );
        },
      ),
    );
  }
}

class _DetailCard extends StatelessWidget {
  const _DetailCard({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: const Color(0xffeee9f8)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: child,
    );
  }
}

class _RoundIcon extends StatelessWidget {
  const _RoundIcon({required this.icon, required this.color});

  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 42,
      height: 42,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(15),
      ),
      child: Icon(icon, color: color, size: 22),
    );
  }
}

class _LoadingCard extends StatelessWidget {
  const _LoadingCard();

  @override
  Widget build(BuildContext context) {
    return const _DetailCard(
      child: Center(
        child: Padding(
          padding: EdgeInsets.all(28),
          child: CircularProgressIndicator(),
        ),
      ),
    );
  }
}

class _MessageCard extends StatelessWidget {
  const _MessageCard({
    required this.icon,
    required this.title,
    required this.message,
  });

  final IconData icon;
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    return _DetailCard(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 22),
        child: Column(
          children: [
            Icon(icon, size: 48, color: const Color(0xff7c3aed)),
            const SizedBox(height: 12),
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Color(0xff64748b), height: 1.4),
            ),
          ],
        ),
      ),
    );
  }
}
