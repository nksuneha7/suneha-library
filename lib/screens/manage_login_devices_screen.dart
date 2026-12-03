import 'package:flutter/material.dart';

import '../services/device_registration_service.dart';

class ManageLoginDevicesScreen extends StatefulWidget {
  const ManageLoginDevicesScreen({
    super.key,
    required this.loadDevices,
    required this.removeDevice,
    required this.retryRegistration,
    required this.cancelLogin,
    required this.onVerified,
  });

  final Future<List<Map<String, dynamic>>> Function() loadDevices;
  final Future<Map<String, dynamic>> Function(String deviceId) removeDevice;
  final Future<Map<String, dynamic>> Function() retryRegistration;
  final Future<void> Function() cancelLogin;
  final VoidCallback onVerified;

  @override
  State<ManageLoginDevicesScreen> createState() =>
      _ManageLoginDevicesScreenState();
}

class _ManageLoginDevicesScreenState extends State<ManageLoginDevicesScreen> {
  List<Map<String, dynamic>> _devices = const [];
  bool _loading = true;
  bool _cancelling = false;
  bool _cancelled = false;
  String? _removingDeviceId;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadDevices();
  }

  Future<void> _loadDevices() async {
    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final devices = await widget.loadDevices();
      if (!mounted || _cancelled) return;
      setState(() => _devices = devices);
    } catch (error) {
      if (!mounted || _cancelled) return;
      setState(() => _error = _messageFor(error));
    } finally {
      if (mounted && !_cancelled) setState(() => _loading = false);
    }
  }

  Future<void> _cancel() async {
    if (_cancelling || _cancelled) return;
    setState(() {
      _cancelling = true;
      _cancelled = true;
      _error = null;
    });
    try {
      await widget.cancelLogin();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _cancelling = false;
        _cancelled = false;
        _error = _messageFor(error);
      });
    }
  }

  Future<void> _confirmRemove(Map<String, dynamic> device) async {
    if (_removingDeviceId != null || _cancelling || _cancelled) return;
    final deviceId = (device['deviceId'] ?? '').toString().trim();
    if (deviceId.isEmpty) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Remove this device?'),
        content: Text(
          'Remove ${_deviceName(device)} from your registered devices?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Keep Device'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Remove Device'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted || _cancelled) return;

    setState(() {
      _removingDeviceId = deviceId;
      _error = null;
    });
    try {
      await widget.removeDevice(deviceId);
      if (_cancelled) return;
      await widget.retryRegistration();
      if (!mounted || _cancelled) return;
      widget.onVerified();
      } catch (error) {
      if (!mounted || _cancelled) return;
      final limitReached =
          error is DeviceRegistrationException && error.isLimitReached;
      setState(() {
        _error = limitReached
            ? 'The device limit is still full. Remove another device to continue.'
            : _messageFor(error);
      });
      await _refreshAfterFailure();
    } finally {
      if (mounted && !_cancelled) {
        setState(() => _removingDeviceId = null);
      }
    }
  }

  Future<void> _refreshAfterFailure() async {
    try {
      final devices = await widget.loadDevices();
      if (!mounted || _cancelled) return;
      setState(() => _devices = devices);
    } catch (_) {
      // Keep the current safe list and the primary removal/retry error.
    }
  }

  String _messageFor(Object error) {
    if (error is DeviceRegistrationException) return error.message;
    return 'Device management failed. Please check your connection and try again.';
  }

  String _deviceName(Map<String, dynamic> device) {
    final name = (device['deviceName'] ?? '').toString().trim();
    if (name.isNotEmpty) return name;
    final fallback = [
      (device['manufacturer'] ?? '').toString().trim(),
      (device['model'] ?? '').toString().trim(),
    ].where((value) => value.isNotEmpty).join(' ');
    if (fallback.isNotEmpty) return fallback;
    final platform = (device['platform'] ?? '').toString().trim();
    return platform.isEmpty ? 'Registered device' : platform;
  }

  String _lastActive(Map<String, dynamic> device) {
    final millis = device['lastSeenAtMillis'];
    if (millis is! num || millis <= 0) return 'Last active: Not available';
    final date = DateTime.fromMillisecondsSinceEpoch(millis.toInt()).toLocal();
    String twoDigits(int value) => value.toString().padLeft(2, '0');
    return 'Last active: ${twoDigits(date.day)}/${twoDigits(date.month)}/${date.year} '
        '${twoDigits(date.hour)}:${twoDigits(date.minute)}';
  }

  @override
Widget build(BuildContext context) {
  const primary = Color(0xFF6750A4);
  const primaryDark = Color(0xFF4F378B);
  const background = Color(0xFFF7F8FC);
  const textPrimary = Color(0xFF1D1B20);
  const textSecondary = Color(0xFF667085);

  return PopScope(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) _cancel();
    },
    child: Scaffold(
      backgroundColor: background,
      appBar: AppBar(
        automaticallyImplyLeading: false,
        elevation: 0,
        scrolledUnderElevation: 0,
        backgroundColor: background,
        surfaceTintColor: Colors.transparent,
        titleSpacing: 20,
        title: const Text(
          'Manage Devices',
          style: TextStyle(
            color: textPrimary,
            fontSize: 20,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
              children: [
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [
                        Color(0xFF6750A4),
                        Color(0xFF7C67B7),
                      ],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(24),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x1A6750A4),
                        blurRadius: 22,
                        offset: Offset(0, 10),
                      ),
                    ],
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 52,
                        height: 52,
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: const Icon(
                          Icons.devices_rounded,
                          color: Colors.white,
                          size: 28,
                        ),
                      ),
                      const SizedBox(width: 16),
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Device Limit Reached',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 22,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            SizedBox(height: 7),
                            Text(
                              'Your current plan has reached its device limit. Remove one registered device to continue.',
                              style: TextStyle(
                                color: Color(0xFFF2EEFA),
                                fontSize: 14,
                                height: 1.45,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 16),

                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF0ECF8),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: const Color(0xFFE2D9F3),
                    ),
                  ),
                  child: const Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.info_outline_rounded,
                        color: primary,
                        size: 21,
                      ),
                      SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Removing a device frees one slot. That device will lose access when the app is opened or resumed again.',
                          style: TextStyle(
                            color: primaryDark,
                            fontSize: 13,
                            height: 1.4,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                if (_error != null) ...[
                  const SizedBox(height: 14),
                  Container(
                    key: const Key('manage-devices-error'),
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFF1F2),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: const Color(0xFFFECACA),
                      ),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(
                          Icons.error_outline_rounded,
                          color: Color(0xFFDC2626),
                          size: 21,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            _error!,
                            style: const TextStyle(
                              color: Color(0xFFB42318),
                              height: 1.4,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],

                const SizedBox(height: 22),

                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Registered devices',
                        style: TextStyle(
                          color: textPrimary,
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (!_loading)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF0ECF8),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          '${_devices.length} device${_devices.length == 1 ? '' : 's'}',
                          style: const TextStyle(
                            color: primary,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                  ],
                ),

                const SizedBox(height: 12),

                if (_loading)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 40),
                    child: Center(
                      child: CircularProgressIndicator(
                        color: primary,
                      ),
                    ),
                  )
                else if (_devices.isEmpty)
                  Container(
                    padding: const EdgeInsets.all(24),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: const Color(0xFFE7E9F0),
                      ),
                    ),
                    child: const Column(
                      children: [
                        Icon(
                          Icons.devices_other_rounded,
                          size: 40,
                          color: Color(0xFF98A2B3),
                        ),
                        SizedBox(height: 12),
                        Text(
                          'No registered devices found',
                          style: TextStyle(
                            color: textPrimary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        SizedBox(height: 5),
                        Text(
                          'Refresh the list and try again.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: textSecondary,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  )
                else
                  for (final device in _devices)
                    _DeviceCard(
                      device: device,
                      name: _deviceName(device),
                      lastActive: _lastActive(device),
                      removing: _removingDeviceId ==
                          (device['deviceId'] ?? '').toString(),
                      enabled:
                          _removingDeviceId == null && !_cancelling,
                      onRemove: () => _confirmRemove(device),
                    ),

                const SizedBox(height: 8),

                SizedBox(
                  height: 50,
                  child: OutlinedButton.icon(
                    key: const Key('manage-devices-refresh'),
                    onPressed:
                        !_loading &&
                                _removingDeviceId == null &&
                                !_cancelling
                            ? _loadDevices
                            : null,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: primary,
                      side: const BorderSide(
                        color: Color(0xFFD7CFE8),
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    icon: const Icon(Icons.refresh_rounded),
                    label: const Text(
                      'Refresh Devices',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),

                const SizedBox(height: 8),

                TextButton(
                  key: const Key('manage-devices-cancel'),
                  onPressed: _cancelling ? null : _cancel,
                  style: TextButton.styleFrom(
                    foregroundColor: textSecondary,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  child: _cancelling
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                          ),
                        )
                      : const Text(
                          'Cancel and return to Login',
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
}

class _DeviceCard extends StatelessWidget {
  const _DeviceCard({
    required this.device,
    required this.name,
    required this.lastActive,
    required this.removing,
    required this.enabled,
    required this.onRemove,
  });

  final Map<String, dynamic> device;
  final String name;
  final String lastActive;
  final bool removing;
  final bool enabled;
  final VoidCallback onRemove;

  @override
Widget build(BuildContext context) {
  const primary = Color(0xFF6750A4);
  const textPrimary = Color(0xFF1D1B20);
  const textSecondary = Color(0xFF667085);

  final deviceId = (device['deviceId'] ?? '').toString();
  final platform = (device['platform'] ?? '').toString().trim();
  final appVersion = (device['appVersion'] ?? '').toString().trim();

  final isWeb = platform.toLowerCase().contains('web');

  return Container(
    margin: const EdgeInsets.only(bottom: 12),
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(20),
      border: Border.all(
        color: const Color(0xFFE7E9F0),
      ),
      boxShadow: const [
        BoxShadow(
          color: Color(0x0D101828),
          blurRadius: 12,
          offset: Offset(0, 4),
        ),
      ],
    ),
    child: Column(
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                color: const Color(0xFFF0ECF8),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(
                isWeb
                    ? Icons.language_rounded
                    : Icons.smartphone_rounded,
                color: primary,
                size: 23,
              ),
            ),

            const SizedBox(width: 13),

            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: textPrimary,
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    [
                      if (platform.isNotEmpty) platform,
                      if (appVersion.isNotEmpty) 'App $appVersion',
                    ].join(' • '),
                    style: const TextStyle(
                      color: textSecondary,
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Row(
                    children: [
                      const Icon(
                        Icons.schedule_rounded,
                        size: 15,
                        color: Color(0xFF98A2B3),
                      ),
                      const SizedBox(width: 5),
                      Expanded(
                        child: Text(
                          lastActive,
                          style: const TextStyle(
                            color: Color(0xFF7A8494),
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),

        const SizedBox(height: 16),

        SizedBox(
          width: double.infinity,
          height: 44,
          child: FilledButton.icon(
            key: Key('remove-device-$deviceId'),
            onPressed: enabled ? onRemove : null,
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFFFECEC),
              foregroundColor: const Color(0xFFB42318),
              disabledBackgroundColor: const Color(0xFFF2F4F7),
              disabledForegroundColor: const Color(0xFF98A2B3),
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(13),
              ),
            ),
            icon: removing
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                    ),
                  )
                : const Icon(
                    Icons.delete_outline_rounded,
                    size: 20,
                  ),
            label: Text(
              removing ? 'Removing...' : 'Remove Device',
              style: const TextStyle(
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
      ],
    ),
  );
}
}
