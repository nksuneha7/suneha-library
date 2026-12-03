import 'package:flutter/material.dart';

import '../../services/friendly_error_message.dart';
import 'user_subscription_models.dart';
import 'user_subscription_service.dart';

class ApplyCouponScreen extends StatefulWidget {
  final UserPlanModel plan;
  final BillingCycle cycle;
  final AppliedCouponModel? appliedCoupon;

  const ApplyCouponScreen({
    super.key,
    required this.plan,
    required this.cycle,
    this.appliedCoupon,
  });

  @override
  State<ApplyCouponScreen> createState() => _ApplyCouponScreenState();
}

class _ApplyCouponScreenState extends State<ApplyCouponScreen> {
  late final TextEditingController _couponController;
  AppliedCouponModel? _coupon;
  bool _isApplying = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _coupon = widget.appliedCoupon;
    _couponController = TextEditingController(text: _coupon?.code ?? '');
  }

  @override
  void dispose() {
    _couponController.dispose();
    super.dispose();
  }

  Future<void> _applyCoupon() async {
    if (_isApplying) return;
    setState(() {
      _isApplying = true;
      _error = null;
    });

    try {
      final coupon = await UserSubscriptionService.instance.validateCoupon(
        code: _couponController.text,
        plan: widget.plan,
        billingCycle: widget.cycle,
      );
      if (!mounted) return;
      setState(() => _coupon = coupon);
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = friendlyErrorMessage(error, fallback: 'Coupon apply failed.'));
    } finally {
      if (mounted) setState(() => _isApplying = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final amount = widget.plan.priceFor(widget.cycle);
    final coupon = _coupon;
    final finalAmount = coupon?.finalAmount ?? amount;
    final discount = coupon?.discountAmount ?? 0;

    return Scaffold(
      backgroundColor: const Color(0xfff8fbff),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
          children: [
            Row(
              children: [
                IconButton.filled(
                  onPressed: () => Navigator.pop(context, widget.appliedCoupon),
                  icon: const Icon(Icons.arrow_back_rounded),
                  style: IconButton.styleFrom(
                    backgroundColor: const Color(0xffdbeafe),
                    foregroundColor: const Color(0xff1d4ed8),
                  ),
                ),
                const SizedBox(width: 10),
                const Expanded(
                  child: Text(
                    'Apply Coupon',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Color(0xff0f172a),
                      fontSize: 24,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            _CouponHero(plan: widget.plan, cycle: widget.cycle),
            const SizedBox(height: 16),
            _Card(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Coupon Code',
                    style: TextStyle(
                      color: Color(0xff0f172a),
                      fontSize: 18,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _couponController,
                    textCapitalization: TextCapitalization.characters,
                    decoration: InputDecoration(
                      hintText: 'Enter coupon code',
                      errorText: _error,
                      prefixIcon: const Icon(Icons.local_offer_rounded),
                      filled: true,
                      fillColor: const Color(0xfff8fbff),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(18),
                        borderSide: const BorderSide(color: Color(0xffbfdbfe)),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(18),
                        borderSide: const BorderSide(color: Color(0xffbfdbfe)),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    height: 54,
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: _isApplying ? null : _applyCoupon,
                      icon: _isApplying
                          ? const SizedBox(
                              height: 18,
                              width: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.check_circle_rounded),
                      label: Text(_isApplying ? 'Checking...' : 'Apply Coupon'),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            _Card(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Price Summary',
                    style: TextStyle(
                      color: Color(0xff0f172a),
                      fontSize: 18,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 14),
                  _AmountRow(label: 'Original Amount', value: _money(amount)),
                  _AmountRow(
                    label: coupon == null
                        ? 'Coupon Discount'
                        : 'Coupon ${coupon.code}',
                    value: '-${_money(discount)}',
                    color: const Color(0xff16a34a),
                  ),
                  const Divider(height: 26),
                  _AmountRow(
                    label: 'Final Amount',
                    value: '${_money(finalAmount)}/${_cycleSuffix(widget.cycle)}',
                    color: const Color(0xff1d4ed8),
                    large: true,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            SizedBox(
              height: 58,
              child: FilledButton.icon(
                onPressed: coupon == null ? null : () => Navigator.pop(context, coupon),
                icon: const Icon(Icons.arrow_forward_rounded),
                label: const Text('Use This Coupon'),
              ),
            ),
            if (coupon != null)
              TextButton(
                onPressed: () {
                  setState(() {
                    _coupon = null;
                    _couponController.clear();
                    _error = null;
                  });
                },
                child: const Text('Remove coupon'),
              ),
          ],
        ),
      ),
    );
  }
}

class _CouponHero extends StatelessWidget {
  final UserPlanModel plan;
  final BillingCycle cycle;

  const _CouponHero({required this.plan, required this.cycle});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xffdbeafe), Color(0xffeff6ff)],
        ),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: const Color(0xffbfdbfe)),
      ),
      child: Row(
        children: [
          Container(
            height: 58,
            width: 58,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(18),
            ),
            child: const Icon(
              Icons.confirmation_number_rounded,
              color: Color(0xff2563eb),
              size: 30,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  plan.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xff0f172a),
                    fontSize: 20,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${cycle.label} plan coupon preview',
                  style: const TextStyle(
                    color: Color(0xff64748b),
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

class _Card extends StatelessWidget {
  final Widget child;

  const _Card({required this.child});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: const Color(0xffdbeafe)),
        boxShadow: [
          BoxShadow(
            blurRadius: 18,
            offset: const Offset(0, 8),
            color: Colors.black.withValues(alpha: .05),
          ),
        ],
      ),
      child: child,
    );
  }
}

class _AmountRow extends StatelessWidget {
  final String label;
  final String value;
  final Color? color;
  final bool large;

  const _AmountRow({
    required this.label,
    required this.value,
    this.color,
    this.large = false,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                color: const Color(0xff64748b),
                fontSize: large ? 15 : 14,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                value,
                style: TextStyle(
                  color: color ?? const Color(0xff0f172a),
                  fontSize: large ? 22 : 16,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

String _money(num value) {
  return 'Rs. ${value.round()}';
}

String _cycleSuffix(BillingCycle cycle) {
  return switch (cycle) {
    BillingCycle.monthly => 'month',
    BillingCycle.sixMonths => '6 months',
    BillingCycle.yearly => 'year',
  };
}
