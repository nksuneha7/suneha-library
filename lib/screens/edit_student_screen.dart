import 'package:flutter/material.dart';

import '../models/student_model.dart';
import '../services/firestore_service.dart';
import '../services/friendly_error_message.dart';

class EditStudentScreen extends StatefulWidget {
  final StudentModel student;

  const EditStudentScreen({super.key, required this.student});

  @override
  State<EditStudentScreen> createState() => _EditStudentScreenState();
}

class _EditStudentScreenState extends State<EditStudentScreen> {
  final _formKey = GlobalKey<FormState>();

  late TextEditingController studentNameController;
  late TextEditingController fatherNameController;
  late TextEditingController phoneNumberController;
  late TextEditingController homePhoneController;
  late TextEditingController addressController;
  late TextEditingController seatIdController;
  late TextEditingController feeAmountController;
  late TextEditingController validityDaysController;
  late TextEditingController demoDaysController;
  late TextEditingController joinDateController;
  late TextEditingController dueDateController;
  late TextEditingController totalPaidController;

  bool isLoading = false;
  late String studentType;

  @override
  void initState() {
    super.initState();
    studentNameController =
        TextEditingController(text: widget.student.studentName);
    fatherNameController =
        TextEditingController(text: widget.student.fatherName);
    phoneNumberController =
        TextEditingController(text: widget.student.phoneNumber);
    homePhoneController =
        TextEditingController(text: widget.student.homePhone);
    addressController =
        TextEditingController(text: widget.student.address);
    seatIdController =
        TextEditingController(text: widget.student.seatId);
    feeAmountController =
        TextEditingController(text: widget.student.feeAmount.toStringAsFixed(0));
    validityDaysController =
        TextEditingController(text: widget.student.validityDays.toString());
    demoDaysController =
        TextEditingController(text: widget.student.demoDays.toString());
    joinDateController =
        TextEditingController(text: widget.student.joinDate);
    dueDateController =
        TextEditingController(text: widget.student.dueDate);
    totalPaidController =
        TextEditingController(text: widget.student.totalPaid.toStringAsFixed(0));

    studentType = widget.student.studentType;
  }

  @override
  void dispose() {
    studentNameController.dispose();
    fatherNameController.dispose();
    phoneNumberController.dispose();
    homePhoneController.dispose();
    addressController.dispose();
    seatIdController.dispose();
    feeAmountController.dispose();
    validityDaysController.dispose();
    demoDaysController.dispose();
    joinDateController.dispose();
    dueDateController.dispose();
    totalPaidController.dispose();
    super.dispose();
  }

