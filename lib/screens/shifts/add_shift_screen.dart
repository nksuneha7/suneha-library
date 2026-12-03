import 'package:flutter/material.dart';

import '../../models/shift_preset.dart';
import '../../services/firestore_service.dart';
import '../../services/friendly_error_message.dart';

typedef SaveShiftCallback = Future<void> Function({
  required String shiftName,
  required String startTime,
  required String endTime,
  required double defaultMonthlyFee,
  required int defaultBillingCycleDays,
});

class AddShiftScreen extends StatefulWidget {
  const AddShiftScreen({
    super.key,
    this.onSaveShift,
  });

  final SaveShiftCallback? onSaveShift;

  @override
  State<AddShiftScreen> createState() => _AddShiftScreenState();
}

class _AddShiftScreenState extends State<AddShiftScreen> {
  final _shiftNameController = TextEditingController();
  final _startTimeController = TextEditingController();
  final _endTimeController = TextEditingController();
  final _defaultMonthlyFeeController = TextEditingController();
  final _defaultBillingCycleDaysController = TextEditingController();

  bool _isSaving = false;
  String? _selectedPresetId;

  @override
  void dispose() {
    _shiftNameController.dispose();
    _startTimeController.dispose();
    _endTimeController.dispose();
    _defaultMonthlyFeeController.dispose();
    _defaultBillingCycleDaysController.dispose();
    super.dispose();
  }

  void _applyPreset(ShiftPreset preset) {
    setState(() {
      _selectedPresetId = preset.id;
      _shiftNameController.text = preset.name;
      _startTimeController.text = preset.startTime;
      _endTimeController.text = preset.endTime;
      if (_defaultBillingCycleDaysController.text.trim().isEmpty) {
        _defaultBillingCycleDaysController.text =
            preset.defaultBillingCycleDays.toString();
      }
    });
  }

  void _syncSelectedPreset() {
    final currentName = _shiftNameController.text.trim().toLowerCase();
    final currentStart = _startTimeController.text.trim().toLowerCase();
    final currentEnd = _endTimeController.text.trim().toLowerCase();

    String? matchedId;
    for (final preset in defaultShiftPresets) {
      if (preset.name.toLowerCase() == currentName &&
          preset.startTime.toLowerCase() == currentStart &&
          preset.endTime.toLowerCase() == currentEnd) {
        matchedId = preset.id;
        break;
      }
    }

    if (matchedId != _selectedPresetId && mounted) {
      setState(() => _selectedPresetId = matchedId);
    }
  }

  Future<void> _selectTime(TextEditingController controller) async {
    final initialTime =
        parseShiftTimeOfDay(controller.text) ?? TimeOfDay.now();
    final time = await showTimePicker(
      context: context,
      initialTime: initialTime,
    );

    if (time != null && mounted) {
      controller.text = time.format(context);
      _syncSelectedPreset();
    }
  }

  Future<void> _saveShift() async {
    final shiftName = _shiftNameController.text.trim();
    final startTime = _startTimeController.text.trim();
    final endTime = _endTimeController.text.trim();
    final defaultMonthlyFee = double.tryParse(
      _defaultMonthlyFeeController.text.trim(),
    );
    final defaultBillingCycleDays = int.tryParse(
      _defaultBillingCycleDaysController.text.trim(),
    );

    if (shiftName.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter shift name')),
      );
      return;
    }

