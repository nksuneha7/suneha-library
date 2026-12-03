import 'package:flutter/material.dart';

/// Tracks onboarding completion for a library owner's dashboard guide card.
class LibrarySetupProgress {
  const LibrarySetupProgress({
    required this.hasRoomSeats,
    required this.hasActiveShift,
    required this.hasStudents,
  });

  final bool hasRoomSeats;
  final bool hasActiveShift;
  final bool hasStudents;

  int get completedCount =>
      (hasRoomSeats ? 1 : 0) +
      (hasActiveShift ? 1 : 0) +
      (hasStudents ? 1 : 0);

  bool get isComplete => completedCount == 3;

  double get progressValue =>
      completedCount == 0 ? 0.08 : (completedCount / 3).clamp(0.0, 1.0);

  /// Shows the setup guide only when required initial setup is genuinely
  /// incomplete, avoiding any startup flash on established libraries.
  static bool shouldShowSetupGuide({
    required int totalSeats,
    required bool? hasActiveShift,
    required int totalStudents,
    bool hasInitialStudentsSnapshot = true,
    bool hasInitialStatsSnapshot = true,
  }) {
    if (!hasInitialStatsSnapshot) {
      return false;
    }
    if (totalSeats <= 0) {
      return true;
    }
    if (!hasInitialStudentsSnapshot || hasActiveShift == null) {
      return false;
    }
    return !hasActiveShift || totalStudents <= 0;
  }
}

class _SetupStepSpec {
  const _SetupStepSpec({
    required this.key,
    required this.chipLabel,
    required this.nextTitle,
    required this.nextSubtitle,
    required this.actionLabel,
    required this.isDone,
    required this.onTap,
  });

  final Key key;
  final String chipLabel;
  final String nextTitle;
  final String nextSubtitle;
  final String actionLabel;
  final bool isDone;
  final VoidCallback onTap;
}

/// Compact, guided 3-step onboarding card shown while initial library setup is incomplete.
class LibrarySetupGuideCard extends StatelessWidget {
  const LibrarySetupGuideCard({
    super.key,
    required this.progress,
    required this.onAddRoom,
    required this.onAddShift,
    required this.onAddStudent,
    this.isReadOnly = false,
    this.isTimeVerificationPending = false,
    this.isVerifyingTime = false,
    this.onReadOnlyTap,
    this.onVerifyTimeTap,
  });

  final LibrarySetupProgress progress;
  final VoidCallback onAddRoom;
  final VoidCallback onAddShift;
  final VoidCallback onAddStudent;
  final bool isReadOnly;
  final bool isTimeVerificationPending;
  final bool isVerifyingTime;
  final VoidCallback? onReadOnlyTap;
  final VoidCallback? onVerifyTimeTap;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final isSmall = width < 360;
    final doneCount = progress.completedCount;

    final steps = <_SetupStepSpec>[
      _SetupStepSpec(
        key: const Key('setup-step-room'),
        chipLabel: '1. Room',
        nextTitle: 'Step 1: Add Room & Seats',
        nextSubtitle: 'Create hall & seat numbers',
        actionLabel: 'Add Room',
        isDone: progress.hasRoomSeats,
        onTap: onAddRoom,
      ),
      _SetupStepSpec(
        key: const Key('setup-step-shift'),
        chipLabel: '2. Shift',
        nextTitle: 'Step 2: Create Shift',
        nextSubtitle: 'Set Morning / Evening / Full Day fee',
        actionLabel: 'Add Shift',
        isDone: progress.hasActiveShift,
        onTap: onAddShift,
      ),
      _SetupStepSpec(
        key: const Key('setup-step-student'),
        chipLabel: '3. Student',
        nextTitle: 'Step 3: Add First Student',
        nextSubtitle: 'Assign seat, shift & fee record',
        actionLabel: 'Add Student',
        isDone: progress.hasStudents,
        onTap: onAddStudent,
      ),
    ];

    final currentIndex = steps.indexWhere((step) => !step.isDone);
    final activeIndex = currentIndex >= 0 ? currentIndex : 0;
    final currentStep = steps[activeIndex];

    VoidCallback? resolveTap(_SetupStepSpec step) {
      if (step.isDone) return null;
      if (isReadOnly) {
        if (isTimeVerificationPending) {
          if (isVerifyingTime) return null;
          return onVerifyTimeTap ?? onReadOnlyTap ?? () {};
        }
        return onReadOnlyTap ?? () {};
      }
      return step.onTap;
    }

