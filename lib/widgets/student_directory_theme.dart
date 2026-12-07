import 'package:flutter/material.dart';

/// Shared theme tokens matching Dashboard Clean Light (with safe Dark mode
/// fallback) across Set Student App and Student Requests screens.
class DirectoryUiPalette {
  const DirectoryUiPalette({
    required this.isDark,
    required this.primary,
    required this.onPrimary,
    required this.indigo,
    required this.blue,
    required this.teal,
    required this.amber,
    required this.appBarBg,
    required this.headerForeground,
    required this.pageBg,
    required this.cardBg,
    required this.cardBorder,
    required this.inputFill,
    required this.textPrimary,
    required this.textSecondary,
    required this.softAccentBg,
    required this.softAccentBorder,
    required this.accentText,
    required this.accentIcon,
    required this.successBg,
    required this.successBorder,
    required this.successText,
    required this.warningBg,
    required this.warningBorder,
    required this.warningText,
    required this.dangerBg,
    required this.dangerBorder,
    required this.dangerText,
    required this.infoBg,
    required this.infoText,
  });

  final bool isDark;
  final Color primary;
  final Color onPrimary;
  final Color indigo;
  final Color blue;
  final Color teal;
  final Color amber;
  final Color appBarBg;
  final Color headerForeground;
  final Color pageBg;
  final Color cardBg;
  final Color cardBorder;
  final Color inputFill;
  final Color textPrimary;
  final Color textSecondary;
  final Color softAccentBg;
  final Color softAccentBorder;
  final Color accentText;
  final Color accentIcon;
  final Color successBg;
  final Color successBorder;
  final Color successText;
  final Color warningBg;
  final Color warningBorder;
  final Color warningText;
  final Color dangerBg;
  final Color dangerBorder;
  final Color dangerText;
  final Color infoBg;
  final Color infoText;

  factory DirectoryUiPalette.of(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    return DirectoryUiPalette(
      isDark: isDark,
      primary: isDark ? const Color(0xff60a5fa) : const Color(0xff2563eb),
      onPrimary: isDark ? const Color(0xff0f172a) : Colors.white,
      indigo: const Color(0xff4f46e5),
      blue: isDark ? const Color(0xff60a5fa) : const Color(0xff2563eb),
      teal: const Color(0xff14b8a6),
      amber: const Color(0xfff59e0b),
      appBarBg: isDark ? cs.surface : const Color(0xff2563eb),
      headerForeground: isDark ? cs.onSurface : Colors.white,
      pageBg: isDark ? theme.scaffoldBackgroundColor : Colors.white,
      cardBg: isDark ? cs.surfaceContainerLow : Colors.white,
      cardBorder: isDark
          ? cs.outlineVariant.withValues(alpha: 0.55)
          : const Color(0xffe2e8f0),
      inputFill: isDark
          ? cs.surfaceContainerHighest.withValues(alpha: 0.45)
          : const Color(0xfff8fafc),
      textPrimary: isDark ? cs.onSurface : const Color(0xff0f172a),
      textSecondary: isDark ? cs.onSurfaceVariant : const Color(0xff64748b),
      softAccentBg: isDark
          ? cs.primaryContainer.withValues(alpha: 0.35)
          : const Color(0xffeff6ff),
      softAccentBorder:
          isDark ? cs.primary.withValues(alpha: 0.45) : const Color(0xffbfdbfe),
      accentText: isDark ? cs.primaryContainer : const Color(0xff1d4ed8),
      accentIcon: isDark ? const Color(0xffa78bfa) : const Color(0xff7c3aed),
      successBg: isDark ? const Color(0xff052e16) : const Color(0xffecfdf5),
      successBorder: isDark ? const Color(0xff166534) : const Color(0xffa7f3d0),
      successText: isDark ? const Color(0xff4ade80) : const Color(0xff15803d),
      warningBg: isDark ? const Color(0xff451a03) : const Color(0xfffffbeb),
      warningBorder: isDark ? const Color(0xff92400e) : const Color(0xfffde68a),
      warningText: isDark ? const Color(0xfffbbf24) : const Color(0xffb45309),
      dangerBg: isDark ? const Color(0xff450a0a) : const Color(0xfffef2f2),
      dangerBorder: isDark ? const Color(0xff991b1b) : const Color(0xfffca5a5),
      dangerText: isDark ? const Color(0xfff87171) : const Color(0xffdc2626),
      infoBg: isDark ? const Color(0xff0c4a6e) : const Color(0xffe0f2fe),
      infoText: isDark ? const Color(0xff38bdf8) : const Color(0xff0369a1),
    );
  }
}

