import 'package:flutter/material.dart';
import 'help_support_screen.dart';

class FaqScreen extends StatefulWidget {
  const FaqScreen({super.key});

  @override
  State<FaqScreen> createState() => _FaqScreenState();
}

class _FaqScreenState extends State<FaqScreen> {
  final TextEditingController _searchController = TextEditingController();

  String _selectedCategory = 'All';
  String _searchText = '';

  final List<_FaqItem> _faqs = const [
    _FaqItem(
      category: 'Student',
      question: 'How do I add a student?',
      answer:
      'Tap Add Student from the dashboard. Fill student details, seat, fee amount, initial paid amount, and validity days, then tap Save Student.',
      icon: Icons.person_add_alt_1_rounded,
    ),
    _FaqItem(
      category: 'Student',
      question: 'How do I edit a student?',
      answer:
      'Open the student profile, tap Edit Details, make the required changes, and save.',
      icon: Icons.edit_rounded,
    ),
    _FaqItem(
      category: 'Seat',
      question: 'How do I change a seat?',
      answer:
      'Open the student profile, tap Change Seat, select an available seat, and confirm.',
      icon: Icons.swap_horiz_rounded,
    ),
    _FaqItem(
      category: 'Seat',
      question: 'Why does the seat already assigned error appear?',
      answer:
      'This appears when the selected seat is already assigned to another student. Please choose an empty seat from the available seat list.',
      icon: Icons.event_seat_rounded,
    ),
    _FaqItem(
      category: 'Fee',
      question: 'How does initial payment work?',
      answer:
      'If the fee is Rs. 500 and Rs. 200 is paid initially, Rs. 300 remains pending. The due date is calculated from join date plus validity days.',
      icon: Icons.payments_rounded,
    ),
    _FaqItem(
      category: 'Fee',
      question: 'Does due date change when pending fee is cleared?',
      answer:
      'No. Clearing pending fee does not change the current due date. The due date moves only when the billing processor runs for a due cycle.',
      icon: Icons.calendar_month_rounded,
    ),
    _FaqItem(
      category: 'Fee',
      question: 'What is the source of the pending amount?',
      answer:
      'The Pending screen uses the Firestore pendingFee field as the source of truth. The UI does not convert feeAmount into pending amount based on due date.',
      icon: Icons.pending_actions_rounded,
    ),
    _FaqItem(
      category: 'Wallet',
      question: 'What is advance wallet?',
      answer:
      'If a student pays extra after clearing pending fee, the extra amount is stored in advanceBalance or wallet.',
      icon: Icons.account_balance_wallet_rounded,
    ),
    _FaqItem(
      category: 'Wallet',
      question: 'How is wallet money used on due date?',
      answer:
      'On the due date, processDueStudents checks the wallet. If the wallet has enough balance for the cycle fee, the fee is adjusted from wallet.',
      icon: Icons.savings_rounded,
    ),
    _FaqItem(
      category: 'Receipt',
      question: 'How do I share a receipt?',
      answer:
      'After fee payment, the receipt screen opens. You can share the receipt as PDF or through WhatsApp from there.',
      icon: Icons.receipt_long_rounded,
    ),
    _FaqItem(
      category: 'Backup',
      question: 'Is data backed up?',
      answer:
      'Data is saved securely in Firebase Firestore cloud and can be accessed again with the same login.',
      icon: Icons.cloud_done_rounded,
    ),
    _FaqItem(
      category: 'Account',
      question: 'What should I do if login has an issue?',
      answer:
      'Check your internet connection and log in with the correct account. If the problem continues, contact support from the Help & Support screen.',
      icon: Icons.lock_person_rounded,
    ),
  ];

  List<String> get _categories {
    final set = <String>{'All'};
    for (final faq in _faqs) {
      set.add(faq.category);
    }
    return set.toList();
  }