    final String ctaTitle;
    final String ctaSubtitle;
    final String ctaActionLabel;
    final showVerifySpinner =
        isReadOnly && isTimeVerificationPending && isVerifyingTime;
    if (showVerifySpinner) {
      ctaTitle = 'Verifying plan access';
      ctaSubtitle = 'Syncing server time, please wait...';
      ctaActionLabel = 'Verifying';
    } else if (isReadOnly && isTimeVerificationPending) {
      ctaTitle = 'Verifying plan access';
      ctaSubtitle = 'Tap Verify to sync server time & unlock setup';
      ctaActionLabel = 'Verify';
    } else if (isReadOnly) {
      ctaTitle = 'Subscription required';
      ctaSubtitle = 'Renew plan to unlock setup';
      ctaActionLabel = 'Plans';
    } else {
      ctaTitle = currentStep.nextTitle;
      ctaSubtitle = currentStep.nextSubtitle;
      ctaActionLabel = currentStep.actionLabel;
    }

    return Container(
      margin: EdgeInsets.fromLTRB(
        isSmall ? 12 : 18,
        8,
        isSmall ? 12 : 18,
        18,
      ),
      padding: EdgeInsets.all(isSmall ? 13 : 16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: const LinearGradient(
          colors: [Color(0xff6d28d9), Color(0xff2563eb)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x244f46e5),
            blurRadius: 14,
            offset: Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Container(
                width: isSmall ? 28 : 32,
                height: isSmall ? 28 : 32,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.withValues(alpha: 0.18),
                  border: Border.all(color: Colors.white24),
                ),
                child: Icon(
                  Icons.rocket_launch_rounded,
                  color: Colors.white,
                  size: isSmall ? 15 : 17,
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  'Quick Library Setup',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: isSmall ? 15.5 : 17,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: EdgeInsets.symmetric(
                  horizontal: isSmall ? 9 : 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: Colors.white24),
                ),
                child: Text(
                  '$doneCount/3 Done',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: isSmall ? 11 : 12,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: LinearProgressIndicator(
              value: progress.progressValue,
              minHeight: 5,
              backgroundColor: Colors.white24,
              valueColor: const AlwaysStoppedAnimation(Color(0xff22d3ee)),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: List<Widget>.generate(steps.length, (index) {
              final step = steps[index];
              final isCurrent = index == activeIndex && !step.isDone;
              return Expanded(
                child: Padding(
                  padding: EdgeInsets.only(
                    right: index == steps.length - 1 ? 0 : 6,
                  ),
                  child: _StepPillChip(
                    key: step.key,
                    label: step.chipLabel,
                    isDone: step.isDone,
                    isCurrent: isCurrent,
                    isCompact: isSmall,
                    onTap: resolveTap(step),
                  ),
                ),
              );
            }),
          ),
          const SizedBox(height: 10),
          Material(
            color: Colors.transparent,
            child: InkWell(
              key: const Key('setup-primary-cta'),
              onTap: resolveTap(currentStep),
              borderRadius: BorderRadius.circular(16),
              child: Container(
                padding: EdgeInsets.symmetric(
                  horizontal: isSmall ? 11 : 13,
                  vertical: isSmall ? 9 : 10,
                ),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            ctaTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: const Color(0xff0f172a),
                              fontSize: isSmall ? 13 : 14,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          const SizedBox(height: 1),
                          Text(
                            ctaSubtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: const Color(0xff475569),
                              fontSize: isSmall ? 11 : 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: EdgeInsets.symmetric(
                        horizontal: isSmall ? 10 : 12,
                        vertical: isSmall ? 6 : 7,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xff6d28d9),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (showVerifySpinner) ...[
                            const SizedBox(
                              width: 11,
                              height: 11,
                              child: CircularProgressIndicator(
                                strokeWidth: 1.8,
                                color: Colors.white,
                              ),
                            ),
                            const SizedBox(width: 5),
                          ],
                          Text(
                            ctaActionLabel,
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: isSmall ? 11.5 : 12.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StepPillChip extends StatelessWidget {
  const _StepPillChip({
    super.key,
    required this.label,
    required this.isDone,
    required this.isCurrent,
    required this.isCompact,
    required this.onTap,
  });

  final String label;
  final bool isDone;
  final bool isCurrent;
  final bool isCompact;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final bgColor = isDone
        ? const Color(0x3834d399)
        : isCurrent
            ? Colors.white.withValues(alpha: 0.24)
            : Colors.white.withValues(alpha: 0.10);

    final borderColor = isDone
        ? const Color(0x886ee7b7)
        : isCurrent
            ? Colors.white70
            : Colors.white24;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: EdgeInsets.symmetric(
            horizontal: isCompact ? 6 : 8,
            vertical: 6,
          ),
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: borderColor),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (isDone) ...[
                Icon(
                  Icons.check_circle_rounded,
                  size: isCompact ? 13 : 14,
                  color: const Color(0xff6ee7b7),
                ),
                const SizedBox(width: 4),
              ],
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    label,
                    maxLines: 1,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: isCompact ? 11 : 12,
                      fontWeight: isCurrent || isDone
                          ? FontWeight.w800
                          : FontWeight.w600,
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
}
