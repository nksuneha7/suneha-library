import 'package:flutter/material.dart';

import '../../services/friendly_error_message.dart';
import 'owner_profile_model.dart';
import 'owner_profile_repository.dart';

class AppControlScreen extends StatelessWidget {
  const AppControlScreen({
    super.key,
    required this.profile,
    required this.profileStream,
    required this.repository,
  });

  final OwnerProfileModel profile;
  final Stream<OwnerProfileModel>? profileStream;
  final OwnerProfileActions repository;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xfff7f5fb),
      appBar: AppBar(
        backgroundColor: const Color(0xff6d28d9),
        foregroundColor: Colors.white,
        title: const Text(
          'App Control',
          style: TextStyle(fontWeight: FontWeight.w900),
        ),
      ),
      body: StreamBuilder<OwnerProfileModel>(
        stream: profileStream,
        initialData: profile,
        builder: (context, snapshot) {
          final currentProfile = snapshot.data ?? profile;
          return ListView(
            padding: const EdgeInsets.all(18),
            children: [
              const Text(
                'PAYMENT CONTROLS',
                style: TextStyle(
                  color: Color(0xff6d28d9),
                  fontSize: 12,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 9),
              Container(
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(color: const Color(0xffeee9f8)),
                ),
                child: Column(
                  children: [
                    _AppControlSwitch(
                      key: const Key('app-control-wallet-auto-pay'),
                      title: 'Auto-pay fees from wallet',
                      subtitle: 'Automatically use wallet balance on future '
                          'due-date billing cycles.',
                      value: currentProfile.walletAutoPayEnabled,
                      onChanged: repository.updateWalletAutoPay,
                    ),
                    const Divider(height: 1, indent: 16, endIndent: 16),
                    _AppControlSwitch(
                      key: const Key('app-control-show-fee-receipt'),
                      title: 'Show receipt after fee payment',
                      subtitle: 'Show the receipt in the same payment dialog '
                          'after a successful manual payment.',
                      value: currentProfile.showFeeReceiptAfterPayment,
                      onChanged: repository.updateShowFeeReceiptAfterPayment,
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _AppControlSwitch extends StatefulWidget {
  const _AppControlSwitch({
    super.key,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final String subtitle;
  final bool value;
  final Future<void> Function(bool value) onChanged;

  @override
  State<_AppControlSwitch> createState() => _AppControlSwitchState();
}

class _AppControlSwitchState extends State<_AppControlSwitch> {
  late bool _value = widget.value;
  bool _saving = false;

  @override
  void didUpdateWidget(covariant _AppControlSwitch oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_saving && oldWidget.value != widget.value) {
      _value = widget.value;
    }
  }

  Future<void> _update(bool value) async {
    if (_saving) return;
    final previous = _value;
    setState(() {
      _value = value;
      _saving = true;
    });
    try {
      await widget.onChanged(value);
    } catch (error) {
      if (!mounted) return;
      setState(() => _value = previous);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            friendlyErrorMessage(
              error,
              fallback: 'App control could not be updated.',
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
    return SwitchListTile.adaptive(
      value: _value,
      onChanged: _saving ? null : _update,
      title: Text(
        widget.title,
        style: const TextStyle(fontWeight: FontWeight.w900),
      ),
      subtitle: Text(widget.subtitle),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
    );
  }
}
