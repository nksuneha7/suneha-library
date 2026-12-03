import 'package:flutter/material.dart';

import '../../models/shift_fee_models.dart';
import '../../services/friendly_error_message.dart';
import '../../services/shift_fee_service.dart';
import '../../services/shift_schedule_update_service.dart';
import 'shift_fee_propagation_screen.dart';

class EditShiftScreen extends StatefulWidget {
  final String shiftId;
  final Map<String, dynamic> shiftData;
  final ShiftFeeDataSource? feeService;
  final ShiftScheduleDataSource? scheduleService;

  const EditShiftScreen({
    super.key,
    required this.shiftId,
    required this.shiftData,
    this.feeService,
    this.scheduleService,
  });

  @override
  State<EditShiftScreen> createState() => _EditShiftScreenState();
}

class _EditShiftScreenState extends State<EditShiftScreen> {
  late TextEditingController _shiftNameController;
  late TextEditingController _startTimeController;
  late TextEditingController _endTimeController;
  late TextEditingController _defaultMonthlyFeeController;
  late TextEditingController _defaultBillingCycleDaysController;
  late ShiftFeeDefaults _originalDefaults;

  bool _isUpdating = false;

  ShiftScheduleDataSource get _scheduleService =>
      widget.scheduleService ?? ShiftScheduleUpdateService();

  String get _ownerUid =>
      (widget.shiftData['ownerUid'] ?? '').toString().trim();

