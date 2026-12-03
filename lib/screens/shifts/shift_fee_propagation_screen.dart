import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../../models/shift_fee_models.dart';
import '../../services/friendly_error_message.dart';
import '../../services/shift_fee_service.dart';
import 'shift_student_selector_screen.dart';

class ShiftFeePropagationScreen extends StatefulWidget {
  const ShiftFeePropagationScreen({
    super.key,
    required this.shiftId,
    required this.shiftName,
    required this.startTime,
    required this.endTime,
    required this.oldDefaultMonthlyFee,
    required this.newDefaultMonthlyFee,
    required this.newDefaultBillingCycleDays,
    this.service,
  });

  final String shiftId;
  final String shiftName;
  final String startTime;
  final String endTime;
  final double? oldDefaultMonthlyFee;
  final double newDefaultMonthlyFee;
  final int newDefaultBillingCycleDays;
  final ShiftFeeDataSource? service;

  @override
  State<ShiftFeePropagationScreen> createState() =>
      _ShiftFeePropagationScreenState();
}

class _ShiftFeePropagationScreenState extends State<ShiftFeePropagationScreen> {
  late final String _operationId;
  List<ShiftFeeStudent> _students = const <ShiftFeeStudent>[];
  Set<String> _manualIds = <String>{};
  bool _includeDefault = false;
  bool _includeCustom = false;
  bool _manualEnabled = false;
  bool _futureOnlyConfirmed = false;
  bool _loading = true;
  bool _saving = false;
  bool _previewStale = true;
  bool _reviewing = false;
  String? _saveError;
  ShiftStudentLoadFailure? _loadFailure;

  ShiftFeeDataSource get _service => widget.service ?? ShiftFeeService.instance;

  ShiftFeeSelection get _selection => ShiftFeeSelection(
        includeDefaultFeeStudents: _includeDefault,
        includeCustomFeeStudents: _includeCustom,
        manuallySelectedStudentIds:
            _manualEnabled ? _manualIds : const <String>{},
        futureOnlyConfirmed: _futureOnlyConfirmed,
      );

  ShiftFeePreview get _preview => buildShiftFeePreview(
        students: _students,
        oldShiftDefaultFee: widget.oldDefaultMonthlyFee,
        selection: _selection,
      );

  bool get _hasAffectedExisting => _preview.uniqueAffectedCount > 0;

  bool get _hasAnyOptionSelection =>
      _includeDefault ||
      _includeCustom ||
      _manualEnabled ||
      _manualIds.isNotEmpty;

  bool get _canApply {
    if (_loading || _saving || _previewStale || _loadFailure != null) {
      return false;
    }
    return _hasAffectedExisting || _futureOnlyConfirmed;
  }

  String get _actionLabel {
    if (_saving) return 'Updating fee...';
    final count = _preview.uniqueAffectedCount;
    if (count > 0) {
      final noun = count == 1 ? 'Student' : 'Students';
      return _reviewing ? 'Update Fee for $count $noun' : 'Review $count $noun';
    }
    if (_futureOnlyConfirmed) return 'Update shift default';
    return 'Select students or choose future students only';
  }

  @override
  void initState() {
    super.initState();
    _operationId = _service.createOperationId(widget.shiftId);
    _loadPreview();
  }

