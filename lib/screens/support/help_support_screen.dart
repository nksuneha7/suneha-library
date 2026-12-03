import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'faq_screen.dart';
import 'support_ticket_screen.dart';

class HelpSupportScreen extends StatelessWidget {
  const HelpSupportScreen({super.key});

  static const String supportPhone = '9992160175';
  static const String supportEmail = 'support.sunehalibrary@gmail.com';
  static const String appVersion = '1.0.0';

  Future<void> _openUri(BuildContext context, Uri uri) async {
    try {
      final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!launched && context.mounted) {
        _showSnack(context, 'Unable to open this support option.');
      }
    } catch (_) {
      if (context.mounted) {
        _showSnack(context, 'Unable to open this support option.');
      }
    }
  }

  void _showSnack(BuildContext context, String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
        backgroundColor: const Color(0xffdc2626),
      ),
    );
  }

  Future<void> _callSupport(BuildContext context) async {
    await _openUri(context, Uri.parse('tel:$supportPhone'));
  }

  Future<void> _whatsAppSupport(BuildContext context) async {
    final message = Uri.encodeComponent(
      'Hello Suneha Library Support, I need help.',
    );
    await _openUri(
      context,
      Uri.parse('https://wa.me/91$supportPhone?text=$message'),
    );
  }

  Future<void> _emailSupport(BuildContext context) async {
    final subject = Uri.encodeComponent('Suneha Library Support');
    final body = Uri.encodeComponent(
      'Hello Support Team,\n\nI need help with Suneha Library app.\n\nIssue details:\n',
    );
    await _openUri(
      context,
      Uri.parse('mailto:$supportEmail?subject=$subject&body=$body'),
    );
  }

  void _openTicket(BuildContext context) {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const SupportTicketScreen()),
    );
  }

  void _openFaq(BuildContext context) {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const FaqScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottomPadding = MediaQuery.of(context).padding.bottom;

    return Scaffold(
      backgroundColor: const Color(0xfff8fbff),
      appBar: AppBar(
        elevation: 0,
        scrolledUnderElevation: 0,
        backgroundColor: const Color(0xfff8fbff),
        foregroundColor: const Color(0xff0f172a),
        titleSpacing: 0,
        title: const Text(
          'Support Center',
          style: TextStyle(
            color: Color(0xff0f172a),
            fontWeight: FontWeight.w900,
          ),
        ),
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final pagePadding = _pagePadding(constraints.maxWidth);
            final contentWidth =
            constraints.maxWidth > 980 ? 900.0 : constraints.maxWidth;

            return Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: contentWidth),
                child: CustomScrollView(
                  keyboardDismissBehavior:
                  ScrollViewKeyboardDismissBehavior.onDrag,
                  slivers: [
                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(
                        pagePadding,
                        8,
                        pagePadding,
                        bottomPadding + pagePadding,
                      ),
                      sliver: SliverList(
                        delegate: SliverChildListDelegate([
                          const _HeaderHero(),
                          _SectionTitle(
                            title: 'Contact Support',
                            actionText: 'We are happy to help!',
                          ),
                          _ContactGrid(
                            onCall: () => _callSupport(context),
                            onWhatsApp: () => _whatsAppSupport(context),
                            onEmail: () => _emailSupport(context),
                          ),
                          _SectionTitle(
                            title: 'Quick Help',
                            actionText: 'Find quick solutions',
                          ),
                          _QuickHelpGrid(
                            onTap: () => _openTicket(context),
                          ),
                          _ReportProblemCard(
                            onTap: () => _openTicket(context),
                          ),
                          _SectionTitle(
                            title: 'Frequently Asked Questions',
                            actionText: 'View All',
                            onActionTap: () => _openFaq(context),
                          ),
                          const _FaqPanel(),
                          const _SectionTitle(title: 'Information'),
                          const _InfoPanel(),
                          Padding(
                            padding: const EdgeInsets.only(top: 18),
                            child: _WhatsAppBanner(
                              onTap: () => _whatsAppSupport(context),
                            ),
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

  double _pagePadding(double width) {
    if (width < 360) return 12;
    if (width < 700) return 16;
    return 28;
  }
}

class _HeaderHero extends StatelessWidget {
  const _HeaderHero();

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isCompact = constraints.maxWidth < 430;

        final titleBlock = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Support Center',
              style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                color: const Color(0xff0f172a),
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(height: 6),
            const Text(
              'Need help? We\'re here for you! 😊',
              style: TextStyle(
                color: Color(0xff475569),
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 9,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: const [
                _OnlineChip(),
                Text(
                  '•',
                  style: TextStyle(
                    color: Color(0xff64748b),
                    fontWeight: FontWeight.w900,
                  ),
                ),
                Text(
                  'Average response time: < 10 min',
                  style: TextStyle(
                    color: Color(0xff475569),
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ],
        );

        final art = Container(
          padding: EdgeInsets.all(isCompact ? 12 : 16),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xffede9fe), Color(0xffeef2ff)],
            ),
            borderRadius: BorderRadius.circular(26),
          ),
          child: Icon(
            Icons.headset_mic_rounded,
            color: const Color(0xff7c3aed),
            size: isCompact ? 46 : 68,
          ),
        );

        if (isCompact) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: titleBlock,
          );
        }

        return Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Row(
            children: [
              Expanded(child: titleBlock),
              const SizedBox(width: 16),
              Flexible(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: FittedBox(child: art),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _OnlineChip extends StatelessWidget {
  const _OnlineChip();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
      decoration: BoxDecoration(
        color: const Color(0xffdcfce7),
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: const Color(0xffbbf7d0)),
      ),
      child: const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.circle, color: Color(0xff22c55e), size: 12),
          SizedBox(width: 7),
          Text(
            'Support Online',
            style: TextStyle(
              color: Color(0xff16a34a),
              fontWeight: FontWeight.w900,
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  final String title;
  final String? actionText;
  final VoidCallback? onActionTap;

  const _SectionTitle({
    required this.title,
    this.actionText,
    this.onActionTap,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 22, 2, 10),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Color(0xff0f172a),
                fontSize: 18,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
          if (actionText != null)
            InkWell(
              onTap: onActionTap,
              borderRadius: BorderRadius.circular(12),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                child: Text(
                  actionText!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: onActionTap == null
                        ? const Color(0xff475569)
                        : const Color(0xff7c3aed),
                    fontWeight: FontWeight.w900,
                    fontSize: 13,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _ContactGrid extends StatelessWidget {
  final VoidCallback onCall;
  final VoidCallback onWhatsApp;
  final VoidCallback onEmail;

  const _ContactGrid({
    required this.onCall,
    required this.onWhatsApp,
    required this.onEmail,
  });

  @override
  Widget build(BuildContext context) {
    return _ResponsiveWrap(
      minTileWidth: 150,
      maxColumns: 3,
      spacing: 12,
      children: [
        _ContactCard(
          title: 'Call Support',
          value: '+91 ${HelpSupportScreen.supportPhone}',
          buttonText: 'Tap to Call',
          icon: Icons.call_rounded,
          color: const Color(0xff16a34a),
          onTap: onCall,
        ),
        _ContactCard(
          title: 'WhatsApp Support',
          value: '+91 ${HelpSupportScreen.supportPhone}',
          buttonText: 'Chat on WhatsApp',
          icon: Icons.chat_rounded,
          color: const Color(0xff16a34a),
          onTap: onWhatsApp,
        ),
        _ContactCard(
          title: 'Email Support',
          value: HelpSupportScreen.supportEmail,
          buttonText: 'Send Email',
          icon: Icons.email_rounded,
          color: const Color(0xff2563eb),
          onTap: onEmail,
        ),
      ],
    );
  }
}

class _ContactCard extends StatelessWidget {
  final String title;
  final String value;
  final String buttonText;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  const _ContactCard({
    required this.title,
    required this.value,
    required this.buttonText,
    required this.icon,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: color.withValues(alpha: .045),
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: color.withValues(alpha: .15)),
            boxShadow: const [
              BoxShadow(
                color: Color(0x08000000),
                blurRadius: 12,
                offset: Offset(0, 6),
              ),
            ],
          ),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final small = constraints.maxWidth < 180;

              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  CircleAvatar(
                    radius: small ? 20 : 24,
                    backgroundColor: color,
                    child: Icon(
                      icon,
                      color: Colors.white,
                      size: small ? 20 : 24,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: color,
                      fontSize: small ? 13 : 15,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: const Color(0xff475569),
                      fontWeight: FontWeight.w700,
                      fontSize: small ? 11 : 12,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Container(
                      padding: EdgeInsets.symmetric(
                        horizontal: small ? 9 : 11,
                        vertical: small ? 7 : 8,
                      ),
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: .09),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: color.withValues(alpha: .14)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(icon, color: color, size: small ? 14 : 16),
                          const SizedBox(width: 7),
                          Flexible(
                            child: Text(
                              buttonText,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: color,
                                fontWeight: FontWeight.w900,
                                fontSize: small ? 11 : 12,
                              ),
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
        ),
      ),
    );
  }
}

class _QuickHelpGrid extends StatelessWidget {
  final VoidCallback onTap;

  const _QuickHelpGrid({required this.onTap});

  @override
  Widget build(BuildContext context) {
    return _ResponsiveWrap(
      minTileWidth: 210,
      maxColumns: 3,
      spacing: 12,
      children: [
        _QuickHelpTile(
          title: 'Login Issue',
          subtitle: 'Help with login related problems',
          icon: Icons.vpn_key_rounded,
          color: const Color(0xff7c3aed),
          onTap: onTap,
        ),
        _QuickHelpTile(
          title: 'Fee Issue',
          subtitle: 'Problems with fee collection or dues',
          icon: Icons.currency_rupee_rounded,
          color: const Color(0xfff97316),
          onTap: onTap,
        ),
        _QuickHelpTile(
          title: 'Seat Issue',
          subtitle: 'Seat booking or change related',
          icon: Icons.event_seat_rounded,
          color: const Color(0xff2563eb),
          onTap: onTap,
        ),
        _QuickHelpTile(
          title: 'Payment Issue',
          subtitle: 'Payment failed or receipt problems',
          icon: Icons.payment_rounded,
          color: const Color(0xff16a34a),
          onTap: onTap,
        ),
        _QuickHelpTile(
          title: 'Bug Report',
          subtitle: 'Found a bug? Let us know',
          icon: Icons.bug_report_rounded,
          color: const Color(0xffef4444),
          onTap: onTap,
        ),
        _QuickHelpTile(
          title: 'Feature Request',
          subtitle: 'Suggest a new feature',
          icon: Icons.post_add_rounded,
          color: const Color(0xff8b5cf6),
          onTap: onTap,
        ),
      ],
    );
  }
}

class _QuickHelpTile extends StatelessWidget {
  final String title;
  final String subtitle;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  const _QuickHelpTile({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xffe2e8f0)),
            boxShadow: const [
              BoxShadow(
                color: Color(0x07000000),
                blurRadius: 12,
                offset: Offset(0, 6),
              ),
            ],
          ),
          child: Row(
            children: [
              CircleAvatar(
                radius: 20,
                backgroundColor: color.withValues(alpha: .12),
                child: Icon(icon, color: color, size: 22),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Color(0xff0f172a),
                        fontWeight: FontWeight.w900,
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Color(0xff64748b),
                        fontWeight: FontWeight.w600,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(
                Icons.chevron_right_rounded,
                color: Color(0xff64748b),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ReportProblemCard extends StatelessWidget {
  final VoidCallback onTap;

  const _ReportProblemCard({required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 18),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          gradient: const LinearGradient(
            colors: [Color(0xfff5f3ff), Color(0xfffaf5ff)],
          ),
          border: Border.all(color: const Color(0xffddd6fe)),
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final compact = constraints.maxWidth < 420;

            final left = Row(
              children: [
                CircleAvatar(
                  radius: compact ? 24 : 30,
                  backgroundColor: const Color(0xffede9fe),
                  child: Icon(
                    Icons.edit_document,
                    color: const Color(0xff7c3aed),
                    size: compact ? 26 : 32,
                  ),
                ),
                const SizedBox(width: 14),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Report a Problem',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Color(0xff7c3aed),
                          fontWeight: FontWeight.w900,
                          fontSize: 16,
                        ),
                      ),
                      SizedBox(height: 4),
                      Text(
                        'Can\'t find what you\'re looking for? Let us know, we\'ll fix it.',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Color(0xff475569),
                          fontWeight: FontWeight.w600,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            );

            final button = FilledButton.icon(
              onPressed: onTap,
              icon: const Icon(Icons.chevron_right_rounded),
              label: const Text('Report Now'),
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xff7c3aed),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
              ),
            );

            if (compact) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  left,
                  const SizedBox(height: 12),
                  button,
                ],
              );
            }

            return Row(
              children: [
                Expanded(child: left),
                const SizedBox(width: 12),
                button,
              ],
            );
          },
        ),
      ),
    );
  }
}

class _FaqPanel extends StatelessWidget {
  const _FaqPanel();

  static const items = [
    _FaqItem(
      question: 'How do I add a student?',
      answer:
      'Open Add Student, fill student details, select seat, enter fee and validity, then save.',
    ),
    _FaqItem(
      question: 'How do I collect fee?',
      answer:
      'Open Pay Fee, select the student, enter the amount and complete the payment.',
    ),
    _FaqItem(
      question: 'How do I download a receipt?',
      answer:
      'After fee payment, open the receipt screen and use download or share option.',
    ),
    _FaqItem(
      question: 'How do I change a seat?',
      answer:
      'Open Student Profile, tap Change Seat, select an available seat and save.',
    ),
    _FaqItem(
      question: 'Is data backup available?',
      answer:
      'Yes. Data is stored securely in Firebase Firestore cloud storage.',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: _panelDecoration(),
      child: Column(
        children: items.map((item) {
          return Theme(
            data: Theme.of(context).copyWith(
              dividerColor: Colors.transparent,
              splashColor: const Color(0xff7c3aed).withValues(alpha: .05),
            ),
            child: ExpansionTile(
              leading: const CircleAvatar(
                radius: 14,
                backgroundColor: Color(0xfff3e8ff),
                child: Icon(
                  Icons.question_mark_rounded,
                  color: Color(0xff7c3aed),
                  size: 15,
                ),
              ),
              tilePadding: const EdgeInsets.symmetric(horizontal: 12),
              childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              iconColor: const Color(0xff7c3aed),
              collapsedIconColor: const Color(0xff64748b),
              title: Text(
                item.question,
                style: const TextStyle(
                  color: Color(0xff0f172a),
                  fontWeight: FontWeight.w900,
                  fontSize: 13,
                ),
              ),
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    item.answer,
                    style: const TextStyle(
                      color: Color(0xff475569),
                      fontWeight: FontWeight.w600,
                      height: 1.35,
                      fontSize: 12,
                    ),
                  ),
                ),
              ],
            ),
          );
        }).toList(),
      ),
    );
  }
}

class _FaqItem {
  final String question;
  final String answer;

  const _FaqItem({
    required this.question,
    required this.answer,
  });
}

class _InfoPanel extends StatelessWidget {
  const _InfoPanel();

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: _panelDecoration(),
      child: const Column(
        children: [
          _InfoTile(
            icon: Icons.info_outline_rounded,
            color: Color(0xff7c3aed),
            title: 'About Us',
            subtitle: 'Know more about Suneha Library',
          ),
          _InfoTile(
            icon: Icons.privacy_tip_outlined,
            color: Color(0xff2563eb),
            title: 'Privacy Policy',
            subtitle: 'Read our privacy policy',
          ),
          _InfoTile(
            icon: Icons.description_outlined,
            color: Color(0xff16a34a),
            title: 'Terms & Conditions',
            subtitle: 'Read our terms and conditions',
          ),
          _InfoTile(
            icon: Icons.apps_rounded,
            color: Color(0xfff97316),
            title: 'App Information',
            subtitle: 'Version 1.0.0  •  Build 1',
            isLast: true,
          ),
        ],
      ),
    );
  }
}

class _InfoTile extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final bool isLast;

  const _InfoTile({
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    this.isLast = false,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        ListTile(
          onTap: () {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(title),
                behavior: SnackBarBehavior.floating,
              ),
            );
          },
          leading: CircleAvatar(
            radius: 18,
            backgroundColor: color.withValues(alpha: .10),
            child: Icon(icon, color: color, size: 20),
          ),
          title: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Color(0xff0f172a),
              fontWeight: FontWeight.w900,
              fontSize: 13,
            ),
          ),
          subtitle: Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Color(0xff64748b),
              fontWeight: FontWeight.w600,
              fontSize: 11,
            ),
          ),
          trailing: const Icon(Icons.chevron_right_rounded),
        ),
        if (!isLast)
          const Divider(height: 1, indent: 70, endIndent: 12),
      ],
    );
  }
}

