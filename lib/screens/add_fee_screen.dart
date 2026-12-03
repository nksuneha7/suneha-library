import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../models/student_model.dart';
import '../services/app_control_preferences.dart';
import '../services/fee_payment_submission_coordinator.dart';
import '../services/firestore_service.dart';
import '../widgets/fee_payment_dialog.dart';

class AddFeeScreen extends StatefulWidget {
  const AddFeeScreen({super.key});

  @override
  State<AddFeeScreen> createState() => _AddFeeScreenState();
}

class _AddFeeScreenState extends State<AddFeeScreen> {
  static const int _pendingLimit = 30;

  final TextEditingController searchController = TextEditingController();

  String searchText = '';
  String? _payingDocId;

  String get uid => FirebaseAuth.instance.currentUser!.uid;

  CollectionReference<Map<String, dynamic>> get _studentsRef {
    return FirebaseFirestore.instance
        .collection('users')
        .doc(uid)
        .collection('libraries')
        .doc('default_library')
        .collection('students');
  }

  Stream<List<Map<String, dynamic>>> pendingStudentsStream() {
    return _studentsRef
        .where('pendingFee', isGreaterThan: 0)
        .orderBy('pendingFee', descending: true)
        .orderBy('nextDueDate')
        .limit(_pendingLimit)
        .snapshots(includeMetadataChanges: false)
        .map((snapshot) {
      return snapshot.docs.map((doc) {
        final data = doc.data();
        return <String, dynamic>{
          'docId': doc.id,
          'studentName': data['studentName'] ?? '',
          'studentCode': data['studentCode'] ?? '',
          'fatherName': data['fatherName'] ?? '',
          'phoneNumber': data['phoneNumber'] ?? '',
          'mobile': data['mobile'] ?? '',
          'seatId': data['seatId'] ?? '',
          'seatLabel': data['seatLabel'] ?? '',
          'studentType': data['studentType'] ?? '',
          'pendingFee': data['pendingFee'] ?? 0,
          'feeAmount': data['feeAmount'] ?? 0,
          'monthlyFee': data['monthlyFee'] ?? 0,
          'nextDueDate': data['nextDueDate'],
          'libraryName': data['libraryName'],
          'paymentMode': data['paymentMode'],
          'collectedBy': data['collectedBy'],
        };
      }).toList(growable: false);
    });
  }

  @override
  void dispose() {
    searchController.dispose();
    super.dispose();
  }

  int _numToInt(dynamic value) {
    if (value is int) return value;
    if (value is num) return value.round();
    return int.tryParse(value?.toString().trim() ?? '') ?? 0;
  }

  int _pendingFee(Map<String, dynamic> student) {
    final pending = _numToInt(student['pendingFee']);
    return pending < 0 ? 0 : pending;
  }

  DateTime? _readDate(dynamic value) {
    if (value == null) return null;
    if (value is Timestamp) return value.toDate();

    if (value is String) {
      try {
        return DateTime.parse(value);
      } catch (_) {
        return null;
      }
    }

    return null;
  }

  String _formatDate(dynamic value) {
    final date = _readDate(value);
    if (date == null) return '-';

    return '${date.day.toString().padLeft(2, '0')}/'
        '${date.month.toString().padLeft(2, '0')}/'
        '${date.year}';
  }

  bool _matchesSearch(Map<String, dynamic> student) {
    if (searchText.isEmpty) return true;

    final studentName = (student['studentName'] ?? '').toString().toLowerCase();
    final seatId = (student['seatId'] ?? student['seatLabel'] ?? '')
        .toString()
        .toLowerCase();
    final phone = (student['phoneNumber'] ?? student['mobile'] ?? '')
        .toString()
        .toLowerCase();
    final father = (student['fatherName'] ?? '').toString().toLowerCase();
    final studentCode = (student['studentCode'] ?? '').toString().toLowerCase();

    return studentName.contains(searchText) ||
        studentCode.contains(searchText) ||
        seatId.contains(searchText) ||
        phone.contains(searchText) ||
        father.contains(searchText);
  }