  Future<void> _loadPreview() async {
    setState(() {
      _loading = true;
      _previewStale = true;
      _loadFailure = null;
    });
    try {
      final students = await _service.loadAllEligibleStudents(
        shiftId: widget.shiftId,
        source: Source.server,
      );
      if (!mounted) return;
      final eligibleIds = students.map((student) => student.id).toSet();
      setState(() {
        _students = students;
        _manualIds = _manualIds.intersection(eligibleIds);
        _loading = false;
        _previewStale = false;
      });
    } catch (error, stackTrace) {
      reportShiftStudentLoadFailure(
        error,
        stackTrace,
        screenName: 'update_shift_fee',
      );
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadFailure = presentShiftStudentLoadFailure(error);
      });
    }
  }

  void _selectionChanged(VoidCallback mutation) {
    setState(() {
      mutation();
      _reviewing = false;
      if (_preview.uniqueAffectedCount > 0) {
        _futureOnlyConfirmed = false;
      }
    });
  }

  Future<void> _openManualSelector() async {
    final selected = await Navigator.push<Set<String>>(
      context,
      MaterialPageRoute(
        builder: (_) => ShiftStudentSelectorScreen(
          shiftId: widget.shiftId,
          oldShiftDefaultFee: widget.oldDefaultMonthlyFee,
          initiallySelectedIds: _manualIds,
          service: widget.service,
        ),
      ),
    );
    if (!mounted || selected == null) return;
    _selectionChanged(() {
      _manualIds = Set<String>.of(selected);
      _manualEnabled = selected.isNotEmpty;
    });
  }

  Future<void> _apply() async {
    if (!_canApply) return;
    setState(() {
      _saving = true;
      _saveError = null;
    });
    final preview = _preview;
    try {
      final result = await _service.applyShiftFeeChange(
        operationId: _operationId,
        shiftId: widget.shiftId,
        shiftName: widget.shiftName,
        startTime: widget.startTime,
        endTime: widget.endTime,
        expectedOldDefaultFee: widget.oldDefaultMonthlyFee,
        newDefaultFee: widget.newDefaultMonthlyFee,
        newDefaultBillingCycleDays: widget.newDefaultBillingCycleDays,
        selection: _selection,
        previewSignature: preview.signature,
      );
      if (!mounted) return;
      Navigator.pop(context, result);
    } on ShiftFeePreviewStaleException {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _previewStale = true;
        _saveError =
            'The student list changed. Review the refreshed summary and try again.';
      });
      await _loadPreview();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _saveError = friendlyErrorMessage(
          error,
          fallback: 'Shift fee update failed. Please try again.',
        );
      });
    }
  }

  void _clearSelection() {
    setState(() {
      _includeDefault = false;
      _includeCustom = false;
      _manualEnabled = false;
      _manualIds.clear();
      _futureOnlyConfirmed = false;
      _reviewing = false;
    });
  }

  void _continueOrApply() {
    if (!_canApply) return;
    if (_hasAffectedExisting && !_reviewing) {
      setState(() => _reviewing = true);
      return;
    }
    _apply();
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final horizontal = media.size.width >= 720 ? 24.0 : 14.0;
    final preview = _preview;
    final hasOldDefault = widget.oldDefaultMonthlyFee != null;

    return Scaffold(
      backgroundColor: const Color(0xfff4f7fb),
      body: Column(
        children: [
          _PremiumHeader(
            shiftName: widget.shiftName,
            onBack: () => Navigator.maybePop(context),
          ),
          Expanded(
            child: SafeArea(
              top: false,
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 860),
                  child: ListView(
                    key: const Key('shift-fee-scroll'),
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    padding:
                        EdgeInsets.fromLTRB(horizontal, 14, horizontal, 24),
                    children: [
                      _CompactFeeSummary(
                        oldFee: widget.oldDefaultMonthlyFee,
                        newFee: widget.newDefaultMonthlyFee,
                      ),
                      const SizedBox(height: 10),
                      _StatusBanner(
                        key: const Key('future-students-banner'),
                        icon: Icons.check_circle_rounded,
                        color: const Color(0xff15803d),
                        background: const Color(0xfff0fdf4),
                        title: 'New students',
                        message:
                            '${_formatFee(widget.newDefaultMonthlyFee)} will be '
                            'automatically used for future students in this shift.',
                      ),
                      if (!hasOldDefault) ...[
                        const SizedBox(height: 10),
                        const _StatusBanner(
                          key: Key('legacy-shift-warning'),
                          icon: Icons.info_outline_rounded,
                          color: Color(0xffb45309),
                          background: Color(0xfffffbeb),
                          title: 'Previous default fee is not configured',
                          message:
                              'Default and custom students cannot be identified '
                              'automatically. You can still select students manually, '
                              'or apply the new fee only to future students.',
                        ),
                      ],
                      const SizedBox(height: 16),
                      if (_loading)
                        const _LoadingStudents()
                      else if (_loadFailure != null)
                        _StudentLoadError(
                          failure: _loadFailure!,
                          onRetry: _loadPreview,
                          onBack: () => Navigator.maybePop(context),
                        )
                      else ...[
                        Text(
                          'Apply to existing students',
                          style:
                              Theme.of(context).textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.w800,
                                  ),
                        ),
                        const SizedBox(height: 8),
                        _CompactOptionRow(
                          key: const Key('default-fee-group'),
                          icon: Icons.account_balance_wallet_outlined,
                          selected: _includeDefault,
                          enabled: hasOldDefault,
                          title: 'Using default fee',
                          subtitle: hasOldDefault
                              ? 'Students following the current shift fee'
                              : 'Unavailable until a previous default fee exists',
                          trailing: hasOldDefault
                              ? '${preview.defaultFeeStudentCount}'
                              : 'Unavailable',
                          onChanged: (value) => _selectionChanged(
                            () => _includeDefault = value,
                          ),
                        ),
                        const SizedBox(height: 7),
                        _CompactOptionRow(
                          key: const Key('custom-fee-group'),
                          icon: Icons.local_offer_outlined,
                          selected: _includeCustom,
                          enabled: hasOldDefault,
                          title: 'Custom or discounted',
                          subtitle: hasOldDefault
                              ? 'Students with a different fee'
                              : 'Unavailable until a previous default fee exists',
                          trailing: hasOldDefault
                              ? '${preview.customFeeStudentCount}'
                              : 'Unavailable',
                          warning: _includeCustom,
                          onChanged: (value) => _selectionChanged(
                            () => _includeCustom = value,
                          ),
                        ),
                        const SizedBox(height: 7),
                        _CompactOptionRow(
                          key: const Key('manual-fee-selection'),
                          icon: Icons.person_search_rounded,
                          selected: _manualEnabled || _manualIds.isNotEmpty,
                          enabled: true,
                          title: 'Select students manually',
                          subtitle: 'Choose one or more specific students',
                          trailing: '${_manualIds.length}',
                          showChevron: true,
                          onTap: _openManualSelector,
                          onChanged: (value) {
                            if (value) {
                              _openManualSelector();
                            } else {
                              _selectionChanged(() {
                                _manualEnabled = false;
                                _manualIds.clear();
                              });
                            }
                          },
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          children: [
                            OutlinedButton.icon(
                              key: const Key('select-all-existing'),
                              onPressed: hasOldDefault && _students.isNotEmpty
                                  ? () => _selectionChanged(() {
                                        _includeDefault = true;
                                        _includeCustom = true;
                                      })
                                  : null,
                              icon:
                                  const Icon(Icons.done_all_rounded, size: 18),
                              label: const Text('Select all'),
                            ),
                            TextButton.icon(
                              key: const Key('clear-all-existing'),
                              onPressed:
                                  _hasAnyOptionSelection || _futureOnlyConfirmed
                                      ? _clearSelection
                                      : null,
                              icon: const Icon(Icons.clear_rounded, size: 18),
                              label: const Text('Clear'),
                            ),
                          ],
                        ),
                        if (!_hasAffectedExisting)
                          _FutureOnlyControl(
                            value: _futureOnlyConfirmed,
                            onChanged: (value) => setState(() {
                              _futureOnlyConfirmed = value;
                              _reviewing = false;
                            }),
                          ),
                        const SizedBox(height: 8),
                        _UpdateSummary(
                          preview: preview,
                          reviewing: _reviewing,
                        ),
                      ],
                      if (_saveError != null) ...[
                        const SizedBox(height: 10),
                        _SaveError(
                          message: _saveError!,
                          onRetry: _apply,
                          onBack: () => Navigator.maybePop(context),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: _StickyAction(
        enabled: _canApply,
        saving: _saving,
        finalAction: _reviewing || _futureOnlyConfirmed,
        label: _actionLabel,
        onPressed: _continueOrApply,
      ),
    );
  }
}

String _formatFee(double value) => '\u20b9${value.toStringAsFixed(0)}';

class _PremiumHeader extends StatelessWidget {
  const _PremiumHeader({
    required this.shiftName,
    required this.onBack,
  });

  final String shiftName;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('shift-fee-premium-header'),
      width: double.infinity,
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xff123b8f), Color(0xff2563eb), Color(0xff38bdf8)],
        ),
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(30)),
        boxShadow: [
          BoxShadow(
            color: Color(0x332563eb),
            blurRadius: 22,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 7, 16, 22),
          child: Row(
            children: [
              IconButton(
                key: const Key('shift-fee-back'),
                tooltip: 'Back',
                onPressed: onBack,
                color: Colors.white,
                icon: const Icon(Icons.arrow_back_rounded),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Update Shift Fee',
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                            color: Colors.white,
                            fontWeight: FontWeight.w800,
                          ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      shiftName.trim().isEmpty ? 'Selected shift' : shiftName,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: Colors.white.withValues(alpha: .86),
                            fontWeight: FontWeight.w500,
                          ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: .15),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: .22),
                  ),
                ),
                child: const Padding(
                  padding: EdgeInsets.all(10),
                  child: Icon(
                    Icons.currency_rupee_rounded,
                    color: Colors.white,
                    size: 22,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CompactFeeSummary extends StatelessWidget {
  const _CompactFeeSummary({
    required this.oldFee,
    required this.newFee,
  });

  final double? oldFee;
  final double newFee;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Card(
      margin: EdgeInsets.zero,
      elevation: 0.8,
      shadowColor: const Color(0x1a0f172a),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: colors.outlineVariant.withValues(alpha: .7)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: _FeeValue(
                label: 'Current Default Fee',
                value: oldFee == null ? 'Not configured' : _formatFee(oldFee!),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: colors.surfaceContainerHighest,
                  shape: BoxShape.circle,
                ),
                child: Padding(
                  padding: const EdgeInsets.all(6),
                  child: Icon(
                    Icons.arrow_forward_rounded,
                    size: 17,
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
            ),
            Expanded(
              child: _FeeValue(
                label: 'New Default Fee',
                value: _formatFee(newFee),
                emphasized: true,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FeeValue extends StatelessWidget {
  const _FeeValue({
    required this.label,
    required this.value,
    this.emphasized = false,
  });

  final String label;
  final String value;
  final bool emphasized;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: emphasized
            ? const Color(0xffeff6ff)
            : colors.surfaceContainerHighest.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: emphasized
              ? const Color(0xffbfdbfe)
              : colors.outlineVariant.withValues(alpha: .55),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: colors.onSurfaceVariant,
                    fontWeight: FontWeight.w700,
                  ),
            ),
            const SizedBox(height: 2),
            Text(
              value,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                    color:
                        emphasized ? const Color(0xff1d4ed8) : colors.onSurface,
                  ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StatusBanner extends StatelessWidget {
  const _StatusBanner({
    super.key,
    required this.icon,
    required this.color,
    required this.background,
    required this.title,
    required this.message,
  });

  final IconData icon;
  final Color color;
  final Color background;
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [background, Colors.white],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withValues(alpha: 0.22)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0d0f172a),
            blurRadius: 12,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                color: color.withValues(alpha: .10),
                shape: BoxShape.circle,
              ),
              child: Padding(
                padding: const EdgeInsets.all(7),
                child: Icon(icon, color: color, size: 19),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      color: color,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(message),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CompactOptionRow extends StatelessWidget {
  const _CompactOptionRow({
    super.key,
    required this.icon,
    required this.selected,
    required this.enabled,
    required this.title,
    required this.subtitle,
    required this.trailing,
    required this.onChanged,
    this.onTap,
    this.warning = false,
    this.showChevron = false,
  });

  final IconData icon;
  final bool selected;
  final bool enabled;
  final String title;
  final String subtitle;
  final String trailing;
  final ValueChanged<bool> onChanged;
  final VoidCallback? onTap;
  final bool warning;
  final bool showChevron;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final borderColor =
        selected ? const Color(0xff2563eb) : colors.outlineVariant;
    final background = warning && selected
        ? const Color(0xfffffbeb)
        : selected
            ? const Color(0xfff4f8ff)
            : colors.surface;

    return Material(
      color: background,
      elevation: selected ? 1.2 : .35,
      shadowColor: const Color(0x1a0f172a),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(17),
        side: BorderSide(color: borderColor),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: enabled ? (onTap ?? () => onChanged(!selected)) : null,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(11, 10, 10, 10),
          child: Row(
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  color: enabled
                      ? (selected
                          ? const Color(0xffdbeafe)
                          : const Color(0xffeef2ff))
                      : colors.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(9),
                  child: Icon(
                    icon,
                    size: 20,
                    color: enabled
                        ? (selected
                            ? const Color(0xff1d4ed8)
                            : const Color(0xff475569))
                        : colors.onSurface.withValues(alpha: .62),
                  ),
                ),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: colors.onSurface,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 88),
                child: Text(
                  trailing,
                  key: ValueKey('option-trailing-$title'),
                  textAlign: TextAlign.end,
                  maxLines: 2,
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: enabled
                            ? const Color(0xff1e40af)
                            : colors.onSurface.withValues(alpha: .72),
                      ),
                ),
              ),
              Checkbox(
                value: selected,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(5),
                ),
                onChanged:
                    enabled ? (value) => onChanged(value ?? false) : null,
                visualDensity: VisualDensity.compact,
              ),
              if (showChevron)
                Icon(
                  Icons.chevron_right_rounded,
                  size: 20,
                  color: colors.onSurfaceVariant,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FutureOnlyControl extends StatelessWidget {
  const _FutureOnlyControl({
    required this.value,
    required this.onChanged,
  });

  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.only(top: 2),
      decoration: BoxDecoration(
        color: value ? const Color(0xffeff6ff) : colors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: value ? const Color(0xff93c5fd) : colors.outlineVariant,
        ),
      ),
      child: CheckboxListTile(
        key: const Key('future-only-confirmation'),
        value: value,
        onChanged: (next) => onChanged(next ?? false),
        controlAffinity: ListTileControlAffinity.leading,
        contentPadding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
        visualDensity: VisualDensity.compact,
        secondary: const Icon(
          Icons.auto_awesome_outlined,
          color: Color(0xff2563eb),
        ),
        title: const Text(
          'Apply only to future students',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        subtitle: const Text('No existing student fee will be changed.'),
      ),
    );
  }
}

class _UpdateSummary extends StatelessWidget {
  const _UpdateSummary({
    required this.preview,
    required this.reviewing,
  });

  final ShiftFeePreview preview;
  final bool reviewing;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: reviewing ? const Color(0xffeff6ff) : colors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: reviewing ? const Color(0xff60a5fa) : colors.outlineVariant,
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0d0f172a),
            blurRadius: 14,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.all(15),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            LayoutBuilder(
              builder: (context, constraints) {
                final title = Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.fact_check_outlined,
                      color: Color(0xff2563eb),
                      size: 21,
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        'Update summary',
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w800,
                            ),
                      ),
                    ),
                  ],
                );
                final narrow = constraints.maxWidth < 310 ||
                    MediaQuery.textScalerOf(context).scale(1) > 1.25;
                if (reviewing && narrow) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      title,
                      const SizedBox(height: 7),
                      const _ReviewBadge(),
                    ],
                  );
                }
                return Row(
                  children: [
                    Expanded(child: title),
                    if (reviewing) const _ReviewBadge(),
                  ],
                );
              },
            ),
            const SizedBox(height: 7),
            const _SummaryLine(label: 'Future students', value: 'Included'),
            _SummaryLine(
              label: 'Existing students selected',
              value: '${preview.uniqueAffectedCount}',
            ),
            _SummaryLine(
              label: 'Existing students unchanged',
              value: '${preview.unchangedCount}',
            ),
            if (preview.duplicateSelectionCount > 0)
              Padding(
                padding: const EdgeInsets.only(top: 5),
                child: Text(
                  '${preview.duplicateSelectionCount} duplicate '
                  '${preview.duplicateSelectionCount == 1 ? 'selection' : 'selections'} removed',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _SummaryLine extends StatelessWidget {
  const _SummaryLine({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Expanded(child: Text(label)),
          const SizedBox(width: 12),
          Text(value, style: const TextStyle(fontWeight: FontWeight.w700)),
        ],
      ),
    );
  }
}

