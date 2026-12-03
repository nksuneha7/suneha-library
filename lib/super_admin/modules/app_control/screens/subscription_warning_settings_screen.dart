import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../controllers/subscription_warning_settings_controller.dart';

class SubscriptionWarningSettingsScreen extends StatefulWidget {
  const SubscriptionWarningSettingsScreen({
    super.key,
    this.controller,
  });

  final SubscriptionWarningSettingsController? controller;

  @override
  State<SubscriptionWarningSettingsScreen> createState() =>
      _SubscriptionWarningSettingsScreenState();
}

class _SubscriptionWarningSettingsScreenState
    extends State<SubscriptionWarningSettingsScreen> {
  static const _presets = [1, 3, 5, 7, 14, 30];

  late final SubscriptionWarningSettingsController _controller;
  late final bool _ownsController;
  late final TextEditingController _daysController;

  @override
  void initState() {
    super.initState();
    _ownsController = widget.controller == null;
    _controller = widget.controller ?? SubscriptionWarningSettingsController();
    _daysController = TextEditingController(text: _controller.draftText);
    _controller.addListener(_handleControllerChanged);
    _controller.start();
  }

  void _handleControllerChanged() {
    if (!mounted) return;
    final nextText = _controller.draftText;
    if (_daysController.text != nextText) {
      _daysController.value = TextEditingValue(
        text: nextText,
        selection: TextSelection.collapsed(offset: nextText.length),
      );
    }
    setState(() {});
  }

  @override
  void dispose() {
    _controller.removeListener(_handleControllerChanged);
    _daysController.dispose();
    if (_ownsController) _controller.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    try {
      await _controller.save();
      if (!mounted || _controller.saveError != null) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Expiry warning setting saved.')),
      );
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xfff4f9ff),
      body: SafeArea(
        bottom: false,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final horizontalPadding = constraints.maxWidth < 390 ? 16.0 : 22.0;
            return SingleChildScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: EdgeInsets.fromLTRB(
                horizontalPadding,
                18,
                horizontalPadding,
                120,
              ),
              child: Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 920),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const _SettingsHeader(),
                      const SizedBox(height: 16),
                      if (_controller.isLoading)
                        const _LoadingCard()
                      else if (_controller.loadError != null)
                        _ErrorCard(
                          message: _controller.loadError!,
                          onRetry: _controller.retry,
                        )
                      else ...[
                        _CurrentSettingCard(controller: _controller),
                        const SizedBox(height: 16),
                        _WarningControlsCard(
                          controller: _controller,
                          daysController: _daysController,
                          presets: _presets,
                        ),
                        const SizedBox(height: 16),
                        _PreviewCard(
                          days: _controller.draftDays ?? _controller.savedDays,
                        ),
                        if (_controller.saveError != null) ...[
                          const SizedBox(height: 16),
                          _ErrorCard(
                            message: _controller.saveError!,
                            onRetry: _controller.canSave ? _save : null,
                          ),
                        ],
                        const SizedBox(height: 18),
                        _Actions(
                          controller: _controller,
                          onSave: _save,
                        ),
                      ],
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

class _SettingsHeader extends StatelessWidget {
  const _SettingsHeader();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xffede9fe), Color(0xffeff6ff)],
        ),
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: const Color(0xffddd6fe)),
      ),
      child: const Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _HeaderIcon(),
          SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Expiry Warning Settings',
                  style: TextStyle(
                    color: Color(0xff1e1b4b),
                    fontSize: 25,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                SizedBox(height: 6),
                Text(
                  'Choose how many days before expiry library owners see a subscription reminder.',
                  style: TextStyle(
                    color: Color(0xff5b5b7a),
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    height: 1.4,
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

class _HeaderIcon extends StatelessWidget {
  const _HeaderIcon();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 52,
      height: 52,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
      ),
      child: const Icon(
        Icons.notifications_active_outlined,
        color: Color(0xff6d28d9),
        size: 28,
      ),
    );
  }
}

class _CurrentSettingCard extends StatelessWidget {
  const _CurrentSettingCard({required this.controller});

  final SubscriptionWarningSettingsController controller;

  @override
  Widget build(BuildContext context) {
    final days = controller.savedDays;
    final source = controller.usesFallback ? 'Default fallback' : 'Saved';
    final updatedAt = controller.updatedAt;
    final updatedText = updatedAt == null
        ? 'No server update time available'
        : 'Last updated ${_formatDate(updatedAt)}';

    return _Card(
      child: Wrap(
        spacing: 18,
        runSpacing: 14,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 610),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Current warning period',
                  style: TextStyle(
                    color: Color(0xff64748b),
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Warnings begin $days ${days == 1 ? 'day' : 'days'} before expiry',
                  style: const TextStyle(
                    color: Color(0xff0f172a),
                    fontSize: 20,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  updatedText,
                  style: const TextStyle(
                    color: Color(0xff64748b),
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          Chip(
            avatar: Icon(
              controller.usesFallback
                  ? Icons.settings_backup_restore_rounded
                  : Icons.cloud_done_rounded,
              size: 18,
            ),
            label: Text(source),
          ),
        ],
      ),
    );
  }
}

class _WarningControlsCard extends StatelessWidget {
  const _WarningControlsCard({
    required this.controller,
    required this.daysController,
    required this.presets,
  });

  final SubscriptionWarningSettingsController controller;
  final TextEditingController daysController;
  final List<int> presets;