  InputDecoration inputStyle(String label, IconData icon) {
    return InputDecoration(
      labelText: label,
      prefixIcon: Icon(icon, color: const Color(0xff4f46e5)),
      filled: true,
      fillColor: Colors.white,
      contentPadding: const EdgeInsets.symmetric(vertical: 18, horizontal: 14),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: const BorderSide(
          color: Color(0xff4f46e5),
          width: 1.4,
        ),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: const BorderSide(color: Colors.red, width: 1.2),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: const BorderSide(color: Colors.red, width: 1.4),
      ),
    );
  }

  Widget buildFieldCard({required Widget child}) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        gradient: const LinearGradient(
          colors: [
            Color(0xfff8fbff),
            Color(0xffffffff),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x14000000),
            blurRadius: 10,
            offset: Offset(0, 5),
          ),
        ],
      ),
      child: child,
    );
  }

  Future<void> _pickDate(TextEditingController controller) async {
    final now = DateTime.now();
    DateTime initialDate = now;

    final parts = controller.text.trim().split('/');
    if (parts.length == 3) {
      final day = int.tryParse(parts[0]) ?? now.day;
      final month = int.tryParse(parts[1]) ?? now.month;
      final year = int.tryParse(parts[2]) ?? now.year;
      initialDate = DateTime(year, month, day);
    }

    final picked = await showDatePicker(
      context: context,
      initialDate: initialDate,
      firstDate: DateTime(2024),
      lastDate: DateTime(2100),
    );

    if (picked != null) {
      controller.text =
      '${picked.day.toString().padLeft(2, '0')}/'
          '${picked.month.toString().padLeft(2, '0')}/'
          '${picked.year}';
      setState(() {});
    }
  }

  Future<void> updateStudent() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() {
      isLoading = true;
    });

    try {
      final feeAmount = double.tryParse(feeAmountController.text.trim()) ?? 0;
      final totalPaid = double.tryParse(totalPaidController.text.trim()) ?? 0;
      final validityDays = int.tryParse(validityDaysController.text.trim()) ?? 0;
      final demoDays = int.tryParse(demoDaysController.text.trim()) ?? 0;

      final isDemo = studentType.trim().toLowerCase() == 'demo';

      final updatedStudent = widget.student.copyWith(
        studentName: studentNameController.text.trim(),
        fatherName: fatherNameController.text.trim(),
        phoneNumber: phoneNumberController.text.trim(),
        homePhone: homePhoneController.text.trim(),
        address: addressController.text.trim(),
        seatId: seatIdController.text.trim(),
        studentType: studentType.trim(),
        feeAmount: isDemo ? 0 : feeAmount,
        validityDays: isDemo ? 0 : validityDays,
        demoDays: isDemo ? demoDays : 0,
        joinDate: joinDateController.text.trim(),
        dueDate: dueDateController.text.trim(),
        totalPaid: isDemo ? 0 : totalPaid,
        isPending: isDemo ? false : totalPaid < feeAmount,
      );

      await FirestoreService.instance.updateStudent(updatedStudent);

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Student updated successfully'),
          backgroundColor: Colors.green,
        ),
      );
      Navigator.pop(context);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(friendlyErrorMessage(e, fallback: 'Student update failed.')),
          backgroundColor: Colors.red,
        ),
      );
    }

    if (!mounted) return;
    setState(() {
      isLoading = false;
    });
  }

  Widget _buildTypeSelector() {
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

  @override
  Widget build(BuildContext context) {
    final isDemo = studentType.trim().toLowerCase() == 'demo';

    return Scaffold(
      backgroundColor: const Color(0xfff4f7fb),
      appBar: AppBar(
        title: const Text(
          'Edit Student',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        elevation: 0,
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
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [
              Color(0xffeef2ff),
              Color(0xfff8fafc),
              Color(0xffecfeff),
            ],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Form(
            key: _formKey,
            child: Column(
              children: [
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(22),
                    gradient: const LinearGradient(
                      colors: [
                        Color(0xff4f46e5),
                        Color(0xff7c3aed),
                      ],
                    ),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x224f46e5),
                        blurRadius: 16,
                        offset: Offset(0, 8),
                      ),
                    ],
                  ),
                  child: const Row(
                    children: [
                      CircleAvatar(
                        radius: 24,
                        backgroundColor: Colors.white24,
                        child: Icon(
                          Icons.edit_rounded,
                          color: Colors.white,
                          size: 24,
                        ),
                      ),
                      SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          'Update student details',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),

                buildFieldCard(child: _buildTypeSelector()),
                const SizedBox(height: 14),

                buildFieldCard(
                  child: TextFormField(
                    controller: studentNameController,
                    decoration: inputStyle('Student Name', Icons.person),
                    validator: (value) {
                      if (value == null || value.trim().isEmpty) {
                        return 'Enter student name';
                      }
                      return null;
                    },
                  ),
                ),
                const SizedBox(height: 14),

                buildFieldCard(
                  child: TextFormField(
                    controller: fatherNameController,
                    decoration: inputStyle('Father Name', Icons.badge),
                    validator: (value) {
                      if (value == null || value.trim().isEmpty) {
                        return 'Enter father name';
                      }
                      return null;
                    },
                  ),
                ),
                const SizedBox(height: 14),

                buildFieldCard(
                  child: TextFormField(
                    controller: phoneNumberController,
                    keyboardType: TextInputType.phone,
                    decoration: inputStyle('Phone Number', Icons.phone),
                    validator: (value) {
                      if (value == null || value.trim().isEmpty) {
                        return 'Enter phone number';
                      }
                      return null;
                    },
                  ),
                ),
                const SizedBox(height: 14),

                buildFieldCard(
                  child: TextFormField(
                    controller: homePhoneController,
                    keyboardType: TextInputType.phone,
                    decoration: inputStyle(
                      'Home Phone (Optional)',
                      Icons.phone_in_talk,
                    ),
                  ),
                ),
                const SizedBox(height: 14),

                buildFieldCard(
                  child: TextFormField(
                    controller: addressController,
                    maxLines: 2,
                    decoration: inputStyle('Address', Icons.location_on),
                    validator: (value) {
                      if (value == null || value.trim().isEmpty) {
                        return 'Enter address';
                      }
                      return null;
                    },
                  ),
                ),
                const SizedBox(height: 14),

                buildFieldCard(
                  child: TextFormField(
                    controller: seatIdController,
                    decoration: inputStyle('Seat No / Seat ID', Icons.event_seat),
                    validator: (value) {
                      if (value == null || value.trim().isEmpty) {
                        return 'Enter seat number';
                      }
                      return null;
                    },
                  ),
                ),
                const SizedBox(height: 14),

                if (isDemo) ...[
                  buildFieldCard(
                    child: TextFormField(
                      controller: demoDaysController,
                      keyboardType: TextInputType.number,
                      decoration: inputStyle('Demo Days', Icons.timelapse),
                      validator: (value) {
                        if (!isDemo) return null;
                        if (value == null || value.trim().isEmpty) {
                          return 'Enter demo days';
                        }
                        if ((int.tryParse(value.trim()) ?? 0) <= 0) {
                          return 'Valid demo days dalo';
                        }
                        return null;
                      },
                    ),
                  ),
                ] else ...[
                  buildFieldCard(
                    child: TextFormField(
                      controller: feeAmountController,
                      keyboardType: TextInputType.number,
                      decoration: inputStyle('Fee Amount', Icons.currency_rupee),
                      validator: (value) {
                        if (isDemo) return null;
                        if (value == null || value.trim().isEmpty) {
                          return 'Enter fee';
                        }
                        if ((double.tryParse(value.trim()) ?? 0) <= 0) {
                          return 'Valid fee dalo';
                        }
                        return null;
                      },
                    ),
                  ),
                  const SizedBox(height: 14),
                  buildFieldCard(
                    child: TextFormField(
                      controller: validityDaysController,
                      keyboardType: TextInputType.number,
                      decoration: inputStyle('Validity Days', Icons.schedule),
                      validator: (value) {
                        if (isDemo) return null;
                        if (value == null || value.trim().isEmpty) {
                          return 'Enter validity days';
                        }
                        if ((int.tryParse(value.trim()) ?? 0) <= 0) {
                          return 'Valid days dalo';
                        }
                        return null;
                      },
                    ),
                  ),
                  const SizedBox(height: 14),
                  buildFieldCard(
                    child: TextFormField(
                      controller: totalPaidController,
                      keyboardType: TextInputType.number,
                      decoration: inputStyle('Total Paid', Icons.payments),
                      validator: (value) {
                        if (isDemo) return null;
                        if (value == null || value.trim().isEmpty) {
                          return 'Enter total paid';
                        }
                        if ((double.tryParse(value.trim()) ?? 0) < 0) {
                          return 'Valid amount dalo';
                        }
                        return null;
                      },
                    ),
                  ),
                ],
                const SizedBox(height: 14),

                buildFieldCard(
                  child: TextFormField(
                    controller: joinDateController,
                    readOnly: true,
                    onTap: () => _pickDate(joinDateController),
                    decoration: inputStyle('Join Date', Icons.calendar_month),
                    validator: (value) {
                      if (value == null || value.trim().isEmpty) {
                        return 'Enter join date';
                      }
                      return null;
                    },
                  ),
                ),
                const SizedBox(height: 14),

                buildFieldCard(
                  child: TextFormField(
                    controller: dueDateController,
                    readOnly: true,
                    onTap: () => _pickDate(dueDateController),
                    decoration: inputStyle('Due Date', Icons.event_available),
                    validator: (value) {
                      if (value == null || value.trim().isEmpty) {
                        return 'Enter due date';
                      }
                      return null;
                    },
                  ),
                ),
                const SizedBox(height: 22),

                SizedBox(
                  width: double.infinity,
                  height: 54,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xff2563eb),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    onPressed: isLoading ? null : updateStudent,
                    icon: isLoading
                        ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.2,
                        color: Colors.white,
                      ),
                    )
                        : const Icon(Icons.save_rounded, color: Colors.white),
                    label: Text(
                      isLoading ? 'Updating...' : 'Update Student',
                      style: const TextStyle(
                        fontSize: 18,
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                )
              ],
            ),
          ),
        ),
      ),
    );
  }
}