class _ReviewBadge extends StatelessWidget {
  const _ReviewBadge();

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: const Color(0xffdbeafe),
        borderRadius: BorderRadius.circular(999),
      ),
      child: const Padding(
        padding: EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        child: Text(
          'Ready to update',
          style: TextStyle(
            color: Color(0xff1d4ed8),
            fontSize: 11,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
    );
  }
}

class _LoadingStudents extends StatelessWidget {
  const _LoadingStudents();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.symmetric(vertical: 34),
      child: Column(
        children: [
          CircularProgressIndicator(),
          SizedBox(height: 12),
          Text('Loading existing students...'),
        ],
      ),
    );
  }
}

class _StudentLoadError extends StatelessWidget {
  const _StudentLoadError({
    required this.failure,
    required this.onRetry,
    required this.onBack,
  });

  final ShiftStudentLoadFailure failure;
  final VoidCallback onRetry;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      key: const Key('shift-student-load-error'),
      decoration: BoxDecoration(
        color: const Color(0xfffff1f2),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xfffecdd3)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(
                  Icons.error_outline_rounded,
                  color: Color(0xffbe123c),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    failure.title,
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 7),
            Text(failure.message),
            const SizedBox(height: 5),
            Text(
              'Error code: ${failure.supportCode}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                FilledButton.tonal(
                  key: const Key('retry-student-load'),
                  onPressed: onRetry,
                  child: const Text('Retry'),
                ),
                TextButton(
                  key: const Key('back-from-student-load'),
                  onPressed: onBack,
                  child: const Text('Back'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _SaveError extends StatelessWidget {
  const _SaveError({
    required this.message,
    required this.onRetry,
    required this.onBack,
  });

  final String message;
  final VoidCallback onRetry;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: const Color(0xfffff1f2),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(
                  Icons.error_outline_rounded,
                  color: Color(0xffbe123c),
                ),
                const SizedBox(width: 9),
                Expanded(child: Text(message)),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                FilledButton.tonal(
                  key: const Key('retry-shift-fee-save'),
                  onPressed: onRetry,
                  child: const Text('Retry'),
                ),
                TextButton(
                  key: const Key('back-from-shift-fee-save'),
                  onPressed: onBack,
                  child: const Text('Back'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _StickyAction extends StatelessWidget {
  const _StickyAction({
    required this.enabled,
    required this.saving,
    required this.finalAction,
    required this.label,
    required this.onPressed,
  });

  final bool enabled;
  final bool saving;
  final bool finalAction;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      elevation: 10,
      color: colors.surface,
      child: SafeArea(
        top: false,
        minimum: const EdgeInsets.fromLTRB(14, 10, 14, 12),
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 860),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                key: const Key('apply-shift-fee'),
                onPressed: enabled && !saving ? onPressed : null,
                icon: saving
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : Icon(
                        finalAction
                            ? Icons.check_circle_outline_rounded
                            : Icons.arrow_forward_rounded,
                        size: 20,
                      ),
                label: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Text(
                    label,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                  ),
                ),
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xff2563eb),
                  foregroundColor: Colors.white,
                  disabledBackgroundColor: colors.surfaceContainerHighest,
                  disabledForegroundColor: colors.onSurfaceVariant,
                  minimumSize: const Size.fromHeight(50),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(15),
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