class _WhatsAppBanner extends StatelessWidget {
  final VoidCallback onTap;

  const _WhatsAppBanner({required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: Material(
          color: const Color(0xff16a34a),
          borderRadius: BorderRadius.circular(99),
          elevation: 10,
          shadowColor: const Color(0x5516a34a),
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(99),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final compact = constraints.maxWidth < 430;

                  if (compact) {
                    return const Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.chat_rounded, color: Colors.white),
                        SizedBox(width: 10),
                        Flexible(
                          child: Text(
                            'Chat on WhatsApp',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w900,
                              fontSize: 15,
                            ),
                          ),
                        ),
                      ],
                    );
                  }

                  return const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.chat_rounded, color: Colors.white),
                      SizedBox(width: 10),
                      Flexible(
                        child: Text(
                          'Chat on WhatsApp',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w900,
                            fontSize: 15,
                          ),
                        ),
                      ),
                      SizedBox(width: 14),
                      DecoratedBox(
                        decoration: BoxDecoration(color: Colors.white24),
                        child: SizedBox(width: 1, height: 22),
                      ),
                      SizedBox(width: 14),
                      Flexible(
                        child: Text(
                          'We usually reply within a few minutes.',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ResponsiveWrap extends StatelessWidget {
  final double minTileWidth;
  final int maxColumns;
  final double spacing;
  final List<Widget> children;

  const _ResponsiveWrap({
    required this.minTileWidth,
    required this.maxColumns,
    required this.spacing,
    required this.children,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final calculated = (constraints.maxWidth / minTileWidth).floor();
        final columns = calculated.clamp(1, maxColumns);
        final itemWidth =
            (constraints.maxWidth - ((columns - 1) * spacing)) / columns;

        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: children
              .map(
                (child) => SizedBox(
              width: itemWidth,
              child: child,
            ),
          )
              .toList(),
        );
      },
    );
  }
}

BoxDecoration _panelDecoration() {
  return BoxDecoration(
    color: Colors.white,
    borderRadius: BorderRadius.circular(18),
    boxShadow: const [
      BoxShadow(
        color: Color(0x0d000000),
        blurRadius: 16,
        offset: Offset(0, 8),
      ),
    ],
  );
}