/// Clean Dashboard-style container card with optional padding & border override.
Widget buildDirectoryCard(
  DirectoryUiPalette palette, {
  required Widget child,
  EdgeInsets padding = const EdgeInsets.all(16),
  double radius = 20,
}) {
  return Container(
    width: double.infinity,
    padding: padding,
    decoration: BoxDecoration(
      color: palette.cardBg,
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: palette.cardBorder),
      boxShadow: palette.isDark
          ? null
          : const [
              BoxShadow(
                color: Color(0x0c0f172a),
                blurRadius: 14,
                offset: Offset(0, 4),
              ),
            ],
    ),
    child: child,
  );
}

/// Stacks fields side-by-side on wide containers and vertically on tight screens.
Widget buildResponsiveFieldPair(
  BuildContext context, {
  required double availableWidth,
  required Widget first,
  required Widget second,
  int firstFlex = 1,
  int secondFlex = 1,
}) {
  final textScale = MediaQuery.textScalerOf(context).scale(1.0);
  final shouldStack = availableWidth < 290 || textScale > 1.38;
  if (shouldStack) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        first,
        const SizedBox(height: 12),
        second,
      ],
    );
  }
  return Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(flex: firstFlex, child: first),
      const SizedBox(width: 10),
      Expanded(flex: secondFlex, child: second),
    ],
  );
}

/// Full-screen error state shared by directory setup and requests screens.
Widget buildDirectoryErrorState(
  DirectoryUiPalette palette, {
  required String message,
  required VoidCallback onRetry,
}) {
  return Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: buildDirectoryCard(
          palette,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircleAvatar(
                radius: 26,
                backgroundColor: palette.dangerBg,
                child: Icon(
                  Icons.cloud_off_rounded,
                  size: 28,
                  color: palette.dangerText,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                message,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: palette.textPrimary,
                ),
              ),
              const SizedBox(height: 14),
              FilledButton.icon(
                onPressed: onRetry,
                style: FilledButton.styleFrom(
                  backgroundColor: palette.primary,
                  foregroundColor: palette.onPrimary,
                ),
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('Try Again'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Interactive reason picker shown before rejecting a student join request.
class RejectReasonDialog extends StatefulWidget {
  const RejectReasonDialog({super.key, required this.studentName});

  final String studentName;

  @override
  State<RejectReasonDialog> createState() => _RejectReasonDialogState();
}

class _RejectReasonDialogState extends State<RejectReasonDialog> {
  static const List<String> _quickReasons = <String>[
    'Selected shift seats are full right now',
    'Please call library before admission',
    'ID proof verification required first',
  ];

  final TextEditingController _noteCtrl = TextEditingController();

  @override
  void dispose() {
    _noteCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = DirectoryUiPalette.of(context);
    return AlertDialog(
      backgroundColor: palette.cardBg,
      title: Text(
        'Reject ${widget.studentName}?',
        style: TextStyle(
          fontWeight: FontWeight.w900,
          color: palette.textPrimary,
        ),
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: _quickReasons.map((reason) {
                return ActionChip(
                  label: Text(
                    reason,
                    style: const TextStyle(fontSize: 11.5),
                  ),
                  onPressed: () {
                    setState(() {
                      _noteCtrl.text = reason;
                    });
                  },
                );
              }).toList(growable: false),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _noteCtrl,
              maxLength: 200,
              maxLines: 2,
              decoration: InputDecoration(
                labelText: 'Optional reason for student',
                hintText: 'e.g. Selected shift seats are full right now',
                filled: true,
                fillColor: palette.inputFill,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: palette.dangerText,
            foregroundColor: Colors.white,
          ),
          onPressed: () => Navigator.pop(context, _noteCtrl.text.trim()),
          child: const Text('Reject'),
        ),
      ],
    );
  }
}
