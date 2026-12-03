import 'package:flutter/material.dart';

import '../../../../services/friendly_error_message.dart';
import '../controllers/subscriptions_controller.dart';
import '../models/owner_subscription_model.dart';

class AssignPlanScreen extends StatefulWidget {
  final OwnerSubscriptionModel? subscription;

  const AssignPlanScreen({
    super.key,
    this.subscription,
  });

  @override
  State<AssignPlanScreen> createState() => _AssignPlanScreenState();
}

class _AssignPlanScreenState extends State<AssignPlanScreen> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final SubscriptionsController _controller = SubscriptionsController();

  late final TextEditingController _ownerUidController;
  late final TextEditingController _planIdController;
  late final TextEditingController _planNameController;
  late final TextEditingController _studentLimitController;
  late final TextEditingController _deviceLimitController;
  late final TextEditingController _amountController;
  late final TextEditingController _discountController;
  late final TextEditingController _daysController;

  String _duration = 'monthly';
  String _renewalType = 'new';
  String _status = 'active';
  String _paymentStatus = 'paid';
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    final sub = widget.subscription;
    _ownerUidController = TextEditingController(text: sub?.ownerUid ?? '');
    _planIdController = TextEditingController(text: sub?.planId ?? '');
    _planNameController = TextEditingController(text: sub?.planName ?? '');
    _studentLimitController =
        TextEditingController(text: _intText(sub?.studentLimit ?? 0));
    _deviceLimitController =
        TextEditingController(text: _intText(sub?.deviceLimit ?? 0));
    _amountController =
        TextEditingController(text: _moneyText(sub?.amount ?? 0));
    _discountController =
        TextEditingController(text: _moneyText(sub?.discount ?? 0));
    _daysController = TextEditingController(text: '30');
    _duration = sub?.duration ?? 'monthly';
    _renewalType = sub == null ? 'new' : 'renewal';
    _status = sub?.status == 'trial' ? 'trial' : 'active';
    _paymentStatus = sub?.paymentStatus ?? 'paid';
  }

  @override
  void dispose() {
    _ownerUidController.dispose();
    _planIdController.dispose();
    _planNameController.dispose();
    _studentLimitController.dispose();
    _deviceLimitController.dispose();
    _amountController.dispose();
    _discountController.dispose();
    _daysController.dispose();
    super.dispose();
  }

  String _intText(int value) => value <= 0 ? '' : value.toString();

  String _moneyText(double value) =>
      value <= 0 ? '' : value.toStringAsFixed(0);

  int _toInt(String value) => int.tryParse(value.trim()) ?? 0;

  double _toDouble(String value) => double.tryParse(value.trim()) ?? 0;

  Future<void> _save() async {
    if (!_formKey.currentState!.validate() || _isSaving) return;

    setState(() => _isSaving = true);
    try {
      final now = DateTime.now();
      final days = _toInt(_daysController.text);
      final request = SubscriptionWriteRequest(
        subscriptionId: widget.subscription?.id ?? '',
        ownerUid: _ownerUidController.text.trim(),
        planId: _planIdController.text.trim(),
        planName: _planNameController.text.trim(),
        studentLimit: _toInt(_studentLimitController.text),
        deviceLimit: _toInt(_deviceLimitController.text),
        duration: _duration,
        renewalType: _renewalType,
        amount: _toDouble(_amountController.text),
        discount: _toDouble(_discountController.text),
        startDate: now,
        endDate: now.add(Duration(days: days <= 0 ? 30 : days)),
        graceEndDate: now.add(Duration(days: (days <= 0 ? 30 : days) + 3)),
        status: _status,
        paymentStatus: _paymentStatus,
      );

      await _controller.saveSubscription(request);
      if (!mounted) return;
      Navigator.of(context).pop();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(friendlyErrorMessage(e, fallback: 'Subscription save failed.')),
          backgroundColor: Colors.red,
        ),
      );
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.subscription == null
            ? 'Assign Plan'
            : 'Renew / Update Subscription'),
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            _TextField(controller: _ownerUidController, label: 'Owner UID'),
            _TextField(controller: _planIdController, label: 'Plan ID'),
            _TextField(controller: _planNameController, label: 'Plan Name'),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                _NumberField(
                  controller: _studentLimitController,
                  label: 'Student Limit',
                ),
                _NumberField(
                  controller: _deviceLimitController,
                  label: 'Device Limit',
                ),
                _NumberField(controller: _daysController, label: 'Days'),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                _MoneyField(controller: _amountController, label: 'Amount'),
                _MoneyField(controller: _discountController, label: 'Discount'),
              ],
            ),
            const SizedBox(height: 12),
            _Dropdown(
              label: 'Duration',
              value: _duration,
              values: const ['monthly', 'sixMonth', 'yearly'],
              onChanged: (value) => setState(() => _duration = value),
            ),
            _Dropdown(
              label: 'Renewal Type',
              value: _renewalType,
              values: const ['trial', 'new', 'renewal', 'upgrade', 'downgrade'],
              onChanged: (value) => setState(() => _renewalType = value),
            ),
            _Dropdown(
              label: 'Status',
              value: _status,
              values: const ['trial', 'active', 'expired', 'cancelled', 'blocked'],
              onChanged: (value) => setState(() => _status = value),
            ),
            _Dropdown(
              label: 'Payment Status',
              value: _paymentStatus,
              values: const ['paid', 'pending', 'failed'],
              onChanged: (value) => setState(() => _paymentStatus = value),
            ),
            const SizedBox(height: 18),
            FilledButton.icon(
              onPressed: _isSaving ? null : _save,
              icon: _isSaving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.save_rounded),
              label: Text(_isSaving ? 'Saving...' : 'Save Subscription'),
            ),
          ],
        ),
      ),
    );
  }
}

class _TextField extends StatelessWidget {
  final TextEditingController controller;
  final String label;

  const _TextField({
    required this.controller,
    required this.label,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextFormField(
        controller: controller,
        decoration: InputDecoration(
          labelText: label,
          border: const OutlineInputBorder(),
        ),
        validator: (value) {
          if ((value ?? '').trim().isEmpty) return '$label required';
          return null;
        },
      ),
    );
  }
}

class _NumberField extends StatelessWidget {
  final TextEditingController controller;
  final String label;

  const _NumberField({
    required this.controller,
    required this.label,
  });

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 150, maxWidth: 260),
      child: TextFormField(
        controller: controller,
        keyboardType: TextInputType.number,
        decoration: InputDecoration(
          labelText: label,
          border: const OutlineInputBorder(),
        ),
        validator: (value) {
          final number = int.tryParse((value ?? '').trim()) ?? 0;
          if (number <= 0) return 'Invalid';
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
    return ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 150, maxWidth: 260),
      child: TextFormField(
        controller: controller,
        keyboardType: TextInputType.number,
        decoration: InputDecoration(
          labelText: label,
          prefixText: 'Rs. ',
          border: const OutlineInputBorder(),
        ),
      ),
    );
  }
}

class _Dropdown extends StatelessWidget {
  final String label;
  final String value;
  final List<String> values;
  final ValueChanged<String> onChanged;

  const _Dropdown({
    required this.label,
    required this.value,
    required this.values,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: DropdownButtonFormField<String>(
        initialValue: value,
        decoration: InputDecoration(
          labelText: label,
          border: const OutlineInputBorder(),
        ),
        items: [
          for (final item in values)
            DropdownMenuItem(value: item, child: Text(item)),
        ],
        onChanged: (value) {
          if (value != null) onChanged(value);
        },
      ),
    );
  }
}
