import 'package:flutter/material.dart';

import '../models/student_model.dart';
import '../services/firestore_service.dart';

class SeatBookingDetailsScreen extends StatefulWidget {
  final String studentName;
  final String fatherName;
  final String phoneNumber;
  final String homePhone;
  final String address;
  final String seatId;

  const SeatBookingDetailsScreen({
    super.key,
    required this.studentName,
    required this.fatherName,
    required this.phoneNumber,
    required this.homePhone,
    required this.address,
    required this.seatId,
  });

  @override
  State<SeatBookingDetailsScreen> createState() =>
      _SeatBookingDetailsScreenState();
}

class _SeatBookingDetailsScreenState extends State<SeatBookingDetailsScreen> {
  final _formKey = GlobalKey<FormState>();

  late final TextEditingController seatIdController;
  final TextEditingController feeController = TextEditingController();
  final TextEditingController validDaysController =
  TextEditingController(text: '30');
  final TextEditingController demoDaysController =
  TextEditingController(text: '3');

  bool isLoading = false;
  late DateTime selectedDate;
  String studentType = 'booked';

  @override
  void initState() {
    super.initState();
    selectedDate = DateTime.now();
    seatIdController = TextEditingController(text: widget.seatId);
  }

  @override
  void dispose() {
    seatIdController.dispose();
    feeController.dispose();
    validDaysController.dispose();
    demoDaysController.dispose();
    super.dispose();
  }