  @override
  void initState() {
    super.initState();

    _shiftNameController = TextEditingController(
      text: (widget.shiftData['shiftName'] ?? '').toString(),
    );

    _startTimeController = TextEditingController(
      text: (widget.shiftData['startTime'] ?? '').toString(),
    );

    _endTimeController = TextEditingController(
      text: (widget.shiftData['endTime'] ?? '').toString(),
    );
    _originalDefaults = ShiftFeeDefaults.fromMap(widget.shiftData);
    _defaultMonthlyFeeController = TextEditingController(
      text: _originalDefaults.monthlyFee == null
          ? ''
          : _formatNumber(_originalDefaults.monthlyFee!),
    );
    _defaultBillingCycleDaysController = TextEditingController(
      text: _originalDefaults.billingCycleDays?.toString() ?? '',
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _resumePendingOperation();
    });
  }

  @override
  void dispose() {
    _shiftNameController.dispose();
    _startTimeController.dispose();
    _endTimeController.dispose();
    _defaultMonthlyFeeController.dispose();
    _defaultBillingCycleDaysController.dispose();
    super.dispose();
  }

  Future<void> _pickTime(TextEditingController controller) async {
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.now(),
    );

    if (time != null && mounted) {
      controller.text = time.format(context);
    }
  }

  Future<void> _updateShift() async {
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

    final normalizedNewFee = normalizeRecurringFee(defaultMonthlyFee);
    final feeChanged = _originalDefaults.monthlyFee == null ||
        normalizeRecurringFee(_originalDefaults.monthlyFee) != normalizedNewFee;
    if (feeChanged) {
      try {
        setState(() => _isUpdating = true);
        await _scheduleService.validateShiftTiming(
          ownerUid: _ownerUid,
          libraryId: 'default_library',
          shiftId: widget.shiftId,
          startTime: startTime,
          endTime: endTime,
        );
        if (!mounted) return;
        final result = await Navigator.push<ShiftFeeApplyResult>(
          context,
          MaterialPageRoute(
            builder: (_) => ShiftFeePropagationScreen(
              shiftId: widget.shiftId,
              shiftName: shiftName,
              startTime: startTime,
              endTime: endTime,
              oldDefaultMonthlyFee: _originalDefaults.monthlyFee,
              newDefaultMonthlyFee: normalizedNewFee,
              newDefaultBillingCycleDays: defaultBillingCycleDays,
              service: widget.feeService,
            ),
          ),
        );
        if (!mounted || result == null) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              result.uniqueAffectedCount == 0
                  ? 'Shift defaults updated for future Students.'
                  : 'Shift fee updated for '
                      '${result.uniqueAffectedCount} Students.',
            ),
          ),
        );
        Navigator.pop(context, true);
      } catch (error) {
        if (!mounted) return;
        final message = error is ShiftScheduleConflictException
            ? error.message
            : friendlyErrorMessage(error, fallback: 'Shift update failed.');
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(message)),
        );
      } finally {
        if (mounted) setState(() => _isUpdating = false);
      }
      return;
    }

    try {
      setState(() => _isUpdating = true);

      await _scheduleService.updateShift(
        ownerUid: _ownerUid,
        libraryId: 'default_library',
        shiftId: widget.shiftId,
        shiftName: shiftName,
        startTime: startTime,
        endTime: endTime,
        additionalShiftFields: <String, Object?>{
          'defaultMonthlyFee': normalizedNewFee,
          'defaultBillingCycleDays': defaultBillingCycleDays,
        },
      );

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Shift updated successfully')),
      );

      Navigator.pop(context);
    } catch (error) {
      if (!mounted) return;
      final message = error is ShiftScheduleConflictException
          ? error.message
          : friendlyErrorMessage(error, fallback: 'Shift update failed.');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(message)),
      );
    } finally {
      if (mounted) {
        setState(() => _isUpdating = false);
      }
    }
  }

  Future<void> _resumePendingOperation() async {
    if (_isUpdating) return;
    try {
      setState(() => _isUpdating = true);
      final scheduleResult = await _scheduleService.resumePendingUpdate(
        ownerUid: _ownerUid,
        libraryId: 'default_library',
        shiftId: widget.shiftId,
      );
      if (scheduleResult != null && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Previous Shift timing update completed.'),
          ),
        );
      }
      final configuredService = widget.feeService;
      final result = configuredService is ShiftFeeService
          ? await configuredService.resumePendingOperation(widget.shiftId)
          : configuredService == null
              ? await ShiftFeeService.instance
                  .resumePendingOperation(widget.shiftId)
              : null;
      if (!mounted) return;
      if (result != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Previous Shift fee update completed for '
              '${result.uniqueAffectedCount} Students.',
            ),
          ),
        );
        Navigator.pop(context, true);
        return;
      }
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            friendlyErrorMessage(
              error,
              fallback: 'Previous Shift fee update needs attention.',
            ),
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _isUpdating = false);
    }
  }

  String _formatNumber(double value) {
    return value.toStringAsFixed(value % 1 == 0 ? 0 : 2);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xfff4f7fb),
      appBar: AppBar(
        title: const Text(
          'Edit Shift',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        backgroundColor: const Color(0xff2563eb),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Card(
          elevation: 0,
          color: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(22),
          ),
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              children: [
                TextField(
                  controller: _shiftNameController,
                  decoration: InputDecoration(
                    labelText: 'Shift Name',
                    prefixIcon: const Icon(Icons.schedule),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _startTimeController,
                  readOnly: true,
                  onTap: () => _pickTime(_startTimeController),
                  decoration: InputDecoration(
                    labelText: 'Start Time',
                    prefixIcon: const Icon(Icons.login),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _endTimeController,
                  readOnly: true,
                  onTap: () => _pickTime(_endTimeController),
                  decoration: InputDecoration(
                    labelText: 'End Time',
                    prefixIcon: const Icon(Icons.logout),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                TextField(
                  key: const Key('edit-shift-default-fee'),
                  controller: _defaultMonthlyFeeController,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    labelText: 'Default Monthly Fee',
                    helperText: _originalDefaults.monthlyFee == null
                        ? 'Not configured.'
                        : null,
                    prefixIcon: const Icon(Icons.currency_rupee_rounded),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                TextField(
                  key: const Key('edit-shift-default-cycle'),
                  controller: _defaultBillingCycleDaysController,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: 'Default Billing Cycle Days',
                    helperText: _originalDefaults.billingCycleDays == null
                        ? 'Not configured.'
                        : null,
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
                    onPressed: _isUpdating ? null : _updateShift,
                    icon: _isUpdating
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
                      _isUpdating ? 'Updating...' : 'Update Shift',
                      style: const TextStyle(fontWeight: FontWeight.bold),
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
  }
}
