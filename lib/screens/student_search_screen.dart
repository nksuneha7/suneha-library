import 'dart:async';

import 'package:flutter/material.dart';

import '../services/firestore_service.dart';
import '../services/student_search_cache_service.dart';
import 'student_view_screen.dart';
import 'package:cached_network_image/cached_network_image.dart';

class StudentSearchScreen extends StatefulWidget {
  const StudentSearchScreen({super.key});

  @override
  State<StudentSearchScreen> createState() => _StudentSearchScreenState();
}

class _StudentSearchScreenState extends State<StudentSearchScreen> {
  // Suneha SaaS palette
  static const Color _primary = Color(0xFF5B4FE9);
  static const Color _primaryDark = Color(0xFF4338CA);
  static const Color _violet = Color(0xFF7C3AED);

  static const Color _background = Color(0xFFF7F7FC);
  static const Color _surface = Colors.white;

  static const Color _textPrimary = Color(0xFF182033);
  static const Color _textSecondary = Color(0xFF667085);
  static const Color _textMuted = Color(0xFF98A2B3);

  static const Color _border = Color(0xFFE7E8F0);
  static const Color _softPurple = Color(0xFFF2F0FF);

  final TextEditingController _controller = TextEditingController();

  final StudentSearchCacheService _searchService =
      StudentSearchCacheService.instance;

  Timer? _debounce;

  List<StudentSearchEntry> _allEntries = [];
  List<StudentSearchEntry> _results = [];

  bool _loading = true;
  String _error = '';
  String _query = '';
  String? _openingStudentId;

  @override
  void initState() {
    super.initState();
    _loadSearch();
  }

  Future<void> _loadSearch() async {
    bool hasCachedData = false;

    // STEP 1:
    // Pehle phone ki persistent/local cache turant load karo.
    // Isse Firestore read nahi hoti.
    try {
      final cachedEntries = await _searchService.cachedOnly();

      if (!mounted) return;

      if (cachedEntries.isNotEmpty) {
        hasCachedData = true;

        setState(() {
          _allEntries = cachedEntries;
          _loading = false;
          _error = '';

          if (_query.isNotEmpty) {
            _results = _searchService.search(
              _allEntries,
              _query,
            );
          }
        });
      }
    } catch (e) {
      debugPrint(
        'Student search local cache load failed: $e',
      );
    }

    // Agar local cache nahi mili to loader dikhana sahi hai.
    if (!hasCachedData && mounted) {
      setState(() {
        _loading = true;
        _error = '';
      });
    }

    // STEP 2:
    // Background me fresh index/version check karo.
    try {
      final result = await _searchService.load();

      if (!mounted) return;

      setState(() {
        _allEntries = result.entries;
        _loading = false;
        _error = '';

        if (_query.isNotEmpty) {
          _results = _searchService.search(
            _allEntries,
            _query,
          );
        }
      });
    } catch (e, stackTrace) {
      debugPrint(
        'Student search refresh failed: $e',
      );
      debugPrintStack(
        stackTrace: stackTrace,
      );

      if (!mounted) return;

      // Agar cached search available hai to user ko
      // server error dikha kar search block nahi karenge.
      if (hasCachedData || _allEntries.isNotEmpty) {
        setState(() {
          _loading = false;
        });
        return;
      }

      setState(() {
        _loading = false;
        _error = 'Unable to load student search. Please try again.';
      });
    }
  }

  void _onSearch(String value) {
    _debounce?.cancel();

    final query = value.trim();

    setState(() {
      _query = query;

      if (query.isEmpty) {
        _results = [];
      }
    });

    if (query.isEmpty) return;

    _debounce = Timer(
      const Duration(milliseconds: 160),
      () {
        final results = _searchService.search(
          _allEntries,
          query,
        );

        if (!mounted) return;

        setState(() {
          _results = results;
        });
      },
    );
  }

  void _clearSearch() {
    _debounce?.cancel();
    _controller.clear();

    setState(() {
      _query = '';
      _results = [];
    });
  }

