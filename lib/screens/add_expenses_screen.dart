import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../services/firestore_service.dart';
import '../services/pending_expense_submission.dart';

class AddExpensesScreen extends StatefulWidget {
  const AddExpensesScreen({super.key});

  @override
  State<AddExpensesScreen> createState() => _AddExpensesScreenState();
}

class _AddExpensesScreenState extends State<AddExpensesScreen> {
  final _formKey = GlobalKey<FormState>();

  final TextEditingController titleController = TextEditingController();
  final TextEditingController amountController = TextEditingController();
  final TextEditingController noteController = TextEditingController();

  bool isLoading = false;
  String selectedType = 'Wi-Fi Bill';

  final List<Map<String, dynamic>> expenseTypes = const [
    {
      'title': 'Wi-Fi Bill',
      'icon': Icons.wifi_rounded,
      'color': Color(0xff8b5cf6),
    },
    {
      'title': 'Electricity Bill',
      'icon': Icons.flash_on_rounded,
      'color': Color(0xfff59e0b),
    },
    {
      'title': 'Water Bill',
      'icon': Icons.water_drop_rounded,
      'color': Color(0xff60a5fa),
    },
    {
      'title': 'Library Rent',
      'icon': Icons.apartment_rounded,
      'color': Color(0xff22c55e),
    },
    {
      'title': 'Tea & Snacks',
      'icon': Icons.local_cafe_rounded,
      'color': Color(0xfff97316),
    },
    {
      'title': 'Cleaning',
      'icon': Icons.cleaning_services_rounded,
      'color': Color(0xff16a34a),
    },
    {
      'title': 'Stationery',
      'icon': Icons.edit_note_rounded,
      'color': Color(0xff7c3aed),
    },
    {
      'title': 'Maintenance',
      'icon': Icons.build_rounded,
      'color': Color(0xffef4444),
    },
    {
      'title': 'Other',
      'icon': Icons.more_horiz_rounded,
      'color': Color(0xff64748b),
    },
  ];

  @override
  void initState() {
    super.initState();
    titleController.text = selectedType;
  }

  @override
  void dispose() {
    titleController.dispose();
    amountController.dispose();
    noteController.dispose();
    super.dispose();
  }

