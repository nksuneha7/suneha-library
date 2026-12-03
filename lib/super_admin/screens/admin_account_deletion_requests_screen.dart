import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../services/account_deletion_request_service.dart';

class AdminAccountDeletionRequestsScreen extends StatefulWidget {
  const AdminAccountDeletionRequestsScreen({super.key});

  @override
  State<AdminAccountDeletionRequestsScreen> createState() =>
      _AdminAccountDeletionRequestsScreenState();
}

class _AdminAccountDeletionRequestsScreenState
    extends State<AdminAccountDeletionRequestsScreen> {
  // ============================================================
  // THEME
  // ============================================================

  static const Color primaryBlue = Color(0xff2563EB);
  static const Color darkBlue = Color(0xff1D4ED8);
  static const Color indigo = Color(0xff4F46E5);

  static const Color background = Color(0xffF5F8FC);
  static const Color cardColor = Colors.white;

  static const Color textPrimary = Color(0xff172033);
  static const Color textSecondary = Color(0xff64748B);

  static const Color pendingColor = Color(0xffF59E0B);
  static const Color approvedColor = Color(0xff2563EB);
  static const Color rejectedColor = Color(0xffDC2626);
  static const Color completedColor = Color(0xff16A34A);

  final TextEditingController _searchController =
  TextEditingController();

  String _selectedFilter = 'All';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  // ============================================================
  // DATE
  // ============================================================

  String _formatDate(dynamic value) {
    if (value is! Timestamp) {
      return 'Not available';
    }

    final date = value.toDate();

    final day = date.day.toString().padLeft(2, '0');
    final month = date.month.toString().padLeft(2, '0');
    final year = date.year.toString();

    final hour = date.hour == 0
        ? 12
        : date.hour > 12
        ? date.hour - 12
        : date.hour;

    final minute = date.minute.toString().padLeft(2, '0');

    final period = date.hour >= 12 ? 'PM' : 'AM';

    return '$day/$month/$year  $hour:$minute $period';
  }

  // ============================================================
  // STATUS
  // ============================================================

  Color _statusColor(String status) {
    switch (status.toLowerCase()) {
      case 'pending':
        return pendingColor;

      case 'approved':
        return approvedColor;

      case 'rejected':
        return rejectedColor;

      case 'completed':
        return completedColor;

      default:
        return textSecondary;
    }
  }

  IconData _statusIcon(String status) {
    switch (status.toLowerCase()) {
      case 'pending':
        return Icons.schedule_rounded;

      case 'approved':
        return Icons.verified_rounded;

      case 'rejected':
        return Icons.cancel_rounded;

      case 'completed':
        return Icons.task_alt_rounded;

      default:
        return Icons.help_outline_rounded;
    }
  }

  String _statusLabel(String status) {
    switch (status.toLowerCase()) {
      case 'pending':
        return 'Pending';

      case 'approved':
        return 'Approved';

      case 'rejected':
        return 'Rejected';

      case 'completed':
        return 'Completed';

      default:
        return status;
    }
  }

  // ============================================================
  // APPROVE
  // ============================================================

  Future<void> _approve(
      BuildContext context,
      String ownerUid,
      ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          title: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: approvedColor.withValues(alpha: 0.10),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.verified_rounded,
                  color: approvedColor,
                ),
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Text(
                  'Approve deletion?',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 18,
                  ),
                ),
              ),
            ],
          ),
          content: const Text(
            'After approval, the owner will be informed that '
                'their account will be deleted within 24 hours.',
            style: TextStyle(
              color: textSecondary,
              height: 1.5,
            ),
          ),
          actionsPadding: const EdgeInsets.fromLTRB(20, 0, 20, 18),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(dialogContext, false);
              },
              child: const Text('Cancel'),
            ),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: approvedColor,
                foregroundColor: Colors.white,
              ),
              onPressed: () {
                Navigator.pop(dialogContext, true);
              },
              icon: const Icon(Icons.check_rounded, size: 18),
              label: const Text('Approve'),
            ),
          ],
        );
      },
    );

    if (confirmed != true) {
      return;
    }

    try {
      await AccountDeletionRequestService.instance.approve(
        ownerUid,
      );

      if (!context.mounted) return;

      _showSuccess(
        context,
        'Deletion request approved successfully.',
      );
    } catch (e) {
      if (!context.mounted) return;

      _showError(
        context,
        'Could not approve request: $e',
      );
    }
  }

  // ============================================================
  // REJECT
  // ============================================================

  Future<void> _reject(
      BuildContext context,
      String ownerUid,
      ) async {
    final controller = TextEditingController();

    final reason = await showDialog<String>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          title: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: rejectedColor.withValues(alpha: 0.10),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.close_rounded,
                  color: rejectedColor,
                ),
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Text(
                  'Reject request',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 18,
                  ),
                ),
              ),
            ],
          ),
          content: TextField(
            controller: controller,
            maxLines: 4,
            decoration: InputDecoration(
              labelText: 'Rejection reason',
              hintText: 'Enter reason for rejection',
              alignLabelWithHint: true,
              filled: true,
              fillColor: background,
              prefixIcon: const Padding(
                padding: EdgeInsets.only(bottom: 55),
                child: Icon(Icons.edit_note_rounded),
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide.none,
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(
                  color: Color(0xffE2E8F0),
                ),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(
                  color: primaryBlue,
                  width: 1.5,
                ),
              ),
            ),
          ),
          actionsPadding: const EdgeInsets.fromLTRB(20, 0, 20, 18),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(dialogContext);
              },
              child: const Text('Cancel'),
            ),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: rejectedColor,
                foregroundColor: Colors.white,
              ),
              onPressed: () {
                Navigator.pop(
                  dialogContext,
                  controller.text.trim(),
                );
              },
              icon: const Icon(Icons.close_rounded, size: 18),
              label: const Text('Reject'),
            ),
          ],
        );
      },
    );

    controller.dispose();

    if (reason == null) {
      return;
    }

    if (reason.trim().isEmpty) {
      if (context.mounted) {
        _showError(
          context,
          'Please enter a rejection reason.',
        );
      }
      return;
    }

    try {
      await AccountDeletionRequestService.instance.reject(
        ownerUid: ownerUid,
        reason: reason,
      );

      if (!context.mounted) return;

      _showSuccess(
        context,
        'Deletion request rejected.',
      );
    } catch (e) {
      if (!context.mounted) return;

      _showError(
        context,
        'Could not reject request: $e',
      );
    }
  }

  // ============================================================
  // COMPLETE
  // ============================================================

  Future<void> _complete(
      BuildContext context,
      String ownerUid,
      ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          title: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: completedColor.withValues(alpha: 0.10),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.task_alt_rounded,
                  color: completedColor,
                ),
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Text(
                  'Complete deletion?',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 18,
                  ),
                ),
              ),
            ],
          ),
          content: const Text(
            'Only continue after you have manually deleted '
                'the owner account and required account data.',
            style: TextStyle(
              color: textSecondary,
              height: 1.5,
            ),
          ),
          actionsPadding: const EdgeInsets.fromLTRB(20, 0, 20, 18),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(dialogContext, false);
              },
              child: const Text('Cancel'),
            ),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: completedColor,
                foregroundColor: Colors.white,
              ),
              onPressed: () {
                Navigator.pop(dialogContext, true);
              },
              icon: const Icon(
                Icons.done_all_rounded,
                size: 18,
              ),
              label: const Text('Mark Completed'),
            ),
          ],
        );
      },
    );

    if (confirmed != true) {
      return;
    }

    try {
      await AccountDeletionRequestService.instance.markCompleted(
        ownerUid,
      );

      if (!context.mounted) return;

      _showSuccess(
        context,
        'Deletion request marked as completed.',
      );
    } catch (e) {
      if (!context.mounted) return;

      _showError(
        context,
        'Could not complete request: $e',
      );
    }
  }

  // ============================================================
  // SNACKBARS
  // ============================================================

  void _showSuccess(
      BuildContext context,
      String message,
      ) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        backgroundColor: completedColor,
        margin: const EdgeInsets.all(16),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
        content: Row(
          children: [
            const Icon(
              Icons.check_circle_rounded,
              color: Colors.white,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                message,
                style: const TextStyle(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showError(
      BuildContext context,
      String message,
      ) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        backgroundColor: rejectedColor,
        margin: const EdgeInsets.all(16),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
        content: Row(
          children: [
            const Icon(
              Icons.error_outline_rounded,
              color: Colors.white,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                message,
                style: const TextStyle(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ============================================================
  // SUMMARY CARD
  // ============================================================

  Widget _summaryCard({
    required String title,
    required int value,
    required IconData icon,
    required Color color,
  }) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: cardColor,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: const Color(0xffE5EAF2),
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.035),
              blurRadius: 18,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Row(
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(
                icon,
                color: color,
                size: 24,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment:
                CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: textSecondary,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    value.toString(),
                    style: const TextStyle(
                      color: textPrimary,
                      fontSize: 24,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ============================================================
  // STATUS BADGE
  // ============================================================

  Widget _statusBadge(String status) {
    final color = _statusColor(status);

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: 11,
        vertical: 7,
      ),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(30),
        border: Border.all(
          color: color.withValues(alpha: 0.16),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            _statusIcon(status),
            color: color,
            size: 15,
          ),
          const SizedBox(width: 5),
          Text(
            _statusLabel(status).toUpperCase(),
            style: TextStyle(
              color: color,
              fontSize: 10,
              fontWeight: FontWeight.w900,
              letterSpacing: 0.4,
            ),
          ),
        ],
      ),
    );
  }

  // ============================================================
  // INFO ROW
  // ============================================================

  Widget _infoRow({
    required IconData icon,
    required String label,
    required String value,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          icon,
          size: 17,
          color: textSecondary,
        ),
        const SizedBox(width: 9),
        Expanded(
          child: RichText(
            text: TextSpan(
              children: [
                TextSpan(
                  text: '$label: ',
                  style: const TextStyle(
                    color: textSecondary,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                TextSpan(
                  text: value,
                  style: const TextStyle(
                    color: textPrimary,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  // ============================================================
  // REQUEST CARD
  // ============================================================

  Widget _requestCard(
      BuildContext context,
      QueryDocumentSnapshot<Map<String, dynamic>> document,
      ) {
    final data = document.data();

    final ownerUid = document.id;

    final email =
    (data['email'] ?? '').toString().trim();

    final reason =
    (data['reason'] ?? '').toString().trim();

    final status =
    (data['status'] ?? 'pending').toString().toLowerCase();

    final rejectionReason =
    (data['rejectionReason'] ?? '').toString().trim();

    final displayName =
    email.isEmpty ? ownerUid : email;

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: const Color(0xffE5EAF2),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.035),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment:
          CrossAxisAlignment.start,
          children: [
            // ----------------------------------------------------
            // HEADER
            // ----------------------------------------------------

            Row(
              crossAxisAlignment:
              CrossAxisAlignment.start,
              children: [
                Container(
                  width: 50,
                  height: 50,
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [
                        primaryBlue,
                        indigo,
                      ],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius:
                    BorderRadius.circular(15),
                  ),
                  child: const Icon(
                    Icons.person_rounded,
                    color: Colors.white,
                    size: 25,
                  ),
                ),

                const SizedBox(width: 14),

                Expanded(
                  child: Column(
                    crossAxisAlignment:
                    CrossAxisAlignment.start,
                    children: [
                      Text(
                        displayName,
                        maxLines: 2,
                        overflow:
                        TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: textPrimary,
                          fontSize: 16,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        'UID: $ownerUid',
                        maxLines: 1,
                        overflow:
                        TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: textSecondary,
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(width: 10),

                _statusBadge(status),
              ],
            ),

            const SizedBox(height: 20),

            // ----------------------------------------------------
            // REASON
            // ----------------------------------------------------

            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(15),
              decoration: BoxDecoration(
                color: background,
                borderRadius:
                BorderRadius.circular(14),
              ),
              child: Column(
                crossAxisAlignment:
                CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(
                          color: primaryBlue
                              .withValues(alpha: 0.10),
                          borderRadius:
                          BorderRadius.circular(9),
                        ),
                        child: const Icon(
                          Icons.chat_bubble_outline_rounded,
                          color: primaryBlue,
                          size: 16,
                        ),
                      ),
                      const SizedBox(width: 9),
                      const Text(
                        'Deletion Reason',
                        style: TextStyle(
                          color: textPrimary,
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),

                  const SizedBox(height: 10),

                  Text(
                    reason.isEmpty
                        ? 'No reason provided'
                        : reason,
                    style: const TextStyle(
                      color: textSecondary,
                      fontSize: 13,
                      height: 1.45,
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 16),

            // ----------------------------------------------------
            // DATES
            // ----------------------------------------------------

            Wrap(
              spacing: 22,
              runSpacing: 10,
              children: [
                _infoRow(
                  icon: Icons.calendar_month_rounded,
                  label: 'Requested',
                  value:
                  _formatDate(data['requestedAt']),
                ),

                if (data['approvedAt'] != null)
                  _infoRow(
                    icon: Icons.verified_rounded,
                    label: 'Approved',
                    value:
                    _formatDate(data['approvedAt']),
                  ),

                if (data['rejectedAt'] != null)
                  _infoRow(
                    icon: Icons.cancel_outlined,
                    label: 'Rejected',
                    value:
                    _formatDate(data['rejectedAt']),
                  ),
              ],
            ),

            // ----------------------------------------------------
            // REJECTION REASON
            // ----------------------------------------------------

            if (rejectionReason.isNotEmpty) ...[
              const SizedBox(height: 15),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(13),
                decoration: BoxDecoration(
                  color: rejectedColor
                      .withValues(alpha: 0.06),
                  borderRadius:
                  BorderRadius.circular(12),
                  border: Border.all(
                    color: rejectedColor
                        .withValues(alpha: 0.12),
                  ),
                ),
                child: Row(
                  crossAxisAlignment:
                  CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.info_outline_rounded,
                      size: 18,
                      color: rejectedColor,
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Text(
                        'Rejection reason: $rejectionReason',
                        style: const TextStyle(
                          color: rejectedColor,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          height: 1.4,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],

            // ----------------------------------------------------
            // ACTIONS
            // ----------------------------------------------------

            if (status == 'pending' ||
                status == 'approved') ...[
              const SizedBox(height: 20),
              const Divider(
                height: 1,
                color: Color(0xffEEF2F7),
              ),
              const SizedBox(height: 16),

              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  if (status == 'pending')
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: primaryBlue,
                        foregroundColor: Colors.white,
                        padding:
                        const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 13,
                        ),
                        shape:
                        RoundedRectangleBorder(
                          borderRadius:
                          BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: () {
                        _approve(
                          context,
                          ownerUid,
                        );
                      },
                      icon: const Icon(
                        Icons.check_rounded,
                        size: 18,
                      ),
                      label: const Text(
                        'Approve Request',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),

                  if (status == 'pending')
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: rejectedColor,
                        side: BorderSide(
                          color: rejectedColor
                              .withValues(alpha: 0.35),
                        ),
                        padding:
                        const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 13,
                        ),
                        shape:
                        RoundedRectangleBorder(
                          borderRadius:
                          BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: () {
                        _reject(
                          context,
                          ownerUid,
                        );
                      },
                      icon: const Icon(
                        Icons.close_rounded,
                        size: 18,
                      ),
                      label: const Text(
                        'Reject',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),

                  if (status == 'approved')
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor:
                        completedColor,
                        foregroundColor: Colors.white,
                        padding:
                        const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 13,
                        ),
                        shape:
                        RoundedRectangleBorder(
                          borderRadius:
                          BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: () {
                        _complete(
                          context,
                          ownerUid,
                        );
                      },
                      icon: const Icon(
                        Icons.done_all_rounded,
                        size: 18,
                      ),
                      label: const Text(
                        'Mark Completed',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  // ============================================================
  // EMPTY STATE
  // ============================================================

  // ============================================================
// EMPTY STATE
// ============================================================

  Widget _emptyState() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isSmallHeight = constraints.maxHeight < 300;

        return SingleChildScrollView(
          physics: const BouncingScrollPhysics(),
          padding: const EdgeInsets.symmetric(
            horizontal: 20,
            vertical: 12,
          ),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: constraints.maxHeight - 24,
            ),
            child: Center(
              child: Container(
                width: double.infinity,
                constraints: const BoxConstraints(
                  maxWidth: 430,
                ),
                padding: EdgeInsets.all(
                  isSmallHeight ? 20 : 28,
                ),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(
                    color: const Color(0xffE2E8F0),
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(
                        alpha: 0.025,
                      ),
                      blurRadius: 20,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // ------------------------------------------------
                    // ICON
                    // ------------------------------------------------

                    Container(
                      width: isSmallHeight ? 62 : 76,
                      height: isSmallHeight ? 62 : 76,
                      decoration: BoxDecoration(
                        color: primaryBlue.withValues(
                          alpha: 0.08,
                        ),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.person_off_outlined,
                        size: isSmallHeight ? 30 : 36,
                        color: primaryBlue,
                      ),
                    ),

                    SizedBox(
                      height: isSmallHeight ? 12 : 16,
                    ),

                    // ------------------------------------------------
                    // TITLE
                    // ------------------------------------------------

                    const Text(
                      'No deletion requests',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: textPrimary,
                        fontSize: 18,
                        fontWeight: FontWeight.w900,
                      ),
                    ),

                    const SizedBox(height: 7),

                    // ------------------------------------------------
                    // DESCRIPTION
                    // ------------------------------------------------

                    const Text(
                      'Account deletion requests from library '
                          'owners will appear here.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: textSecondary,
                        fontSize: 13,
                        height: 1.45,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  // ============================================================
  // ERROR STATE
  // ============================================================

  Widget _errorState(Object error) {
    return Center(
      child: Container(
        constraints: const BoxConstraints(
          maxWidth: 520,
        ),
        margin: const EdgeInsets.all(24),
        padding: const EdgeInsets.all(28),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: rejectedColor.withValues(alpha: 0.15),
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.cloud_off_rounded,
              color: rejectedColor,
              size: 48,
            ),
            const SizedBox(height: 14),
            const Text(
              'Could not load requests',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w900,
                color: textPrimary,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              '$error',
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: textSecondary,
                fontSize: 12,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ============================================================
  // SEARCH + FILTER
  // ============================================================

  List<QueryDocumentSnapshot<Map<String, dynamic>>>
  _filterDocuments(
      List<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
      ) {
    final search =
    _searchController.text.trim().toLowerCase();

    return docs.where((document) {
      final data = document.data();

      final email =
      (data['email'] ?? '').toString().toLowerCase();

      final reason =
      (data['reason'] ?? '').toString().toLowerCase();

      final uid = document.id.toLowerCase();

      final status =
      (data['status'] ?? 'pending')
          .toString()
          .toLowerCase();

      final matchesSearch =
          search.isEmpty ||
              email.contains(search) ||
              reason.contains(search) ||
              uid.contains(search);

      final matchesFilter =
          _selectedFilter == 'All' ||
              status == _selectedFilter.toLowerCase();

      return matchesSearch && matchesFilter;
    }).toList();
  }

  Widget _filterChip(
      String label,
      ) {
    final selected =
        _selectedFilter == label;

    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) {
        setState(() {
          _selectedFilter = label;
        });
      },
      selectedColor:
      primaryBlue.withValues(alpha: 0.12),
      backgroundColor: Colors.white,
      side: BorderSide(
        color: selected
            ? primaryBlue.withValues(alpha: 0.30)
            : const Color(0xffE2E8F0),
      ),
      labelStyle: TextStyle(
        color: selected
            ? primaryBlue
            : textSecondary,
        fontWeight: FontWeight.w700,
        fontSize: 12,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
      ),
    );
  }

  // ============================================================
  // MAIN BUILD
  // ============================================================

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: background,

      appBar: AppBar(
        elevation: 0,
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,

        titleSpacing: 24,

        title: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [
                    primaryBlue,
                    indigo,
                  ],
                ),
                borderRadius:
                BorderRadius.circular(12),
              ),
              child: const Icon(
                Icons.delete_sweep_rounded,
                color: Colors.white,
                size: 22,
              ),
            ),

            const SizedBox(width: 12),

            const Column(
              crossAxisAlignment:
              CrossAxisAlignment.start,
              children: [
                Text(
                  'Account Deletion',
                  style: TextStyle(
                    color: textPrimary,
                    fontSize: 18,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                Text(
                  'Manage owner deletion requests',
                  style: TextStyle(
                    color: textSecondary,
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),

      body: StreamBuilder<
          QuerySnapshot<Map<String, dynamic>>>(
        stream: AccountDeletionRequestService
            .instance
            .requestsStream(),

        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return _errorState(
              snapshot.error!,
            );
          }

          if (snapshot.connectionState ==
              ConnectionState.waiting) {
            return const Center(
              child: CircularProgressIndicator(
                color: primaryBlue,
              ),
            );
          }

          final docs =
              snapshot.data?.docs ?? [];

          // ----------------------------------------------------
          // COUNTS
          // ----------------------------------------------------

          int pending = 0;
          int approved = 0;
          int rejected = 0;
          int completed = 0;

          for (final document in docs) {
            final status =
            (document.data()['status'] ??
                'pending')
                .toString()
                .toLowerCase();

            switch (status) {
              case 'pending':
                pending++;
                break;

              case 'approved':
                approved++;
                break;

              case 'rejected':
                rejected++;
                break;

              case 'completed':
                completed++;
                break;
            }
          }

          final filteredDocs =
          _filterDocuments(docs);

          return LayoutBuilder(
            builder: (context, constraints) {
              final isMobile =
                  constraints.maxWidth < 700;

              final contentWidth =
              constraints.maxWidth > 1200
                  ? 1150.0
                  : double.infinity;

              return Center(
                child: SizedBox(
                  width: contentWidth,
                  child: Column(
                    children: [
                      // =================================================
                      // HEADER AREA
                      // =================================================

                      Padding(
                        padding: EdgeInsets.fromLTRB(
                          isMobile ? 16 : 28,
                          24,
                          isMobile ? 16 : 28,
                          0,
                        ),
                        child: Column(
                          crossAxisAlignment:
                          CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Deletion Requests',
                              style: TextStyle(
                                color: textPrimary,
                                fontSize: 25,
                                fontWeight: FontWeight.w900,
                              ),
                            ),

                            const SizedBox(height: 5),

                            const Text(
                              'Review and manage account deletion '
                                  'requests submitted by library owners.',
                              style: TextStyle(
                                color: textSecondary,
                                fontSize: 13,
                              ),
                            ),

                            const SizedBox(height: 22),

                            // =================================================
                            // SUMMARY
                            // =================================================

                            if (isMobile)
                              Column(
                                children: [
                                  Row(
                                    children: [
                                      _summaryCard(
                                        title: 'Total',
                                        value: docs.length,
                                        icon: Icons
                                            .description_outlined,
                                        color:
                                        primaryBlue,
                                      ),
                                      const SizedBox(
                                        width: 10,
                                      ),
                                      _summaryCard(
                                        title: 'Pending',
                                        value: pending,
                                        icon: Icons
                                            .schedule_rounded,
                                        color:
                                        pendingColor,
                                      ),
                                    ],
                                  ),
                                  const SizedBox(
                                    height: 10,
                                  ),
                                  Row(
                                    children: [
                                      _summaryCard(
                                        title: 'Approved',
                                        value: approved,
                                        icon: Icons
                                            .verified_rounded,
                                        color:
                                        approvedColor,
                                      ),
                                      const SizedBox(
                                        width: 10,
                                      ),
                                      _summaryCard(
                                        title: 'Completed',
                                        value: completed,
                                        icon: Icons
                                            .task_alt_rounded,
                                        color:
                                        completedColor,
                                      ),
                                    ],
                                  ),
                                ],
                              )
                            else
                              Row(
                                children: [
                                  _summaryCard(
                                    title: 'Total Requests',
                                    value: docs.length,
                                    icon: Icons
                                        .description_outlined,
                                    color: primaryBlue,
                                  ),
                                  const SizedBox(
                                    width: 12,
                                  ),
                                  _summaryCard(
                                    title: 'Pending',
                                    value: pending,
                                    icon: Icons
                                        .schedule_rounded,
                                    color: pendingColor,
                                  ),
                                  const SizedBox(
                                    width: 12,
                                  ),
                                  _summaryCard(
                                    title: 'Approved',
                                    value: approved,
                                    icon: Icons
                                        .verified_rounded,
                                    color: approvedColor,
                                  ),
                                  const SizedBox(
                                    width: 12,
                                  ),
                                  _summaryCard(
                                    title: 'Completed',
                                    value: completed,
                                    icon: Icons
                                        .task_alt_rounded,
                                    color: completedColor,
                                  ),
                                ],
                              ),

                            const SizedBox(height: 20),

                            // =================================================
                            // SEARCH
                            // =================================================

                            Container(
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius:
                                BorderRadius.circular(
                                  15,
                                ),
                                border: Border.all(
                                  color: const Color(
                                    0xffE2E8F0,
                                  ),
                                ),
                              ),
                              child: TextField(
                                controller:
                                _searchController,
                                onChanged: (_) {
                                  setState(() {});
                                },
                                decoration:
                                InputDecoration(
                                  hintText:
                                  'Search by email, UID or reason...',
                                  hintStyle:
                                  const TextStyle(
                                    color:
                                    Color(0xff94A3B8),
                                    fontSize: 13,
                                  ),
                                  prefixIcon:
                                  const Icon(
                                    Icons.search_rounded,
                                    color: primaryBlue,
                                  ),
                                  suffixIcon:
                                  _searchController
                                      .text
                                      .isNotEmpty
                                      ? IconButton(
                                    onPressed: () {
                                      _searchController
                                          .clear();
                                      setState(
                                              () {});
                                    },
                                    icon:
                                    const Icon(
                                      Icons
                                          .clear_rounded,
                                    ),
                                  )
                                      : null,
                                  border:
                                  InputBorder.none,
                                  contentPadding:
                                  const EdgeInsets
                                      .symmetric(
                                    vertical: 17,
                                  ),
                                ),
                              ),
                            ),

                            const SizedBox(height: 12),

                            // =================================================
                            // FILTERS
                            // =================================================

                            SingleChildScrollView(
                              scrollDirection:
                              Axis.horizontal,
                              child: Row(
                                children: [
                                  _filterChip('All'),
                                  const SizedBox(width: 8),
                                  _filterChip('Pending'),
                                  const SizedBox(width: 8),
                                  _filterChip('Approved'),
                                  const SizedBox(width: 8),
                                  _filterChip('Rejected'),
                                  const SizedBox(width: 8),
                                  _filterChip('Completed'),
                                ],
                              ),
                            ),

                            const SizedBox(height: 22),

                            // =================================================
                            // RESULT COUNT
                            // =================================================

                            Row(
                              children: [
                                const Icon(
                                  Icons.list_alt_rounded,
                                  size: 18,
                                  color: textSecondary,
                                ),
                                const SizedBox(width: 7),
                                Text(
                                  '${filteredDocs.length} request'
                                      '${filteredDocs.length == 1 ? '' : 's'}',
                                  style:
                                  const TextStyle(
                                    color:
                                    textSecondary,
                                    fontSize: 12,
                                    fontWeight:
                                    FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),

                            const SizedBox(height: 12),
                          ],
                        ),
                      ),

                      // =================================================
                      // REQUEST LIST
                      // =================================================

                      Expanded(
                        child: filteredDocs.isEmpty
                            ? _emptyState()
                            : ListView.separated(
                          padding:
                          EdgeInsets.fromLTRB(
                            isMobile ? 16 : 28,
                            4,
                            isMobile ? 16 : 28,
                            30,
                          ),
                          itemCount:
                          filteredDocs.length,
                          separatorBuilder:
                              (_, __) =>
                          const SizedBox(
                            height: 14,
                          ),
                          itemBuilder:
                              (context, index) {
                            return _requestCard(
                              context,
                              filteredDocs[index],
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}