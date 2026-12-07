import 'package:flutter/material.dart';

import '../../../../services/friendly_error_message.dart';
import '../models/subscription_plan_model.dart';
import 'plan_feature_chip.dart';

class PlanForm extends StatefulWidget {
  final SubscriptionPlanModel initialPlan;
  final Future<void> Function(SubscriptionPlanModel plan) onSubmit;

  const PlanForm({
    super.key,
    required this.initialPlan,
    required this.onSubmit,
  });

  @override
  State<PlanForm> createState() => _PlanFormState();
}

class _PlanFormState extends State<PlanForm> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late final TextEditingController _descriptionController;
  late final TextEditingController _maxRoomsController;
  late final TextEditingController _maxTotalSeatsController;
  late final TextEditingController _maxActiveStudentsController;
  late final TextEditingController _maxShiftsController;
  late final TextEditingController _maxDevicesController;
  late final TextEditingController _maxExpenseEntriesController;
  late final TextEditingController _maxFeePaymentsController;
  late final TextEditingController _maxSeatsPerRoomController;
  late final TextEditingController _maxSeatCreatePerOperationController;
  late final TextEditingController _monthlyController;
  late final TextEditingController _sixMonthController;
  late final TextEditingController _yearlyController;
  late final TextEditingController _playProductIdController;
  late final TextEditingController _playMonthlyBasePlanIdController;
  late final TextEditingController _playSixMonthBasePlanIdController;
  late final TextEditingController _playYearlyBasePlanIdController;
  late final TextEditingController _trialDaysController;
  late final TextEditingController _sortOrderController;

  late bool _isPopular;
  late bool _isActive;
  late bool _playBillingEnabled;
  late bool _playMonthlyEnabled;
  late bool _playSixMonthEnabled;
  late bool _playYearlyEnabled;
  late Map<String, bool> _features;
  late Map<String, bool> _unlimitedLimits;
  bool _isSaving = false;

  static const List<String> _featureKeys = [
    'students',
    'fees',
    'seats',
    'expenses',
    'reports',
    'pdfExport',
    'excelExport',
    'whatsappReminder',
    'analytics',
    'attendance',
    'webAccess',
    'backup',
    'customBranding',
    'studentApp',
  ];

  @override
  void initState() {
    super.initState();
    final plan = widget.initialPlan;
    _nameController = TextEditingController(text: plan.name);
    _descriptionController = TextEditingController(text: plan.description);
    _maxRoomsController = TextEditingController(text: _intText(plan.maxRooms));
    _maxTotalSeatsController =
        TextEditingController(text: _intText(plan.maxTotalSeats));
    _maxActiveStudentsController =
        TextEditingController(text: _intText(plan.maxActiveStudents));
    _maxShiftsController =
        TextEditingController(text: _intText(plan.maxShifts));
    _maxDevicesController =
        TextEditingController(text: _intText(plan.maxDevices));
    _maxExpenseEntriesController =
        TextEditingController(text: _intText(plan.maxExpenseEntriesPerMonth));
    _maxFeePaymentsController =
        TextEditingController(text: _intText(plan.maxFeePaymentsPerMonth));
    _maxSeatsPerRoomController =
        TextEditingController(text: plan.maxSeatsPerRoom.toString());
    _maxSeatCreatePerOperationController =
        TextEditingController(text: plan.maxSeatCreatePerOperation.toString());
    _monthlyController =
        TextEditingController(text: _moneyText(plan.monthlyPrice));
    _sixMonthController =
        TextEditingController(text: _moneyText(plan.sixMonthPrice));
    _yearlyController =
        TextEditingController(text: _moneyText(plan.yearlyPrice));

    _playProductIdController = TextEditingController(text: plan.playProductId);

    _playMonthlyBasePlanIdController =
        TextEditingController(text: plan.playMonthlyBasePlanId);

    _playSixMonthBasePlanIdController =
        TextEditingController(text: plan.playSixMonthBasePlanId);

    _playYearlyBasePlanIdController =
        TextEditingController(text: plan.playYearlyBasePlanId);

    _playBillingEnabled = plan.playBillingEnabled;
    _playMonthlyEnabled = plan.playMonthlyEnabled;
    _playSixMonthEnabled = plan.playSixMonthEnabled;
    _playYearlyEnabled = plan.playYearlyEnabled;
    _trialDaysController =
        TextEditingController(text: _intText(plan.trialDays));
    _sortOrderController =
        TextEditingController(text: _intText(plan.sortOrder));
    _isPopular = plan.isPopular;
    _isActive = plan.isActive;
    _features = {
      for (final key in _featureKeys) key: plan.features[key] == true,
      for (final entry in plan.features.entries) entry.key: entry.value,
    };
    _unlimitedLimits = {
      'maxRooms': plan.maxRooms <= 0,
      'maxTotalSeats': plan.maxTotalSeats <= 0,
      'maxActiveStudents': plan.maxActiveStudents <= 0,
      'maxShifts': plan.maxShifts <= 0,
      'maxDevices': plan.maxDevices <= 0,
      'maxExpenseEntriesPerMonth': plan.maxExpenseEntriesPerMonth <= 0,
      'maxFeePaymentsPerMonth': plan.maxFeePaymentsPerMonth <= 0,
    };
  }

  @override
  void dispose() {
    _nameController.dispose();
    _descriptionController.dispose();
    _maxRoomsController.dispose();
    _maxTotalSeatsController.dispose();
    _maxActiveStudentsController.dispose();
    _maxShiftsController.dispose();
    _maxDevicesController.dispose();
    _maxExpenseEntriesController.dispose();
    _maxFeePaymentsController.dispose();
    _maxSeatsPerRoomController.dispose();
    _maxSeatCreatePerOperationController.dispose();
    _monthlyController.dispose();
    _sixMonthController.dispose();
    _yearlyController.dispose();
    _trialDaysController.dispose();
    _playProductIdController.dispose();
    _playMonthlyBasePlanIdController.dispose();
    _playSixMonthBasePlanIdController.dispose();
    _playYearlyBasePlanIdController.dispose();
    _sortOrderController.dispose();
    super.dispose();
  }

  String _intText(int value) => value <= 0 ? '' : value.toString();

  String _moneyText(double value) => value <= 0 ? '' : value.toStringAsFixed(0);

  int _toInt(String value) => int.tryParse(value.trim()) ?? 0;

  double _toDouble(String value) => double.tryParse(value.trim()) ?? 0;

  int _limitValue(String key, TextEditingController controller) {
    if (_unlimitedLimits[key] == true) {
      return 0;
    }
    return _toInt(controller.text);
  }

  void _setUnlimited(String key, bool value) {
    setState(() => _unlimitedLimits[key] = value);
  }

  String _previewLimit(String key, TextEditingController controller) {
    if (_unlimitedLimits[key] == true) {
      return 'Unlimited';
    }
    final value = _toInt(controller.text);
    return value <= 0 ? 'Unlimited' : value.toString();
  }

  String? _playBillingValidationError({
    required bool isTrialPlan,
  }) {
    if (isTrialPlan || !_playBillingEnabled) {
      return null;
    }

    if (_playProductIdController.text.trim().isEmpty) {
      return 'Google Play Product ID is required.';
    }

    if (!_playMonthlyEnabled && !_playSixMonthEnabled && !_playYearlyEnabled) {
      return 'Enable at least one Google Play billing period.';
    }

    if (_playMonthlyEnabled &&
        _playMonthlyBasePlanIdController.text.trim().isEmpty) {
      return 'Monthly Base Plan ID is required.';
    }

    if (_playSixMonthEnabled &&
        _playSixMonthBasePlanIdController.text.trim().isEmpty) {
      return '6 Month Base Plan ID is required.';
    }

    if (_playYearlyEnabled &&
        _playYearlyBasePlanIdController.text.trim().isEmpty) {
      return 'Yearly Base Plan ID is required.';
    }

    return null;
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate() || _isSaving) {
      return;
    }

    final isTrialPlan = widget.initialPlan.isFirstFreePlan;

    final billingError = _playBillingValidationError(
      isTrialPlan: isTrialPlan,
    );

    if (billingError != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(billingError),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    setState(() => _isSaving = true);

    try {
      final maxActiveStudents =
          _limitValue('maxActiveStudents', _maxActiveStudentsController);
      final maxDevices = _limitValue('maxDevices', _maxDevicesController);
      final plan = widget.initialPlan.copyWith(
        name: _nameController.text.trim(),
        description: _descriptionController.text.trim(),
        studentLimit: maxActiveStudents,
        deviceLimit: maxDevices,
        maxRooms: _limitValue('maxRooms', _maxRoomsController),
        maxTotalSeats: _limitValue('maxTotalSeats', _maxTotalSeatsController),
        maxActiveStudents: maxActiveStudents,
        maxShifts: _limitValue('maxShifts', _maxShiftsController),
        maxDevices: maxDevices,
        maxExpenseEntriesPerMonth: _limitValue(
          'maxExpenseEntriesPerMonth',
          _maxExpenseEntriesController,
        ),
        maxFeePaymentsPerMonth: _limitValue(
          'maxFeePaymentsPerMonth',
          _maxFeePaymentsController,
        ),
        maxSeatsPerRoom: _toInt(_maxSeatsPerRoomController.text),
        maxSeatCreatePerOperation:
            _toInt(_maxSeatCreatePerOperationController.text),
        schemaVersion: 3,
        planVersion: widget.initialPlan.planVersion,
        monthlyPrice: isTrialPlan ? 0 : _toDouble(_monthlyController.text),
        sixMonthPrice: isTrialPlan ? 0 : _toDouble(_sixMonthController.text),
        yearlyPrice: isTrialPlan ? 0 : _toDouble(_yearlyController.text),
        playBillingEnabled: isTrialPlan ? false : _playBillingEnabled,
        playProductId: isTrialPlan ? '' : _playProductIdController.text.trim(),
        playMonthlyEnabled: isTrialPlan ? false : _playMonthlyEnabled,
        playMonthlyBasePlanId:
            isTrialPlan ? '' : _playMonthlyBasePlanIdController.text.trim(),
        playSixMonthEnabled: isTrialPlan ? false : _playSixMonthEnabled,
        playSixMonthBasePlanId:
            isTrialPlan ? '' : _playSixMonthBasePlanIdController.text.trim(),
        playYearlyEnabled: isTrialPlan ? false : _playYearlyEnabled,
        playYearlyBasePlanId:
            isTrialPlan ? '' : _playYearlyBasePlanIdController.text.trim(),
        trialDays: _toInt(_trialDaysController.text),
        sortOrder: _toInt(_sortOrderController.text),
        isPopular: isTrialPlan ? false : _isPopular,
        isActive: _isActive,
        isFirstFreePlan: isTrialPlan ? true : false,
        features: _features,
      );

      await widget.onSubmit(plan);
      if (!mounted) {
        return;
      }
      Navigator.of(context).pop();
    } catch (e) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(friendlyErrorMessage(e, fallback: 'Plan save failed.')),
          backgroundColor: Colors.red,
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isTrialPlan = widget.initialPlan.isFirstFreePlan;

    return Form(
      key: _formKey,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final maxWidth = constraints.maxWidth > 720 ? 680.0 : double.infinity;

          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
            children: [
              Center(
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: maxWidth),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _FormHeader(
                        isEdit: widget.initialPlan.id.isNotEmpty,
                        isTrialPlan: isTrialPlan,
                      ),
                      const SizedBox(height: 16),
                      _SectionCard(
                        title: 'Basic Details',
                        icon: Icons.article_rounded,
                        child: Column(
                          children: [
                            _PlanTextField(
                              controller: _nameController,
                              label: 'Plan Name',
                              icon: Icons.workspace_premium_rounded,
                              validator: (value) {
                                if ((value ?? '').trim().isEmpty) {
                                  return 'Plan name required';
                                }
                                return null;
                              },
                            ),
                            const SizedBox(height: 14),
                            _PlanTextField(
                              controller: _descriptionController,
                              label: 'Description',
                              icon: Icons.notes_rounded,
                              maxLines: 3,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      _SectionCard(
                        title: 'Pricing',
                        icon: Icons.currency_rupee_rounded,
                        child: isTrialPlan
                            ? const _TrialPriceNotice()
                            : Wrap(
                                spacing: 12,
                                runSpacing: 12,
                                children: [
                                  _MoneyField(
                                    controller: _monthlyController,
                                    label: 'Monthly Price',
                                  ),
                                  _MoneyField(
                                    controller: _sixMonthController,
                                    label: '6 Month Price',
                                  ),
                                  _MoneyField(
                                    controller: _yearlyController,
                                    label: 'Yearly Price',
                                  ),
                                ],
                              ),
                      ),
                      if (!isTrialPlan) ...[
                        const SizedBox(height: 16),
                        _SectionCard(
                          title: 'Google Play Billing',
                          icon: Icons.play_circle_fill_rounded,
                          child: Column(
                            children: [
                              _SwitchRow(
                                title: 'Google Play Billing',
                                subtitle:
                                    'Allow this plan to be purchased through Google Play.',
                                value: _playBillingEnabled,
                                onChanged: (value) {
                                  setState(() {
                                    _playBillingEnabled = value;
                                  });
                                },
                              ),
                              if (_playBillingEnabled) ...[
                                const SizedBox(height: 14),
                                _PlanTextField(
                                  controller: _playProductIdController,
                                  label: 'Google Play Product ID',
                                  icon: Icons.inventory_2_rounded,
                                ),
                                const SizedBox(height: 14),
                                _SwitchRow(
                                  title: 'Monthly',
                                  subtitle:
                                      'Allow monthly Google Play subscription.',
                                  value: _playMonthlyEnabled,
                                  onChanged: (value) {
                                    setState(() {
                                      _playMonthlyEnabled = value;
                                    });
                                  },
                                ),
                                if (_playMonthlyEnabled) ...[
                                  const SizedBox(height: 10),
                                  _PlanTextField(
                                    controller:
                                        _playMonthlyBasePlanIdController,
                                    label: 'Monthly Base Plan ID',
                                    icon: Icons.calendar_view_month_rounded,
                                  ),
                                ],
                                const SizedBox(height: 12),
                                _SwitchRow(
                                  title: '6 Months',
                                  subtitle:
                                      'Allow 6 month Google Play subscription.',
                                  value: _playSixMonthEnabled,
                                  onChanged: (value) {
                                    setState(() {
                                      _playSixMonthEnabled = value;
                                    });
                                  },
                                ),
                                if (_playSixMonthEnabled) ...[
                                  const SizedBox(height: 10),
                                  _PlanTextField(
                                    controller:
                                        _playSixMonthBasePlanIdController,
                                    label: '6 Month Base Plan ID',
                                    icon: Icons.date_range_rounded,
                                  ),
                                ],
                                const SizedBox(height: 12),
                                _SwitchRow(
                                  title: 'Yearly',
                                  subtitle:
                                      'Allow yearly Google Play subscription.',
                                  value: _playYearlyEnabled,
                                  onChanged: (value) {
                                    setState(() {
                                      _playYearlyEnabled = value;
                                    });
                                  },
                                ),
                                if (_playYearlyEnabled) ...[
                                  const SizedBox(height: 10),
                                  _PlanTextField(
                                    controller: _playYearlyBasePlanIdController,
                                    label: 'Yearly Base Plan ID',
                                    icon: Icons.event_available_rounded,
                                  ),
                                ],
                                const SizedBox(height: 14),
                                Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: const Color(0xffeff6ff),
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(
                                      color: const Color(0xffbfdbfe),
                                    ),
                                  ),
                                  child: const Text(
                                    'Product ID and Base Plan IDs must match Google Play Console exactly.',
                                    style: TextStyle(
                                      color: Color(0xff1e40af),
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: 16),
                      _SectionCard(
                        title: 'Capacity Limits',
                        icon: Icons.tune_rounded,
                        child: _LimitWrap(
                          children: [
                            _LimitField(
                              controller: _maxRoomsController,
                              label: 'Rooms',
                              icon: Icons.meeting_room_rounded,
                              isUnlimited: _unlimitedLimits['maxRooms'] == true,
                              onUnlimitedChanged: (value) =>
                                  _setUnlimited('maxRooms', value),
                            ),
                            _LimitField(
                              controller: _maxTotalSeatsController,
                              label: 'Total Seats',
                              icon: Icons.event_seat_rounded,
                              isUnlimited:
                                  _unlimitedLimits['maxTotalSeats'] == true,
                              onUnlimitedChanged: (value) =>
                                  _setUnlimited('maxTotalSeats', value),
                            ),
                            _LimitField(
                              controller: _maxActiveStudentsController,
                              label: 'Active Students',
                              icon: Icons.groups_rounded,
                              isUnlimited:
                                  _unlimitedLimits['maxActiveStudents'] == true,
                              onUnlimitedChanged: (value) =>
                                  _setUnlimited('maxActiveStudents', value),
                            ),
                            _LimitField(
                              controller: _maxShiftsController,
                              label: 'Shifts',
                              icon: Icons.schedule_rounded,
                              isUnlimited:
                                  _unlimitedLimits['maxShifts'] == true,
                              onUnlimitedChanged: (value) =>
                                  _setUnlimited('maxShifts', value),
                            ),
                            _LimitField(
                              controller: _maxDevicesController,
                              label: 'Devices',
                              icon: Icons.devices_rounded,
                              isUnlimited:
                                  _unlimitedLimits['maxDevices'] == true,
                              onUnlimitedChanged: (value) =>
                                  _setUnlimited('maxDevices', value),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      _SectionCard(
                        title: 'Monthly Usage Limits',
                        icon: Icons.calendar_month_rounded,
                        child: _LimitWrap(
                          children: [
                            _LimitField(
                              controller: _maxExpenseEntriesController,
                              label: 'Expenses / Month',
                              icon: Icons.receipt_long_rounded,
                              isUnlimited: _unlimitedLimits[
                                      'maxExpenseEntriesPerMonth'] ==
                                  true,
                              onUnlimitedChanged: (value) => _setUnlimited(
                                'maxExpenseEntriesPerMonth',
                                value,
                              ),
                            ),
                            _LimitField(
                              controller: _maxFeePaymentsController,
                              label: 'Fee Payments / Month',
                              icon: Icons.payments_rounded,
                              isUnlimited:
                                  _unlimitedLimits['maxFeePaymentsPerMonth'] ==
                                      true,
                              onUnlimitedChanged: (value) => _setUnlimited(
                                'maxFeePaymentsPerMonth',
                                value,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      _SectionCard(
                        title: 'Feature Access',
                        icon: Icons.checklist_rounded,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _SwitchRow(
                              title: 'Suneha Student App Access',
                              subtitle:
                                  'Owners on this plan can publish library details, location search & join requests.',
                              value: _features['studentApp'] == true ||
                                  _features['sunehaStudentApp'] == true,
                              onChanged: (value) {
                                setState(() {
                                  _features['studentApp'] = value;
                                  if (_features.containsKey('sunehaStudentApp')) {
                                    _features['sunehaStudentApp'] = value;
                                  }
                                });
                              },
                            ),
                            const SizedBox(height: 12),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                for (final entry in _features.entries)
                                  if (entry.key != 'studentApp')
                                    PlanFeatureChip(
                                      label: entry.key,
                                      enabled: entry.value,
                                      onChanged: (value) {
                                        setState(
                                            () => _features[entry.key] = value);
                                      },
                                    ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      _SectionCard(
                        title: 'Trial',
                        icon: Icons.timer_rounded,
                        child: _LimitWrap(
                          children: [
                            _NumberField(
                              controller: _trialDaysController,
                              label: 'Trial Days',
                              icon: Icons.timer_rounded,
                              allowZero: true,
                            ),
                            _NumberField(
                              controller: _sortOrderController,
                              label: 'Sort Order',
                              icon: Icons.sort_rounded,
                              allowZero: true,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      _SectionCard(
                        title: 'Fair Use',
                        icon: Icons.security_rounded,
                        child: _LimitWrap(
                          children: [
                            _PositiveNumberField(
                              controller: _maxSeatsPerRoomController,
                              label: 'Max Seats / Room',
                              icon: Icons.event_seat_rounded,
                            ),
                            _PositiveNumberField(
                              controller: _maxSeatCreatePerOperationController,
                              label: 'Seat Create / Operation',
                              icon: Icons.add_task_rounded,
                              extraValidator: (value) {
                                final perRoom =
                                    _toInt(_maxSeatsPerRoomController.text);
                                final perOperation = _toInt(value ?? '');
                                if (perOperation > perRoom) {
                                  return 'Cannot exceed seats per room';
                                }
                                return null;
                              },
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      _SectionCard(
                        title: 'Plan Status / Preview',
                        icon: Icons.visibility_rounded,
                        child: Column(
                          children: [
                            _SwitchRow(
                              title: 'Active Plan',
                              subtitle: 'Users can see and request this plan.',
                              value: _isActive,
                              onChanged: (value) {
                                setState(() => _isActive = value);
                              },
                            ),
                            if (!isTrialPlan) ...[
                              const SizedBox(height: 10),
                              _SwitchRow(
                                title: 'Popular Plan',
                                subtitle: 'Highlight this plan in user app.',
                                value: _isPopular,
                                onChanged: (value) {
                                  setState(() => _isPopular = value);
                                },
                              ),
                            ] else
                              const _TrialVisibilityNotice(),
                            const SizedBox(height: 14),
                            _EntitlementPreview(
                              values: {
                                'Rooms': _previewLimit(
                                  'maxRooms',
                                  _maxRoomsController,
                                ),
                                'Total Seats': _previewLimit(
                                  'maxTotalSeats',
                                  _maxTotalSeatsController,
                                ),
                                'Active Students': _previewLimit(
                                  'maxActiveStudents',
                                  _maxActiveStudentsController,
                                ),
                                'Shifts': _previewLimit(
                                  'maxShifts',
                                  _maxShiftsController,
                                ),
                                'Devices': _previewLimit(
                                  'maxDevices',
                                  _maxDevicesController,
                                ),
                                'Expenses/month': _previewLimit(
                                  'maxExpenseEntriesPerMonth',
                                  _maxExpenseEntriesController,
                                ),
                                'Fee payments/month': _previewLimit(
                                  'maxFeePaymentsPerMonth',
                                  _maxFeePaymentsController,
                                ),
                                'Student App': (_features['studentApp'] ==
                                            true ||
                                        _features['sunehaStudentApp'] == true)
                                    ? 'Included'
                                    : 'Off',
                              },
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 20),
                      SizedBox(
                        height: 56,
                        child: FilledButton.icon(
                          onPressed: _isSaving ? null : _submit,
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xff0284c7),
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(18),
                            ),
                            textStyle: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          icon: _isSaving
                              ? const SizedBox(
                                  height: 18,
                                  width: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Icon(Icons.save_rounded),
                          label: Text(_isSaving ? 'Saving...' : 'Save Plan'),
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
    );
  }
}

class _FormHeader extends StatelessWidget {
  final bool isEdit;
  final bool isTrialPlan;

  const _FormHeader({
    required this.isEdit,
    required this.isTrialPlan,
  });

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
        border: Border.all(color: const Color(0xffbae6fd)),
      ),
      child: Row(
        children: [
          Container(
            width: 50,
            height: 50,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Icon(
              isTrialPlan
                  ? Icons.timer_rounded
                  : isEdit
                      ? Icons.edit_rounded
                      : Icons.add_card_rounded,
              color: const Color(0xff0284c7),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isTrialPlan
                      ? (isEdit ? 'Edit Trial Plan' : 'Create Trial Plan')
                      : (isEdit ? 'Edit Plan' : 'Create Main Plan'),
                  style: const TextStyle(
                    color: Color(0xff0f172a),
                    fontSize: 22,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  isTrialPlan
                      ? 'This plan is only for first-time free trial access.'
                      : 'Update pricing, limits and available features.',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xff64748b),
                    fontSize: 13,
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

class _TrialPriceNotice extends StatelessWidget {
  const _TrialPriceNotice();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xffecfdf5),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xffbbf7d0)),
      ),
      child: const Row(
        children: [
          Icon(Icons.verified_user_rounded, color: Color(0xff16a34a)),
          SizedBox(width: 10),
          Expanded(
            child: Text(
              'Trial plan is free. Users will not see this in paid plan list.',
              style: TextStyle(
                color: Color(0xff166534),
                fontSize: 13,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TrialVisibilityNotice extends StatelessWidget {
  const _TrialVisibilityNotice();

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xffeff6ff),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xffbfdbfe)),
      ),
      child: const Row(
        children: [
          Icon(Icons.lock_rounded, color: Color(0xff2563eb)),
          SizedBox(width: 10),
          Expanded(
            child: Text(
              'Trial plan is hidden from user app and assigned only on first signup.',
              style: TextStyle(
                color: Color(0xff1e40af),
                fontSize: 13,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  final String title;
  final IconData icon;
  final Widget child;

  const _SectionCard({
    required this.title,
    required this.icon,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0xffdbeafe)),
        boxShadow: [
          BoxShadow(
            blurRadius: 16,
            offset: const Offset(0, 8),
            color: Colors.black.withValues(alpha: 0.045),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: const Color(0xffe0f2fe),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: const Color(0xff0284c7), size: 19),
              ),
              const SizedBox(width: 10),
              Text(
                title,
                style: const TextStyle(
                  color: Color(0xff0f172a),
                  fontSize: 16,
                  fontWeight: FontWeight.w900,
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

class _PlanTextField extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final IconData icon;
  final int maxLines;
  final String? Function(String?)? validator;

  const _PlanTextField({
    required this.controller,
    required this.label,
    required this.icon,
    this.maxLines = 1,
    this.validator,
  });

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller: controller,
      maxLines: maxLines,
      validator: validator,
      decoration: _inputDecoration(label: label, icon: icon),
    );
  }
}

class _NumberField extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final IconData icon;
  final bool allowZero;

  const _NumberField({
    required this.controller,
    required this.label,
    required this.icon,
    this.allowZero = false,
  });

  @override
  Widget build(BuildContext context) {
    return _ResponsiveFieldBox(
      child: TextFormField(
        controller: controller,
        keyboardType: TextInputType.number,
        decoration: _inputDecoration(label: label, icon: icon),
        validator: (value) {
          final trimmed = (value ?? '').trim();
          final number = trimmed.isEmpty ? 0 : int.tryParse(trimmed) ?? -1;
          if (allowZero ? number < 0 : number <= 0) {
            return 'Invalid value';
          }
          return null;
        },
      ),
    );
  }
}

class _MoneyField extends StatelessWidget {
  final TextEditingController controller;
  final String label;

  const _MoneyField({
    required this.controller,
    required this.label,
  });

  @override
  Widget build(BuildContext context) {
    return _ResponsiveFieldBox(
      child: TextFormField(
        controller: controller,
        keyboardType: TextInputType.number,
        decoration: _inputDecoration(
          label: label,
          icon: Icons.currency_rupee_rounded,
          prefixText: 'Rs. ',
        ),
        validator: (value) {
          final trimmed = (value ?? '').trim();
          final number = trimmed.isEmpty ? 0 : double.tryParse(trimmed) ?? -1;
          if (number < 0) {
            return 'Invalid price';
          }
          return null;
        },
      ),
    );
  }
}

class _LimitWrap extends StatelessWidget {
  final List<Widget> children;

  const _LimitWrap({required this.children});

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 12,
      runSpacing: 12,
      children: children,
    );
  }
}

class _LimitField extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final IconData icon;
  final bool isUnlimited;
  final ValueChanged<bool> onUnlimitedChanged;

  const _LimitField({
    required this.controller,
    required this.label,
    required this.icon,
    required this.isUnlimited,
    required this.onUnlimitedChanged,
  });

  @override
  Widget build(BuildContext context) {
    return _ResponsiveFieldBox(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextFormField(
            controller: controller,
            enabled: !isUnlimited,
            keyboardType: TextInputType.number,
            decoration: _inputDecoration(label: label, icon: icon).copyWith(
              helperText: isUnlimited ? 'Unlimited' : '0 means unlimited',
            ),
            validator: (value) {
              if (isUnlimited) {
                return null;
              }
              final trimmed = (value ?? '').trim();
              final number = trimmed.isEmpty ? 0 : int.tryParse(trimmed) ?? -1;
              if (number < 0) {
                return 'Cannot be negative';
              }
              return null;
            },
          ),
          const SizedBox(height: 6),
          _CompactSwitch(
            label: 'Unlimited',
            value: isUnlimited,
            onChanged: onUnlimitedChanged,
          ),
        ],
      ),
    );
  }
}

class _PositiveNumberField extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final IconData icon;
  final String? Function(String?)? extraValidator;

  const _PositiveNumberField({
    required this.controller,
    required this.label,
    required this.icon,
    this.extraValidator,
  });

  @override
  Widget build(BuildContext context) {
    return _ResponsiveFieldBox(
      child: TextFormField(
        controller: controller,
        keyboardType: TextInputType.number,
        decoration: _inputDecoration(label: label, icon: icon),
        validator: (value) {
          final number = int.tryParse((value ?? '').trim()) ?? 0;
          if (number <= 0) {
            return 'Must be greater than 0';
          }
          return extraValidator?.call(value);
        },
      ),
    );
  }
}

class _ResponsiveFieldBox extends StatelessWidget {
  final Widget child;

  const _ResponsiveFieldBox({required this.child});

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    return SizedBox(
      width: width < 430 ? double.infinity : 210,
      child: child,
    );
  }
}

class _CompactSwitch extends StatelessWidget {
  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;

  const _CompactSwitch({
    required this.label,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(999),
      onTap: () => onChanged(!value),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Switch(
            value: value,
            activeThumbColor: Colors.white,
            activeTrackColor: const Color(0xff0284c7),
            inactiveThumbColor: Colors.white,
            inactiveTrackColor: const Color(0xffcbd5e1),
            onChanged: onChanged,
          ),
          Text(
            label,
            style: const TextStyle(
              color: Color(0xff334155),
              fontSize: 12,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}

class _SwitchRow extends StatelessWidget {
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  const _SwitchRow({
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xfff8fafc),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xffe2e8f0)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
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
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Switch(
            value: value,
            activeThumbColor: Colors.white,
            activeTrackColor: const Color(0xff0284c7),
            inactiveThumbColor: Colors.white,
            inactiveTrackColor: const Color(0xffcbd5e1),
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }
}

class _EntitlementPreview extends StatelessWidget {
  final Map<String, String> values;

  const _EntitlementPreview({required this.values});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xfff8fafc),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xffe2e8f0)),
      ),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final entry in values.entries)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xffdbeafe)),
              ),
              child: Text(
                '${entry.key}: ${entry.value}',
                style: const TextStyle(
                  color: Color(0xff334155),
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

InputDecoration _inputDecoration({
  required String label,
  required IconData icon,
  String? prefixText,
}) {
  return InputDecoration(
    labelText: label,
    prefixText: prefixText,
    prefixIcon: Icon(icon, color: const Color(0xff0284c7)),
    filled: true,
    fillColor: const Color(0xfff8fafc),
    labelStyle: const TextStyle(
      color: Color(0xff64748b),
      fontWeight: FontWeight.w700,
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(16),
      borderSide: const BorderSide(color: Color(0xffdbeafe)),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(16),
      borderSide: const BorderSide(color: Color(0xff38bdf8), width: 1.5),
    ),
    errorBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(16),
      borderSide: const BorderSide(color: Color(0xffef4444)),
    ),
    focusedErrorBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(16),
      borderSide: const BorderSide(color: Color(0xffef4444), width: 1.5),
    ),
  );
}