  List<_FaqItem> get _filteredFaqs {
    return _faqs.where((faq) {
      final categoryMatch =
          _selectedCategory == 'All' || faq.category == _selectedCategory;

      final query = _searchText.trim().toLowerCase();
      final searchMatch = query.isEmpty ||
          faq.question.toLowerCase().contains(query) ||
          faq.answer.toLowerCase().contains(query) ||
          faq.category.toLowerCase().contains(query);

      return categoryMatch && searchMatch;
    }).toList();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Color _categoryColor(String category) {
    switch (category.toLowerCase()) {
      case 'student':
        return const Color(0xff4f46e5);
      case 'seat':
        return const Color(0xff2563eb);
      case 'fee':
        return const Color(0xfff97316);
      case 'wallet':
        return const Color(0xff0f766e);
      case 'receipt':
        return const Color(0xff7c3aed);
      case 'backup':
        return const Color(0xff16a34a);
      case 'account':
        return const Color(0xffef4444);
      default:
        return const Color(0xff4f46e5);
    }
  }

  @override
  Widget build(BuildContext context) {
    final filteredFaqs = _filteredFaqs;

    return Scaffold(
      backgroundColor: const Color(0xfff4f7fb),
      appBar: AppBar(
        elevation: 0,
        foregroundColor: Colors.white,
        title: const Text(
          'FAQs',
          style: TextStyle(fontWeight: FontWeight.w900),
        ),
        actions: [
          IconButton(
            tooltip: 'Support',
            onPressed: () {
              Navigator.pushReplacement(
                context,
                MaterialPageRoute(
                  builder: (_) => const HelpSupportScreen(),
                ),
              );
            },
            icon: const Icon(Icons.support_agent_rounded),
          ),
        ],
        flexibleSpace: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              colors: [Color(0xff4f46e5), Color(0xff7c3aed), Color(0xff2563eb)],
              begin: Alignment.centerLeft,
              end: Alignment.centerRight,
            ),
          ),
        ),
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final maxWidth = constraints.maxWidth > 760 ? 720.0 : double.infinity;

            return Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: maxWidth),
                child: CustomScrollView(
                  keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                  slivers: [
                    SliverPadding(
                      padding: const EdgeInsets.all(16),
                      sliver: SliverList(
                        delegate: SliverChildListDelegate.fixed([
                          _HeaderCard(totalFaqs: _faqs.length),
                          const SizedBox(height: 16),
                          _SearchBox(
                            controller: _searchController,
                            onChanged: (value) {
                              setState(() => _searchText = value);
                            },
                          ),
                          const SizedBox(height: 14),
                          _CategoryChips(
                            categories: _categories,
                            selectedCategory: _selectedCategory,
                            colorBuilder: _categoryColor,
                            onSelected: (category) {
                              setState(() => _selectedCategory = category);
                            },
                          ),
                          const SizedBox(height: 16),
                          if (filteredFaqs.isEmpty)
                            const _EmptyFaqBox()
                          else
                            Text(
                              '${filteredFaqs.length} questions found',
                              style: const TextStyle(
                                color: Color(0xff64748b),
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          if (filteredFaqs.isNotEmpty) const SizedBox(height: 10),
                        ]),
                      ),
                    ),
                    if (filteredFaqs.isNotEmpty)
                      SliverPadding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                        sliver: SliverList.builder(
                          itemCount: filteredFaqs.length,
                          itemBuilder: (context, index) {
                            final faq = filteredFaqs[index];
                            return _FaqCard(
                              faq: faq,
                              color: _categoryColor(faq.category),
                            );
                          },
                        ),
                      ),
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 22),
                      sliver: SliverList(
                        delegate: SliverChildListDelegate.fixed([
                          _StillNeedHelpCard(
                            onTap: () {
                              Navigator.pushReplacement(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => const HelpSupportScreen(),
                                ),
                              );
                            },
                          ),
                        ]),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _FaqItem {
  final String category;
  final String question;
  final String answer;
  final IconData icon;

  const _FaqItem({
    required this.category,
    required this.question,
    required this.answer,
    required this.icon,
  });
}

class _HeaderCard extends StatelessWidget {
  final int totalFaqs;

  const _HeaderCard({required this.totalFaqs});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(30),
        gradient: const LinearGradient(
          colors: [Color(0xff4f46e5), Color(0xff7c3aed), Color(0xff2563eb)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x334f46e5),
            blurRadius: 24,
            offset: Offset(0, 12),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            height: 64,
            width: 64,
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(.18),
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white.withOpacity(.24)),
            ),
            child: const Icon(
              Icons.help_rounded,
              color: Colors.white,
              size: 36,
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Help Topics',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 26,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  '$totalFaqs common questions for Suneha Library',
                  style: const TextStyle(
                    color: Colors.white70,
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

class _SearchBox extends StatelessWidget {
  final TextEditingController controller;
  final ValueChanged<String> onChanged;

  const _SearchBox({
    required this.controller,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        boxShadow: const [
          BoxShadow(
            color: Color(0x12000000),
            blurRadius: 16,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: TextField(
        controller: controller,
        onChanged: onChanged,
        decoration: const InputDecoration(
          border: InputBorder.none,
          icon: Icon(Icons.search_rounded, color: Color(0xff4f46e5)),
          hintText: 'Search FAQ...',
          hintStyle: TextStyle(
            fontWeight: FontWeight.w700,
            color: Color(0xff94a3b8),
          ),
        ),
      ),
    );
  }
}

class _CategoryChips extends StatelessWidget {
  final List<String> categories;
  final String selectedCategory;
  final Color Function(String category) colorBuilder;
  final ValueChanged<String> onSelected;

  const _CategoryChips({
    required this.categories,
    required this.selectedCategory,
    required this.colorBuilder,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: categories.map((category) {
          final selected = category == selectedCategory;
          final color = colorBuilder(category);

          return Padding(
            padding: const EdgeInsets.only(right: 9),
            child: ChoiceChip(
              selected: selected,
              label: Text(
                category,
                style: TextStyle(
                  color: selected ? Colors.white : color,
                  fontWeight: FontWeight.w900,
                ),
              ),
              selectedColor: color,
              backgroundColor: color.withOpacity(.08),
              side: BorderSide(color: color.withOpacity(.20)),
              onSelected: (_) => onSelected(category),
            ),
          );
        }).toList(),
      ),
    );
  }
}

class _FaqCard extends StatelessWidget {
  final _FaqItem faq;
  final Color color;

  const _FaqCard({
    required this.faq,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        boxShadow: const [
          BoxShadow(
            color: Color(0x10000000),
            blurRadius: 14,
            offset: Offset(0, 7),
          ),
        ],
      ),
      child: Theme(
        data: Theme.of(context).copyWith(
          dividerColor: Colors.transparent,
          splashColor: color.withOpacity(.08),
          highlightColor: color.withOpacity(.04),
        ),
        child: ExpansionTile(
          tilePadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          leading: CircleAvatar(
            radius: 21,
            backgroundColor: color.withOpacity(.10),
            child: Icon(faq.icon, color: color, size: 22),
          ),
          title: Text(
            faq.question,
            style: const TextStyle(
              color: Color(0xff0f172a),
              fontWeight: FontWeight.w900,
              fontSize: 15.5,
            ),
          ),
          subtitle: Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              faq.category,
              style: TextStyle(
                color: color,
                fontWeight: FontWeight.w800,
                fontSize: 12,
              ),
            ),
          ),
          iconColor: color,
          collapsedIconColor: color,
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                faq.answer,
                style: const TextStyle(
                  color: Color(0xff475569),
                  fontWeight: FontWeight.w600,
                  height: 1.45,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyFaqBox extends StatelessWidget {
  const _EmptyFaqBox();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 42, horizontal: 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(26),
      ),
      child: const Column(
        children: [
          Icon(Icons.search_off_rounded, color: Color(0xff94a3b8), size: 58),
          SizedBox(height: 12),
          Text(
            'No FAQ found',
            style: TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.w900,
              color: Color(0xff334155),
            ),
          ),
          SizedBox(height: 6),
          Text(
            'Try another keyword or category.',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Color(0xff64748b),
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _StillNeedHelpCard extends StatelessWidget {
  final VoidCallback onTap;

  const _StillNeedHelpCard({required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(26),
        gradient: const LinearGradient(
          colors: [Color(0xfffffbeb), Color(0xfffff7ed)],
        ),
        border: Border.all(color: const Color(0xffffe7a3)),
      ),
      child: Row(
        children: [
          const CircleAvatar(
            radius: 25,
            backgroundColor: Color(0xffffedd5),
            child: Icon(Icons.support_agent_rounded, color: Color(0xfff97316)),
          ),
          const SizedBox(width: 14),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Still need help?',
                  style: TextStyle(
                    color: Color(0xff0f172a),
                    fontWeight: FontWeight.w900,
                    fontSize: 16,
                  ),
                ),
                SizedBox(height: 3),
                Text(
                  'Contact Suneha Library support.',
                  style: TextStyle(
                    color: Color(0xff64748b),
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          TextButton(
            onPressed: onTap,
            child: const Text(
              'Support',
              style: TextStyle(fontWeight: FontWeight.w900),
            ),
          ),
        ],
      ),
    );
  }
}
