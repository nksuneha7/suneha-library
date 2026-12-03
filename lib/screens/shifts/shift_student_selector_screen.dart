import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../../models/shift_fee_models.dart';
import '../../services/shift_fee_service.dart';

class ShiftStudentSelectorScreen extends StatefulWidget {
  const ShiftStudentSelectorScreen({
    super.key,
    required this.shiftId,
    required this.oldShiftDefaultFee,
    required this.initiallySelectedIds,
    this.service,
  });

  final String shiftId;
  final double? oldShiftDefaultFee;
  final Set<String> initiallySelectedIds;
  final ShiftFeeDataSource? service;

  @override
  State<ShiftStudentSelectorScreen> createState() =>
      _ShiftStudentSelectorScreenState();
}

class _ShiftStudentSelectorScreenState
    extends State<ShiftStudentSelectorScreen> {
  final _searchController = TextEditingController();
  final _students = <ShiftFeeStudent>[];
  late final Set<String> _selectedIds =
      Set<String>.of(widget.initiallySelectedIds);
  Timer? _searchDebounce;
  DocumentSnapshot<Map<String, dynamic>>? _cursor;
  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = true;
  ShiftStudentLoadFailure? _loadFailure;
  int _requestGeneration = 0;

  ShiftFeeDataSource get _service => widget.service ?? ShiftFeeService.instance;

  @override
  void initState() {
    super.initState();
    _load(refresh: true);
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _load({required bool refresh}) async {
    if (_loadingMore || (!refresh && !_hasMore)) return;
    final generation = refresh ? ++_requestGeneration : _requestGeneration;
    setState(() {
      if (refresh) {
        _loading = true;
        _loadFailure = null;
      } else {
        _loadingMore = true;
      }
    });
    try {
      final page = await _service.loadStudentPage(
        shiftId: widget.shiftId,
        search: _searchController.text,
        startAfter: refresh ? null : _cursor,
      );
      if (!mounted || generation != _requestGeneration) return;
      setState(() {
        if (refresh) _students.clear();
        final existingIds = _students.map((student) => student.id).toSet();
        _students.addAll(
          page.students.where((student) => existingIds.add(student.id)),
        );
        _cursor = page.lastDocument;
        _hasMore = page.hasMore;
        _loadFailure = null;
        _loading = false;
        _loadingMore = false;
      });
    } catch (error, stackTrace) {
      reportShiftStudentLoadFailure(
        error,
        stackTrace,
        screenName: 'select_shift_students',
      );
      if (!mounted || generation != _requestGeneration) return;
      setState(() {
        _loadFailure = presentShiftStudentLoadFailure(error);
        _loading = false;
        _loadingMore = false;
      });
    }
  }

  void _searchChanged(String _) {
    setState(() {});
    _searchDebounce?.cancel();
    _searchDebounce = Timer(
      const Duration(milliseconds: 350),
      () => _load(refresh: true),
    );
  }

  void _toggle(String studentId, bool selected) {
    setState(() {
      if (selected) {
        _selectedIds.add(studentId);
      } else {
        _selectedIds.remove(studentId);
      }
    });
  }

  void _selectVisible() {
    setState(() {
      _selectedIds.addAll(_students.map((student) => student.id));
    });
  }

  void _clearSelection() => setState(_selectedIds.clear);

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final horizontal = width >= 720 ? 24.0 : 14.0;
    return Scaffold(
      appBar: AppBar(title: const Text('Select students')),
      body: SafeArea(
        bottom: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: Column(
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(horizontal, 10, horizontal, 6),
                  child: TextField(
                    key: const Key('shift-student-search'),
                    controller: _searchController,
                    onChanged: _searchChanged,
                    textInputAction: TextInputAction.search,
                    decoration: InputDecoration(
                      hintText: 'Search students...',
                      prefixIcon: const Icon(Icons.search_rounded),
                      suffixIcon: _searchController.text.isEmpty
                          ? null
                          : IconButton(
                              tooltip: 'Clear search',
                              onPressed: () {
                                _searchController.clear();
                                setState(() {});
                                _load(refresh: true);
                              },
                              icon: const Icon(Icons.close_rounded),
                            ),
                      isDense: true,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: horizontal),
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      OutlinedButton.icon(
                        key: const Key('select-visible-students'),
                        onPressed: _students.isEmpty ? null : _selectVisible,
                        icon: const Icon(Icons.done_all_rounded, size: 18),
                        label: const Text('Select all'),
                      ),
                      TextButton(
                        key: const Key('clear-selected-students-top'),
                        onPressed:
                            _selectedIds.isEmpty ? null : _clearSelection,
                        child: const Text('Clear'),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 2),
                Expanded(child: _buildBody(horizontal)),
              ],
            ),
          ),
        ),
      ),
      bottomNavigationBar: _SelectorBottomAction(
        selectedCount: _selectedIds.length,
        onClear: _selectedIds.isEmpty ? null : _clearSelection,
        onDone: () => Navigator.pop(context, _selectedIds),
      ),
    );
  }

  Widget _buildBody(double horizontal) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_loadFailure != null && _students.isEmpty) {
      return _SelectorMessage(
        failure: _loadFailure!,
        onRetry: () => _load(refresh: true),
        onBack: () => Navigator.maybePop(context),
      );
    }
    if (_students.isEmpty) {
      return const _EmptyStudents();
    }

    final hasFooter = _hasMore || _loadFailure != null;
    return ListView.builder(
      padding: EdgeInsets.fromLTRB(horizontal, 4, horizontal, 24),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      itemCount: _students.length + (hasFooter ? 1 : 0),
      itemBuilder: (context, index) {
        if (index == _students.length) {
          if (_loadFailure != null) {
            return _InlineLoadError(
              message: _loadFailure!.message,
              onRetry: () => _load(refresh: false),
            );
          }
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Center(
              child: FilledButton.tonal(
                onPressed: _loadingMore ? null : () => _load(refresh: false),
                child: _loadingMore
                    ? const SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('Load more'),
              ),
            ),
          );
        }

        final student = _students[index];
        final defaultFee = widget.oldShiftDefaultFee;
        final kind = defaultFee == null ? null : student.classify(defaultFee);
        final kindLabel = kind == null
            ? 'Fee type unavailable'
            : kind == ShiftFeeStudentKind.shiftDefault
                ? 'Default fee'
                : 'Custom fee';
        final selected = _selectedIds.contains(student.id);

        return Card(
          margin: const EdgeInsets.only(bottom: 7),
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(13),
            side: BorderSide(
              color: Theme.of(context).colorScheme.outlineVariant,
            ),
          ),
          child: CheckboxListTile(
            key: ValueKey('shift-student-${student.id}'),
            value: selected,
            onChanged: (value) => _toggle(student.id, value ?? false),
            controlAffinity: ListTileControlAffinity.leading,
            visualDensity: VisualDensity.compact,
            contentPadding: const EdgeInsets.fromLTRB(7, 2, 12, 2),
            title: Row(
              children: [
                Expanded(
                  child: Text(
                    student.name.isEmpty ? 'Unnamed student' : student.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '\u20b9${student.feeAmount.toStringAsFixed(0)}',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ],
            ),
            subtitle: Text(kindLabel),
          ),
        );
      },
    );
  }
}

