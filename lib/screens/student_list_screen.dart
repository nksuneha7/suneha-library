import 'package:cached_network_image/cached_network_image.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/student_model.dart';
import '../services/trusted_due_date_policy.dart';
import '../services/trusted_time_service.dart';
import '../services/firestore_service.dart';
import '../services/friendly_error_message.dart';
import '../services/library_branding_service.dart';
import '../services/library_message_formatter.dart';
import '../services/owner_data_change_notifier.dart';
import '../services/student_search_cache_service.dart';
import 'add_student_screen.dart';
import 'change_seat_screen.dart';
import 'deleted_students_screen.dart';
import 'fee_history_screen.dart';
import 'student_view_screen.dart';
import '../widgets/global_search_button.dart';

class StudentListScreen extends StatefulWidget {
  const StudentListScreen({super.key});

  @override
  State<StudentListScreen> createState() => _StudentListScreenState();
}

class _StudentListScreenState extends State<StudentListScreen> {
  static const int _pageSize = 25;

  final TextEditingController _searchController = TextEditingController();
  final StudentSearchCacheService _studentSearchCache =
      StudentSearchCacheService.instance;

  List<StudentSearchEntry> _studentSearchEntries = const <StudentSearchEntry>[];

  List<StudentSearchEntry> _globalSearchResults = const <StudentSearchEntry>[];

  bool _isSearchIndexLoading = false;
  bool _searchServerCheckStarted = false;
  String? _searchIndexError;
  String selectedFilter = 'all';
  String sortBy = 'name';
  String selectedRoom = 'all';

  final Set<String> _selectedStudentIds = <String>{};
  final List<StudentModel> _students = [];
  DocumentSnapshot<Map<String, dynamic>>? _lastDocument;
  bool _isLoading = true;
  bool _isLoadingMore = false;
  bool _hasMore = true;
  String? _loadError;
  int? _lastOwnerChangeSequence;

  @override
  void initState() {
    super.initState();
    OwnerDataChangeNotifier.instance.addListener(_handleOwnerDataChange);

    _loadStudents(refresh: true);

    // Sirf phone ki persistent cache read hogi.
    // Is call se Firestore read nahi hoti.
    _hydrateStudentSearchCache();
  }

