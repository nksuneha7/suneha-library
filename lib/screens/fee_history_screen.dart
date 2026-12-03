import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../services/firestore_service.dart';
import 'fee_receipt_screen.dart';

class FeeHistoryScreen extends StatefulWidget {
  const FeeHistoryScreen({
    super.key,
    this.studentId,
    this.studentName,
  });

  final String? studentId;
  final String? studentName;

  bool get isStudentMode => studentId != null && studentId!.trim().isNotEmpty;

  @override
  State<FeeHistoryScreen> createState() => _FeeHistoryScreenState();
}

class _FeeHistoryScreenState extends State<FeeHistoryScreen> {
  int get _pageSize => widget.isStudentMode ? 20 : 25;

  final TextEditingController searchController = TextEditingController();
  String searchText = '';
  final List<Map<String, dynamic>> _fees = [];
  DocumentSnapshot<Map<String, dynamic>>? _lastDocument;
  bool _isLoading = true;
  bool _isLoadingMore = false;
  bool _hasMore = true;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _loadFees(refresh: true);
  }

  @override
  void dispose() {
    searchController.dispose();
    super.dispose();
  }

  Future<void> _loadFees({bool refresh = false}) async {
    if (_isLoadingMore) return;

    setState(() {
      if (refresh) {
        _isLoading = true;
        _errorMessage = null;
        _hasMore = true;
        _lastDocument = null;
      } else {
        _isLoadingMore = true;
      }
    });

    try {
      final page = widget.isStudentMode
          ? await FirestoreService.instance.getStudentFeeHistoryPage(
              studentId: widget.studentId!,
              limit: _pageSize,
              startAfter: refresh ? null : _lastDocument,
            )
          : await FirestoreService.instance.getFeeHistoryPage(
              limit: _pageSize,
              startAfter: refresh ? null : _lastDocument,
            );

      if (!mounted) return;
      setState(() {
        if (refresh) {
          _fees
            ..clear()
            ..addAll(page.items);
        } else {
          final existingIds = _fees.map((item) => item['id']).toSet();
          _fees.addAll(
            page.items.where((item) => !existingIds.contains(item['id'])),
          );
        }
        _lastDocument = page.lastDocument;
        _hasMore = page.hasMore;
        _errorMessage = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'Fee history could not be loaded.';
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

  String _formatDate(String? value) {
    if (value == null || value.trim().isEmpty) return '-';
    try {
      final date = DateTime.parse(value);
      return '${date.day.toString().padLeft(2, '0')}/'
          '${date.month.toString().padLeft(2, '0')}/'
          '${date.year}';
    } catch (_) {
      return value;
    }
  }

  Widget _buildTopCard() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(26),
        gradient: const LinearGradient(
          colors: [
            Color(0xff7c3aed),
            Color(0xffa855f7),
            Color(0xffec4899),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x337c3aed),
            blurRadius: 20,
            offset: Offset(0, 10),
          ),
        ],
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 26,
            backgroundColor: Colors.white24,
            child: Icon(
              Icons.receipt_long_rounded,
              color: Colors.white,
              size: 28,
            ),
          ),
          SizedBox(width: 12),
          Expanded(
            child: Text(
              widget.isStudentMode
                  ? '${widget.studentName ?? 'Student'} Receipts'
                  : 'Fee History',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 23,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSearchBox() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: const [
          BoxShadow(
            color: Color(0x12000000),
            blurRadius: 12,
            offset: Offset(0, 6),
          ),
        ],
      ),
      child: TextField(
        controller: searchController,
        onChanged: (value) {
          setState(() {
            searchText = value.trim().toLowerCase();
          });
        },
        decoration: const InputDecoration(
          border: InputBorder.none,
          icon: Icon(Icons.search_rounded, color: Color(0xff4b5563)),
          hintText: 'Search by student / seat / phone',
          hintStyle: TextStyle(
            color: Color(0xff6b7280),
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
    );
  }

  Widget _infoBox({
    required IconData icon,
    required String title,
    required String value,
    required Color color1,
    required Color color2,
  }) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        gradient: LinearGradient(
          colors: [
            color1.withValues(alpha: 0.10),
            color2.withValues(alpha: 0.10),
          ],
        ),
        border: Border.all(color: color1.withValues(alpha: 0.18)),
      ),
      child: Row(
        children: [
          Container(
            height: 38,
            width: 38,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(colors: [color1, color2]),
            ),
            child: Icon(icon, color: Colors.white, size: 18),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 12,
                    color: Color(0xff6b7280),
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  value,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    color: Color(0xff111827),
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFeeCard(Map<String, dynamic> fee) {
    final studentName = (fee['studentName'] ?? '').toString();
    final studentCode = (fee['studentCode'] ?? '').toString();
    final fatherName = (fee['fatherName'] ?? '').toString();
    final seatId = (fee['seatId'] ?? '').toString();
    final phone = (fee['phoneNumber'] ?? '').toString();
    final amount = (fee['amount'] as num?)?.toDouble() ?? 0;
    final nextDueDate = (fee['nextDueDate'] ?? '-').toString();
    final paymentDate = _formatDate(fee['paymentDate']?.toString());
    final studentType = (fee['studentType'] ?? '').toString();

    return InkWell(
      borderRadius: BorderRadius.circular(22),
      onTap: () {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => FeeReceiptScreen(feeData: fee),
          ),
        );
      },
      child: Container(
        margin: const EdgeInsets.only(bottom: 14),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(22),
          color: Colors.white,
          border: Border.all(color: const Color(0xffe8ecff)),
          boxShadow: const [
            BoxShadow(
              color: Color(0x14000000),
              blurRadius: 12,
              offset: Offset(0, 6),
            ),
          ],
        ),
        child: Column(
          children: [
            Row(
              children: [
                Container(
                  height: 54,
                  width: 54,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(
                      colors: [Color(0xff7c3aed), Color(0xffec4899)],
                    ),
                  ),
                  child: const Icon(
                    Icons.person,
                    color: Colors.white,
                    size: 28,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        studentCode.isEmpty
                            ? (studentName.isEmpty
                                ? 'Unknown Student'
                                : studentName)
                            : '${studentName.isEmpty ? 'Unknown Student' : studentName} · $studentCode',
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          color: Color(0xff111827),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Father: ${fatherName.isEmpty ? '-' : fatherName}',
                        style: const TextStyle(
                          fontSize: 13,
                          color: Color(0xff4b5563),
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Seat: ${seatId.isEmpty ? '-' : seatId}',
                        style: const TextStyle(
                          fontSize: 13,
                          color: Color(0xff4b5563),
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(30),
                    gradient: const LinearGradient(
                      colors: [Color(0xff059669), Color(0xff10b981)],
                    ),
                  ),
                  child: Text(
                    '₹ ${amount.toStringAsFixed(0)}',
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                      fontSize: 13,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: _infoBox(
                    icon: Icons.phone_rounded,
                    title: 'Mobile',
                    value: phone.isEmpty ? '-' : phone,
                    color1: const Color(0xff2563eb),
                    color2: const Color(0xff06b6d4),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _infoBox(
                    icon: Icons.calendar_today_rounded,
                    title: 'Paid On',
                    value: paymentDate,
                    color1: const Color(0xff7c3aed),
                    color2: const Color(0xffa855f7),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: _infoBox(
                    icon: Icons.event_available_rounded,
                    title: 'Next Due',
                    value: nextDueDate,
                    color1: const Color(0xfff59e0b),
                    color2: const Color(0xffef4444),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _infoBox(
                    icon: Icons.badge_rounded,
                    title: 'Type',
                    value: studentType.isEmpty ? '-' : studentType,
                    color1: const Color(0xff0f766e),
                    color2: const Color(0xff14b8a6),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => FeeReceiptScreen(feeData: fee),
                    ),
                  );
                },
                icon: const Icon(Icons.receipt_rounded),
                label: const Text(
                  'View Receipt',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xff4f46e5),
                  foregroundColor: Colors.white,
                  minimumSize: const Size.fromHeight(50),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  bool _matchesSearch(Map<String, dynamic> fee) {
    if (searchText.isEmpty) return true;

    final studentName = (fee['studentName'] ?? '').toString().toLowerCase();
    final seatId = (fee['seatId'] ?? '').toString().toLowerCase();
    final phone = (fee['phoneNumber'] ?? '').toString().toLowerCase();
    final father = (fee['fatherName'] ?? '').toString().toLowerCase();
    final studentCode = (fee['studentCode'] ?? '').toString().toLowerCase();

    return studentName.contains(searchText) ||
        studentCode.contains(searchText) ||
        seatId.contains(searchText) ||
        phone.contains(searchText) ||
        father.contains(searchText);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xffeef4ff),
      appBar: AppBar(
        elevation: 0,
        foregroundColor: Colors.white,
        title: Text(
          widget.isStudentMode ? 'Receipts' : 'Fee History',
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        flexibleSpace: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              colors: [
                Color(0xff7c3aed),
                Color(0xffa855f7),
                Color(0xffec4899),
              ],
            ),
          ),
        ),
      ),
      body: SafeArea(
        child: _isLoading
            ? const Center(child: CircularProgressIndicator())
            : RefreshIndicator(
                onRefresh: () => _loadFees(refresh: true),
                child: SingleChildScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.all(16),
                  child: Builder(
                    builder: (context) {
                      final fees = _fees.where(_matchesSearch).toList();

                      return Column(
                        children: [
                          _buildTopCard(),
                          if (!widget.isStudentMode) ...[
                            const SizedBox(height: 14),
                            _buildSearchBox(),
                          ],
                          const SizedBox(height: 16),
                          if (_errorMessage != null)
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.symmetric(vertical: 24),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(22),
                                border: Border.all(
                                  color: const Color(0xfffecaca),
                                ),
                              ),
                              child: Column(
                                children: [
                                  const Icon(
                                    Icons.error_outline_rounded,
                                    color: Color(0xffef4444),
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    _errorMessage!,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  TextButton(
                                    onPressed: () => _loadFees(refresh: true),
                                    child: const Text('Retry'),
                                  ),
                                ],
                              ),
                            )
                          else if (fees.isEmpty)
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.symmetric(vertical: 40),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(22),
                                border: Border.all(
                                  color: const Color(0xffe5e7eb),
                                ),
                              ),
                              child: const Column(
                                children: [
                                  Icon(
                                    Icons.inbox_rounded,
                                    size: 42,
                                    color: Color(0xff94a3b8),
                                  ),
                                  SizedBox(height: 10),
                                  Text(
                                    'No fee history found',
                                    style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w700,
                                      color: Color(0xff64748b),
                                    ),
                                  ),
                                ],
                              ),
                            )
                          else
                            ...fees.map(_buildFeeCard),
                          if (_hasMore && searchText.isEmpty) ...[
                            const SizedBox(height: 8),
                            SizedBox(
                              width: double.infinity,
                              child: OutlinedButton(
                                onPressed: _isLoadingMore
                                    ? null
                                    : () => _loadFees(refresh: false),
                                child: _isLoadingMore
                                    ? const SizedBox(
                                        height: 18,
                                        width: 18,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                        ),
                                      )
                                    : const Text('Load More'),
                              ),
                            ),
                          ],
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