class _SelectorBottomAction extends StatelessWidget {
  const _SelectorBottomAction({
    required this.selectedCount,
    required this.onClear,
    required this.onDone,
  });

  final int selectedCount;
  final VoidCallback? onClear;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final textScale = MediaQuery.textScalerOf(context).scale(1);
    return Material(
      elevation: 8,
      color: Theme.of(context).colorScheme.surface,
      child: SafeArea(
        top: false,
        minimum: const EdgeInsets.fromLTRB(14, 9, 14, 11),
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final actions = Wrap(
                  spacing: 5,
                  runSpacing: 4,
                  children: [
                    TextButton(
                      key: const Key('clear-selected-students'),
                      onPressed: onClear,
                      child: const Text('Clear'),
                    ),
                    FilledButton(
                      key: const Key('finish-student-selection'),
                      onPressed: onDone,
                      child: const Text('Done'),
                    ),
                  ],
                );
                final count = Text(
                  '$selectedCount ${selectedCount == 1 ? 'student' : 'students'} selected',
                  key: const Key('shift-selected-count'),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                );
                if (constraints.maxWidth < 360 || textScale > 1.35) {
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      count,
                      const SizedBox(height: 5),
                      Align(alignment: Alignment.centerRight, child: actions),
                    ],
                  );
                }
                return Row(
                  children: [
                    Expanded(child: count),
                    actions,
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _SelectorMessage extends StatelessWidget {
  const _SelectorMessage({
    required this.failure,
    required this.onRetry,
    required this.onBack,
  });

  final ShiftStudentLoadFailure failure;
  final VoidCallback onRetry;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.error_outline_rounded,
              size: 42,
              color: Color(0xffbe123c),
            ),
            const SizedBox(height: 10),
            Text(
              failure.title,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
            ),
            const SizedBox(height: 6),
            Text(failure.message, textAlign: TextAlign.center),
            const SizedBox(height: 5),
            Text(
              'Error code: ${failure.supportCode}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              alignment: WrapAlignment.center,
              children: [
                FilledButton.tonal(
                  key: const Key('retry-selector-load'),
                  onPressed: onRetry,
                  child: const Text('Retry'),
                ),
                TextButton(
                  key: const Key('back-from-selector-load'),
                  onPressed: onBack,
                  child: const Text('Back'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _InlineLoadError extends StatelessWidget {
  const _InlineLoadError({
    required this.message,
    required this.onRetry,
  });

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        children: [
          Text(message, textAlign: TextAlign.center),
          TextButton(onPressed: onRetry, child: const Text('Retry')),
        ],
      ),
    );
  }
}

class _EmptyStudents extends StatelessWidget {
  const _EmptyStudents();

  @override
  Widget build(BuildContext context) {
    return const Center(
      child: Padding(
        padding: EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.people_outline_rounded, size: 42),
            SizedBox(height: 10),
            Text(
              'No active students found in this shift.',
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}
