import 'package:flutter/material.dart';

import '../services/friendly_error_message.dart';
import '../services/seat_assignment_service.dart';
import '../services/student_app_directory_service.dart';
import '../widgets/student_directory_theme.dart';
import 'add_student_screen.dart';
import 'subscription_access_gate.dart';

/// Standalone Dashboard-themed screen for Library Owners to review and
/// approve/reject online admission requests and existing-student seat claims
/// submitted from Suneha Student App.
class StudentRequestsScreen extends StatefulWidget {
  const StudentRequestsScreen({
    super.key,
    this.isReadOnlyOverride,
    this.loadRequestsFn,
    this.approveRequestFn,
    this.quickApproveRequestFn,
    this.rejectRequestFn,
    this.loadLinkableStudentsFn,
    this.admitNewStudentFn,
  });

  final bool? isReadOnlyOverride;
  final Future<List<OwnerJoinRequestItem>> Function()? loadRequestsFn;
  final Future<void> Function(String requestId, String studentId)?
      approveRequestFn;
  final Future<String> Function(OwnerJoinRequestItem req)?
      quickApproveRequestFn;
  final Future<void> Function(String requestId, String note)? rejectRequestFn;
  final Future<List<LinkableLibraryStudent>> Function()? loadLinkableStudentsFn;
  final Future<String?> Function(OwnerJoinRequestItem req)? admitNewStudentFn;

  @override
  State<StudentRequestsScreen> createState() => _StudentRequestsScreenState();
}

class _StudentRequestsScreenState extends State<StudentRequestsScreen> {
  bool _isLoading = true;
  bool _isBusyRequest = false;
  String? _loadError;
  List<OwnerJoinRequestItem> _requests = const <OwnerJoinRequestItem>[];
  String _requestFilter = 'pending';

  @override
  void initState() {
    super.initState();
    _loadRequests();
  }

  bool _effectiveReadOnly(BuildContext context) {
    if (widget.isReadOnlyOverride != null) return widget.isReadOnlyOverride!;
    return context
            .dependOnInheritedWidgetOfExactType<SubscriptionAccessScope>()
            ?.access
            .isReadOnly ??
        false;
  }

  Future<void> _loadRequests() async {
    setState(() {
      _isLoading = true;
      _loadError = null;
    });
    try {
      final list = widget.loadRequestsFn != null
          ? await widget.loadRequestsFn!()
          : await StudentAppDirectoryService.instance.loadJoinRequests();
      if (!mounted) return;
      setState(() {
        _requests = list;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadError = friendlyErrorMessage(
          e,
          fallback: 'Unable to load Student Requests.',
        );
        _isLoading = false;
      });
    }
  }