  void showMessage(String message, {bool error = false}) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: error ? Colors.red : Colors.green,
      ),
    );
  }

  InputDecoration fieldDecoration({
    required String hint,
    required IconData icon,
  }) {
    return InputDecoration(
      hintText: hint,
      prefixIcon: Icon(icon, color: const Color(0xff4f46e5)),
      filled: true,
      fillColor: Colors.white,
      contentPadding: const EdgeInsets.symmetric(vertical: 20, horizontal: 16),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(22),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(22),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(22),
        borderSide: const BorderSide(color: Color(0xff7c3aed), width: 1.5),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(22),
        borderSide: const BorderSide(color: Colors.red, width: 1.2),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(22),
        borderSide: const BorderSide(color: Colors.red, width: 1.5),
      ),
    );
  }

  Widget build3DBox({required Widget child}) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        gradient: const LinearGradient(
          colors: [
            Color(0xffeef2ff),
            Color(0xffffffff),
          ],
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x334f46e5),
            blurRadius: 18,
            offset: Offset(0, 10),
          ),
        ],
      ),
      child: child,
    );
  }

  String formatDate(DateTime date) {
    return '${date.day.toString().padLeft(2, '0')}/'
        '${date.month.toString().padLeft(2, '0')}/'
        '${date.year}';
  }

  Future<void> pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: selectedDate,
      firstDate: DateTime(2024),
      lastDate: DateTime(2100),
    );

    if (picked != null) {
      setState(() {
        selectedDate = picked;
      });
    }
  }

  int get selectedDays {
    if (studentType == 'demo') {
      return int.tryParse(demoDaysController.text.trim()) ?? 0;
    }
    return int.tryParse(validDaysController.text.trim()) ?? 0;
  }

  DateTime get previewDueDate {
    final days = selectedDays;
    if (days <= 0) return selectedDate;
    return selectedDate.add(Duration(days: days));
  }

  Widget _studentTypeSelector() {
    return Container(
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        children: [
          Expanded(
            child: GestureDetector(
              onTap: () {
                setState(() {
                  studentType = 'demo';
                });
              },
              child: Container(
                height: 52,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  gradient: studentType == 'demo'
                      ? const LinearGradient(
                    colors: [Color(0xfff97316), Color(0xffef4444)],
                  )
                      : null,
                  color: studentType == 'demo'
                      ? null
                      : const Color(0xfff3f4f6),
                ),
                child: Center(
                  child: Text(
                    'Demo',
                    style: TextStyle(
                      color: studentType == 'demo'
                          ? Colors.white
                          : const Color(0xff374151),
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: GestureDetector(
              onTap: () {
                setState(() {
                  studentType = 'booked';
                });
              },
              child: Container(
                height: 52,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  gradient: studentType == 'booked'
                      ? const LinearGradient(
                    colors: [Color(0xff4f46e5), Color(0xff7c3aed)],
                  )
                      : null,
                  color: studentType == 'booked'
                      ? null
                      : const Color(0xfff3f4f6),
                ),
                child: Center(
                  child: Text(
                    'Seat Booked',
                    style: TextStyle(
                      color: studentType == 'booked'
                          ? Colors.white
                          : const Color(0xff374151),
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> saveStudent() async {
    if (!_formKey.currentState!.validate()) return;

    final seatId = seatIdController.text.trim();
    final feeAmount = double.tryParse(feeController.text.trim()) ?? 0;
    final validityDays = int.tryParse(validDaysController.text.trim()) ?? 0;
    final demoDays = int.tryParse(demoDaysController.text.trim()) ?? 0;

    if (seatId.isEmpty) {
      showMessage('Seat ID is required.', error: true);
      return;
    }

    if (studentType == 'demo') {
      if (demoDays <= 0) {
        showMessage('Please enter valid demo days.', error: true);
        return;
      }
    } else {
      if (feeAmount <= 0) {
        showMessage('Please enter a valid fee amount.', error: true);
        return;
      }

      if (validityDays <= 0) {
        showMessage('Please enter valid validity days.', error: true);
        return;
      }
    }

    setState(() => isLoading = true);

    try {
      final seatAvailable =
      await FirestoreService.instance.isSeatIdAvailable(seatId);

      if (!seatAvailable) {
        if (!mounted) return;

        showMessage(
          'Seat ID "$seatId" is already assigned.',
          error: true,
        );

        setState(() => isLoading = false);
        return;
      }

      final student = StudentModel(
        id: '',
        studentName: widget.studentName.trim(),
        fatherName: widget.fatherName.trim(),
        phoneNumber: widget.phoneNumber.trim(),
        homePhone: widget.homePhone.trim(),
        address: widget.address.trim(),
        seatId: seatId,
        seatDocId: '',
        pendingFeeAmount: 0,
        advanceBalance: 0,
        nextDueDate: null,
        roomId: '',
        previousSeatId: '',
        previousRoomName: '',
        lastSeatChangedAt: null,
        seatChangeHistory: const [],
        shiftId: '',
        shiftName: '',
        shiftStartTime: '',
        shiftEndTime: '',
        roomName: '',
        sheetNo: 0,
        photoUrl: '',
        studentType: studentType,
        demoDays: studentType == 'demo' ? demoDays : 0,
        feeAmount: studentType == 'demo' ? 0 : feeAmount,
        validityDays: studentType == 'demo' ? 0 : validityDays,
        joinDate: formatDate(selectedDate),
        dueDate: formatDate(previewDueDate),
        totalPaid: studentType == 'demo' ? 0 : 0,
        isPending: studentType != 'demo',
        className: '',
        rollNo: '',
        gender: '',
        sortTime: selectedDate,
      );

      await FirestoreService.instance.addStudent(student);

      if (!mounted) return;

      showMessage('Student registration saved successfully.');

      Navigator.popUntil(context, (route) => route.isFirst);
    } catch (e) {
      if (!mounted) return;

      showMessage(
        'Failed to save student: $e',
        error: true,
      );
    }

    if (mounted) {
      setState(() => isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final dueDatePreviewText = formatDate(previewDueDate);

    return Scaffold(
      backgroundColor: const Color(0xfff3f4ff),
      appBar: AppBar(
        elevation: 0,
        title: const Text(
          'Seat & Fee Details',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        flexibleSpace: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              colors: [
                Color(0xff4f46e5),
                Color(0xff7c3aed),
                Color(0xff2563eb),
              ],
            ),
          ),
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Form(
          key: _formKey,
          child: Column(
            children: [
              build3DBox(
                child: TextFormField(
                  controller: seatIdController,
                  decoration: fieldDecoration(
                    hint: 'Seat Number / Seat ID',
                    icon: Icons.event_seat_outlined,
                  ),
                  validator: (value) {
                    if (value == null || value.trim().isEmpty) {
                      return 'Seat ID is required';
                    }
                    return null;
                  },
                ),
              ),
              const SizedBox(height: 14),
              build3DBox(
                child: TextFormField(
                  initialValue: widget.studentName,
                  readOnly: true,
                  decoration: fieldDecoration(
                    hint: 'Student Name',
                    icon: Icons.person_outline,
                  ),
                ),
              ),
              const SizedBox(height: 14),
              build3DBox(
                child: TextFormField(
                  initialValue: widget.fatherName,
                  readOnly: true,
                  decoration: fieldDecoration(
                    hint: 'Father Name',
                    icon: Icons.badge_outlined,
                  ),
                ),
              ),
              const SizedBox(height: 14),
              build3DBox(
                child: TextFormField(
                  initialValue: widget.phoneNumber,
                  readOnly: true,
                  decoration: fieldDecoration(
                    hint: 'Phone Number',
                    icon: Icons.call_outlined,
                  ),
                ),
              ),
              const SizedBox(height: 14),
              build3DBox(child: _studentTypeSelector()),
              const SizedBox(height: 14),
              build3DBox(
                child: InkWell(
                  borderRadius: BorderRadius.circular(22),
                  onTap: pickDate,
                  child: InputDecorator(
                    decoration: fieldDecoration(
                      hint: 'Join Date',
                      icon: Icons.calendar_month_outlined,
                    ),
                    child: Text(
                      formatDate(selectedDate),
                      style: const TextStyle(
                        fontSize: 16,
                        color: Color(0xff111827),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              if (studentType == 'demo') ...[
                build3DBox(
                  child: TextFormField(
                    controller: demoDaysController,
                    keyboardType: TextInputType.number,
                    onChanged: (_) => setState(() {}),
                    decoration: fieldDecoration(
                      hint: 'Demo Days',
                      icon: Icons.timelapse_outlined,
                    ),
                    validator: (value) {
                      if (studentType != 'demo') return null;

                      if (value == null || value.trim().isEmpty) {
                        return 'Demo days are required';
                      }

                      if ((int.tryParse(value.trim()) ?? 0) <= 0) {
                        return 'Please enter valid demo days';
                      }

                      return null;
                    },
                  ),
                ),
              ] else ...[
                build3DBox(
                  child: TextFormField(
                    controller: feeController,
                    keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                    decoration: fieldDecoration(
                      hint: 'Fee Amount',
                      icon: Icons.currency_rupee,
                    ),
                    validator: (value) {
                      if (studentType != 'booked') return null;

                      if (value == null || value.trim().isEmpty) {
                        return 'Fee amount is required';
                      }

                      if ((double.tryParse(value.trim()) ?? 0) <= 0) {
                        return 'Please enter a valid fee amount';
                      }

                      return null;
                    },
                  ),
                ),
                const SizedBox(height: 14),
                build3DBox(
                  child: TextFormField(
                    controller: validDaysController,
                    keyboardType: TextInputType.number,
                    onChanged: (_) => setState(() {}),
                    decoration: fieldDecoration(
                      hint: 'Validity Days',
                      icon: Icons.schedule_rounded,
                    ),
                    validator: (value) {
                      if (studentType != 'booked') return null;

                      if (value == null || value.trim().isEmpty) {
                        return 'Validity days are required';
                      }

                      if ((int.tryParse(value.trim()) ?? 0) <= 0) {
                        return 'Please enter valid validity days';
                      }

                      return null;
                    },
                  ),
                ),
              ],
              const SizedBox(height: 18),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(20),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x12000000),
                      blurRadius: 8,
                      offset: Offset(0, 4),
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Student Type: ${studentType == 'demo' ? 'Demo' : 'Seat Booked'}',
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                        color: Color(0xff111827),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Join Date: ${formatDate(selectedDate)}',
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 15,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      studentType == 'demo'
                          ? 'Demo Days: ${demoDaysController.text.trim().isEmpty ? '0' : demoDaysController.text.trim()}'
                          : 'Validity Days: ${validDaysController.text.trim().isEmpty ? '0' : validDaysController.text.trim()}',
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 15,
                      ),
                    ),
                    if (studentType == 'booked') ...[
                      const SizedBox(height: 8),
                      Text(
                        'Fee Amount: ₹ ${(double.tryParse(feeController.text.trim()) ?? 0).toStringAsFixed(0)}',
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 15,
                        ),
                      ),
                    ],
                    const SizedBox(height: 8),
                    Text(
                      'Next Date / Due Date: $dueDatePreviewText',
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                        color: Color(0xffdc2626),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              SizedBox(
                width: double.infinity,
                height: 58,
                child: ElevatedButton.icon(
                  onPressed: isLoading ? null : saveStudent,
                  icon: isLoading
                      ? const SizedBox(
                    height: 20,
                    width: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                      : const Icon(Icons.save_alt_rounded),
                  label: Text(
                    isLoading ? 'Saving...' : 'Save Seat Booking',
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xff4f46e5),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(22),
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