  void showMessage(String message, {bool error = false}) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: error ? Colors.red : Colors.green,
      ),
    );
  }

  String _dateText() {
    final now = DateTime.now();
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];

    return '${months[now.month - 1]} ${now.day}, ${now.year}';
  }

  String _timeText() {
    final now = DateTime.now();
    final hour = now.hour > 12 ? now.hour - 12 : (now.hour == 0 ? 12 : now.hour);
    final minute = now.minute.toString().padLeft(2, '0');
    final ampm = now.hour >= 12 ? 'PM' : 'AM';

    return '$hour:$minute $ampm';
  }

  Future<void> saveExpense() async {
    if (!_formKey.currentState!.validate()) return;

    final amount = double.tryParse(amountController.text.trim()) ?? 0;

    if (amount <= 0) {
      showMessage('Please enter a valid amount.', error: true);
      return;
    }

    setState(() => isLoading = true);

    try {
      final title = titleController.text.trim();
      final note = noteController.text.trim();
      final expenseTitle = note.isEmpty ? title : '$title - $note';
      final ownerUid = FirebaseAuth.instance.currentUser!.uid;
      const libraryId = FirestoreService.defaultLibraryId;
      final pendingService = PendingExpenseSubmissionService.instance;
      final existingPending = await pendingService.read();
      final pending = existingPending?.matches(
                ownerUid: ownerUid,
                libraryId: libraryId,
                title: expenseTitle,
                amount: amount,
              ) ==
              true
          ? existingPending!
          : PendingExpenseSubmission(
              ownerUid: ownerUid,
              libraryId: libraryId,
              expenseId: FirebaseFirestore.instance
                  .collection('users')
                  .doc(ownerUid)
                  .collection('libraries')
                  .doc(libraryId)
                  .collection('expenses')
                  .doc()
                  .id,
              normalizedTitle: normalizeExpenseTitle(expenseTitle),
              normalizedAmount: amount,
              createdAt: DateTime.now().toUtc(),
            );
      await pendingService.write(pending);

      await FirestoreService.instance.addExpense(
        expenseId: pending.expenseId,
        title: expenseTitle,
        amount: amount,
      );
      await pendingService.clear();

      if (!mounted) return;

      showMessage('Expense saved successfully.');

      titleController.text = selectedType;
      amountController.clear();
      noteController.clear();
    } catch (e) {
      showMessage('Failed to save expense: $e', error: true);
    } finally {
      if (mounted) setState(() => isLoading = false);
    }
  }

  void selectExpenseType(Map<String, dynamic> item) {
    setState(() {
      selectedType = item['title'] as String;
      titleController.text = selectedType;
    });
  }

  InputDecoration inputDecoration({
    required String hint,
    required IconData icon,
    Widget? suffixIcon,
  }) {
    return InputDecoration(
      hintText: hint,
      prefixIcon: Icon(icon, color: const Color(0xff7c3aed)),
      suffixIcon: suffixIcon,
      filled: true,
      fillColor: Colors.white,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: const BorderSide(color: Color(0xffe5e7eb)),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: const BorderSide(color: Color(0xffe5e7eb)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: const BorderSide(color: Color(0xff7c3aed), width: 1.4),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: const BorderSide(color: Colors.red),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: const BorderSide(color: Colors.red),
      ),
    );
  }

  Widget _header() {
    final width = MediaQuery.of(context).size.width;
    final isSmall = width < 360;

    return Container(
      width: double.infinity,
      padding: EdgeInsets.fromLTRB(
        isSmall ? 16 : 22,
        isSmall ? 24 : 34,
        isSmall ? 16 : 22,
        isSmall ? 26 : 34,
      ),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0xffff7a18), Color(0xffef4444), Color(0xffec4899)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.only(
          bottomLeft: Radius.circular(34),
          bottomRight: Radius.circular(34),
        ),
      ),
      child: Stack(
        children: [
          Positioned(
            right: -8,
            bottom: -8,
            child: Icon(
              Icons.local_library_rounded,
              size: isSmall ? 82 : 110,
              color: Colors.white.withOpacity(.15),
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    height: isSmall ? 38 : 42,
                    width: isSmall ? 38 : 42,
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(.18),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: Colors.white30),
                    ),
                    child: const Icon(Icons.menu_book_rounded, color: Colors.white),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Text(
                      'Suneha Lib',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 21,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                ],
              ),
              SizedBox(height: isSmall ? 22 : 28),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  'Add Expense',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: isSmall ? 28 : 34,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Track and manage every library expense.',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: isSmall ? 13 : 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _typeCard(Map<String, dynamic> item) {
    final title = item['title'] as String;
    final icon = item['icon'] as IconData;
    final color = item['color'] as Color;
    final selected = selectedType == title;

    return LayoutBuilder(
      builder: (context, constraints) {
        final small = constraints.maxWidth < 110;

        return InkWell(
          onTap: () => selectExpenseType(item),
          borderRadius: BorderRadius.circular(16),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            padding: EdgeInsets.all(small ? 8 : 10),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: selected ? const Color(0xff7c3aed) : const Color(0xffe5e7eb),
                width: selected ? 1.8 : 1,
              ),
            ),
            child: Stack(
              children: [
                Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    CircleAvatar(
                      radius: small ? 20 : 24,
                      backgroundColor: color.withOpacity(.12),
                      child: Icon(icon, color: color, size: small ? 21 : 25),
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      height: 30,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          title,
                          textAlign: TextAlign.center,
                          maxLines: 2,
                          style: const TextStyle(
                            color: Color(0xff334155),
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                if (selected)
                  Positioned(
                    right: 0,
                    top: 0,
                    child: Container(
                      height: small ? 20 : 22,
                      width: small ? 20 : 22,
                      decoration: const BoxDecoration(
                        color: Color(0xff7c3aed),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.check_rounded,
                        color: Colors.white,
                        size: small ? 13 : 15,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _dateTimeBox({
    required String title,
    required String value,
    required IconData icon,
  }) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              color: Color(0xff334155),
              fontSize: 13,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 7),
          Container(
            height: MediaQuery.of(context).size.width < 360 ? 48 : 54,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xffe5e7eb)),
            ),
            child: Row(
              children: [
                Icon(icon, color: const Color(0xff7c3aed)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    value,
                    style: const TextStyle(
                      color: Color(0xff64748b),
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const Icon(
                  Icons.keyboard_arrow_down_rounded,
                  color: Color(0xff94a3b8),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _formCard() {
    final width = MediaQuery.of(context).size.width;
    final columns = width < 360
        ? 2
        : width < 650
        ? 3
        : 4;

    return Transform.translate(
      offset: const Offset(0, -28),
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 18),
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: Colors.white.withOpacity(.98),
          borderRadius: BorderRadius.circular(26),
          boxShadow: const [
            BoxShadow(
              color: Color(0x20000000),
              blurRadius: 24,
              offset: Offset(0, 10),
            ),
          ],
        ),
        child: Form(
          key: _formKey,
          child: ListView(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            children: [
              const Row(
                children: [
                  Icon(Icons.sell_outlined, color: Color(0xff7c3aed)),
                  SizedBox(width: 10),
                  Text(
                    'Select Expense Type',
                    style: TextStyle(
                      color: Color(0xff334155),
                      fontSize: 17,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              GridView.builder(
                itemCount: expenseTypes.length,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: columns,
                  crossAxisSpacing: width < 360 ? 8 : 10,
                  mainAxisSpacing: width < 360 ? 8 : 10,
                  mainAxisExtent: width < 360
                      ? 108
                      : width < 650
                      ? 118
                      : 126,
                ),
                itemBuilder: (context, index) => _typeCard(expenseTypes[index]),
              ),
              const SizedBox(height: 18),
              const Divider(),
              const SizedBox(height: 12),
              const Text(
                'Expense Title',
                style: TextStyle(
                  color: Color(0xff334155),
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 7),
              TextFormField(
                controller: titleController,
                textCapitalization: TextCapitalization.words,
                decoration: inputDecoration(
                  hint: 'Enter expense title',
                  icon: Icons.receipt_long_rounded,
                ),
                validator: (value) {
                  if (value == null || value.trim().isEmpty) {
                    return 'Expense title is required';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 14),
              const Text(
                'Amount (₹)',
                style: TextStyle(
                  color: Color(0xff334155),
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 7),
              TextFormField(
                controller: amountController,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: inputDecoration(
                  hint: 'Enter amount',
                  icon: Icons.currency_rupee_rounded,
                  suffixIcon: const Icon(
                    Icons.account_balance_wallet_outlined,
                    color: Color(0xff94a3b8),
                  ),
                ),
                validator: (value) {
                  if (value == null || value.trim().isEmpty) {
                    return 'Amount is required';
                  }

                  final amount = double.tryParse(value.trim());
                  if (amount == null || amount <= 0) {
                    return 'Please enter a valid amount';
                  }

                  return null;
                },
              ),
              const SizedBox(height: 14),
              width < 360
                  ? Column(
                children: [
                  Row(
                    children: [
                      _dateTimeBox(
                        title: 'Date',
                        value: _dateText(),
                        icon: Icons.calendar_month_rounded,
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      _dateTimeBox(
                        title: 'Time',
                        value: _timeText(),
                        icon: Icons.access_time_rounded,
                      ),
                    ],
                  ),
                ],
              )
                  : Row(
                children: [
                  _dateTimeBox(
                    title: 'Date',
                    value: _dateText(),
                    icon: Icons.calendar_month_rounded,
                  ),
                  const SizedBox(width: 12),
                  _dateTimeBox(
                    title: 'Time',
                    value: _timeText(),
                    icon: Icons.access_time_rounded,
                  ),
                ],
              ),
              const SizedBox(height: 14),
              const Text(
                'Note (Optional)',
                style: TextStyle(
                  color: Color(0xff334155),
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 7),
              TextFormField(
                controller: noteController,
                maxLines: 4,
                maxLength: 200,
                decoration: inputDecoration(
                  hint: 'Add a note about this expense...',
                  icon: Icons.edit_note_rounded,
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                height: width < 360 ? 52 : 58,
                child: ElevatedButton.icon(
                  onPressed: isLoading ? null : saveExpense,
                  style: ElevatedButton.styleFrom(
                    elevation: 8,
                    shadowColor: const Color(0x44ef4444),
                    backgroundColor: Colors.transparent,
                    padding: EdgeInsets.zero,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(18),
                    ),
                  ),
                  icon: const SizedBox.shrink(),
                  label: Ink(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(18),
                      gradient: const LinearGradient(
                        colors: [
                          Color(0xffff7a18),
                          Color(0xffef4444),
                          Color(0xffec4899),
                        ],
                      ),
                    ),
                    child: Center(
                      child: isLoading
                          ? const SizedBox(
                        height: 22,
                        width: 22,
                        child: CircularProgressIndicator(
                          color: Colors.white,
                          strokeWidth: 2.4,
                        ),
                      )
                          : const Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.save_rounded, color: Colors.white),
                          SizedBox(width: 12),
                          Text(
                            'Save Expense',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 16,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _footerText() {
    return Transform.translate(
      offset: const Offset(0, -12),
      child: const Padding(
        padding: EdgeInsets.symmetric(horizontal: 20),
        child: Text(
          'Record daily library expenses. The dashboard will update automatically.',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: Color(0xff64748b),
            fontSize: 12,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xfff4f7fb),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.only(
            bottom: MediaQuery.of(context).padding.bottom + 80,
          ),
          child: Column(
            children: [
              _header(),
              _formCard(),
              _footerText(),
            ],
          ),
        ),
      ),
    );
  }
}