  Future<void> _openStudent(
    StudentSearchEntry entry,
  ) async {
    if (_openingStudentId != null) return;

    setState(() {
      _openingStudentId = entry.id;
    });

    try {
      final student = await FirestoreService.instance.getStudentById(entry.id);

      if (!mounted) return;

      setState(() {
        _openingStudentId = null;
      });

      if (student == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Student not found'),
          ),
        );
        return;
      }

      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => StudentViewScreen(
            student: student,
          ),
        ),
      );
    } catch (e) {
      debugPrint('Open student failed: $e');

      if (!mounted) return;

      setState(() {
        _openingStudentId = null;
      });

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Unable to open student. Please try again.',
          ),
        ),
      );
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _background,
      body: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;

          final tinyPhone = width < 360;
          final phone = width < 700;

          final horizontalPadding = tinyPhone
              ? 10.0
              : phone
                  ? 14.0
                  : width >= 1100
                      ? 32.0
                      : 24.0;

          final columns = width >= 1280
              ? 3
              : width >= 900
                  ? 2
                  : 1;

          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: 1380,
              ),
              child: CustomScrollView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                slivers: [
                  SliverAppBar(
                    pinned: false,
                    floating: false,
                    snap: false,
                    backgroundColor: Colors.white,
                    surfaceTintColor: Colors.white,
                    elevation: 0,
                    scrolledUnderElevation: 0,
                    toolbarHeight: 64,
                    leading: IconButton(
                      tooltip: 'Back',
                      onPressed: () => Navigator.maybePop(context),
                      icon: const Icon(
                        Icons.arrow_back_rounded,
                        color: _textPrimary,
                      ),
                    ),
                    title: const Text(
                      'Student Directory',
                      style: TextStyle(
                        color: _textPrimary,
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.3,
                      ),
                    ),
                    bottom: const PreferredSize(
                      preferredSize: Size.fromHeight(1),
                      child: Divider(
                        height: 1,
                        thickness: 1,
                        color: _border,
                      ),
                    ),
                  ),
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(
                      horizontalPadding,
                      phone ? 14 : 24,
                      horizontalPadding,
                      0,
                    ),
                    sliver: SliverToBoxAdapter(
                      child: _heroSection(
                        compact: phone,
                        tiny: tinyPhone,
                      ),
                    ),
                  ),
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(
                      horizontalPadding,
                      phone ? 12 : 18,
                      horizontalPadding,
                      0,
                    ),
                    sliver: SliverToBoxAdapter(
                      child: _searchPanel(
                        compact: phone,
                      ),
                    ),
                  ),
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(
                      horizontalPadding,
                      16,
                      horizontalPadding,
                      12,
                    ),
                    sliver: SliverToBoxAdapter(
                      child: _resultHeader(),
                    ),
                  ),
                  _buildContentSliver(
                    columns: columns,
                    compact: phone,
                    horizontalPadding: horizontalPadding,
                  ),
                  SliverToBoxAdapter(
                    child: SizedBox(
                      height: 24 + MediaQuery.paddingOf(context).bottom,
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

  Widget _heroSection({
    required bool compact,
    required bool tiny,
  }) {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(
        tiny
            ? 18
            : compact
                ? 20
                : 26,
      ),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [
            _primaryDark,
            _primary,
            _violet,
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(
          compact ? 20 : 24,
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x265B4FE9),
            blurRadius: 28,
            offset: Offset(0, 12),
          ),
        ],
      ),
      child: compact
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _heroIcon(),
                const SizedBox(height: 18),
                Text(
                  'Find any student instantly',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: tiny ? 20 : 23,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.5,
                  ),
                ),
                const SizedBox(height: 7),
                const Text(
                  'Search by name, student ID, phone, seat or room.',
                  style: TextStyle(
                    color: Color(0xFFEDEBFF),
                    fontSize: 13,
                    height: 1.45,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 16),
                _totalStudentsBadge(),
              ],
            )
          : Row(
              children: [
                _heroIcon(),
                const SizedBox(width: 20),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Find any student instantly',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 26,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.6,
                        ),
                      ),
                      SizedBox(height: 7),
                      Text(
                        'Search your complete student directory by name, '
                        'ID, phone, seat or room.',
                        style: TextStyle(
                          color: Color(0xFFEDEBFF),
                          fontSize: 14,
                          height: 1.4,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 16),
                _totalStudentsBadge(),
              ],
            ),
    );
  }

  Widget _heroIcon() {
    return Container(
      width: 52,
      height: 52,
      decoration: BoxDecoration(
        color: const Color(0x26FFFFFF),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: const Color(0x38FFFFFF),
        ),
      ),
      alignment: Alignment.center,
      child: const Icon(
        Icons.manage_search_rounded,
        color: Colors.white,
        size: 29,
      ),
    );
  }

  Widget _totalStudentsBadge() {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: 13,
        vertical: 9,
      ),
      decoration: BoxDecoration(
        color: const Color(0x20FFFFFF),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: const Color(0x30FFFFFF),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.groups_2_outlined,
            color: Colors.white,
            size: 17,
          ),
          const SizedBox(width: 7),
          Text(
            _loading ? 'Loading students' : '${_allEntries.length} students',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  Widget _searchPanel({
    required bool compact,
  }) {
    return Container(
      padding: EdgeInsets.all(
        compact ? 12 : 18,
      ),
      decoration: BoxDecoration(
        color: _surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: _border,
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0D101828),
            blurRadius: 24,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _controller,
            autofocus: compact,
            onChanged: _onSearch,
            textInputAction: TextInputAction.search,
            style: const TextStyle(
              color: _textPrimary,
              fontSize: 15,
              fontWeight: FontWeight.w600,
            ),
            decoration: InputDecoration(
              hintText: compact
                  ? 'Search student...'
                  : 'Search by name, ID, phone, seat or room',
              hintStyle: const TextStyle(
                color: _textMuted,
                fontSize: 14,
                fontWeight: FontWeight.w500,
              ),
              prefixIcon: const Icon(
                Icons.search_rounded,
                color: _primary,
                size: 24,
              ),
              suffixIcon: _query.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Clear',
                      onPressed: _clearSearch,
                      icon: const Icon(
                        Icons.close_rounded,
                        color: _textSecondary,
                        size: 20,
                      ),
                    ),
              filled: true,
              fillColor: const Color(0xFFF8F8FC),
              contentPadding: const EdgeInsets.symmetric(
                vertical: 18,
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(15),
                borderSide: const BorderSide(
                  color: _border,
                ),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(15),
                borderSide: const BorderSide(
                  color: _primary,
                  width: 1.6,
                ),
              ),
            ),
          ),
          if (!compact) ...[
            const SizedBox(height: 13),
            const Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _SearchHintChip(
                  icon: Icons.person_outline_rounded,
                  text: 'Name',
                ),
                _SearchHintChip(
                  icon: Icons.badge_outlined,
                  text: 'Student ID',
                ),
                _SearchHintChip(
                  icon: Icons.phone_outlined,
                  text: 'Mobile',
                ),
                _SearchHintChip(
                  icon: Icons.event_seat_outlined,
                  text: 'Seat',
                ),
                _SearchHintChip(
                  icon: Icons.meeting_room_outlined,
                  text: 'Room',
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _resultHeader() {
    if (_loading || _error.isNotEmpty) {
      return const SizedBox.shrink();
    }

    return Row(
      children: [
        Expanded(
          child: Text(
            _query.isEmpty
                ? 'Student directory'
                : _results.isEmpty
                    ? 'No matching students'
                    : '${_results.length} '
                        '${_results.length == 1 ? 'student' : 'students'} found',
            style: const TextStyle(
              color: _textPrimary,
              fontSize: 15,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        if (_query.isNotEmpty)
          Flexible(
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: 10,
                vertical: 6,
              ),
              decoration: BoxDecoration(
                color: _softPurple,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                '"$_query"',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: _primaryDark,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildContentSliver({
    required int columns,
    required bool compact,
    required double horizontalPadding,
  }) {
    if (_loading) {
      if (columns == 1) {
        return SliverPadding(
          padding: EdgeInsets.symmetric(
            horizontal: horizontalPadding,
          ),
          sliver: SliverList(
            delegate: SliverChildBuilderDelegate(
              (context, index) {
                return Padding(
                  padding: const EdgeInsets.only(
                    bottom: 11,
                  ),
                  child: _loadingCard(),
                );
              },
              childCount: 5,
            ),
          ),
        );
      }

      return SliverPadding(
        padding: EdgeInsets.symmetric(
          horizontal: horizontalPadding,
        ),
        sliver: SliverGrid(
          delegate: SliverChildBuilderDelegate(
            (_, __) => _loadingCard(),
            childCount: columns * 3,
          ),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            mainAxisExtent: 166,
            crossAxisSpacing: 16,
            mainAxisSpacing: 16,
          ),
        ),
      );
    }

    if (_error.isNotEmpty) {
      return SliverFillRemaining(
        hasScrollBody: false,
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: horizontalPadding,
          ),
          child: _errorState(),
        ),
      );
    }

    if (_query.isEmpty) {
      return SliverFillRemaining(
        hasScrollBody: false,
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: horizontalPadding,
          ),
          child: _initialState(
            compact: compact,
          ),
        ),
      );
    }

    if (_results.isEmpty) {
      return SliverFillRemaining(
        hasScrollBody: false,
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: horizontalPadding,
          ),
          child: _emptyState(),
        ),
      );
    }

    if (columns == 1) {
      return SliverPadding(
        padding: EdgeInsets.symmetric(
          horizontal: horizontalPadding,
        ),
        sliver: SliverList(
          delegate: SliverChildBuilderDelegate(
            (context, index) {
              return Padding(
                padding: const EdgeInsets.only(
                  bottom: 11,
                ),
                child: _studentCard(
                  _results[index],
                  compact: true,
                ),
              );
            },
            childCount: _results.length,
          ),
        ),
      );
    }

    return SliverPadding(
      padding: EdgeInsets.symmetric(
        horizontal: horizontalPadding,
      ),
      sliver: SliverGrid(
        delegate: SliverChildBuilderDelegate(
          (context, index) {
            return _studentCard(
              _results[index],
              compact: false,
            );
          },
          childCount: _results.length,
        ),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: columns,
          mainAxisExtent: 166,
          crossAxisSpacing: 16,
          mainAxisSpacing: 16,
        ),
      ),
    );
  }

  Widget _studentCard(
    StudentSearchEntry student, {
    required bool compact,
  }) {
    final isOpening = _openingStudentId == student.id;

    final name = student.studentName.trim().isEmpty
        ? 'Unnamed student'
        : student.studentName.trim();

    final initial = name.isEmpty ? '?' : name[0].toUpperCase();

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: isOpening ? null : () => _openStudent(student),
        borderRadius: BorderRadius.circular(19),
        child: Ink(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(19),
            border: Border.all(
              color: _border,
            ),
            boxShadow: const [
              BoxShadow(
                color: Color(0x0A101828),
                blurRadius: 16,
                offset: Offset(0, 5),
              ),
            ],
          ),
          child: Row(
            children: [
              Container(
                width: 5,
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      _primary,
                      _violet,
                    ],
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                  ),
                  borderRadius: BorderRadius.only(
                    topLeft: Radius.circular(19),
                    bottomLeft: Radius.circular(19),
                  ),
                ),
              ),
              Expanded(
                child: Padding(
                  padding: EdgeInsets.all(
                    compact ? 14 : 17,
                  ),
                  child: Row(
                    children: [
                      SizedBox(
                        width: compact ? 64 : 68,
                        height: compact ? 64 : 68,
                        child: ClipOval(
                          child: student.photoUrl.trim().isNotEmpty
                              ? CachedNetworkImage(
                            imageUrl: student.photoUrl.trim(),
                            fit: BoxFit.cover,
                            memCacheWidth: 180,
                            memCacheHeight: 180,
                            placeholder: (context, url) {
                              return Container(
                                color: const Color(0xFFF2F0FF),
                                alignment: Alignment.center,
                                child: const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: _primary,
                                  ),
                                ),
                              );
                            },
                            errorWidget: (context, url, error) {
                              return Container(
                                color: const Color(0xFFF2F0FF),
                                alignment: Alignment.center,
                                child: Text(
                                  initial,
                                  style: TextStyle(
                                    color: _primary,
                                    fontSize: compact ? 20 : 22,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              );
                            },
                          )
                              : Container(
                            color: const Color(0xFFF2F0FF),
                            alignment: Alignment.center,
                            child: Text(
                              initial,
                              style: TextStyle(
                                color: _primary,
                                fontSize: compact ? 20 : 22,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ),
                      ),
                      SizedBox(
                        width: compact ? 12 : 15,
                      ),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: _textPrimary,
                                    fontSize: compact ? 15 : 16,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: -0.15,
                                  ),
                                ),
                                if (student.studentType.trim().isNotEmpty)
                                  _typeBadge(
                                    student.studentType,
                                  ),
                              ],
                            ),
                            const SizedBox(height: 5),
                            if (student.studentCode.isNotEmpty)
                              Text(
                                student.studentCode,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: _primaryDark,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: [
                                if (student.seatId.isNotEmpty)
                                  _infoChip(
                                    Icons.event_seat_outlined,
                                    student.seatId,
                                  ),
                                if (student.roomName.isNotEmpty)
                                  _infoChip(
                                    Icons.meeting_room_outlined,
                                    student.roomName,
                                  ),
                                if (!compact && student.phoneNumber.isNotEmpty)
                                  _infoChip(
                                    Icons.phone_outlined,
                                    student.phoneNumber,
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      if (isOpening)
                        const SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: _primary,
                          ),
                        )
                      else
                        Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: _softPurple,
                            borderRadius: BorderRadius.circular(11),
                          ),
                          alignment: Alignment.center,
                          child: const Icon(
                            Icons.arrow_forward_ios_rounded,
                            size: 14,
                            color: _primary,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _typeBadge(String type) {
    return Container(
      margin: const EdgeInsets.only(left: 8),
      constraints: const BoxConstraints(
        maxWidth: 90,
      ),
      padding: const EdgeInsets.symmetric(
        horizontal: 8,
        vertical: 4,
      ),
      decoration: BoxDecoration(
        color: const Color(0xFFECFDF3),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        type,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          color: Color(0xFF067647),
          fontSize: 10,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  Widget _infoChip(
    IconData icon,
    String value,
  ) {
    return Container(
      constraints: const BoxConstraints(
        maxWidth: 170,
      ),
      padding: const EdgeInsets.symmetric(
        horizontal: 8,
        vertical: 5,
      ),
      decoration: BoxDecoration(
        color: const Color(0xFFF7F7FB),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: const Color(0xFFEDEDF3),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            icon,
            size: 13,
            color: _textSecondary,
          ),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: _textSecondary,
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _initialState({
    required bool compact,
  }) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.only(
          bottom: 70,
        ),
        child: Container(
          constraints: const BoxConstraints(
            maxWidth: 460,
          ),
          padding: EdgeInsets.all(
            compact ? 24 : 32,
          ),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(
              color: _border,
            ),
          ),
          child: Column(
            children: [
              Container(
                width: 72,
                height: 72,
                decoration: const BoxDecoration(
                  color: _softPurple,
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.person_search_rounded,
                  color: _primary,
                  size: 35,
                ),
              ),
              const SizedBox(height: 18),
              const Text(
                'Search your student directory',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: _textPrimary,
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'Enter a name, student ID, mobile number, '
                'seat or room to find a student.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: _textSecondary,
                  fontSize: 13,
                  height: 1.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _emptyState() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 72,
            height: 72,
            decoration: const BoxDecoration(
              color: _softPurple,
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.search_off_rounded,
              color: _primary,
              size: 34,
            ),
          ),
          const SizedBox(height: 18),
          const Text(
            'No students found',
            style: TextStyle(
              color: _textPrimary,
              fontSize: 18,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 7),
          const Padding(
            padding: EdgeInsets.symmetric(
              horizontal: 20,
            ),
            child: Text(
              'Try another name, student ID, phone, seat or room.',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: _textSecondary,
                fontSize: 13,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _errorState() {
    return Center(
      child: Container(
        constraints: const BoxConstraints(
          maxWidth: 420,
        ),
        padding: const EdgeInsets.all(28),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(
            color: _border,
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.cloud_off_rounded,
              color: Color(0xFFD92D20),
              size: 38,
            ),
            const SizedBox(height: 15),
            const Text(
              'Search unavailable',
              style: TextStyle(
                color: _textPrimary,
                fontSize: 18,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 7),
            Text(
              _error,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: _textSecondary,
                fontSize: 13,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 18),
            FilledButton.icon(
              onPressed: _loadSearch,
              icon: const Icon(
                Icons.refresh_rounded,
                size: 18,
              ),
              label: const Text('Try again'),
              style: FilledButton.styleFrom(
                backgroundColor: _primary,
                foregroundColor: Colors.white,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _loadingCard() {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(19),
        border: Border.all(
          color: _border,
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 50,
            height: 50,
            decoration: const BoxDecoration(
              color: Color(0xFFF0F0F5),
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _skeletonLine(
                  width: 130,
                  height: 12,
                ),
                const SizedBox(height: 10),
                _skeletonLine(
                  width: 90,
                  height: 10,
                ),
                const SizedBox(height: 12),
                _skeletonLine(
                  width: 170,
                  height: 26,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _skeletonLine({
    required double width,
    required double height,
  }) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: const Color(0xFFF0F0F5),
        borderRadius: BorderRadius.circular(8),
      ),
    );
  }
}

class _SearchHintChip extends StatelessWidget {
  final IconData icon;
  final String text;

  const _SearchHintChip({
    required this.icon,
    required this.text,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: 10,
        vertical: 7,
      ),
      decoration: BoxDecoration(
        color: const Color(0xFFF7F7FC),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: const Color(0xFFE7E8F0),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            icon,
            size: 14,
            color: const Color(0xFF667085),
          ),
          const SizedBox(width: 5),
          Text(
            text,
            style: const TextStyle(
              color: Color(0xFF667085),
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