  void _showMsg(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<String?> _openAdmitForm(OwnerJoinRequestItem req) {
    if (widget.admitNewStudentFn != null) {
      return widget.admitNewStudentFn!(req);
    }
    return Navigator.push<String>(
      context,
      MaterialPageRoute(
        builder: (_) => AddStudentScreen(
          returnCreatedStudentId: true,
          prefill: StudentAdmissionPrefill(
            studentName: req.studentName,
            phoneNumber: req.studentPhone,
            fatherName: req.fatherName,
            address: req.address,
            gender: req.gender,
            photoUrl: req.studentPhotoUrl,
            preferredShiftId: req.requestedShiftId,
            preferredShiftHint: req.requestedShift,
            preferredRoomId: req.requestedRoomId,
            preferredRoomName: req.requestedRoomName,
            preferredSeatDocId: req.requestedSeatDocId,
            preferredSeatNumber: req.requestedSeatNumber,
          ),
        ),
      ),
    );
  }

  Future<void> _onApproveTap(OwnerJoinRequestItem req) async {
    if (_isBusyRequest) return;
    final palette = DirectoryUiPalette.of(context);
    final isSeatClaim = req.isSeatClaim;
    final hasDirect = req.hasDirectSeatSelection;
    final choice = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: palette.cardBg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 38,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 14),
                  decoration: BoxDecoration(
                    color: palette.cardBorder,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              Row(
                children: [
                  CircleAvatar(
                    radius: 24,
                    backgroundColor: palette.softAccentBg,
                    backgroundImage: req.studentPhotoUrl.isNotEmpty
                        ? NetworkImage(req.studentPhotoUrl)
                        : null,
                    child: req.studentPhotoUrl.isEmpty
                        ? Icon(
                            Icons.person_rounded,
                            color: palette.accentIcon,
                          )
                        : null,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isSeatClaim
                              ? 'Verify & Link ${req.studentName}'
                              : 'Admit ${req.studentName}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w900,
                            color: palette.textPrimary,
                          ),
                        ),
                        Text(
                          req.studentPhone,
                          style: TextStyle(
                            fontSize: 12.5,
                            color: palette.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (isSeatClaim) ...[
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: palette.softAccentBg,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: palette.softAccentBorder),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Claimed Seat: ${req.claimedSeatNumber.isEmpty ? 'Not entered' : req.claimedSeatNumber}',
                        style: TextStyle(
                          fontWeight: FontWeight.w900,
                          color: palette.accentText,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        'Submitted ID: ${req.claimedStudentCode.isEmpty ? 'Not provided' : req.claimedStudentCode}',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: palette.accentIcon,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                if (req.hasAnyClaimMatch) ...[
                  ListTile(
                    key: const ValueKey('confirm-seat-claim-button'),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                      side: BorderSide(
                        color: req.hasExactClaimMatch
                            ? palette.successBorder
                            : palette.warningBorder,
                      ),
                    ),
                    tileColor: req.hasExactClaimMatch
                        ? palette.successBg
                        : palette.warningBg,
                    leading: Icon(
                      req.hasExactClaimMatch
                          ? Icons.verified_rounded
                          : Icons.fact_check_outlined,
                      color: req.hasExactClaimMatch
                          ? palette.successText
                          : palette.warningText,
                    ),
                    title: Text(
                      req.hasExactClaimMatch
                          ? 'Confirm & Link Seat (${req.matchedStudentCode})'
                          : 'Link Matched Student (${req.matchedStudentCode})',
                      style: TextStyle(
                        fontWeight: FontWeight.w900,
                        color: req.hasExactClaimMatch
                            ? palette.successText
                            : palette.warningText,
                      ),
                    ),
                    subtitle: Text(
                      '${req.matchedStudentName} · Seat ${req.matchedSeatNumber}${req.matchedRoomName.isNotEmpty ? ' · ${req.matchedRoomName}' : ''}${req.matchedPhoneHint.isNotEmpty ? ' · ${req.matchedPhoneHint}' : ''}',
                      style: TextStyle(color: palette.textSecondary),
                    ),
                    onTap: () => Navigator.pop(ctx, 'claim_match'),
                  ),
                  const SizedBox(height: 10),
                ],
                ListTile(
                  key: const ValueKey('pick-seat-claim-student-button'),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                    side: BorderSide(color: palette.cardBorder),
                  ),
                  leading: Icon(Icons.link_rounded, color: palette.infoText),
                  title: Text(
                    req.hasAnyClaimMatch
                        ? 'Pick Different Admitted Student'
                        : 'Pick Admitted Student Manually',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      color: palette.textPrimary,
                    ),
                  ),
                  subtitle: Text(
                    'Connect this Student App & phone directly without creating a duplicate admission',
                    style: TextStyle(color: palette.textSecondary),
                  ),
                  onTap: () => Navigator.pop(ctx, 'existing'),
                ),
              ] else ...[
                if (hasDirect) ...[
                  const SizedBox(height: 12),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: palette.softAccentBg,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: palette.softAccentBorder),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${req.requestedRoomName.isNotEmpty ? '${req.requestedRoomName} · ' : ''}Seat ${req.requestedSeatNumber}',
                          style: TextStyle(
                            fontWeight: FontWeight.w900,
                            color: palette.accentText,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '${req.requestedShift}${req.requestedFee != null ? ' · ₹${req.requestedFee}/mo (${req.requestedBillingCycleDays}d)' : ''}',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: palette.accentIcon,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  ListTile(
                    key: const ValueKey('one-tap-approve-button'),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                      side: BorderSide(color: palette.successBorder),
                    ),
                    tileColor: palette.successBg,
                    leading: Icon(
                      Icons.verified_rounded,
                      color: palette.successText,
                    ),
                    title: Text(
                      'Approve & Assign Seat Now',
                      style: TextStyle(
                        fontWeight: FontWeight.w900,
                        color: palette.successText,
                      ),
                    ),
                    subtitle: Text(
                      'Instantly books Seat ${req.requestedSeatNumber} with selected Shift price & photo',
                      style: TextStyle(color: palette.textSecondary),
                    ),
                    onTap: () => Navigator.pop(ctx, 'quick'),
                  ),
                  const SizedBox(height: 10),
                ] else ...[
                  const SizedBox(height: 8),
                  Text(
                    'Assign a seat using your standard Student Admission flow, or link this account to an existing admitted student.',
                    style:
                        TextStyle(fontSize: 12.5, color: palette.textSecondary),
                  ),
                  const SizedBox(height: 14),
                ],
                ListTile(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                    side: BorderSide(color: palette.cardBorder),
                  ),
                  leading: Icon(
                    Icons.person_add_alt_1_rounded,
                    color: palette.accentIcon,
                  ),
                  title: Text(
                    hasDirect
                        ? 'Edit Details / Collect Cash Fee First'
                        : 'New Admission (Assign Seat & Fee)',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      color: palette.textPrimary,
                    ),
                  ),
                  subtitle: Text(
                    'Opens Add Student with photo, name, phone, shift & seat pre-filled',
                    style: TextStyle(color: palette.textSecondary),
                  ),
                  onTap: () => Navigator.pop(ctx, 'new'),
                ),
                const SizedBox(height: 10),
                ListTile(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                    side: BorderSide(color: palette.cardBorder),
                  ),
                  leading: Icon(Icons.link_rounded, color: palette.infoText),
                  title: Text(
                    'Link Already Admitted Student',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      color: palette.textPrimary,
                    ),
                  ),
                  subtitle: Text(
                    'Connect an existing library seat record directly',
                    style: TextStyle(color: palette.textSecondary),
                  ),
                  onTap: () => Navigator.pop(ctx, 'existing'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
    if (!mounted || choice == null) return;

    if (choice == 'quick') {
      await _runQuickApprove(req);
      return;
    }

    String? chosenStudentId;
    if (choice == 'claim_match') {
      chosenStudentId = req.matchedStudentDocId.trim();
    } else if (choice == 'new') {
      chosenStudentId = await _openAdmitForm(req);
    } else if (choice == 'existing') {
      chosenStudentId = await _pickExistingStudentId();
    }

    if (!mounted || chosenStudentId == null || chosenStudentId.trim().isEmpty) {
      return;
    }

    await _finalizeApprove(req.id, chosenStudentId.trim());
  }

  Future<void> _runQuickApprove(OwnerJoinRequestItem req) async {
    setState(() => _isBusyRequest = true);
    try {
      if (widget.quickApproveRequestFn != null) {
        await widget.quickApproveRequestFn!(req);
      } else {
        await StudentAppDirectoryService.instance
            .admitAndApproveJoinRequest(req);
      }
      if (!mounted) return;
      _showMsg(
        '${req.studentName} approved and assigned Seat ${req.requestedSeatNumber}!',
      );
      await _loadRequests();
    } on SeatAssignmentException catch (e) {
      if (!mounted) return;
      setState(() => _isBusyRequest = false);
      _showMsg('${e.message} Opening admission form...');
      final createdId = await _openAdmitForm(req);
      if (!mounted || createdId == null || createdId.trim().isEmpty) return;
      await _finalizeApprove(req.id, createdId.trim());
    } catch (e) {
      if (!mounted) return;
      _showMsg(friendlyErrorMessage(e, fallback: 'Approval failed.'));
    } finally {
      if (mounted) setState(() => _isBusyRequest = false);
    }
  }

  Future<void> _finalizeApprove(String requestId, String studentId) async {
    setState(() => _isBusyRequest = true);
    try {
      if (widget.approveRequestFn != null) {
        await widget.approveRequestFn!(requestId, studentId);
      } else {
        await StudentAppDirectoryService.instance.approveJoinRequest(
          requestId: requestId,
          studentId: studentId,
        );
      }
      if (!mounted) return;
      _showMsg('Student approved and linked to Suneha Student App.');
      await _loadRequests();
    } catch (e) {
      if (!mounted) return;
      _showMsg(friendlyErrorMessage(e, fallback: 'Approval failed.'));
    } finally {
      if (mounted) setState(() => _isBusyRequest = false);
    }
  }

  Future<String?> _pickExistingStudentId() async {
    setState(() => _isBusyRequest = true);
    List<LinkableLibraryStudent> students = const <LinkableLibraryStudent>[];
    try {
      students = widget.loadLinkableStudentsFn != null
          ? await widget.loadLinkableStudentsFn!()
          : await StudentAppDirectoryService.instance
              .loadExistingStudentsForLink();
    } catch (e) {
      if (mounted) {
        _showMsg(friendlyErrorMessage(e, fallback: 'Could not load students.'));
      }
      return null;
    } finally {
      if (mounted) setState(() => _isBusyRequest = false);
    }

    if (!mounted) return null;
    if (students.isEmpty) {
      _showMsg('No unlinked active students found. Use New Admission instead.');
      return null;
    }

    final palette = DirectoryUiPalette.of(context);
    String search = '';
    return showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: palette.cardBg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final q = search.trim().toLowerCase();
          final filtered = students.where((s) {
            if (q.isEmpty) return true;
            return s.studentName.toLowerCase().contains(q) ||
                s.studentCode.toLowerCase().contains(q) ||
                s.seatId.toLowerCase().contains(q) ||
                s.phoneNumber.toLowerCase().contains(q);
          }).toList(growable: false);

          return DraggableScrollableSheet(
            expand: false,
            initialChildSize: 0.72,
            maxChildSize: 0.92,
            builder: (_, scrollCtrl) => Column(
              children: [
                const SizedBox(height: 10),
                Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: palette.cardBorder,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  'Select Admitted Student',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w900,
                    color: palette.textPrimary,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(14),
                  child: TextField(
                    onChanged: (v) => setSheetState(() => search = v),
                    decoration: InputDecoration(
                      prefixIcon: const Icon(Icons.search_rounded),
                      hintText: 'Search by name, STD code, or seat',
                      filled: true,
                      fillColor: palette.inputFill,
                      isDense: true,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: filtered.isEmpty
                      ? Center(
                          child: Text(
                            'No matching student found',
                            style: TextStyle(
                              color: palette.textSecondary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        )
                      : ListView.separated(
                          controller: scrollCtrl,
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          itemCount: filtered.length,
                          separatorBuilder: (_, __) => Divider(
                            height: 1,
                            color: palette.cardBorder,
                          ),
                          itemBuilder: (_, idx) {
                            final st = filtered[idx];
                            return ListTile(
                              title: Text(
                                st.studentName,
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  color: palette.textPrimary,
                                ),
                              ),
                              subtitle: Text(
                                '${st.studentCode} · Seat ${st.seatId.isEmpty ? 'N/A' : st.seatId}${st.roomName.isNotEmpty ? ' (${st.roomName})' : ''}',
                                style: TextStyle(color: palette.textSecondary),
                              ),
                              trailing: const Icon(Icons.chevron_right_rounded),
                              onTap: () => Navigator.pop(ctx, st.id),
                            );
                          },
                        ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _onRejectTap(OwnerJoinRequestItem req) async {
    if (_isBusyRequest) return;
    final note = await showDialog<String>(
      context: context,
      builder: (_) => RejectReasonDialog(studentName: req.studentName),
    );
    if (note == null || !mounted) return;

    setState(() => _isBusyRequest = true);
    try {
      if (widget.rejectRequestFn != null) {
        await widget.rejectRequestFn!(req.id, note);
      } else {
        await StudentAppDirectoryService.instance.rejectJoinRequest(
          requestId: req.id,
          ownerNote: note,
        );
      }
      if (!mounted) return;
      _showMsg('Join request rejected.');
      await _loadRequests();
    } catch (e) {
      if (!mounted) return;
      _showMsg(friendlyErrorMessage(e, fallback: 'Reject failed.'));
    } finally {
      if (mounted) setState(() => _isBusyRequest = false);
    }
  }

  void _showStudentPhotoPreview(
    DirectoryUiPalette palette,
    OwnerJoinRequestItem req,
  ) {
    if (req.studentPhotoUrl.trim().isEmpty) return;
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: palette.cardBg,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        req.studentName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontWeight: FontWeight.w900,
                          fontSize: 15.5,
                          color: palette.textPrimary,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(ctx),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
                ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: InteractiveViewer(
                    child: Image.network(
                      req.studentPhotoUrl,
                      height: 300,
                      width: double.infinity,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => const Padding(
                        padding: EdgeInsets.all(24),
                        child: Icon(Icons.broken_image_outlined, size: 48),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = DirectoryUiPalette.of(context);
    final isReadOnly = _effectiveReadOnly(context);
    final pendingCount = _requests.where((r) => r.isPending).length;

    return Scaffold(
      backgroundColor: palette.pageBg,
      appBar: AppBar(
        elevation: 0,
        scrolledUnderElevation: 0,
        backgroundColor: palette.appBarBg,
        foregroundColor: palette.headerForeground,
        surfaceTintColor: Colors.transparent,
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Divider(height: 1, color: palette.cardBorder),
        ),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Student Requests',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontWeight: FontWeight.w900, fontSize: 18),
            ),
            if (!_isLoading && _loadError == null)
              Text(
                pendingCount > 0
                    ? '$pendingCount pending · Online Joins & Seat Claims'
                    : 'Approve Online Joins & Seat Claims',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: palette.textSecondary,
                ),
              ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: _isLoading ? null : _loadRequests,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : (_loadError != null
              ? buildDirectoryErrorState(
                  palette,
                  message: _loadError!,
                  onRetry: _loadRequests,
                )
              : _buildBody(palette, isReadOnly: isReadOnly)),
    );
  }

  Widget _buildBody(
    DirectoryUiPalette palette, {
    required bool isReadOnly,
  }) {
    final pendingCount = _requests.where((r) => r.isPending).length;
    final approvedCount = _requests.where((r) => r.isApproved).length;
    final rejectedCount = _requests.where((r) => r.isRejected).length;

    final countFor = <String, int>{
      'pending': pendingCount,
      'approved': approvedCount,
      'rejected': rejectedCount,
      'all': _requests.length,
    };

    final filtered = _requests.where((r) {
      if (_requestFilter == 'all') return true;
      return r.status.toLowerCase() == _requestFilter;
    }).toList(growable: false);

    return RefreshIndicator(
      onRefresh: _loadRequests,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isWide = constraints.maxWidth >= 760;
          final horizPad = constraints.maxWidth < 360 ? 12.0 : 16.0;
          final maxWidth = isWide ? 1080.0 : 640.0;

          return Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: maxWidth),
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: EdgeInsets.fromLTRB(horizPad, 14, horizPad, 32),
                children: [
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children:
                          ['pending', 'approved', 'rejected', 'all'].map((key) {
                        final selected = _requestFilter == key;
                        final count = countFor[key] ?? 0;
                        final label =
                            '${key[0].toUpperCase()}${key.substring(1)}${count > 0 ? ' ($count)' : ''}';
                        return Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                            label: Text(
                              label,
                              style: TextStyle(
                                fontWeight: FontWeight.w800,
                                color: selected
                                    ? palette.onPrimary
                                    : palette.textSecondary,
                              ),
                            ),
                            selected: selected,
                            selectedColor: palette.primary,
                            backgroundColor: palette.cardBg,
                            side: BorderSide(
                              color: selected
                                  ? palette.primary
                                  : palette.cardBorder,
                            ),
                            onSelected: (_) =>
                                setState(() => _requestFilter = key),
                          ),
                        );
                      }).toList(growable: false),
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (filtered.isEmpty)
                    buildDirectoryCard(
                      palette,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 28),
                        child: Column(
                          children: [
                            CircleAvatar(
                              radius: 28,
                              backgroundColor: palette.softAccentBg,
                              child: Icon(
                                Icons.inbox_rounded,
                                size: 30,
                                color: palette.accentIcon,
                              ),
                            ),
                            const SizedBox(height: 12),
                            Text(
                              'No $_requestFilter requests',
                              style: TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 15,
                                color: palette.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'When students request to join or claim seats from Suneha Student App, they will appear here.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 12.5,
                                color: palette.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  else if (isWide)
                    Wrap(
                      spacing: 14,
                      runSpacing: 14,
                      children: filtered.map((req) {
                        final cardWidth =
                            (constraints.maxWidth.clamp(0.0, maxWidth) -
                                    (horizPad * 2) -
                                    14) /
                                2;
                        return SizedBox(
                          width: cardWidth,
                          child: _buildRequestCard(
                            context,
                            palette,
                            req,
                            cardWidth: cardWidth,
                            isReadOnly: isReadOnly,
                          ),
                        );
                      }).toList(growable: false),
                    )
                  else
                    ...filtered.map(
                      (req) => Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: _buildRequestCard(
                          context,
                          palette,
                          req,
                          cardWidth: constraints.maxWidth - (horizPad * 2) - 32,
                          isReadOnly: isReadOnly,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildRequestCard(
    BuildContext context,
    DirectoryUiPalette palette,
    OwnerJoinRequestItem req, {
    required double cardWidth,
    required bool isReadOnly,
  }) {
    final statusColor = req.isApproved
        ? palette.successText
        : req.isRejected
            ? palette.dangerText
            : palette.warningText;
    final statusBg = req.isApproved
        ? palette.successBg
        : req.isRejected
            ? palette.dangerBg
            : palette.warningBg;

    return buildDirectoryCard(
      palette,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              GestureDetector(
                onTap: req.studentPhotoUrl.isNotEmpty
                    ? () => _showStudentPhotoPreview(palette, req)
                    : null,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    CircleAvatar(
                      radius: 24,
                      backgroundColor: palette.softAccentBg,
                      backgroundImage: req.studentPhotoUrl.isNotEmpty
                          ? NetworkImage(req.studentPhotoUrl)
                          : null,
                      child: req.studentPhotoUrl.isEmpty
                          ? Icon(
                              Icons.person_rounded,
                              color: palette.accentIcon,
                            )
                          : null,
                    ),
                    if (req.studentPhotoUrl.isNotEmpty)
                      Positioned(
                        right: -2,
                        bottom: -2,
                        child: Container(
                          padding: const EdgeInsets.all(2.5),
                          decoration: BoxDecoration(
                            color: palette.primary,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: palette.cardBg,
                              width: 1.5,
                            ),
                          ),
                          child: Icon(
                            Icons.zoom_in_rounded,
                            size: 11,
                            color: palette.onPrimary,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      req.studentName,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontWeight: FontWeight.w900,
                        fontSize: 15.5,
                        color: palette.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'App ID: ${req.globalStudentCode.isEmpty ? 'Student' : req.globalStudentCode} · ${req.studentPhone}',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: palette.textSecondary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: statusBg,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  req.status.toUpperCase(),
                  style: TextStyle(
                    color: statusColor,
                    fontWeight: FontWeight.w900,
                    fontSize: 11,
                  ),
                ),
              ),
            ],
          ),
          if (req.studentEmail.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              req.studentEmail,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, color: palette.textSecondary),
            ),
          ],
          if (req.fatherName.isNotEmpty || req.address.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              [
                if (req.fatherName.isNotEmpty) 'S/o ${req.fatherName}',
                if (req.gender.isNotEmpty) req.gender,
                if (req.address.isNotEmpty) req.address,
              ].join(' · '),
              style: TextStyle(fontSize: 12, color: palette.textSecondary),
            ),
          ],
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              if (req.isSeatClaim) ...[
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: palette.infoBg,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    'EXISTING SEAT LINK',
                    style: TextStyle(
                      fontSize: 11,
                      color: palette.infoText,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: palette.softAccentBg,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: palette.softAccentBorder),
                  ),
                  child: Text(
                    'Seat: ${req.claimedSeatNumber.isNotEmpty ? req.claimedSeatNumber : req.requestedSeatNumber}',
                    style: TextStyle(
                      fontSize: 12,
                      color: palette.accentText,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                if (req.claimedStudentCode.isNotEmpty)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: palette.softAccentBg,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: palette.softAccentBorder),
                    ),
                    child: Text(
                      'ID: ${req.claimedStudentCode}',
                      style: TextStyle(
                        fontSize: 12,
                        color: palette.accentText,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
              ] else ...[
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: palette.softAccentBg,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: palette.softAccentBorder),
                  ),
                  child: Text(
                    'Shift: ${req.requestedShift}${req.requestedFee != null ? ' · ₹${req.requestedFee}/mo' : ''}',
                    style: TextStyle(
                      fontSize: 12,
                      color: palette.accentText,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                if (req.requestedSeatNumber.isNotEmpty)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: palette.successBg,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: palette.successBorder),
                    ),
                    child: Text(
                      '${req.requestedRoomName.isNotEmpty ? '${req.requestedRoomName} · ' : ''}Seat ${req.requestedSeatNumber}',
                      style: TextStyle(
                        fontSize: 12,
                        color: palette.successText,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
              ],
            ],
          ),
          if (req.isSeatClaim && req.isPending) ...[
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: req.hasExactClaimMatch
                    ? palette.successBg
                    : palette.warningBg,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: req.hasExactClaimMatch
                      ? palette.successBorder
                      : palette.warningBorder,
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    req.hasExactClaimMatch
                        ? Icons.verified_rounded
                        : req.hasAnyClaimMatch
                            ? Icons.fact_check_outlined
                            : Icons.manage_search_rounded,
                    size: 17,
                    color: req.hasExactClaimMatch
                        ? palette.successText
                        : palette.warningText,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      req.hasExactClaimMatch
                          ? 'Verified Match: ${req.matchedStudentName} (${req.matchedStudentCode} · Seat ${req.matchedSeatNumber}${req.matchedPhoneHint.isNotEmpty ? ' · ${req.matchedPhoneHint}' : ''})'
                          : req.hasAnyClaimMatch
                              ? 'Possible Match: ${req.matchedStudentName} (${req.matchedStudentCode} · Seat ${req.matchedSeatNumber}${req.matchedPhoneHint.isNotEmpty ? ' · ${req.matchedPhoneHint}' : ''}) — Please double-check'
                              : 'No automatic match found — verify details & link manually or reject.',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: req.hasExactClaimMatch
                            ? palette.successText
                            : palette.warningText,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (req.notes.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              'Note: ${req.notes}',
              style: TextStyle(fontSize: 12, color: palette.textPrimary),
            ),
          ],
          if (req.isApproved && req.assignedStudentCode.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              'Admitted: ${req.assignedStudentCode}${req.assignedSeatNumber.isNotEmpty ? ' · Seat ${req.assignedSeatNumber}' : ''}',
              style: TextStyle(
                color: palette.successText,
                fontWeight: FontWeight.w800,
                fontSize: 12.5,
              ),
            ),
          ],
          if (req.isRejected && req.ownerNote.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              'Reason: ${req.ownerNote}',
              style: TextStyle(
                color: palette.dangerText,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          if (req.isPending && !isReadOnly) ...[
            const SizedBox(height: 12),
            buildResponsiveFieldPair(
              context,
              availableWidth: cardWidth,
              firstFlex: 1,
              secondFlex: 2,
              first: SizedBox(
                height: 44,
                child: OutlinedButton(
                  onPressed: _isBusyRequest ? null : () => _onRejectTap(req),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: palette.dangerText,
                    side: BorderSide(color: palette.dangerBorder),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: const Text('Reject'),
                ),
              ),
              second: SizedBox(
                height: 44,
                child: FilledButton.icon(
                  key: ValueKey('approve-request-${req.id}'),
                  onPressed: _isBusyRequest ? null : () => _onApproveTap(req),
                  icon: const Icon(
                    Icons.check_circle_outline_rounded,
                    size: 18,
                  ),
                  label: Text(
                    req.isSeatClaim
                        ? (req.hasExactClaimMatch
                            ? 'Confirm & Link (${req.matchedStudentCode})'
                            : 'Verify & Link Seat')
                        : req.hasDirectSeatSelection
                            ? 'Approve (${req.requestedSeatNumber})'
                            : 'Approve & Admit',
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xff16a34a),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