  @override
  void dispose() {
    OwnerDataChangeNotifier.instance.removeListener(_handleOwnerDataChange);
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _hydrateStudentSearchCache() async {
    try {
      final entries = await _studentSearchCache.cachedOnly();

      if (!mounted) return;

      final query = _searchController.text.trim();

      setState(() {
        _studentSearchEntries = entries;

        _globalSearchResults = query.isEmpty
            ? const <StudentSearchEntry>[]
            : _studentSearchCache.search(
                entries,
                query,
                limit: 50,
              );
      });
    } catch (_) {
      // Local search cache failure normal student list ko
      // kabhi break nahi karega.
    }
  }

  void _handleSearchChanged(String value) {
    final query = value.trim();

    setState(() {
      if (query.isEmpty) {
        _globalSearchResults = const <StudentSearchEntry>[];
        _searchIndexError = null;
        _searchServerCheckStarted = false;
      } else {
        _globalSearchResults = _studentSearchCache.search(
          _studentSearchEntries,
          query,
          limit: 50,
        );
      }
    });

    if (query.isNotEmpty && !_searchServerCheckStarted) {
      _searchServerCheckStarted = true;
      _refreshStudentSearchIndex();
    }
  }

  Future<void> _refreshStudentSearchIndex({
    bool forceServerCheck = false,
  }) async {
    if (_isSearchIndexLoading) return;

    setState(() {
      _isSearchIndexLoading = true;
      _searchIndexError = null;
    });

    try {
      final result = await _studentSearchCache.load(
        forceServerCheck: forceServerCheck,
      );

      if (!mounted) return;

      final query = _searchController.text.trim();

      setState(() {
        _studentSearchEntries = result.entries;

        _globalSearchResults = query.isEmpty
            ? const <StudentSearchEntry>[]
            : _studentSearchCache.search(
                result.entries,
                query,
                limit: 50,
              );

        _isSearchIndexLoading = false;
        _searchIndexError = null;
      });
    } catch (error) {
      if (!mounted) return;

      setState(() {
        _isSearchIndexLoading = false;
        _searchServerCheckStarted = false;

        _searchIndexError = friendlyErrorMessage(
          error,
          fallback: 'Student search could not be loaded.',
        );
      });
    }
  }

  void _handleOwnerDataChange() {
    final change = OwnerDataChangeNotifier.instance.lastChange;
    if (change == null) return;
    final ownerUid = FirebaseAuth.instance.currentUser?.uid;
    if (ownerUid == null || change.ownerUid != ownerUid) return;
    if (_lastOwnerChangeSequence == change.sequence) return;
    _lastOwnerChangeSequence = change.sequence;

    if (change.type == OwnerDataChangeType.studentChanged ||
        change.type == OwnerDataChangeType.seatAssignmentChanged ||
        change.type == OwnerDataChangeType.dueCyclesProcessed) {
      _refreshFirstPageAfterMutation();
    } else if (change.type == OwnerDataChangeType.feePaymentRecorded) {
      _refreshLoadedStudent(change.studentId);
    } else if (change.type == OwnerDataChangeType.shiftFeeUpdated) {
      _applyShiftFeeUpdates(change.updatedStudents);
    }
  }

  void _applyShiftFeeUpdates(List<StudentModel> updatedStudents) {
    if (!mounted || updatedStudents.isEmpty) return;
    final updates = <String, StudentModel>{
      for (final student in updatedStudents) student.id: student,
    };
    var changed = false;
    for (var index = 0; index < _students.length; index++) {
      final replacement = updates[_students[index].id];
      if (replacement == null) continue;
      _students[index] = replacement;
      changed = true;
    }
    if (changed) setState(() {});
  }

  Future<void> _loadStudents({bool refresh = false}) async {
    if (_isLoadingMore) return;

    setState(() {
      if (refresh) {
        _isLoading = true;
        _loadError = null;
        _hasMore = true;
        _lastDocument = null;
      } else {
        _isLoadingMore = true;
      }
    });

    try {
      final page = await FirestoreService.instance.getStudentsPage(
        limit: _pageSize,
        startAfter: refresh ? null : _lastDocument,
      );

      if (!mounted) return;
      setState(() {
        if (refresh) {
          _students
            ..clear()
            ..addAll(page.items);
        } else {
          final existingIds = _students.map((student) => student.id).toSet();
          _students.addAll(
            page.items.where((student) => !existingIds.contains(student.id)),
          );
        }
        _lastDocument = page.lastDocument;
        _hasMore = page.hasMore;
        _loadError = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadError = friendlyErrorMessage(
          e,
          fallback: 'Students load failed.',
        );
      });
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _isLoadingMore = false;
        });
      }
    }
  }

  Future<void> _refreshFirstPageAfterMutation() async {
    if (_isLoading || _isLoadingMore) return;

    try {
      final page = await FirestoreService.instance.getStudentsPage(
        limit: _pageSize,
      );

      if (!mounted) return;
      setState(() {
        final firstPageIds = page.items.map((student) => student.id).toSet();
        final merged = <StudentModel>[
          ...page.items,
          ..._students.where((student) => !firstPageIds.contains(student.id)),
        ];

        _students
          ..clear()
          ..addAll(merged);

        if (_students.length <= _pageSize) {
          _lastDocument = page.lastDocument;
          _hasMore = page.hasMore;
        }

        _loadError = null;
      });
    } catch (e) {
      debugPrint('Student list focused refresh failed: $e');
    }
  }

  Future<void> _refreshLoadedStudent(String? studentId) async {
    if (_isLoading ||
        _isLoadingMore ||
        studentId == null ||
        studentId.isEmpty) {
      return;
    }

    final index = _students.indexWhere((student) => student.id == studentId);
    if (index < 0) return;

    try {
      final updatedStudent =
          await FirestoreService.instance.getStudentById(studentId);
      if (!mounted || updatedStudent == null) return;

      setState(() {
        _students[index] = updatedStudent;
      });
    } catch (e) {
      debugPrint('Student list focused row refresh failed: $e');
    }
  }

  bool get _hasSelection => _selectedStudentIds.isNotEmpty;

  DateTime? _parseDate(String dateText) {
    try {
      final value = dateText.trim();
      if (value.isEmpty) return null;

      if (value.contains('/')) {
        final parts = value.split('/');
        if (parts.length != 3) return null;

        final day = int.tryParse(parts[0].trim());
        final month = int.tryParse(parts[1].trim());
        final year = int.tryParse(parts[2].trim());

        if (day == null || month == null || year == null) return null;
        return DateTime(year, month, day);
      }

      final parsed = DateTime.tryParse(value);
      if (parsed == null) return null;

      return DateTime(parsed.year, parsed.month, parsed.day);
    } catch (_) {
      return null;
    }
  }

  bool _isDue(StudentModel student) {
    if (student.isDemo) return false;

    final dueDate = _parseDate(student.dueDate);
    if (dueDate == null) return false;

    final trustedNow = TrustedTimeService.instance.nowUtc;
    if (trustedNow == null) return student.isPending && student.pendingFee > 0;
    return isDueAt(dueDate: dueDate, trustedNowUtc: trustedNow);
  }

  bool _isDueSoon(StudentModel student) {
    if (student.isDemo) return false;

    final dueDate = _parseDate(student.dueDate);
    if (dueDate == null) return false;

    final trustedNow = TrustedTimeService.instance.nowUtc;
    if (trustedNow == null) return false;
    final daysLeft =
        daysUntilDueAt(dueDate: dueDate, trustedNowUtc: trustedNow);

    return daysLeft > 0 && daysLeft <= 3;
  }

  int _daysDifference(StudentModel student) {
    final dueDate = _parseDate(student.dueDate);
    if (dueDate == null) return 9999;

    final trustedNow = TrustedTimeService.instance.nowUtc;
    if (trustedNow == null) return 9999;
    return daysUntilDueAt(dueDate: dueDate, trustedNowUtc: trustedNow);
  }

  double _effectivePendingFee(StudentModel student) {
    if (student.isDemo) return 0;
    return student.pendingFee > 0 ? student.pendingFee : 0;
  }

  String _statusTitle(StudentModel student) {
    final pending = _effectivePendingFee(student);
    final diff = _daysDifference(student);

    if (student.isDemo) return 'Demo';
    if (diff < 0) return 'Overdue';
    if (diff == 0) return 'Due Today';
    if (diff > 0 && diff <= 3) return 'Due Soon';
    if (pending > 0) return 'Pending';
    return 'Paid';
  }

  Color _statusColor(StudentModel student) {
    final status = _statusTitle(student).toLowerCase();

    if (status.contains('overdue')) return const Color(0xffdc2626);
    if (status.contains('due today')) return const Color(0xfff97316);
    if (status.contains('due soon')) return const Color(0xffd97706);
    if (status.contains('pending')) return const Color(0xfff97316);
    if (status.contains('demo')) return const Color(0xff7c3aed);

    return const Color(0xff059669);
  }

  String _statusSubText(StudentModel student) {
    final pending = _effectivePendingFee(student);
    final diff = _daysDifference(student);

    if (student.isDemo) return '₹ 0';
    if (pending > 0) return '₹ ${pending.toStringAsFixed(0)}';
    if (diff > 0 && diff <= 3) return '$diff days left';

    return '₹ ${student.totalPaid.toStringAsFixed(0)} paid';
  }

  String _dueInfo(StudentModel student) {
    final diff = _daysDifference(student);

    if (student.isDemo) return 'Demo student';
    if (diff == 9999) return 'No due date';
    if (diff < 0) return 'Overdue by ${diff.abs()} days';
    if (diff == 0) return 'Due today';

    return 'Due in $diff days';
  }

  Future<void> _deleteStudent(
      BuildContext context, StudentModel student) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: const Text(
          'Cancel Registration',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        content: Text(
          'Do you want to cancel the registration of "${student.studentName}"?\n\nThe assigned seat will become vacant.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('No'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.red,
              foregroundColor: Colors.white,
            ),
            child: const Text('Yes, Cancel'),
          ),
        ],
      ),
    );

    if (confirm != true) return;

    try {
      await FirestoreService.instance.deleteStudent(student.id);

      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
                '${student.studentName} registration cancelled successfully.'),
            backgroundColor: Colors.red,
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(friendlyErrorMessage(e, fallback: 'Action failed.')),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  Future<void> _editStudent(BuildContext context, StudentModel student) async {
    final changed = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => AddStudentScreen(student: student),
      ),
    );

    if (changed == true) {
      await _refreshFirstPageAfterMutation();
    }
  }

  Future<void> _addStudent(BuildContext context) async {
    final changed = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => const AddStudentScreen(),
      ),
    );

    if (changed == true) {
      await _refreshFirstPageAfterMutation();
    }
  }

  void _openStudentView(
    BuildContext context,
    StudentModel student,
  ) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => StudentViewScreen(
          student: student,
        ),
      ),
    );
  }

  Future<void> _openGlobalSearchStudent(
    BuildContext context,
    StudentSearchEntry entry,
  ) async {
    StudentModel? loadedStudent;

    for (final student in _students) {
      if (student.id == entry.id) {
        loadedStudent = student;
        break;
      }
    }

    // Student current loaded page me hai to extra Firestore read nahi.
    if (loadedStudent != null) {
      _openStudentView(context, loadedStudent);
      return;
    }

    try {
      // Loaded page ke bahar ka student ho to sirf uska
      // single full document read hoga.
      final student = await FirestoreService.instance.getStudentById(
        entry.id,
      );

      if (!context.mounted) return;

      if (student == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Student is no longer available.',
            ),
          ),
        );
        return;
      }

      _openStudentView(context, student);
    } catch (error) {
      if (!context.mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            friendlyErrorMessage(
              error,
              fallback: 'Student details could not be opened.',
            ),
          ),
        ),
      );
    }
  }

  void _openDeletedStudents(BuildContext context) {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const DeletedStudentsScreen()),
    );
  }

  void _openReceipt(BuildContext context, StudentModel student) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => FeeHistoryScreen(
          studentId: student.id,
          studentName: student.studentName,
        ),
      ),
    );
  }

  void _changeSeat(BuildContext context, StudentModel student) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ChangeSeatScreen(student: student),
      ),
    );
  }

  String _cleanPhoneNumber(String phone) {
    var cleanPhone = phone.replaceAll(RegExp(r'[^0-9]'), '');

    if (cleanPhone.length == 10) {
      cleanPhone = '91$cleanPhone';
    }

    return cleanPhone;
  }

  String _formatPhone(String phone) {
    final cleanPhone = phone.replaceAll(RegExp(r'[^0-9]'), '');

    if (cleanPhone.length == 10) {
      return '${cleanPhone.substring(0, 5)} ${cleanPhone.substring(5)}';
    }

    return phone;
  }

  Future<void> _sendWhatsAppMessage(StudentModel student) async {
    final phone = _cleanPhoneNumber(student.phoneNumber);

    if (phone.length < 10) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Invalid phone number'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    final pendingAmount = _effectivePendingFee(student);
    final dueDate = student.dueDate.isEmpty ? '-' : student.dueDate;
    final libraryName = await LibraryBrandingService().loadCurrentLibraryName();

    final message = LibraryMessageFormatter.studentFeeReminder(
      libraryName: libraryName,
      studentName: student.studentName,
      pendingAmount: pendingAmount,
      totalPaid: student.totalPaid,
      dueDate: dueDate,
      isDue: _isDue(student),
    );

    final url = Uri.parse(
      'https://wa.me/$phone?text=${Uri.encodeComponent(message)}',
    );

    final opened = await launchUrl(
      url,
      mode: LaunchMode.externalApplication,
    );

    if (!opened && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not open WhatsApp'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  Future<void> _sendBulkWhatsApp(List<StudentModel> students) async {
    final selected =
        students.where((s) => _selectedStudentIds.contains(s.id)).toList();

    if (selected.isEmpty) return;

    for (final student in selected.take(1)) {
      await _sendWhatsAppMessage(student);
    }

    if (selected.length > 1 && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
              'WhatsApp opens one by one. Please send the next students manually.'),
        ),
      );
    }
  }

  List<String> _roomOptions(List<StudentModel> students) {
    final rooms = students
        .map((e) => e.roomName.trim())
        .where((e) => e.isNotEmpty)
        .toSet()
        .toList();

    rooms.sort();
    return ['all', ...rooms];
  }

  List<StudentModel> _filterStudents(List<StudentModel> students) {
    final q = _searchController.text.trim().toLowerCase();

    final filtered = students.where((s) {
      final pending = _effectivePendingFee(s) > 0;
      final due = _isDue(s);
      final dueSoon = _isDueSoon(s);

      final searchOk = q.isEmpty ||
          s.studentName.toLowerCase().contains(q) ||
          s.studentCode.toLowerCase().contains(q) ||
          s.fatherName.toLowerCase().contains(q) ||
          s.phoneNumber.toLowerCase().contains(q) ||
          s.seatId.toLowerCase().contains(q) ||
          s.roomName.toLowerCase().contains(q);

      bool filterOk = true;

      if (selectedFilter == 'active') filterOk = s.isBooked;
      if (selectedFilter == 'pending') filterOk = pending;
      if (selectedFilter == 'paid') filterOk = !pending && !due && !s.isDemo;
      if (selectedFilter == 'demo') filterOk = s.isDemo;
      if (selectedFilter == 'overdue') filterOk = due;
      if (selectedFilter == 'dueSoon') filterOk = dueSoon;
      if (selectedFilter == 'left') filterOk = !s.isBooked && !s.isDemo;

      final roomOk = selectedRoom == 'all' || s.roomName.trim() == selectedRoom;

      return searchOk && filterOk && roomOk;
    }).toList();

    filtered.sort((a, b) {
      if (sortBy == 'seat') return a.seatId.compareTo(b.seatId);
      if (sortBy == 'due')
        return _daysDifference(a).compareTo(_daysDifference(b));
      if (sortBy == 'pending') {
        return _effectivePendingFee(b).compareTo(_effectivePendingFee(a));
      }
      return a.studentName.toLowerCase().compareTo(b.studentName.toLowerCase());
    });

    return filtered;
  }

  String _initials(String name) {
    final parts = name.trim().split(' ').where((e) => e.isNotEmpty).toList();

    if (parts.isEmpty) return 'S';
    if (parts.length == 1) return parts.first.substring(0, 1).toUpperCase();

    return '${parts[0][0]}${parts[1][0]}'.toUpperCase();
  }

  void _toggleSelection(String id) {
    setState(() {
      if (_selectedStudentIds.contains(id)) {
        _selectedStudentIds.remove(id);
      } else {
        _selectedStudentIds.add(id);
      }
    });
  }

  void _selectAll(List<StudentModel> students) {
    setState(() {
      if (_selectedStudentIds.length == students.length) {
        _selectedStudentIds.clear();
      } else {
        _selectedStudentIds
          ..clear()
          ..addAll(students.map((e) => e.id));
      }
    });
  }

  Widget _studentAvatar(
    StudentModel student, {
    double radius = 28,
  }) {
    final photoUrl = student.photoUrl.trim();

    if (photoUrl.isNotEmpty) {
      return SizedBox(
        width: radius * 2,
        height: radius * 2,
        child: ClipOval(
          child: CachedNetworkImage(
            imageUrl: photoUrl,
            fit: BoxFit.cover,

            // Memory usage bhi controlled rahegi.
            memCacheWidth: (radius * 4).round(),
            memCacheHeight: (radius * 4).round(),

            placeholder: (context, url) {
              return Container(
                color: const Color(0xffede9fe),
                alignment: Alignment.center,
                child: SizedBox(
                  width: radius * .55,
                  height: radius * .55,
                  child: const CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Color(0xff7c3aed),
                  ),
                ),
              );
            },

            errorWidget: (context, url, error) {
              return Container(
                color: const Color(0xffede9fe),
                alignment: Alignment.center,
                child: Text(
                  _initials(student.studentName),
                  style: TextStyle(
                    color: const Color(0xff5b35f5),
                    fontSize: radius * .62,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              );
            },
          ),
        ),
      );
    }

    return CircleAvatar(
      radius: radius,
      backgroundColor: const Color(0xffede9fe),
      child: Text(
        _initials(student.studentName),
        style: TextStyle(
          color: const Color(0xff5b35f5),
          fontSize: radius * .62,
          fontWeight: FontWeight.w900,
        ),
      ),
    );
  }

  Widget _glassButton({
    required IconData icon,
    required VoidCallback onTap,
    String? tooltip,
  }) {
    return IconButton(
      tooltip: tooltip,
      onPressed: onTap,
      icon: Icon(icon, color: Color(0xff0f172a), size: 24),
      style: IconButton.styleFrom(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
    );
  }

  Widget _searchBox(double width, bool compact) {
    return SizedBox(
      width: width,
      child: const GlobalSearchButton(
        margin: EdgeInsets.zero,
      ),
    );
  }

  Widget _topPill({
    required IconData icon,
    required String text,
    required VoidCallback onTap,
    bool expanded = false,
    bool compact = false,
  }) {
    final child = InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(22),
      child: Container(
        height: compact ? 52 : 56,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          color: Colors.white.withOpacity(.96),
          borderRadius: BorderRadius.circular(22),
          boxShadow: const [
            BoxShadow(
              color: Color(0x14000000),
              blurRadius: 14,
              offset: Offset(0, 7),
            ),
          ],
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: const Color(0xff5b35f5), size: 20),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Color(0xff1e1b4b),
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
            const SizedBox(width: 4),
            const Icon(Icons.keyboard_arrow_down_rounded,
                color: Color(0xff1e1b4b)),
          ],
        ),
      ),
    );

    return expanded ? Expanded(child: child) : child;
  }

  Widget _statCard({
    required IconData icon,
    required String title,
    required String value,
    required Color color,
  }) {
    return Container(
      width: double.infinity,
      constraints: const BoxConstraints(minHeight: 86),
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(.94),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xffe5e7eb)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0f000000),
            blurRadius: 14,
            offset: Offset(0, 7),
          ),
        ],
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 19,
            backgroundColor: color.withOpacity(.12),
            child: Icon(icon, color: color, size: 20),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xff334155),
                    fontWeight: FontWeight.w800,
                    fontSize: 12,
                  ),
                ),
                SizedBox(
                  width: double.infinity,
                  height: 26,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      value,
                      maxLines: 1,
                      style: const TextStyle(
                        color: Color(0xff0f172a),
                        fontWeight: FontWeight.w900,
                        fontSize: 21,
                      ),
                    ),
                  ),
                ),
                const Text(
                  'Students',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Color(0xff475569),
                    fontWeight: FontWeight.w600,
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _filterChip(String key, String label, IconData icon, Color color) {
    final active = selectedFilter == key;

    return GestureDetector(
      onTap: () => setState(() => selectedFilter = key),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        margin: const EdgeInsets.only(right: 10),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: active ? const Color(0xff5b35f5) : Colors.white,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(
            color: active ? const Color(0xff5b35f5) : const Color(0xffe5e7eb),
          ),
          boxShadow: const [
            BoxShadow(
              color: Color(0x0d000000),
              blurRadius: 10,
              offset: Offset(0, 5),
            ),
          ],
        ),
        child: Row(
          children: [
            Icon(icon, size: 17, color: active ? Colors.white : color),
            const SizedBox(width: 7),
            Text(
              label,
              style: TextStyle(
                color: active ? Colors.white : const Color(0xff334155),
                fontWeight: FontWeight.w900,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _bulkBar(List<StudentModel> filtered) {
    final allSelected =
        filtered.isNotEmpty && _selectedStudentIds.length == filtered.length;

    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: const Color(0xfff8f5ff),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0xffddd6fe)),
      ),
      child: Row(
        children: [
          InkWell(
            onTap: () => _selectAll(filtered),
            borderRadius: BorderRadius.circular(12),
            child: Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: allSelected ? const Color(0xff5b35f5) : Colors.white,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: allSelected
                      ? const Color(0xff5b35f5)
                      : const Color(0xffcbd5e1),
                  width: 1.4,
                ),
              ),
              child: allSelected
                  ? const Icon(Icons.check_rounded,
                      color: Colors.white, size: 20)
                  : null,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              '${_selectedStudentIds.length} Selected',
              style: const TextStyle(
                color: Color(0xff5b35f5),
                fontSize: 16,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
          if (_hasSelection) ...[
            _bulkAction(Icons.chat_rounded, 'WhatsApp', const Color(0xff16a34a),
                () => _sendBulkWhatsApp(filtered)),
            const SizedBox(width: 8),
            _bulkAction(
                Icons.delete_outline_rounded, '', const Color(0xffef4444), () {
              setState(() => _selectedStudentIds.clear());
            }),
          ],
        ],
      ),
    );
  }

  Widget _bulkAction(
      IconData icon, String label, Color color, VoidCallback onTap) {
    return OutlinedButton.icon(
      onPressed: onTap,
      icon: Icon(icon, size: 18),
      label: label.isEmpty ? const SizedBox.shrink() : Text(label),
      style: OutlinedButton.styleFrom(
        foregroundColor: color,
        side: BorderSide(color: color.withOpacity(.32)),
        backgroundColor: Colors.white,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    );
  }

  Widget _smallAction({
    required IconData icon,
    required String text,
    required Color color,
    required VoidCallback onTap,
  }) {
    return SizedBox(
      height: 42,
      child: OutlinedButton.icon(
        onPressed: onTap,
        icon: Icon(icon, size: 17),
        label: FittedBox(
          child: Text(
            text,
            maxLines: 1,
            style: const TextStyle(fontWeight: FontWeight.w900),
          ),
        ),
        style: OutlinedButton.styleFrom(
          foregroundColor: color,
          side: BorderSide(color: color.withOpacity(.45)),
          backgroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
      ),
    );
  }

  Widget _popupMenu(BuildContext context, StudentModel student) {
    return PopupMenuButton<String>(
      tooltip: 'More options',
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      icon: const Icon(Icons.more_vert_rounded, color: Color(0xff334155)),
      onSelected: (value) {
        if (value == 'view') _openStudentView(context, student);
        if (value == 'edit') _editStudent(context, student);
        if (value == 'changeSeat') _changeSeat(context, student);
        if (value == 'receipt') _openReceipt(context, student);
        if (value == 'whatsapp') _sendWhatsAppMessage(student);
        if (value == 'cancel') _deleteStudent(context, student);
      },
      itemBuilder: (context) => const [
        PopupMenuItem(
          value: 'view',
          child: Row(
            children: [
              Icon(Icons.remove_red_eye_rounded, size: 20),
              SizedBox(width: 10),
              Text('View Profile'),
            ],
          ),
        ),
        PopupMenuItem(
          value: 'edit',
          child: Row(
            children: [
              Icon(Icons.edit_rounded, size: 20),
              SizedBox(width: 10),
              Text('Edit Student'),
            ],
          ),
        ),
        PopupMenuItem(
          value: 'changeSeat',
          child: Row(
            children: [
              Icon(Icons.event_seat_rounded, size: 20),
              SizedBox(width: 10),
              Text('Change Seat'),
            ],
          ),
        ),
        PopupMenuItem(
          value: 'receipt',
          child: Row(
            children: [
              Icon(Icons.receipt_long_rounded, size: 20),
              SizedBox(width: 10),
              Text('Receipt'),
            ],
          ),
        ),
        PopupMenuItem(
          value: 'whatsapp',
          child: Row(
            children: [
              Icon(Icons.chat_rounded, color: Color(0xff16a34a), size: 20),
              SizedBox(width: 10),
              Text('Send WhatsApp'),
            ],
          ),
        ),
        PopupMenuDivider(),
        PopupMenuItem(
          value: 'cancel',
          child: Row(
            children: [
              Icon(Icons.cancel_rounded, color: Colors.red, size: 20),
              SizedBox(width: 10),
              Text('Cancel Registration', style: TextStyle(color: Colors.red)),
            ],
          ),
        ),
      ],
    );
  }

  Widget _statusAmountBox(StudentModel student, bool compact) {
    final statusColor = _statusColor(student);
    final title = _statusTitle(student);
    final sub = _statusSubText(student);

    return Container(
      constraints: BoxConstraints(
        minWidth: compact ? 0 : 112,
        maxWidth: compact ? double.infinity : 132,
      ),
      padding: EdgeInsets.all(compact ? 12 : 13),
      decoration: BoxDecoration(
        color: statusColor.withOpacity(.10),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: statusColor.withOpacity(.22)),
      ),
      child: Row(
        mainAxisSize: compact ? MainAxisSize.max : MainAxisSize.min,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: statusColor,
                    fontWeight: FontWeight.w900,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  sub,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: statusColor,
                    fontWeight: FontWeight.w900,
                    fontSize: compact ? 19 : 20,
                  ),
                ),
                Text(
                  title.toLowerCase().contains('paid')
                      ? 'Total Paid'
                      : 'Due Amount',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: statusColor,
                    fontWeight: FontWeight.w700,
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
          Icon(
            title.toLowerCase().contains('paid')
                ? Icons.check_circle_rounded
                : title.toLowerCase().contains('overdue')
                    ? Icons.schedule_rounded
                    : Icons.notifications_active_rounded,
            color: statusColor,
            size: 22,
          ),
        ],
      ),
    );
  }

  Widget _miniMeta(IconData icon, String text, {Color? color}) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, color: color ?? const Color(0xff64748b), size: 15),
        const SizedBox(width: 5),
        Flexible(
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: color ?? const Color(0xff475569),
              fontWeight: FontWeight.w800,
              fontSize: 12,
            ),
          ),
        ),
      ],
    );
  }

  Widget _studentCard(
      BuildContext context, StudentModel student, bool compact) {
    final pendingAmount = _effectivePendingFee(student);
    final statusColor = _statusColor(student);
    final seatText = student.seatId.trim().isEmpty ? 'No Seat' : student.seatId;
    final roomText =
        student.roomName.trim().isEmpty ? 'No Room' : student.roomName;
    final selected = _selectedStudentIds.contains(student.id);
    final paid = pendingAmount <= 0 && !_isDue(student);

    final card = Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: EdgeInsets.all(compact ? 12 : 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: selected ? const Color(0xff5b35f5) : Colors.transparent,
          width: selected ? 1.4 : 0,
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x12000000),
            blurRadius: 16,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _studentAvatar(
                student,
                radius: compact ? 42 : 45,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: InkWell(
                  onTap: () => _openStudentView(context, student),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 7,
                        runSpacing: 5,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            student.studentName.trim().isEmpty
                                ? 'Unknown Student'
                                : student.studentName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: compact ? 16 : 19,
                              fontWeight: FontWeight.w900,
                              color: Color(0xff0f172a),
                            ),
                          ),
                          if (student.studentCode.isNotEmpty)
                            Text(
                              student.studentCode,
                              style: const TextStyle(
                                color: Color(0xff5b35f5),
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 4),
                            decoration: BoxDecoration(
                              color: statusColor.withOpacity(.10),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                  color: statusColor.withOpacity(.18)),
                            ),
                            child: Text(
                              _statusTitle(student),
                              style: TextStyle(
                                color: statusColor,
                                fontWeight: FontWeight.w900,
                                fontSize: 11,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 5),
                      Text(
                        'Father: ${student.fatherName.trim().isEmpty ? '-' : student.fatherName}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Color(0xff334155),
                          fontWeight: FontWeight.w700,
                          fontSize: 13,
                        ),
                      ),
                      const SizedBox(height: 7),
                      Wrap(
                        spacing: 10,
                        runSpacing: 6,
                        children: [
                          _miniMeta(Icons.event_seat_rounded, seatText,
                              color: const Color(0xff5b35f5)),
                          _miniMeta(Icons.home_rounded, roomText),
                          _miniMeta(Icons.phone_rounded,
                              _formatPhone(student.phoneNumber)),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              _popupMenu(context, student),
            ],
          ),
          const SizedBox(height: 12),
          if (compact) ...[
            _statusAmountBox(student, true),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                    child: _miniMeta(Icons.calendar_month_rounded,
                        'Due: ${student.dueDate.isEmpty ? '-' : student.dueDate}')),
                const SizedBox(width: 8),
                Expanded(
                    child: _miniMeta(Icons.timelapse_rounded, _dueInfo(student),
                        color: statusColor)),
              ],
            ),
          ] else
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Row(
                    children: [
                      Expanded(
                          child: _miniMeta(Icons.calendar_month_rounded,
                              'Due: ${student.dueDate.isEmpty ? '-' : student.dueDate}')),
                      const SizedBox(width: 8),
                      Expanded(
                          child: _miniMeta(
                              Icons.timelapse_rounded, _dueInfo(student),
                              color: statusColor)),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                _statusAmountBox(student, false),
              ],
            ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _smallAction(
                  icon: Icons.remove_red_eye_rounded,
                  text: compact ? 'View' : 'View Profile',
                  color: const Color(0xff5b35f5),
                  onTap: () => _openStudentView(context, student),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _smallAction(
                  icon: paid
                      ? Icons.receipt_long_rounded
                      : Icons.account_balance_wallet_rounded,
                  text: paid ? 'Receipt' : 'Collect',
                  color:
                      paid ? const Color(0xff059669) : const Color(0xfff97316),
                  onTap: () {
                    if (paid) {
                      _openReceipt(context, student);
                    } else {
                      _openStudentView(context, student);
                    }
                  },
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _smallAction(
                  icon: Icons.chat_rounded,
                  text: 'WhatsApp',
                  color: const Color(0xff16a34a),
                  onTap: () => _sendWhatsAppMessage(student),
                ),
              ),
            ],
          ),
        ],
      ),
    );

    return Dismissible(
      key: ValueKey('student_${student.id}'),
      direction: DismissDirection.horizontal,
      confirmDismiss: (direction) async {
        if (direction == DismissDirection.startToEnd) {
          await _sendWhatsAppMessage(student);
        } else {
          if (paid) {
            _openReceipt(context, student);
          } else {
            _openStudentView(context, student);
          }
        }
        return false;
      },
      background: Container(
        margin: const EdgeInsets.only(bottom: 14),
        padding: const EdgeInsets.only(left: 22),
        alignment: Alignment.centerLeft,
        decoration: BoxDecoration(
          color: const Color(0xff16a34a),
          borderRadius: BorderRadius.circular(24),
        ),
        child: const Row(
          children: [
            Icon(Icons.chat_rounded, color: Colors.white, size: 28),
            SizedBox(width: 8),
            Text('WhatsApp',
                style: TextStyle(
                    color: Colors.white, fontWeight: FontWeight.w900)),
          ],
        ),
      ),
      secondaryBackground: Container(
        margin: const EdgeInsets.only(bottom: 14),
        padding: const EdgeInsets.only(right: 22),
        alignment: Alignment.centerRight,
        decoration: BoxDecoration(
          color: paid ? const Color(0xff059669) : const Color(0xfff97316),
          borderRadius: BorderRadius.circular(24),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            Text(
              paid ? 'Receipt' : 'Collect Fee',
              style: const TextStyle(
                  color: Colors.white, fontWeight: FontWeight.w900),
            ),
            const SizedBox(width: 8),
            Icon(
              paid
                  ? Icons.receipt_long_rounded
                  : Icons.account_balance_wallet_rounded,
              color: Colors.white,
              size: 28,
            ),
          ],
        ),
      ),
      child: card,
    );
  }

  Widget _globalSearchResultCard(
    BuildContext context,
    StudentSearchEntry entry,
    bool compact,
  ) {
    final hasSeat = entry.seatId.trim().isNotEmpty;
    final hasRoom = entry.roomName.trim().isNotEmpty;
    final hasPhone = entry.phoneNumber.trim().isNotEmpty;
    final hasCode = entry.studentCode.trim().isNotEmpty;

    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () => _openGlobalSearchStudent(
          context,
          entry,
        ),
        child: Container(
          padding: EdgeInsets.all(compact ? 14 : 16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: const Color(0xffe8eaf2),
            ),
            boxShadow: const [
              BoxShadow(
                color: Color(0x0d000000),
                blurRadius: 16,
                offset: Offset(0, 6),
              ),
            ],
          ),
          child: Row(
            children: [
              CircleAvatar(
                radius: compact ? 23 : 25,
                backgroundColor: const Color(0xffede9fe),
                child: Text(
                  _initials(entry.studentName),
                  style: const TextStyle(
                    color: Color(0xff6d28d9),
                    fontWeight: FontWeight.w900,
                  ),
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
                            entry.studentName.isEmpty
                                ? 'Student'
                                : entry.studentName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Color(0xff0f172a),
                              fontSize: 15,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                        if (hasCode) ...[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xfff3f0ff),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Text(
                              entry.studentCode,
                              style: const TextStyle(
                                color: Color(0xff6d28d9),
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 7),
                    Wrap(
                      spacing: 12,
                      runSpacing: 5,
                      children: [
                        if (hasPhone)
                          _searchResultInfo(
                            Icons.phone_outlined,
                            entry.phoneNumber,
                          ),
                        if (hasSeat)
                          _searchResultInfo(
                            Icons.event_seat_outlined,
                            'Seat ${entry.seatId}',
                          ),
                        if (hasRoom)
                          _searchResultInfo(
                            Icons.meeting_room_outlined,
                            entry.roomName,
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              const Icon(
                Icons.chevron_right_rounded,
                color: Color(0xff94a3b8),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _searchResultInfo(
    IconData icon,
    String text,
  ) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          icon,
          size: 14,
          color: const Color(0xff64748b),
        ),
        const SizedBox(width: 4),
        Text(
          text,
          style: const TextStyle(
            color: Color(0xff64748b),
            fontSize: 11,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }

  Widget _globalSearchSliver(bool compact) {
    final query = _searchController.text.trim();

    return SliverPadding(
      padding: EdgeInsets.fromLTRB(
        compact ? 10 : 16,
        12,
        compact ? 10 : 16,
        compact ? 190 : 180,
      ),
      sliver: SliverList(
        delegate: SliverChildListDelegate(
          [
            Row(
              children: [
                Expanded(
                  child: Text(
                    _isSearchIndexLoading
                        ? 'Searching students...'
                        : '${_globalSearchResults.length} result'
                            '${_globalSearchResults.length == 1 ? '' : 's'}',
                    style: const TextStyle(
                      color: Color(0xff334155),
                      fontWeight: FontWeight.w800,
                      fontSize: 13,
                    ),
                  ),
                ),
                if (_isSearchIndexLoading)
                  const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            if (_searchIndexError != null) ...[
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: const Color(0xfffffbeb),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    color: const Color(0xfffde68a),
                  ),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.cloud_off_rounded,
                      color: Color(0xffd97706),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _searchIndexError!,
                        style: const TextStyle(
                          color: Color(0xff92400e),
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () {
                        _searchServerCheckStarted = true;
                        _refreshStudentSearchIndex(
                          forceServerCheck: true,
                        );
                      },
                      child: const Text('Retry'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
            ],
            if (_globalSearchResults.isEmpty && !_isSearchIndexLoading)
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 32,
                ),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(
                    color: const Color(0xffe8eaf2),
                  ),
                ),
                child: Column(
                  children: [
                    const Icon(
                      Icons.person_search_rounded,
                      size: 48,
                      color: Color(0xff7c3aed),
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'No student found',
                      style: TextStyle(
                        color: Color(0xff0f172a),
                        fontWeight: FontWeight.w900,
                        fontSize: 17,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      'No student matches "$query".',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Color(0xff64748b),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              )
            else
              ..._globalSearchResults.map(
                (entry) => Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _globalSearchResultCard(
                    context,
                    entry,
                    compact,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _emptyState() {
    return SliverFillRemaining(
      hasScrollBody: false,
      child: Center(
        child: Container(
          margin: const EdgeInsets.all(20),
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(24),
          ),
          child: const Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.groups_2_outlined, color: Color(0xff7c3aed), size: 58),
              SizedBox(height: 12),
              Text(
                'No assigned students found',
                style: TextStyle(fontWeight: FontWeight.w900, fontSize: 18),
              ),
              SizedBox(height: 5),
              Text(
                'Try another filter or add a new student.',
                textAlign: TextAlign.center,
                style: TextStyle(
                    color: Color(0xff64748b), fontWeight: FontWeight.w600),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _header({
    required BuildContext context,
    required List<StudentModel> allStudents,
    required List<StudentModel> filtered,
    required bool compact,
  }) {
    final total = allStudents.length;
    final active = allStudents.where((s) => s.isBooked).length;
    final pending =
        allStudents.where((s) => _effectivePendingFee(s) > 0).length;
    final paid = allStudents
        .where((s) => !s.isDemo && _effectivePendingFee(s) <= 0 && !_isDue(s))
        .length;
    final dueSoon = allStudents.where(_isDueSoon).length;
    final overdue =
        allStudents.where((s) => _isDue(s) && _daysDifference(s) < 0).length;

    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0xfff7f8ff), Color(0xffeef4ff)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(24)),
      ),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding:
              EdgeInsets.fromLTRB(compact ? 12 : 18, 12, compact ? 12 : 18, 22),
          child: Column(
            children: [
              Row(
                children: [
                  const SizedBox(width: 8),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Student List',
                          style: TextStyle(
                            color: Color(0xff0f172a),
                            fontSize: compact ? 22 : 25,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        SizedBox(height: 2),
                        Text(
                          'Assigned students and fee status',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: Color(0xff64748b),
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                  _glassButton(
                    icon: Icons.restore_from_trash_rounded,
                    tooltip: 'Deleted Students',
                    onTap: () => _openDeletedStudents(context),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              if (compact) ...[
                _searchBox(double.infinity, true),
                const SizedBox(height: 10),
                Row(
                  children: [
                    _topPill(
                      icon: Icons.home_rounded,
                      text: selectedRoom == 'all' ? 'All Rooms' : selectedRoom,
                      expanded: true,
                      compact: compact,
                      onTap: () => _showRoomSheet(allStudents),
                    ),
                    const SizedBox(width: 10),
                    _topPill(
                      icon: Icons.swap_vert_rounded,
                      text: _sortLabel(),
                      expanded: true,
                      compact: compact,
                      onTap: _showSortSheet,
                    ),
                  ],
                ),
              ] else
                Row(
                  children: [
                    Expanded(
                        flex: 2, child: _searchBox(double.infinity, false)),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _topPill(
                        icon: Icons.home_rounded,
                        text:
                            selectedRoom == 'all' ? 'All Rooms' : selectedRoom,
                        expanded: true,
                        compact: compact,
                        onTap: () => _showRoomSheet(allStudents),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _topPill(
                        icon: Icons.swap_vert_rounded,
                        text: _sortLabel(),
                        expanded: true,
                        compact: compact,
                        onTap: _showSortSheet,
                      ),
                    ),
                  ],
                ),
              const SizedBox(height: 14),
              LayoutBuilder(
                builder: (context, constraints) {
                  final cardWidth = compact
                      ? (constraints.maxWidth - 10) / 2
                      : (constraints.maxWidth - 20) / 3;

                  return Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      SizedBox(
                          width: cardWidth,
                          child: _statCard(
                              icon: Icons.groups_rounded,
                              title: 'Total',
                              value: '$total',
                              color: const Color(0xff7c3aed))),
                      SizedBox(
                          width: cardWidth,
                          child: _statCard(
                              icon: Icons.verified_rounded,
                              title: 'Active',
                              value: '$active',
                              color: const Color(0xff16a34a))),
                      SizedBox(
                          width: cardWidth,
                          child: _statCard(
                              icon: Icons.account_balance_wallet_rounded,
                              title: 'Pending',
                              value: '$pending',
                              color: const Color(0xfff97316))),
                      SizedBox(
                          width: cardWidth,
                          child: _statCard(
                              icon: Icons.calendar_month_rounded,
                              title: 'Paid',
                              value: '$paid',
                              color: const Color(0xff2563eb))),
                      SizedBox(
                          width: cardWidth,
                          child: _statCard(
                              icon: Icons.notifications_active_rounded,
                              title: 'Due Soon',
                              value: '$dueSoon',
                              color: const Color(0xffd97706))),
                      SizedBox(
                          width: cardWidth,
                          child: _statCard(
                              icon: Icons.schedule_rounded,
                              title: 'Overdue',
                              value: '$overdue',
                              color: const Color(0xffef4444))),
                    ],
                  );
                },
              ),
              const SizedBox(height: 14),
              SizedBox(
                height: 44,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: [
                    _filterChip('all', 'All', Icons.grid_view_rounded,
                        const Color(0xff5b35f5)),
                    _filterChip('active', 'Active', Icons.circle,
                        const Color(0xff16a34a)),
                    _filterChip('pending', 'Pending', Icons.circle,
                        const Color(0xfff97316)),
                    _filterChip('paid', 'Paid', Icons.receipt_long_rounded,
                        const Color(0xff2563eb)),
                    _filterChip(
                        'dueSoon',
                        'Due Soon',
                        Icons.notifications_active_rounded,
                        const Color(0xffd97706)),
                    _filterChip('overdue', 'Overdue', Icons.schedule_rounded,
                        const Color(0xffef4444)),
                    _filterChip('demo', 'Demo', Icons.timer_outlined,
                        const Color(0xff7c3aed)),
                    _filterChip('left', 'Left', Icons.person_off_rounded,
                        const Color(0xff64748b)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _sortLabel() {
    if (sortBy == 'seat') return 'Seat No.';
    if (sortBy == 'due') return 'Due Date';
    if (sortBy == 'pending') return 'Pending';
    return 'Name';
  }

  void _showSortSheet() {
    showModalBottomSheet<void>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Sort Students',
                  style: TextStyle(fontWeight: FontWeight.w900, fontSize: 18),
                ),
                const SizedBox(height: 12),
                _sortTile('name', 'Sort by Name', Icons.sort_by_alpha_rounded),
                _sortTile('seat', 'Seat No.', Icons.event_seat_rounded),
                _sortTile('due', 'Due Date', Icons.calendar_month_rounded),
                _sortTile(
                    'pending', 'Pending Amount', Icons.currency_rupee_rounded),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _sortTile(String key, String title, IconData icon) {
    final active = sortBy == key;

    return ListTile(
      leading: Icon(icon,
          color: active ? const Color(0xff5b35f5) : const Color(0xff64748b)),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
      trailing: active
          ? const Icon(Icons.check_circle_rounded, color: Color(0xff5b35f5))
          : null,
      onTap: () {
        setState(() => sortBy = key);
        Navigator.pop(context);
      },
    );
  }

  void _showRoomSheet(List<StudentModel> students) {
    final rooms = _roomOptions(students);

    showModalBottomSheet<void>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: ListView(
              shrinkWrap: true,
              children: [
                const Text(
                  'Select Room',
                  style: TextStyle(fontWeight: FontWeight.w900, fontSize: 18),
                ),
                const SizedBox(height: 12),
                ...rooms.map(
                  (room) => ListTile(
                    leading: const Icon(Icons.home_rounded),
                    title: Text(room == 'all' ? 'All Rooms' : room),
                    trailing: selectedRoom == room
                        ? const Icon(Icons.check_circle_rounded,
                            color: Color(0xff5b35f5))
                        : null,
                    onTap: () {
                      setState(() => selectedRoom = room);
                      Navigator.pop(context);
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _loadingCard(bool compact) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: .35, end: 1),
      duration: const Duration(milliseconds: 900),
      curve: Curves.easeInOut,
      builder: (context, value, child) {
        return Opacity(
          opacity: value,
          child: Container(
            margin: const EdgeInsets.only(bottom: 14),
            padding: EdgeInsets.all(compact ? 12 : 14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(24),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x10000000),
                  blurRadius: 16,
                  offset: Offset(0, 8),
                ),
              ],
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    _skeletonBox(width: 26, height: 26, radius: 8),
                    const SizedBox(width: 10),
                    _skeletonBox(
                        width: compact ? 54 : 62,
                        height: compact ? 54 : 62,
                        radius: 40),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _skeletonBox(width: 150, height: 18, radius: 8),
                          const SizedBox(height: 9),
                          _skeletonBox(width: 120, height: 13, radius: 7),
                          const SizedBox(height: 9),
                          _skeletonBox(width: 190, height: 13, radius: 7),
                        ],
                      ),
                    ),
                    _skeletonBox(width: 34, height: 34, radius: 12),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                        child: _skeletonBox(
                            width: double.infinity, height: 42, radius: 14)),
                    const SizedBox(width: 10),
                    Expanded(
                        child: _skeletonBox(
                            width: double.infinity, height: 42, radius: 14)),
                    const SizedBox(width: 10),
                    Expanded(
                        child: _skeletonBox(
                            width: double.infinity, height: 42, radius: 14)),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _skeletonBox(
      {required double width, required double height, required double radius}) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: const Color(0xffe5e7eb),
        borderRadius: BorderRadius.circular(radius),
      ),
    );
  }

  Widget _loadingSliver(bool compact) {
    return SliverPadding(
      padding: EdgeInsets.fromLTRB(
          compact ? 10 : 16, 12, compact ? 10 : 16, compact ? 190 : 180),
      sliver: SliverList(
        delegate: SliverChildListDelegate(
          [
            _bulkBar(const []),
            const SizedBox(height: 12),
            _loadingCard(compact),
            _loadingCard(compact),
            _loadingCard(compact),
            _loadingCard(compact),
          ],
        ),
      ),
    );
  }

  Widget _sliverBody(
    List<StudentModel> allStudents,
    List<StudentModel> filtered,
    bool compact, {
    bool hasMore = false,
    bool isLoadingMore = false,
  }) {
    return SliverPadding(
      padding: EdgeInsets.fromLTRB(
          compact ? 10 : 16, 12, compact ? 10 : 16, compact ? 190 : 180),
      sliver: SliverList(
        delegate: SliverChildListDelegate(
          [
            _bulkBar(filtered),
            const SizedBox(height: 12),
            if (filtered.isEmpty)
              Container(
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(24)),
                child: const Column(
                  children: [
                    Icon(Icons.groups_2_outlined,
                        color: Color(0xff7c3aed), size: 54),
                    SizedBox(height: 10),
                    Text('No assigned students found',
                        style: TextStyle(
                            fontWeight: FontWeight.w900, fontSize: 17)),
                    SizedBox(height: 5),
                    Text('Try another filter or add a new student.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Color(0xff64748b))),
                  ],
                ),
              )
            else
              ...filtered
                  .map((student) => _studentCard(context, student, compact)),
            if (hasMore && _searchController.text.trim().isEmpty) ...[
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton(
                  onPressed: isLoadingMore
                      ? null
                      : () => _loadStudents(refresh: false),
                  child: isLoadingMore
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Load More'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final compact = width < 430;
        final maxContentWidth = width > 760 ? 680.0 : double.infinity;

        return Scaffold(
          backgroundColor: const Color(0xfff8fbff),
          floatingActionButtonLocation: FloatingActionButtonLocation.endFloat,
          floatingActionButton: Padding(
            padding: EdgeInsets.only(bottom: compact ? 72 : 82),
            child: FloatingActionButton.extended(
              onPressed: () => _addStudent(context),
              backgroundColor: const Color(0xff5b35f5),
              foregroundColor: Colors.white,
              icon: const Icon(Icons.add),
              label: Text(
                compact ? 'Add' : 'Add Student',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
          ),
          body: RefreshIndicator(
            onRefresh: () => _loadStudents(refresh: true),
            child: Builder(
              builder: (context) {
                if (_isLoading) {
                  return Center(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: maxContentWidth),
                      child: CustomScrollView(
                        slivers: [
                          SliverToBoxAdapter(
                            child: _header(
                              context: context,
                              allStudents: const [],
                              filtered: const [],
                              compact: compact,
                            ),
                          ),
                          _loadingSliver(compact),
                        ],
                      ),
                    ),
                  );
                }

                if (_loadError != null) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(18),
                      child: Text(
                        _loadError!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.red,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  );
                }

                final allStudents = _students;
                final filtered = _filterStudents(allStudents);

                return Center(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: maxContentWidth),
                    child: CustomScrollView(
                      slivers: [
                        SliverToBoxAdapter(
                          child: _header(
                            context: context,
                            allStudents: allStudents,
                            filtered: filtered,
                            compact: compact,
                          ),
                        ),
                        if (_searchController.text.trim().isNotEmpty)
                          _globalSearchSliver(compact)
                        else
                          _sliverBody(
                            allStudents,
                            filtered,
                            compact,
                            hasMore: _hasMore,
                            isLoadingMore: _isLoadingMore,
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        );
      },
    );
  }
}