    if (startTime.isEmpty || endTime.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please select start and end time')),
      );
      return;
    }

    final parsedStart = parseShiftTimeOfDay(startTime);
    final parsedEnd = parseShiftTimeOfDay(endTime);
    if (parsedStart != null &&
        parsedEnd != null &&
        parsedStart.hour == parsedEnd.hour &&
        parsedStart.minute == parsedEnd.minute) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Start time and end time cannot be the same'),
        ),
      );
      return;
    }

    if (defaultMonthlyFee == null || defaultMonthlyFee <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter a valid default monthly fee')),
      );
      return;
    }
    if (defaultBillingCycleDays == null || defaultBillingCycleDays <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter valid billing cycle days')),
      );
      return;
    }

    try {
      setState(() => _isSaving = true);

      final saveShift = widget.onSaveShift ?? FirestoreService.instance.addShift;
      await saveShift(
        shiftName: shiftName,
        startTime: startTime,
        endTime: endTime,
        defaultMonthlyFee: defaultMonthlyFee,
        defaultBillingCycleDays: defaultBillingCycleDays,
      );

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Shift added successfully')),
      );

      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content:
              Text(friendlyErrorMessage(e, fallback: 'Shift save failed.')),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  Widget _buildPresetChips({required bool isCompact}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Default Shifts',
          style: TextStyle(
            fontSize: isCompact ? 13 : 14,
            fontWeight: FontWeight.w800,
            color: const Color(0xff1e293b),
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: isCompact ? 8 : 10,
          runSpacing: isCompact ? 8 : 10,
          children: defaultShiftPresets.map((preset) {
            final isSelected = _selectedPresetId == preset.id;
            return _PresetShiftChip(
              key: Key('preset-shift-${preset.id}'),
              label: preset.name,
              isSelected: isSelected,
              isCompact: isCompact,
              onTap: _isSaving ? null : () => _applyPreset(preset),
            );
          }).toList(growable: false),
        ),
      ],
    );
  }

  Widget _buildTimeField({
    required Key fieldKey,
    required TextEditingController controller,
    required String label,
    required IconData icon,
  }) {
    return TextField(
      key: fieldKey,
      controller: controller,
      readOnly: true,
      onTap: () => _selectTime(controller),
      decoration: InputDecoration(
        labelText: label,
        prefixIcon: Icon(icon),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xfff4f7fb),
      appBar: AppBar(
        title: const Text(
          'Add Shift',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        flexibleSpace: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              colors: [Color(0xff3b82f6), Color(0xff06b6d4)],
            ),
          ),
        ),
      ),
      body: SafeArea(
        top: false,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            final isCompact = width < 360;
            final isWide = width >= 520;
            final outerPadding = isCompact ? 12.0 : 16.0;
            final cardPadding = isCompact ? 14.0 : 18.0;

            return SingleChildScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: EdgeInsets.all(outerPadding),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 560),
                  child: Container(
                    padding: EdgeInsets.all(cardPadding),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(22),
                      boxShadow: const [
                        BoxShadow(
                          color: Color(0x14000000),
                          blurRadius: 10,
                          offset: Offset(0, 5),
                        ),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _buildPresetChips(isCompact: isCompact),
                        Divider(
                          height: isCompact ? 24 : 28,
                          color: const Color(0xffe2e8f0),
                        ),
                        TextField(
                          key: const Key('shift-name-field'),
                          controller: _shiftNameController,
                          textCapitalization: TextCapitalization.words,
                          onChanged: (_) => _syncSelectedPreset(),
                          decoration: InputDecoration(
                            labelText: 'Shift Name',
                            hintText: 'Example: Morning Shift',
                            prefixIcon: const Icon(Icons.badge_outlined),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        if (isWide)
                          Row(
                            children: [
                              Expanded(
                                child: _buildTimeField(
                                  fieldKey: const Key('shift-start-time-field'),
                                  controller: _startTimeController,
                                  label: 'Start Time',
                                  icon: Icons.access_time_rounded,
                                ),
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: _buildTimeField(
                                  fieldKey: const Key('shift-end-time-field'),
                                  controller: _endTimeController,
                                  label: 'End Time',
                                  icon: Icons.access_time_filled_rounded,
                                ),
                              ),
                            ],
                          )
                        else ...[
                          _buildTimeField(
                            fieldKey: const Key('shift-start-time-field'),
                            controller: _startTimeController,
                            label: 'Start Time',
                            icon: Icons.access_time_rounded,
                          ),
                          const SizedBox(height: 16),
                          _buildTimeField(
                            fieldKey: const Key('shift-end-time-field'),
                            controller: _endTimeController,
                            label: 'End Time',
                            icon: Icons.access_time_filled_rounded,
                          ),
                        ],
                        const SizedBox(height: 16),
                        TextField(
                          key: const Key('shift-default-fee-field'),
                          controller: _defaultMonthlyFeeController,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: InputDecoration(
                            labelText: 'Default Monthly Fee',
                            prefixIcon: const Icon(Icons.currency_rupee_rounded),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        TextField(
                          key: const Key('shift-default-cycle-field'),
                          controller: _defaultBillingCycleDaysController,
                          keyboardType: TextInputType.number,
                          decoration: InputDecoration(
                            labelText: 'Default Billing Cycle Days',
                            prefixIcon: const Icon(Icons.event_repeat_rounded),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                        ),
                        const SizedBox(height: 24),
                        SizedBox(
                          width: double.infinity,
                          height: 52,
                          child: ElevatedButton.icon(
                            key: const Key('save-shift-button'),
                            onPressed: _isSaving ? null : _saveShift,
                            icon: _isSaving
                                ? const SizedBox(
                                    height: 18,
                                    width: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  )
                                : const Icon(Icons.save),
                            label: Text(
                              _isSaving ? 'Saving...' : 'Save Shift',
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xff2563eb),
                              foregroundColor: Colors.white,
                              disabledBackgroundColor: const Color(0xff93c5fd),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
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

class _PresetShiftChip extends StatelessWidget {
  const _PresetShiftChip({
    super.key,
    required this.label,
    required this.isSelected,
    required this.isCompact,
    required this.onTap,
  });

  final String label;
  final bool isSelected;
  final bool isCompact;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(24),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          constraints: BoxConstraints(minHeight: isCompact ? 36 : 40),
          padding: EdgeInsets.symmetric(
            horizontal: isCompact ? 12 : 16,
            vertical: isCompact ? 8 : 10,
          ),
          decoration: BoxDecoration(
            color: isSelected
                ? const Color(0xff2563eb)
                : const Color(0xfff1f5f9),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(
              color: isSelected
                  ? const Color(0xff2563eb)
                  : const Color(0xffcbd5e1),
              width: 1.2,
            ),
            boxShadow: isSelected
                ? const [
                    BoxShadow(
                      color: Color(0x282563eb),
                      blurRadius: 8,
                      offset: Offset(0, 3),
                    ),
                  ]
                : null,
          ),
          child: Text(
            label,
            style: TextStyle(
              color: isSelected ? Colors.white : const Color(0xff1e293b),
              fontSize: isCompact ? 13 : 14,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }
}
