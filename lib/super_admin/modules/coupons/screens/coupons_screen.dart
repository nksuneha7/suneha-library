import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../../../services/friendly_error_message.dart';

class CouponsScreen extends StatefulWidget {
  const CouponsScreen({super.key});

  @override
  State<CouponsScreen> createState() => _CouponsScreenState();
}

class _CouponsScreenState extends State<CouponsScreen> {
  final _codeController = TextEditingController();
  final _ownerUidController = TextEditingController();
  final _planIdController = TextEditingController();
  final _discountController = TextEditingController();
  final _maxRedemptionsController = TextEditingController(text: '1');
  final _validDaysController = TextEditingController(text: '30');
  String _couponScope = 'owner';
  String _discountType = 'percent';
  bool _isActive = true;
  bool _isSaving = false;

  @override
  void dispose() {
    _codeController.dispose();
    _ownerUidController.dispose();
    _planIdController.dispose();
    _discountController.dispose();
    _maxRedemptionsController.dispose();
    _validDaysController.dispose();
    super.dispose();
  }

  Future<void> _saveCoupon() async {
    final code = _codeController.text.trim().toUpperCase();
    final ownerUid = _ownerUidController.text.trim();
    final discount = double.tryParse(_discountController.text.trim()) ?? 0;
    final maxRedemptions =
        int.tryParse(_maxRedemptionsController.text.trim()) ?? 1;
    final validDays = int.tryParse(_validDaysController.text.trim()) ?? 0;
    final isGlobal = _couponScope == 'global';

    if (code.isEmpty ||
        (!isGlobal && ownerUid.isEmpty) ||
        discount <= 0 ||
        maxRedemptions <= 0 ||
        validDays <= 0 ||
        _isSaving) {
      _showMessage('Coupon code, scope, discount, validity, and max usage are required.');
      return;
    }

    setState(() => _isSaving = true);
    try {
      final expiresAt = DateTime.now().add(Duration(days: validDays));
      final firestore = FirebaseFirestore.instance;
      final couponRef = firestore.collection('coupons').doc(code);
      final existingCoupon = await couponRef.get();
      final batch = firestore.batch();

      batch.set(
        couponRef,
        {
          'code': code,
          'scope': _couponScope,
          'isGlobal': isGlobal,
          'targetOwnerUid': isGlobal ? '' : ownerUid,
          'planId': _planIdController.text.trim(),
          'discountType': _discountType,
          'discountValue': discount,
          'isActive': _isActive,
          'maxRedemptions': maxRedemptions,
          'usedCount': 0,
          'validDays': validDays,
          'expiresAt': Timestamp.fromDate(expiresAt),
          'createdAt': FieldValue.serverTimestamp(),
          'updatedAt': FieldValue.serverTimestamp(),
        },
        SetOptions(merge: true),
      );

      batch.set(firestore.collection('admin_logs').doc(), {
        'adminUid': FirebaseAuth.instance.currentUser?.uid ?? '',
        'action': existingCoupon.exists ? 'update_coupon' : 'create_coupon',
        'targetType': 'coupon',
        'targetId': code,
        'newValue': {
          'scope': _couponScope,
          'isGlobal': isGlobal,
          'targetOwnerUid': isGlobal ? '' : ownerUid,
          'planId': _planIdController.text.trim(),
          'discountType': _discountType,
          'discountValue': discount,
          'isActive': _isActive,
          'maxRedemptions': maxRedemptions,
          'validDays': validDays,
        },
        'createdAt': FieldValue.serverTimestamp(),
      });

      await batch.commit();

      if (!mounted) return;
      _codeController.clear();
      _ownerUidController.clear();
      _planIdController.clear();
      _discountController.clear();
      _maxRedemptionsController.text = '1';
      _validDaysController.text = '30';
      setState(() => _couponScope = 'owner');
      _showMessage('Special coupon saved.', success: true);
    } catch (e) {
      if (!mounted) return;
      _showMessage(friendlyErrorMessage(e, fallback: 'Coupon save failed.'));
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  void _showMessage(String message, {bool success = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: success ? const Color(0xff16a34a) : Colors.red,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xfff4f9ff),
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 120),
          children: [
            const _Header(),
            const SizedBox(height: 16),
            _CouponFormCard(
              codeController: _codeController,
              ownerUidController: _ownerUidController,
              planIdController: _planIdController,
              discountController: _discountController,
              maxRedemptionsController: _maxRedemptionsController,
              validDaysController: _validDaysController,
              couponScope: _couponScope,
              discountType: _discountType,
              isActive: _isActive,
              isSaving: _isSaving,
              onScopeChanged: (value) {
                if (value != null) setState(() => _couponScope = value);
              },
              onDiscountTypeChanged: (value) {
                if (value != null) setState(() => _discountType = value);
              },
              onActiveChanged: (value) => setState(() => _isActive = value),
              onSave: _saveCoupon,
            ),
            const SizedBox(height: 16),
            const _CouponListCard(),
          ],
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header();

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
      child: const Row(
        children: [
          Icon(Icons.local_offer_rounded, color: Color(0xff2563eb), size: 36),
          SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Special Coupons',
                  style: TextStyle(
                    color: Color(0xff0f172a),
                    fontSize: 24,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                SizedBox(height: 4),
                Text(
                  'Create owner-specific discounts for selected libraries.',
                  style: TextStyle(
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

class _CouponFormCard extends StatelessWidget {
  final TextEditingController codeController;
  final TextEditingController ownerUidController;
  final TextEditingController planIdController;
  final TextEditingController discountController;
  final TextEditingController maxRedemptionsController;
  final TextEditingController validDaysController;
  final String couponScope;
  final String discountType;
  final bool isActive;
  final bool isSaving;
  final ValueChanged<String?> onScopeChanged;
  final ValueChanged<String?> onDiscountTypeChanged;
  final ValueChanged<bool> onActiveChanged;
  final VoidCallback onSave;

  const _CouponFormCard({
    required this.codeController,
    required this.ownerUidController,
    required this.planIdController,
    required this.discountController,
    required this.maxRedemptionsController,
    required this.validDaysController,
    required this.couponScope,
    required this.discountType,
    required this.isActive,
    required this.isSaving,
    required this.onScopeChanged,
    required this.onDiscountTypeChanged,
    required this.onActiveChanged,
    required this.onSave,
  });

  @override
  Widget build(BuildContext context) {
    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Create Coupon',
            style: TextStyle(
              color: Color(0xff0f172a),
              fontSize: 18,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 14),
          _Field(controller: codeController, label: 'Coupon Code'),
          DropdownButtonFormField<String>(
            initialValue: couponScope,
            decoration: _inputDecoration('Coupon For'),
            items: const [
              DropdownMenuItem(value: 'owner', child: Text('Single Owner')),
              DropdownMenuItem(value: 'global', child: Text('All Owners')),
            ],
            onChanged: onScopeChanged,
          ),
          const SizedBox(height: 12),
          if (couponScope == 'owner')
            _Field(controller: ownerUidController, label: 'Target Owner UID'),
          _Field(controller: planIdController, label: 'Plan ID optional'),
          Row(
            children: [
              Expanded(
                child: _Field(
                  controller: discountController,
                  label: 'Discount',
                  keyboardType: TextInputType.number,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: DropdownButtonFormField<String>(
                  initialValue: discountType,
                  decoration: _inputDecoration('Type'),
                  items: const [
                    DropdownMenuItem(value: 'percent', child: Text('Percent')),
                    DropdownMenuItem(value: 'flat', child: Text('Flat Rs.')),
                  ],
                  onChanged: onDiscountTypeChanged,
                ),
              ),
            ],
          ),
          _Field(
            controller: maxRedemptionsController,
            label: 'Max Redemptions',
            keyboardType: TextInputType.number,
          ),
          _Field(
            controller: validDaysController,
            label: 'Valid For Days',
            keyboardType: TextInputType.number,
          ),
          const SizedBox(height: 10),
          SwitchListTile(
            value: isActive,
            onChanged: onActiveChanged,
            title: const Text(
              'Active Coupon',
              style: TextStyle(fontWeight: FontWeight.w900),
            ),
            contentPadding: EdgeInsets.zero,
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 54,
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: isSaving ? null : onSave,
              icon: isSaving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.save_rounded),
              label: Text(isSaving ? 'Saving...' : 'Save Coupon'),
            ),
          ),
        ],
      ),
    );
  }
}

class _CouponListCard extends StatelessWidget {
  const _CouponListCard();

  @override
  Widget build(BuildContext context) {
    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Recent Coupons',
            style: TextStyle(
              color: Color(0xff0f172a),
              fontSize: 18,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 12),
          StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            stream: FirebaseFirestore.instance
                .collection('coupons')
                .orderBy('createdAt', descending: true)
                .limit(20)
                .snapshots(),
            builder: (context, snapshot) {
              final docs = snapshot.data?.docs ?? const [];
              if (docs.isEmpty) {
                return const Padding(
                  padding: EdgeInsets.symmetric(vertical: 18),
                  child: Center(child: Text('No coupons found.')),
                );
              }

              return Column(
                children: [
                  for (final doc in docs) _CouponTileV2(data: doc.data()),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _CouponTile extends StatelessWidget {
  final Map<String, dynamic> data;

  const _CouponTile({required this.data});

  @override
  Widget build(BuildContext context) {
    final code = (data['code'] ?? '').toString();
    final type = (data['discountType'] ?? 'percent').toString();
    final value = data['discountValue'] ?? 0;
    final ownerUid = (data['targetOwnerUid'] ?? '').toString();
    final active = data['isActive'] == true;

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xfff8fbff),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xffdbeafe)),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.confirmation_number_rounded,
            color: Color(0xff2563eb),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  code,
                  style: const TextStyle(
                    color: Color(0xff0f172a),
                    fontWeight: FontWeight.w900,
                  ),
                ),
                Text(
                  '$ownerUid • ${type == 'percent' ? '$value%' : 'Rs. $value'}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xff64748b),
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          Text(
            active ? 'Active' : 'Off',
            style: TextStyle(
              color: active ? const Color(0xff16a34a) : const Color(0xffef4444),
              fontWeight: FontWeight.w900,
            ),
          ),
        ],
      ),
    );
  }
}

class _CouponTileV2 extends StatelessWidget {
  final Map<String, dynamic> data;

  const _CouponTileV2({required this.data});

  @override
  Widget build(BuildContext context) {
    final code = (data['code'] ?? '').toString();
    final type = (data['discountType'] ?? 'percent').toString();
    final value = data['discountValue'] ?? 0;
    final ownerUid = (data['targetOwnerUid'] ?? '').toString();
    final scope = (data['scope'] ?? '').toString();
    final isGlobal = data['isGlobal'] == true || scope == 'global';
    final planId = (data['planId'] ?? '').toString();
    final usedCount = data['usedCount'] ?? 0;
    final maxRedemptions = data['maxRedemptions'] ?? 1;
    final expiresAt = data['expiresAt'];
    final active = data['isActive'] == true;

    final expiryDate = expiresAt is Timestamp ? expiresAt.toDate() : null;
    final expiresText = expiryDate == null
        ? '-'
        : '${expiryDate.day.toString().padLeft(2, '0')}/'
            '${expiryDate.month.toString().padLeft(2, '0')}/'
            '${expiryDate.year}';
    final ownerText = isGlobal
        ? 'All owners'
        : ownerUid.isEmpty
            ? 'Owner not set'
            : ownerUid;
    final planText = planId.isEmpty ? 'All plans' : planId;
    final discountText = type == 'percent' ? '$value%' : 'Rs. $value';

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xfff8fbff),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xffdbeafe)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: const Color(0xffdbeafe),
              borderRadius: BorderRadius.circular(14),
            ),
            child: const Icon(
              Icons.confirmation_number_rounded,
              color: Color(0xff2563eb),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        code,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Color(0xff0f172a),
                          fontSize: 15,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    _CouponBadge(
                      text: active ? 'Active' : 'Off',
                      color: active
                          ? const Color(0xff16a34a)
                          : const Color(0xffef4444),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  '$ownerText | $planText | $discountText',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xff64748b),
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    _MiniCouponMeta(
                      icon: Icons.people_alt_rounded,
                      text: isGlobal ? 'Global coupon' : 'Single owner',
                    ),
                    _MiniCouponMeta(
                      icon: Icons.repeat_rounded,
                      text: 'Use $usedCount/$maxRedemptions',
                    ),
                    _MiniCouponMeta(
                      icon: Icons.event_available_rounded,
                      text: 'Valid till $expiresText',
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CouponBadge extends StatelessWidget {
  final String text;
  final Color color;

  const _CouponBadge({
    required this.text,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .10),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: color,
          fontSize: 11,
          fontWeight: FontWeight.w900,
        ),
      ),
    );
  }
}

class _MiniCouponMeta extends StatelessWidget {
  final IconData icon;
  final String text;

  const _MiniCouponMeta({
    required this.icon,
    required this.text,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: const Color(0xffdbeafe)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: const Color(0xff2563eb)),
          const SizedBox(width: 4),
          Text(
            text,
            style: const TextStyle(
              color: Color(0xff64748b),
              fontSize: 11,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}

class _Field extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final TextInputType? keyboardType;

  const _Field({
    required this.controller,
    required this.label,
    this.keyboardType,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextField(
        controller: controller,
        keyboardType: keyboardType,
        decoration: _inputDecoration(label),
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
            color: Colors.black.withValues(alpha: 0.05),
          ),
        ],
      ),
      child: child,
    );
  }
}

InputDecoration _inputDecoration(String label) {
  return InputDecoration(
    labelText: label,
    filled: true,
    fillColor: const Color(0xfff8fbff),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(16),
      borderSide: const BorderSide(color: Color(0xffdbeafe)),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(16),
      borderSide: const BorderSide(color: Color(0xffdbeafe)),
    ),
  );
}
