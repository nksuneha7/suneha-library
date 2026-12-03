import 'package:flutter/material.dart';

import '../../../../services/friendly_error_message.dart';
import '../controllers/payments_controller.dart';
import '../models/admin_payment_model.dart';

class AddManualPaymentScreen extends StatefulWidget {
  const AddManualPaymentScreen({super.key});

  @override
  State<AddManualPaymentScreen> createState() => _AddManualPaymentScreenState();
}

class _AddManualPaymentScreenState extends State<AddManualPaymentScreen> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final PaymentsController _controller = PaymentsController();
  final TextEditingController _ownerUidController = TextEditingController();
  final TextEditingController _subscriptionIdController = TextEditingController();
  final TextEditingController _planIdController = TextEditingController();
  final TextEditingController _amountController = TextEditingController();
  final TextEditingController _discountController = TextEditingController();
  final TextEditingController _transactionIdController = TextEditingController();
  String _method = 'cash';
  String _status = 'paid';
  bool _isSaving = false;

  @override
  void dispose() {
    _ownerUidController.dispose();
    _subscriptionIdController.dispose();
    _planIdController.dispose();
    _amountController.dispose();
    _discountController.dispose();
    _transactionIdController.dispose();
    super.dispose();
  }

  double _toDouble(String value) => double.tryParse(value.trim()) ?? 0;

  Future<void> _save() async {
    if (!_formKey.currentState!.validate() || _isSaving) return;
    setState(() => _isSaving = true);

    try {
      await _controller.addManualPayment(
        PaymentWriteRequest(
          ownerUid: _ownerUidController.text.trim(),
          subscriptionId: _subscriptionIdController.text.trim(),
          planId: _planIdController.text.trim(),
          amount: _toDouble(_amountController.text),
          discount: _toDouble(_discountController.text),
          method: _method,
          transactionId: _transactionIdController.text.trim(),
          status: _status,
          paidAt: DateTime.now(),
        ),
      );

      if (!mounted) return;
      Navigator.pop(context);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(friendlyErrorMessage(e, fallback: 'Payment save failed.')),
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
      appBar: AppBar(title: const Text('Add Manual Payment')),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            _RequiredField(controller: _ownerUidController, label: 'Owner UID'),
            _RequiredField(
              controller: _subscriptionIdController,
              label: 'Subscription ID',
            ),
            _RequiredField(controller: _planIdController, label: 'Plan ID'),
            _MoneyField(controller: _amountController, label: 'Amount'),
            _MoneyField(
              controller: _discountController,
              label: 'Discount',
              requiredField: false,
            ),
            TextField(
              controller: _transactionIdController,
              decoration: const InputDecoration(
                labelText: 'Transaction ID',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            _Dropdown(
              label: 'Method',
              value: _method,
              values: const ['cash', 'upi', 'bank', 'razorpay'],
              onChanged: (value) => setState(() => _method = value),
            ),
            _Dropdown(
              label: 'Status',
              value: _status,
              values: const ['paid', 'pending', 'failed', 'refunded'],
              onChanged: (value) => setState(() => _status = value),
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
              label: Text(_isSaving ? 'Saving...' : 'Save Payment'),
            ),
          ],
        ),
      ),
    );
  }
}

class _RequiredField extends StatelessWidget {
  final TextEditingController controller;
  final String label;

  const _RequiredField({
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

class _MoneyField extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final bool requiredField;

  const _MoneyField({
    required this.controller,
    required this.label,
    this.requiredField = true,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextFormField(
        controller: controller,
        keyboardType: TextInputType.number,
        decoration: InputDecoration(
          labelText: label,
          prefixText: 'Rs. ',
          border: const OutlineInputBorder(),
        ),
        validator: (value) {
          final amount = double.tryParse((value ?? '').trim()) ?? 0;
          if (requiredField && amount <= 0) return 'Invalid amount';
          if (!requiredField && amount < 0) return 'Invalid amount';
          return null;
        },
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