  @override
  Widget build(BuildContext context) {
    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Warning period',
            style: TextStyle(
              color: Color(0xff0f172a),
              fontSize: 18,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 5),
          const Text(
            'Select a preset or enter a whole number from 1 to 30.',
            style: TextStyle(
              color: Color(0xff64748b),
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 9,
            runSpacing: 9,
            children: [
              for (final days in presets)
                ChoiceChip(
                  key: Key('warning-preset-$days'),
                  label: Text('$days ${days == 1 ? 'day' : 'days'}'),
                  selected: controller.draftDays == days,
                  onSelected: (_) => controller.selectPreset(days),
                ),
            ],
          ),
          const SizedBox(height: 16),
          TextField(
            key: const Key('warning-days-input'),
            controller: daysController,
            keyboardType: TextInputType.number,
            textInputAction: TextInputAction.done,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            onChanged: controller.setDraftText,
            decoration: InputDecoration(
              labelText: 'Custom warning days',
              helperText: 'Allowed range: 1–30 days',
              errorText: controller.validationError,
              prefixIcon: const Icon(Icons.schedule_outlined),
              suffixText: controller.draftDays == 1 ? 'day' : 'days',
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PreviewCard extends StatelessWidget {
  const _PreviewCard({required this.days});

  final int days;

  @override
  Widget build(BuildContext context) {
    final previewDays = days.clamp(1, 30);
    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Owner preview',
            style: TextStyle(
              color: Color(0xff0f172a),
              fontSize: 18,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 5),
          const Text(
            'Preview only. This does not alter any subscription.',
            style: TextStyle(
              color: Color(0xff64748b),
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 14),
          _PreviewMessage(
            text: previewDays == 1
                ? 'Your plan expires in 1 day.'
                : 'Your plan expires in $previewDays days.',
            expired: false,
          ),
          const SizedBox(height: 10),
          const _PreviewMessage(
            text: 'Your plan has expired.',
            expired: true,
          ),
        ],
      ),
    );
  }
}

class _PreviewMessage extends StatelessWidget {
  const _PreviewMessage({
    required this.text,
    required this.expired,
  });

  final String text;
  final bool expired;

  @override
  Widget build(BuildContext context) {
    final color = expired ? const Color(0xffdc2626) : const Color(0xffd97706);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: expired ? const Color(0xfffff1f2) : const Color(0xfffffbeb),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        children: [
          Icon(
            expired ? Icons.event_busy_rounded : Icons.schedule_rounded,
            color: color,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: TextStyle(color: color, fontWeight: FontWeight.w900),
            ),
          ),
        ],
      ),
    );
  }
}

class _Actions extends StatelessWidget {
  const _Actions({
    required this.controller,
    required this.onSave,
  });

  final SubscriptionWarningSettingsController controller;
  final VoidCallback onSave;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final stack = constraints.maxWidth < 480;
        final save = FilledButton.icon(
          key: const Key('save-warning-days'),
          onPressed: controller.canSave ? onSave : null,
          icon: controller.isSaving
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : const Icon(Icons.save_rounded),
          label: Text(controller.isSaving ? 'Saving…' : 'Save changes'),
        );
        final reset = OutlinedButton.icon(
          key: const Key('reset-warning-days'),
          onPressed: controller.isSaving ? null : controller.resetToDefault,
          icon: const Icon(Icons.restart_alt_rounded),
          label: const Text('Reset to default'),
        );
        final indicator = AnimatedSwitcher(
          duration: const Duration(milliseconds: 180),
          child: controller.hasUnsavedChanges
              ? const Text(
                  'Unsaved changes',
                  key: Key('warning-unsaved'),
                  style: TextStyle(
                    color: Color(0xffb45309),
                    fontWeight: FontWeight.w800,
                  ),
                )
              : const Text(
                  'All changes saved',
                  key: Key('warning-saved'),
                  style: TextStyle(
                    color: Color(0xff15803d),
                    fontWeight: FontWeight.w800,
                  ),
                ),
        );

        if (stack) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              indicator,
              const SizedBox(height: 12),
              save,
              const SizedBox(height: 10),
              reset,
            ],
          );
        }
        return Row(
          children: [
            Expanded(child: indicator),
            reset,
            const SizedBox(width: 10),
            save,
          ],
        );
      },
    );
  }
}

class _LoadingCard extends StatelessWidget {
  const _LoadingCard();

  @override
  Widget build(BuildContext context) {
    return const _Card(
      child: Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: CircularProgressIndicator(),
        ),
      ),
    );
  }
}

class _ErrorCard extends StatelessWidget {
  const _ErrorCard({
    required this.message,
    this.onRetry,
  });

  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return _Card(
      child: Row(
        children: [
          const Icon(Icons.error_outline_rounded, color: Color(0xffdc2626)),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(
                color: Color(0xff991b1b),
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          if (onRetry != null)
            TextButton(onPressed: onRetry, child: const Text('Retry')),
        ],
      ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: const Color(0xffe2e8f0)),
        boxShadow: [
          BoxShadow(
            blurRadius: 18,
            offset: const Offset(0, 8),
            color: Colors.black.withValues(alpha: 0.05),
          ),
        ],
      ),
      child: child,
    );
  }
}

String _formatDate(DateTime value) {
  final local = value.toLocal();
  String two(int number) => number.toString().padLeft(2, '0');
  return '${two(local.day)}/${two(local.month)}/${local.year} '
      '${two(local.hour)}:${two(local.minute)}';
}