  Future<void> _payFee(Map<String, dynamic> student) async {
    final docId = (student['docId'] ?? '').toString();
    if (docId.isEmpty || _payingDocId != null) return;

    final currentPending = _pendingFee(student);
    if (currentPending <= 0) return;

    setState(() => _payingDocId = docId);

    try {
      final freshDoc = await _studentsRef.doc(docId).get();

      if (!freshDoc.exists) {
        throw Exception('Student not found');
      }

      final freshData = freshDoc.data() ?? {};

      final freshStudent = StudentModel.fromMap(
        freshDoc.id,
        freshData,
      );
      if (!mounted) return;
      final showReceiptAfterPayment = await AppControlPreferences.instance
          .loadShowFeeReceiptAfterPayment();
      if (!mounted) return;
      await showFeePaymentDialog(
        context,
        student: freshStudent,
        showReceiptAfterPayment: showReceiptAfterPayment,
        onPaymentConfirmed: (paymentRequest) => _submitPayment(
          freshStudent: freshStudent,
          freshData: freshData,
          paymentRequest: paymentRequest,
        ),
      );
      if (!mounted) return;
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(feePaymentSubmissionErrorMessage(
            e,
            fallback: 'Payment update failed.',
          )),
          backgroundColor: Colors.red,
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _payingDocId = null);
      }
    }
  }

  Future<Map<String, dynamic>> _submitPayment({
    required StudentModel freshStudent,
    required Map<String, dynamic> freshData,
    required FeePaymentRequest paymentRequest,
  }) async {
    final now = DateTime.now();

    Map<String, dynamic>? committedFeeData;
    final result = await FeePaymentSubmissionCoordinator.instance.submit(
      ownerUid: uid,
      libraryId: FirestoreService.defaultLibraryId,
      studentId: freshStudent.id,
      requestedCashAmount: paymentRequest.cashAmount,
      requestedWalletAmount: paymentRequest.walletAmountToUse,
      allowAdvance: paymentRequest.allowAdvance,
      submitPayment: (paymentId) => FirestoreService.instance.addFee(
        paymentId: paymentId,
        student: freshStudent,
        amount: paymentRequest.cashAmount,
        walletAmountToUse: paymentRequest.walletAmountToUse,
        allowAdvance: paymentRequest.allowAdvance,
      ),
      lookupCommittedPayment: FirestoreService.instance.getFeeTransactionById,
      beforePendingCleanup: (confirmedResult) async {
        final transaction = await FirestoreService.instance
            .getFeeTransactionById(confirmedResult.feeTransactionId);
        if (transaction == null) {
          throw Exception('Confirmed fee transaction could not be loaded.');
        }
        committedFeeData = transaction;
      },
    );

    final updatedStudent = result.updatedStudent;
    final updatedTotalPaid = updatedStudent.totalPaid;
    final updatedDueDate = updatedStudent.dueDate;
    final authoritativeFeeData = committedFeeData;
    if (authoritativeFeeData == null) {
      throw Exception('Confirmed fee transaction could not be loaded.');
    }
    final committedRemaining =
        _numToInt(authoritativeFeeData['remainingPending']);
    final committedApplied =
        _numToInt(authoritativeFeeData['totalAppliedToPending']);

    final feeData = <String, dynamic>{
      ...freshData,
      ...authoritativeFeeData,
      ...feePaymentReceiptTransactionReferences(result),
      'currentFee': committedRemaining + committedApplied,
      'paidAmount': authoritativeFeeData['amount'] ?? result.amountPaid,
      'remainingPending': result.remainingPending,
      'paymentDate':
          authoritativeFeeData['paymentDate'] ?? now.toIso8601String(),
      'studentName': authoritativeFeeData['studentName'] ?? '',
      'studentCode':
          authoritativeFeeData['studentCode'] ?? freshData['studentCode'] ?? '',
      'fatherName': authoritativeFeeData['fatherName'] ?? '',
      'seatId': authoritativeFeeData['seatId'] ?? '',
      'phone': freshData['phoneNumber'] ?? freshData['mobile'] ?? '',
      'mobile': freshData['mobile'] ?? freshData['phoneNumber'] ?? '',
      'studentType': authoritativeFeeData['studentType'] ?? '',
      'paymentMode': freshData['paymentMode'] ?? 'Cash/UPI',
      'collectedBy': freshData['collectedBy'] ?? 'Admin',
      'nextDueDate': updatedDueDate,
      'dueDate': updatedDueDate,
      'totalPaid': updatedTotalPaid,
      'paidFee': updatedTotalPaid,
      'cashAmount': result.cashAmount,
      'walletUsed': result.walletUsed,
      'totalApplied': result.cashAmount + result.walletUsed,
    };

    return feeData;
  }

  Widget _buildTopCard(List<Map<String, dynamic>> students) {
    final totalPending = students.fold<int>(
      0,
      (sum, student) => sum + _pendingFee(student),
    );

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(30),
        gradient: const LinearGradient(
          colors: [
            Color(0xffff6b00),
            Color(0xffef4444),
            Color(0xffec4899),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x33ef4444),
            blurRadius: 22,
            offset: Offset(0, 12),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              CircleAvatar(
                radius: 32,
                backgroundColor: Colors.white24,
                child: Icon(
                  Icons.currency_rupee_rounded,
                  color: Colors.white,
                  size: 34,
                ),
              ),
              SizedBox(width: 14),
              Expanded(
                child: Text(
                  'Pay Pending Fee',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 27,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),
          Row(
            children: [
              Expanded(
                child: _TopSmallCard(
                  icon: Icons.groups_rounded,
                  title: 'Pending Students',
                  value: '${students.length}',
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: _TopSmallCard(
                  icon: Icons.account_balance_wallet_rounded,
                  title: 'Pending Amount',
                  value: '₹ $totalPending',
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSearchBox() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 5),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        boxShadow: const [
          BoxShadow(
            color: Color(0x12000000),
            blurRadius: 16,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: TextField(
        controller: searchController,
        onChanged: (value) {
          final newValue = value.trim().toLowerCase();
          if (newValue == searchText) return;
          setState(() => searchText = newValue);
        },
        decoration: const InputDecoration(
          border: InputBorder.none,
          icon: Icon(
            Icons.search_rounded,
            color: Color(0xff4b5563),
            size: 30,
          ),
          hintText: 'Search by name / seat / phone / father',
          hintStyle: TextStyle(
            color: Color(0xff6b7280),
            fontSize: 16,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }

  Widget _buildStudentCard(Map<String, dynamic> student) {
    final docId = (student['docId'] ?? '').toString();
    final studentName = (student['studentName'] ?? '').toString();
    final studentCode = (student['studentCode'] ?? '').toString();
    final fatherName = (student['fatherName'] ?? '').toString();
    final seatId = (student['seatId'] ?? student['seatLabel'] ?? '').toString();
    final phone =
        (student['phoneNumber'] ?? student['mobile'] ?? '').toString();

    final pending = _pendingFee(student);
    final studentModel = StudentModel.fromMap(docId, student);
    final currentCycleFee = studentModel.currentCycleFee;
    final isThisPaying = _payingDocId == docId;

    return RepaintBoundary(
      child: Container(
        margin: const EdgeInsets.only(bottom: 16),
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(26),
          border: Border.all(color: const Color(0xffffd6d6)),
          boxShadow: const [
            BoxShadow(
              color: Color(0x14000000),
              blurRadius: 16,
              offset: Offset(0, 8),
            ),
          ],
        ),
        child: Column(
          children: [
            Row(
              children: [
                const _AvatarIcon(),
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
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w900,
                          color: Color(0xff111827),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Father: ${fatherName.isEmpty ? '-' : fatherName}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          color: Color(0xff4b5563),
                        ),
                      ),
                      Text(
                        'Seat: ${seatId.isEmpty ? '-' : seatId}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          color: Color(0xff4b5563),
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 13,
                    vertical: 9,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xffdc2626),
                    borderRadius: BorderRadius.circular(40),
                  ),
                  child: Text(
                    '₹ $pending',
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: _MiniInfo(
                    icon: Icons.phone,
                    title: 'Mobile',
                    value: phone.isEmpty ? '-' : phone,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _MiniInfo(
                    icon: Icons.calendar_month,
                    title: 'Due Date',
                    value: _formatDate(student['nextDueDate']),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: _MiniInfo(
                    icon: Icons.currency_rupee,
                    title: 'Current Cycle Fee',
                    value: '₹ ${currentCycleFee.toStringAsFixed(0)}',
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _MiniInfo(
                    icon: Icons.pending_actions,
                    title: 'Pending Fee',
                    value: '₹ $pending',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              height: 52,
              child: ElevatedButton.icon(
                onPressed: pending <= 0 || _payingDocId != null
                    ? null
                    : () => _payFee(student),
                icon: isThisPaying
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.payment_rounded),
                label: Text(
                  isThisPaying ? 'Please wait...' : 'Pay Fee',
                  style: const TextStyle(
                    fontWeight: FontWeight.w900,
                    fontSize: 16,
                  ),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xff7c3aed),
                  foregroundColor: Colors.white,
                  disabledBackgroundColor: const Color(0xffc4b5fd),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _emptyBox() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 42, horizontal: 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(26),
      ),
      child: const Column(
        children: [
          Icon(Icons.verified_rounded, color: Color(0xff10b981), size: 58),
          SizedBox(height: 12),
          Text(
            'No pending fee students',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.w900,
              color: Color(0xff374151),
            ),
          ),
          SizedBox(height: 6),
          Text(
            'All visible students are cleared.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontWeight: FontWeight.w700,
              color: Color(0xff6b7280),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xffeefbff),
      appBar: AppBar(
        elevation: 0,
        title: const Text(
          'Pay Fee',
          style: TextStyle(fontWeight: FontWeight.w900),
        ),
        flexibleSpace: const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [Color(0xffff6b00), Color(0xffef4444)],
            ),
          ),
        ),
      ),
      body: SafeArea(
        child: StreamBuilder<List<Map<String, dynamic>>>(
          stream: pendingStudentsStream(),
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Text(
                    'Something went wrong:\n${snapshot.error}',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Colors.red,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              );
            }

            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }

            final allStudents = snapshot.data ?? const <Map<String, dynamic>>[];
            final visibleStudents =
                allStudents.where((s) => _pendingFee(s) > 0).where((s) {
              if (searchText.isEmpty) return true;
              return _matchesSearch(s);
            }).toList(growable: false);
            return CustomScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              slivers: [
                SliverPadding(
                  padding: const EdgeInsets.all(16),
                  sliver: SliverList(
                    delegate: SliverChildListDelegate.fixed([
                      _buildTopCard(allStudents),
                      const SizedBox(height: 16),
                      _buildSearchBox(),
                      const SizedBox(height: 18),
                      if (visibleStudents.isEmpty) _emptyBox(),
                    ]),
                  ),
                ),
                if (visibleStudents.isNotEmpty)
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    sliver: SliverList.builder(
                      itemCount: visibleStudents.length,
                      itemBuilder: (context, index) {
                        return _buildStudentCard(visibleStudents[index]);
                      },
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _TopSmallCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String value;

  const _TopSmallCard({
    required this.icon,
    required this.title,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 22, horizontal: 12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        color: Colors.white.withOpacity(.13),
      ),
      child: Column(
        children: [
          CircleAvatar(
            radius: 26,
            backgroundColor: Colors.white24,
            child: Icon(icon, color: Colors.white, size: 28),
          ),
          const SizedBox(height: 14),
          Text(
            title,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 14,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 25,
              fontWeight: FontWeight.w900,
            ),
          ),
        ],
      ),
    );
  }
}

class _AvatarIcon extends StatelessWidget {
  const _AvatarIcon();

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 58,
      width: 58,
      decoration: const BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          colors: [Color(0xffff6b00), Color(0xffef4444)],
        ),
      ),
      child: const Icon(
        Icons.person_rounded,
        color: Colors.white,
        size: 32,
      ),
    );
  }
}

class _MiniInfo extends StatelessWidget {
  final IconData icon;
  final String title;
  final String value;

  const _MiniInfo({
    required this.icon,
    required this.title,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xfffff7ed),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xffffedd5)),
      ),
      child: Row(
        children: [
          Icon(icon, color: const Color(0xfff97316), size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: Color(0xff6b7280),
                  ),
                ),
                Text(
                  value,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w900,
                    color: Color(0xff111827),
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
