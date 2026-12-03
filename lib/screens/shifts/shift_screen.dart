import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../models/shift_fee_models.dart';
import '../../services/safe_firestore_write_service.dart';
import '../../services/seat_assignment_service.dart';
import '../../services/friendly_error_message.dart';
import 'add_shift_screen.dart';
import 'edit_shift_screen.dart';
import 'shift_students_screen.dart';

class ShiftScreen extends StatefulWidget {
  const ShiftScreen({super.key});

  @override
  State<ShiftScreen> createState() => _ShiftScreenState();
}

class _ShiftScreenState extends State<ShiftScreen> {
  final TextEditingController _searchController = TextEditingController();
  String _selectedFilter = 'All';

  String get uid => FirebaseAuth.instance.currentUser!.uid;

  CollectionReference<Map<String, dynamic>> get shiftsRef {
    return FirebaseFirestore.instance
        .collection('users')
        .doc(uid)
        .collection('libraries')
        .doc('default_library')
        .collection('shifts');
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _openAddShift() {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const AddShiftScreen()),
    );
  }

  void _openEditShift(String shiftId, Map<String, dynamic> data) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => EditShiftScreen(
          shiftId: shiftId,
          shiftData: data,
        ),
      ),
    );
  }

  void _openShiftStudents(String shiftId, String shiftName) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ShiftStudentsScreen(
          shiftId: shiftId,
          shiftName: shiftName,
        ),
      ),
    );
  }

  Future<void> _deleteShift(String shiftId) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        title: const Text('Delete Shift'),
        content: const Text('Are you sure you want to delete this shift?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xffef4444),
              foregroundColor: Colors.white,
            ),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirm != true) return;

    try {
      await SeatAssignmentService().assertShiftCanBeDeleted(
        ownerUid: uid,
        libraryId: 'default_library',
        shiftId: shiftId,
      );
      await SafeFirestoreWriteService.instance.delete(shiftsRef.doc(shiftId));

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Shift deleted successfully')),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            friendlyErrorMessage(error, fallback: 'Shift could not be deleted.'),
          ),
        ),
      );
    }
  }

  List<QueryDocumentSnapshot<Map<String, dynamic>>> _filterShifts(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
  ) {
    final query = _searchController.text.trim().toLowerCase();

    final filtered = docs.where((doc) {
      final data = doc.data();
      final name = (data['shiftName'] ?? '').toString().toLowerCase();
      final start = (data['startTime'] ?? '').toString().toLowerCase();
      final end = (data['endTime'] ?? '').toString().toLowerCase();

      final matchesSearch = query.isEmpty ||
          name.contains(query) ||
          start.contains(query) ||
          end.contains(query);

      final filter = _selectedFilter.toLowerCase();
      final matchesFilter = filter == 'all' || name.contains(filter);

      return matchesSearch && matchesFilter;
    }).toList();

    filtered.sort((a, b) {
      final aTime = a.data()['createdAt'];
      final bTime = b.data()['createdAt'];
      if (aTime is Timestamp && bTime is Timestamp) {
        return bTime.compareTo(aTime);
      }
      return (a.data()['shiftName'] ?? '')
          .toString()
          .compareTo((b.data()['shiftName'] ?? '').toString());
    });

    return filtered;
  }

  int _totalStudents(List<QueryDocumentSnapshot<Map<String, dynamic>>> docs) {
    int total = 0;
    for (final doc in docs) {
      final value = doc.data()['studentsCount'] ?? doc.data()['students'];
      if (value is int) total += value;
      if (value is num) total += value.toInt();
    }
    return total;
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.of(context).size.width;
    final horizontalPadding = width < 360 ? 14.0 : 18.0;

    return Scaffold(
      backgroundColor: const Color(0xfff4f7fb),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _openAddShift,
        backgroundColor: const Color(0xff2563eb),
        foregroundColor: Colors.white,
        elevation: 10,
        icon: const Icon(Icons.add),
        label: Text(
          width < 340 ? 'Shift' : 'New Shift',
          style: const TextStyle(fontWeight: FontWeight.w900),
        ),
      ),
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: shiftsRef.snapshots(includeMetadataChanges: true),
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Text(
                  'Shift load error: ${snapshot.error}',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Color(0xffef4444),
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            );
          }

          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }

          final allShifts = snapshot.data?.docs ?? [];
          final visibleShifts = _filterShifts(allShifts);
          final activeCount = allShifts.where((doc) {
            final value = doc.data()['isActive'];
            return value != false;
          }).length;
          final totalStudents = _totalStudents(allShifts);

          return CustomScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            slivers: [
              SliverToBoxAdapter(
                child: _PremiumHeader(
                  activeCount: activeCount,
                  studentsCount: totalStudents,
                  onAdd: _openAddShift,
                ),
              ),
              SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    horizontalPadding,
                    14,
                    horizontalPadding,
                    0,
                  ),
                  child: Column(
                    children: [
                      _SearchBox(
                        controller: _searchController,
                        onChanged: (_) => setState(() {}),
                      ),
                      const SizedBox(height: 10),
                      _FilterChips(
                        selected: _selectedFilter,
                        onChanged: (value) {
                          setState(() => _selectedFilter = value);
                        },
                      ),
                      const SizedBox(height: 12),
                    ],
                  ),
                ),
              ),
              if (allShifts.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: _EmptyShiftView(onAddShift: _openAddShift),
                )
              else if (visibleShifts.isEmpty)
                const SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(
                    child: Text(
                      'No matching shifts found',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w900,
                        color: Color(0xff64748b),
                      ),
                    ),
                  ),
                )
              else
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(
                    horizontalPadding,
                    0,
                    horizontalPadding,
                    100,
                  ),
                  sliver: SliverList.builder(
                    itemCount: visibleShifts.length + 1,
                    itemBuilder: (context, index) {
                      if (index == visibleShifts.length) {
                        return const _FooterNote();
                      }

                      final doc = visibleShifts[index];
                      final data = doc.data();
                      final name = (data['shiftName'] ?? 'Shift').toString();

                      return ShiftCard(
                        shiftId: doc.id,
                        data: data,
                        onEdit: () => _openEditShift(doc.id, data),
                        onStudents: () => _openShiftStudents(doc.id, name),
                        onDelete: () => _deleteShift(doc.id),
                      );
                    },
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _PremiumHeader extends StatelessWidget {
  final int activeCount;
  final int studentsCount;
  final VoidCallback onAdd;

  const _PremiumHeader({
    required this.activeCount,
    required this.studentsCount,
    required this.onAdd,
  });

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;
    final width = size.width;
    final topPadding = MediaQuery.of(context).padding.top;

    final headerHeight = width < 360 ? 205.0 : 225.0;
    final titleSize = width < 360 ? 36.0 : 44.0;
    final sidePadding = width < 360 ? 16.0 : 20.0;

    return Container(
      height: headerHeight + topPadding,
      padding:
          EdgeInsets.fromLTRB(sidePadding, topPadding + 12, sidePadding, 18),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0xff2563eb), Color(0xff06b6d4)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Stack(
        children: [
          Positioned(
            right: -18,
            top: 24,
            child: Icon(
              Icons.schedule_rounded,
              color: Colors.white.withOpacity(0.13),
              size: width < 360 ? 95 : 125,
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Good Afternoon 👋',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: width < 360 ? 16 : 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  InkWell(
                    onTap: onAdd,
                    borderRadius: BorderRadius.circular(50),
                    child: Container(
                      height: width < 360 ? 44 : 50,
                      width: width < 360 ? 44 : 50,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(50),
                        boxShadow: const [
                          BoxShadow(
                            color: Color(0x22000000),
                            blurRadius: 16,
                            offset: Offset(0, 8),
                          ),
                        ],
                      ),
                      child: const Icon(
                        Icons.add,
                        color: Color(0xff2563eb),
                        size: 28,
                      ),
                    ),
                  ),
                ],
              ),
              SizedBox(height: width < 360 ? 12 : 18),
              Text(
                'Shifts',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: titleSize,
                  height: 0.95,
                  fontWeight: FontWeight.w900,
                  letterSpacing: -1.5,
                ),
              ),
              SizedBox(height: width < 360 ? 14 : 18),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  _HeaderPill(
                    icon: Icons.monitor_heart_outlined,
                    text: '$activeCount Active Shifts',
                  ),
                  _HeaderPill(
                    icon: Icons.groups_rounded,
                    text: '$studentsCount Students Assigned',
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _HeaderPill extends StatelessWidget {
  final IconData icon;
  final String text;

  const _HeaderPill({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.of(context).size.width;
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: width < 360 ? 10 : 12,
        vertical: width < 360 ? 8 : 9,
      ),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.18),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: Colors.white, size: 17),
          const SizedBox(width: 8),
          Text(
            text,
            style: TextStyle(
              color: Colors.white,
              fontSize: width < 360 ? 12 : 14,
              fontWeight: FontWeight.w800,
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

  const _SearchBox({required this.controller, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.of(context).size.width;
    return Container(
      height: width < 360 ? 50 : 58,
      padding: EdgeInsets.symmetric(horizontal: width < 360 ? 14 : 18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(width < 360 ? 18 : 24),
        boxShadow: const [
          BoxShadow(
            color: Color(0x16000000),
            blurRadius: 18,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: Row(
        children: [
          Icon(
            Icons.search_rounded,
            color: const Color(0xff2563eb),
            size: width < 360 ? 22 : 26,
          ),
          SizedBox(width: width < 360 ? 10 : 14),
          Expanded(
            child: TextField(
              controller: controller,
              onChanged: onChanged,
              decoration: const InputDecoration(
                hintText: 'Search shifts...',
                border: InputBorder.none,
                isDense: true,
                hintStyle: TextStyle(
                  color: Color(0xff9ca3af),
                  fontWeight: FontWeight.w700,
                ),
              ),
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
          Container(height: 30, width: 1, color: const Color(0xffe5e7eb)),
          const SizedBox(width: 10),
          const Icon(Icons.tune_rounded, color: Color(0xff2563eb)),
        ],
      ),
    );
  }
}

class _FilterChips extends StatelessWidget {
  final String selected;
  final ValueChanged<String> onChanged;

  const _FilterChips({required this.selected, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.of(context).size.width;
    final items = const [
      ('All', Icons.grid_view_rounded),
      ('Morning', Icons.wb_sunny_outlined),
      ('Evening', Icons.wb_twilight_outlined),
      ('Night', Icons.nightlight_round),
    ];

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      physics: const BouncingScrollPhysics(),
      child: Row(
        children: items.map((item) {
          final active = selected == item.$1;
          return Padding(
            padding: const EdgeInsets.only(right: 10),
            child: InkWell(
              onTap: () => onChanged(item.$1),
              borderRadius: BorderRadius.circular(20),
              child: Container(
                padding: EdgeInsets.symmetric(
                  horizontal: width < 360 ? 14 : 18,
                  vertical: width < 360 ? 9 : 11,
                ),
                decoration: BoxDecoration(
                  color: active ? const Color(0xff2563eb) : Colors.white,
                  borderRadius: BorderRadius.circular(20),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x0f000000),
                      blurRadius: 10,
                      offset: Offset(0, 5),
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    Icon(
                      item.$2,
                      color: active ? Colors.white : const Color(0xff2563eb),
                      size: width < 360 ? 18 : 20,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      item.$1,
                      style: TextStyle(
                        color: active ? Colors.white : const Color(0xff111827),
                        fontSize: width < 360 ? 13 : 15,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }
}

class _EmptyShiftView extends StatelessWidget {
  final VoidCallback onAddShift;

  const _EmptyShiftView({required this.onAddShift});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            height: 100,
            width: 100,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(32),
              gradient: const LinearGradient(
                colors: [Color(0xff2563eb), Color(0xff06b6d4)],
              ),
            ),
            child: const Icon(
              Icons.schedule_rounded,
              size: 54,
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 22),
          const Text(
            'No shifts added yet',
            style: TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.w900,
              color: Color(0xff111827),
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            'Create your first shift to manage students by time slots.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: Color(0xff64748b),
            ),
          ),
          const SizedBox(height: 24),
          ElevatedButton.icon(
            onPressed: onAddShift,
            icon: const Icon(Icons.add),
            label: const Text('Add Shift'),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xff2563eb),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 30, vertical: 16),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class ShiftCard extends StatelessWidget {
  final String shiftId;
  final Map<String, dynamic> data;
  final VoidCallback onEdit;
  final VoidCallback onStudents;
  final VoidCallback onDelete;

  const ShiftCard({
    super.key,
    required this.shiftId,
    required this.data,
    required this.onEdit,
    required this.onStudents,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.of(context).size.width;
    final compact = width < 370;
    final shiftName = (data['shiftName'] ?? 'Shift').toString();
    final startTime = (data['startTime'] ?? '-').toString();
    final endTime = (data['endTime'] ?? '-').toString();
    final students = data['studentsCount'] ?? data['students'] ?? 0;
    final isActive = data['isActive'] != false;
    final defaults = ShiftFeeDefaults.fromMap(data);
    final feeText = defaults.monthlyFee == null
        ? 'Fee: Not configured'
        : '₹${defaults.monthlyFee!.toStringAsFixed(0)}';
    final cycleText = defaults.billingCycleDays == null
        ? 'Cycle: Not configured'
        : '${defaults.billingCycleDays} days';

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: EdgeInsets.all(compact ? 12 : 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(compact ? 24 : 28),
        boxShadow: const [
          BoxShadow(
            color: Color(0x11000000),
            blurRadius: 20,
            offset: Offset(0, 9),
          ),
        ],
      ),
      child: Column(
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                height: compact ? 50 : 58,
                width: compact ? 50 : 58,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(compact ? 17 : 20),
                  gradient: const LinearGradient(
                    colors: [Color(0xff4f46e5), Color(0xff06b6d4)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x304f46e5),
                      blurRadius: 14,
                      offset: Offset(0, 7),
                    ),
                  ],
                ),
                child: Icon(
                  Icons.access_time_rounded,
                  color: Colors.white,
                  size: compact ? 26 : 30,
                ),
              ),
              SizedBox(width: compact ? 10 : 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      shiftName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: compact ? 18 : 20,
                        fontWeight: FontWeight.w900,
                        color: const Color(0xff111827),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: isActive
                            ? const Color(0xffdcfce7)
                            : const Color(0xfff3f4f6),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            height: 9,
                            width: 9,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: isActive
                                  ? const Color(0xff16a34a)
                                  : const Color(0xff6b7280),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            isActive ? 'Active' : 'Inactive',
                            style: TextStyle(
                              color: isActive
                                  ? const Color(0xff16a34a)
                                  : const Color(0xff6b7280),
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              PopupMenuButton<String>(
                icon: const Icon(Icons.more_vert_rounded, size: 28),
                onSelected: (value) {
                  if (value == 'students') onStudents();
                  if (value == 'edit') onEdit();
                  if (value == 'delete') onDelete();
                },
                itemBuilder: (context) => const [
                  PopupMenuItem(
                      value: 'students', child: Text('Manage Students')),
                  PopupMenuItem(value: 'edit', child: Text('Edit Shift')),
                  PopupMenuItem(value: 'delete', child: Text('Delete Shift')),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(height: 1, color: const Color(0xffeef2f7)),
          const SizedBox(height: 10),
          Container(
            padding: EdgeInsets.symmetric(
              horizontal: compact ? 10 : 14,
              vertical: compact ? 12 : 14,
            ),
            decoration: BoxDecoration(
              color: const Color(0xfff8fafc),
              borderRadius: BorderRadius.circular(18),
            ),
            child: Row(
              children: [
                Flexible(child: _TimePill(value: startTime, compact: compact)),
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: compact ? 6 : 12),
                    child: const Divider(
                      color: Color(0xff2563eb),
                      thickness: 1.4,
                    ),
                  ),
                ),
                Flexible(child: _TimePill(value: endTime, compact: compact)),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerLeft,
            child: Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                _MiniChip(
                  icon: Icons.groups_rounded,
                  text: '$students Students',
                  color: const Color(0xff2563eb),
                ),
                _MiniChip(
                  icon: Icons.currency_rupee_rounded,
                  text: feeText,
                  color: const Color(0xff059669),
                ),
                _MiniChip(
                  icon: Icons.calendar_month_rounded,
                  text: cycleText,
                  color: const Color(0xff7c3aed),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Container(height: 1, color: const Color(0xffeef2f7)),
          const SizedBox(height: 8),
          _ActionRow(
            compact: compact,
            onEdit: onEdit,
            onStudents: onStudents,
            onDelete: onDelete,
          ),
        ],
      ),
    );
  }
}

class _ActionRow extends StatelessWidget {
  final bool compact;
  final VoidCallback onEdit;
  final VoidCallback onStudents;
  final VoidCallback onDelete;

  const _ActionRow({
    required this.compact,
    required this.onEdit,
    required this.onStudents,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: TextButton.icon(
            onPressed: onEdit,
            icon: const Icon(Icons.edit_rounded, size: 20),
            label: Text(compact ? 'Edit' : 'Edit'),
          ),
        ),
        Container(height: 28, width: 1, color: const Color(0xffe5e7eb)),
        Expanded(
          child: TextButton.icon(
            onPressed: onStudents,
            icon: const Icon(Icons.manage_accounts_rounded, size: 20),
            label: Text(compact ? 'Manage' : 'Manage'),
          ),
        ),
        Container(height: 28, width: 1, color: const Color(0xffe5e7eb)),
        Expanded(
          child: TextButton.icon(
            onPressed: onDelete,
            icon: const Icon(Icons.delete_outline_rounded, size: 20),
            label: Text(compact ? 'Delete' : 'Delete'),
            style: TextButton.styleFrom(
              foregroundColor: const Color(0xffef4444),
              padding: const EdgeInsets.symmetric(horizontal: 4),
            ),
          ),
        ),
      ],
    );
  }
}

class _TimePill extends StatelessWidget {
  final String value;
  final bool compact;

  const _TimePill({required this.value, required this.compact});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          height: compact ? 32 : 36,
          width: compact ? 32 : 36,
          decoration: BoxDecoration(
            color: const Color(0xffeef2ff),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Icon(
            Icons.schedule_rounded,
            color: const Color(0xff2563eb),
            size: compact ? 17 : 19,
          ),
        ),
        SizedBox(width: compact ? 6 : 8),
        Flexible(
          child: Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: const Color(0xff111827),
              fontSize: compact ? 13 : 15,
              fontWeight: FontWeight.w900,
            ),
          ),
        ),
      ],
    );
  }
}

class _MiniChip extends StatelessWidget {
  final IconData icon;
  final String text;
  final Color color;

  const _MiniChip({
    required this.icon,
    required this.text,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.of(context).size.width;
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: width < 360 ? 10 : 12,
        vertical: width < 360 ? 8 : 10,
      ),
      decoration: BoxDecoration(
        color: color.withOpacity(0.09),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: color, size: width < 360 ? 17 : 19),
          const SizedBox(width: 8),
          Text(
            text,
            style: TextStyle(
              color: color,
              fontSize: width < 360 ? 13 : 15,
              fontWeight: FontWeight.w900,
            ),
          ),
        ],
      ),
    );
  }
}

class _FooterNote extends StatelessWidget {
  const _FooterNote();

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.of(context).size.width;
    return Container(
      margin: const EdgeInsets.only(top: 4, bottom: 20),
      padding: EdgeInsets.all(width < 360 ? 14 : 18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: const Color(0xffdbeafe)),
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
          const CircleAvatar(
            radius: 28,
            backgroundColor: Color(0xffeef2ff),
            child: Icon(Icons.auto_stories_rounded, color: Color(0xff2563eb)),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: const [
                Text(
                  'Organized shifts, better library.',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w900,
                    color: Color(0xff111827),
                  ),
                ),
                SizedBox(height: 4),
                Text(
                  'Well planned shifts help create a better experience for students and staff. 💙',
                  style: TextStyle(
                    color: Color(0xff475569),
                    fontWeight: FontWeight.w600,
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
