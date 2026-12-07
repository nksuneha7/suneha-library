import 'dart:async';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../models/student_model.dart';
import '../models/shift_fee_models.dart';
import '../services/friendly_error_message.dart';
import '../services/notification_service.dart';
import '../services/owner_data_change_notifier.dart';
import '../services/person_photo_crop_service.dart';
import '../services/safe_firestore_write_service.dart';
import '../services/seat_assignment_service.dart';
import '../services/trusted_due_date_policy.dart';
import '../services/trusted_time_service.dart';
import '../services/student_photo_service.dart';
import '../services/student_save_timing.dart';
import '../widgets/add_room_dialog.dart';
import '../widgets/available_seat_picker_sheet.dart';
import 'shifts/add_shift_screen.dart';

class StudentAdmissionPrefill {
  const StudentAdmissionPrefill({
    this.studentName = '',
    this.phoneNumber = '',
    this.fatherName = '',
    this.address = '',
    this.gender = '',
    this.photoUrl = '',
    this.preferredShiftId = '',
    this.preferredShiftHint = '',
    this.preferredRoomId = '',
    this.preferredRoomName = '',
    this.preferredSeatDocId = '',
    this.preferredSeatNumber = '',
  });

  final String studentName;
  final String phoneNumber;
  final String fatherName;
  final String address;
  final String gender;
  final String photoUrl;
  final String preferredShiftId;
  final String preferredShiftHint;
  final String preferredRoomId;
  final String preferredRoomName;
  final String preferredSeatDocId;
  final String preferredSeatNumber;
}

class AddStudentScreen extends StatefulWidget {
  final StudentModel? student;
  final StudentAdmissionPrefill? prefill;
  final bool returnCreatedStudentId;

  const AddStudentScreen({
    super.key,
    this.student,
    this.prefill,
    this.returnCreatedStudentId = false,
  });

  @override
  State<AddStudentScreen> createState() => _AddStudentScreenState();
}

class _AddStudentScreenState extends State<AddStudentScreen> {
  final _formKey = GlobalKey<FormState>();

  final studentNameController = TextEditingController();
  final fatherNameController = TextEditingController();
  final phoneNumberController = TextEditingController();
  final homePhoneController = TextEditingController();
  final addressController = TextEditingController();
  final seatIdController = TextEditingController();
  final feeAmountController = TextEditingController();
  final initialPaidController = TextEditingController();
  final validityDaysController = TextEditingController(text: '30');

  final studentNameFocus = FocusNode();
  final fatherNameFocus = FocusNode();
  final phoneFocus = FocusNode();
  final homePhoneFocus = FocusNode();
  final addressFocus = FocusNode();
  final feeFocus = FocusNode();
  final validityFocus = FocusNode();

  File? selectedPhotoFile;
  int _photoPrepGeneration = 0;
  File? _preparedPhotoSource;
  File? _preparedPhotoFile;
  Future<File>? _preparedPhotoFuture;
  String uploadedPhotoUrl = '';
  bool isPhotoUploading = false;
  bool isLoading = false;

  int currentStep = 1;

  String selectedGender = 'Male';
  String selectedStudentType = 'Seat Booked';
  String selectedFeeStatus = 'Pending';

  DateTime joinDate = DateTime.now();
  bool _joinDateChosenByUser = false;

  String? selectedRoomId;
  String? selectedRoomName;
  String? selectedSeatDocId;
  int? selectedSheetNo;

  String? selectedShiftId;
  String? selectedShiftName;
  String? selectedShiftStartTime;
  String? selectedShiftEndTime;
  double? selectedShiftDefaultMonthlyFee;
  int? selectedShiftDefaultBillingCycleDays;

  List<QueryDocumentSnapshot<Map<String, dynamic>>> shiftDocs = [];
  bool isShiftLoading = false;
  String? shiftLoadError;

  bool? hasRooms;
  bool isRoomCheckLoading = false;

  bool get isEditMode => widget.student != null;

  String get uid => FirebaseAuth.instance.currentUser!.uid;

  DocumentReference<Map<String, dynamic>> get libraryDoc =>
      FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .collection('libraries')
          .doc('default_library');

  CollectionReference<Map<String, dynamic>> get roomsRef =>
      libraryDoc.collection('rooms');

  CollectionReference<Map<String, dynamic>> get seatsRef =>
      libraryDoc.collection('seats');

  CollectionReference<Map<String, dynamic>> get studentsRef =>
      libraryDoc.collection('students');

  CollectionReference<Map<String, dynamic>> get shiftsRef =>
      libraryDoc.collection('shifts');

  CollectionReference<Map<String, dynamic>> get deletedRecordsRef =>
      libraryDoc.collection('deleted_records');

  CollectionReference<Map<String, dynamic>> get activityLogsRef =>
      libraryDoc.collection('activity_logs');

  CollectionReference<Map<String, dynamic>> get feeTransactionsRef =>
      libraryDoc.collection('fee_transactions');

  DocumentReference<Map<String, dynamic>> get dashboardStatsDoc =>
      libraryDoc.collection('dashboard_stats').doc('current');

  Future<void> loadShiftsOnce() async {
    if (isShiftLoading) return;

    setState(() {
      isShiftLoading = true;
      shiftLoadError = null;
    });

    try {
      final snap = await shiftsRef.where('isActive', isEqualTo: true).get(
            const GetOptions(source: Source.serverAndCache),
          );

      if (!mounted) return;

      final docs = snap.docs.toList(growable: true);
      docs.sort((a, b) {
        final aTime = a.data()['createdAt'];
        final bTime = b.data()['createdAt'];
        if (aTime is Timestamp && bTime is Timestamp) {
          return bTime.compareTo(aTime);
        }
        return (a.data()['shiftName'] ?? '')
            .toString()
            .compareTo((b.data()['shiftName'] ?? '').toString());
      });

      setState(() {
        shiftDocs = docs;
        if (selectedShiftId == null &&
            !isEditMode &&
            widget.prefill != null &&
            (widget.prefill!.preferredShiftId.trim().isNotEmpty ||
                widget.prefill!.preferredShiftHint.trim().isNotEmpty)) {
          final prefShiftId = widget.prefill!.preferredShiftId.trim();
          final hint = widget.prefill!.preferredShiftHint
              .split(':')
              .first
              .trim()
              .toLowerCase();
          for (final candidate in docs) {
            final cData = candidate.data();
            final sName = (cData['shiftName'] ?? '').toString().trim();
            if ((prefShiftId.isNotEmpty && candidate.id == prefShiftId) ||
                sName.toLowerCase() == hint ||
                (hint.isNotEmpty && sName.toLowerCase().contains(hint))) {
              final defaults = ShiftFeeDefaults.fromMap(cData);
              selectedShiftId = candidate.id;
              selectedShiftName = sName;
              selectedShiftStartTime = (cData['startTime'] ?? '').toString();
              selectedShiftEndTime = (cData['endTime'] ?? '').toString();
              selectedShiftDefaultMonthlyFee = defaults.monthlyFee;
              selectedShiftDefaultBillingCycleDays = defaults.billingCycleDays;
              if (defaults.monthlyFee != null &&
                  feeAmountController.text.trim().isEmpty) {
                feeAmountController.text =
                    formatShiftFeeInput(defaults.monthlyFee!);
              }
              if (defaults.billingCycleDays != null) {
                validityDaysController.text =
                    defaults.billingCycleDays.toString();
              }
              break;
            }
          }
        }
        for (final candidate in docs) {
          if (candidate.id != selectedShiftId) continue;
          final defaults = ShiftFeeDefaults.fromMap(candidate.data());
          selectedShiftDefaultMonthlyFee = defaults.monthlyFee;
          selectedShiftDefaultBillingCycleDays = defaults.billingCycleDays;
          break;
        }
        isShiftLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        shiftLoadError =
            friendlyErrorMessage(e, fallback: 'Failed to load shifts.');
        isShiftLoading = false;
      });
    }
  }

  Future<void> loadRoomsOnce() async {
    if (isRoomCheckLoading) return;

    setState(() => isRoomCheckLoading = true);

    try {
      final snap = await roomsRef.limit(1).get(
            const GetOptions(source: Source.serverAndCache),
          );
      if (!mounted) return;
      setState(() {
        hasRooms = snap.docs.isNotEmpty;
        isRoomCheckLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => isRoomCheckLoading = false);
    }
  }

  Future<void> _recordCreatedRoom(
    CreatedRoomResult created, {
    bool showSnackBar = true,
  }) async {
    if (mounted) {
      setState(() => hasRooms = true);
    }

    if (created.roomId.isNotEmpty) {
      try {
        await _logActivity(
          action: 'create',
          module: 'rooms',
          recordId: created.roomId,
          data: created.toActivityData(),
        );
      } catch (_) {}
    }

    if (showSnackBar && mounted) {
      showMsg(created.successMessage);
    }
  }

  Future<void> _createRoomFromStep2() async {
    final created = await showAddRoomDialog(context);
    if (!mounted || created == null) return;
    await _recordCreatedRoom(created, showSnackBar: true);
  }

  @override
  void initState() {
    super.initState();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      loadShiftsOnce();
      loadRoomsOnce();
    });

    final student = widget.student;
    if (student != null) {
      studentNameController.text = student.studentName;
      fatherNameController.text = student.fatherName;
      phoneNumberController.text = student.phoneNumber;
      homePhoneController.text = student.homePhone;
      addressController.text = student.address;
      seatIdController.text = student.seatId;
      feeAmountController.text = student.feeAmount.toStringAsFixed(0);
      initialPaidController.text = student.totalPaid.toStringAsFixed(0);
      validityDaysController.text = student.validityDays.toString();
      selectedGender = student.gender.isEmpty ? 'Male' : student.gender;
      selectedStudentType =
          student.studentType.toLowerCase() == 'demo' ? 'Demo' : 'Seat Booked';
      selectedFeeStatus = student.isPending ? 'Pending' : 'Paid';
      selectedRoomId = student.roomId.isEmpty ? null : student.roomId;
      selectedRoomName = student.roomName.isEmpty ? null : student.roomName;
      selectedSheetNo = student.sheetNo <= 0 ? null : student.sheetNo;
      if (student.seatDocId.isNotEmpty) {
        selectedSeatDocId = student.seatDocId;
      } else if (selectedRoomId != null && selectedSheetNo != null) {
        selectedSeatDocId = '${selectedRoomId!}_$selectedSheetNo';
      }
      uploadedPhotoUrl = student.photoUrl;
      final storedJoinDate = _parseDateText(student.joinDate);
      if (storedJoinDate != null) {
        joinDate = storedJoinDate;
        _joinDateChosenByUser = true;
      }

      WidgetsBinding.instance.addPostFrameCallback((_) {
        _loadExistingShiftForEdit(student.id);
      });
    } else if (widget.prefill != null) {
      final p = widget.prefill!;
      studentNameController.text = p.studentName.trim();
      phoneNumberController.text = p.phoneNumber.trim();
      fatherNameController.text = p.fatherName.trim();
      addressController.text = p.address.trim();
      if (p.gender.trim() == 'Female' || p.gender.trim() == 'Male') {
        selectedGender = p.gender.trim();
      }
      if (p.photoUrl.trim().isNotEmpty) {
        uploadedPhotoUrl = p.photoUrl.trim();
      }
      if (p.preferredRoomId.trim().isNotEmpty) {
        selectedRoomId = p.preferredRoomId.trim();
        selectedRoomName = p.preferredRoomName.trim().isEmpty
            ? null
            : p.preferredRoomName.trim();
      }
      if (p.preferredSeatDocId.trim().isNotEmpty) {
        selectedSeatDocId = p.preferredSeatDocId.trim();
        final rLabel = p.preferredRoomName.trim();
        final sLabel = p.preferredSeatNumber.trim();
        seatIdController.text = rLabel.isNotEmpty && sLabel.isNotEmpty
            ? '$rLabel - $sLabel'
            : sLabel;
      }
    }
  }

  Future<void> _loadExistingShiftForEdit(String studentId) async {
    try {
      final doc = await studentsRef.doc(studentId).get();
      if (!mounted || !doc.exists) return;

      final data = doc.data() ?? {};
      final shiftId = (data['shiftId'] ?? '').toString();
      final shiftName = (data['shiftName'] ?? '').toString();

      if (shiftId.isEmpty) return;

      setState(() {
        selectedShiftId = shiftId;
        selectedShiftName = shiftName.isEmpty ? null : shiftName;
        selectedShiftStartTime = (data['shiftStartTime'] ?? '').toString();
        selectedShiftEndTime = (data['shiftEndTime'] ?? '').toString();
        for (final candidate in shiftDocs) {
          if (candidate.id != shiftId) continue;
          final defaults = ShiftFeeDefaults.fromMap(candidate.data());
          selectedShiftDefaultMonthlyFee = defaults.monthlyFee;
          selectedShiftDefaultBillingCycleDays = defaults.billingCycleDays;
          break;
        }
      });
    } catch (_) {}
  }

  @override
  void dispose() {
    _discardPreparedPhoto();
    studentNameController.dispose();
    fatherNameController.dispose();
    phoneNumberController.dispose();
    homePhoneController.dispose();
    addressController.dispose();
    seatIdController.dispose();
    initialPaidController.dispose();
    feeAmountController.dispose();
    validityDaysController.dispose();

    studentNameFocus.dispose();
    fatherNameFocus.dispose();
    phoneFocus.dispose();
    homePhoneFocus.dispose();
    addressFocus.dispose();
    feeFocus.dispose();
    validityFocus.dispose();

    super.dispose();
  }

  String _dateText(DateTime date) {
    return '${date.day.toString().padLeft(2, '0')}/'
        '${date.month.toString().padLeft(2, '0')}/'
        '${date.year}';
  }

  DateTime? _parseDateText(String value) {
    final parts = value.trim().split('/');
    if (parts.length != 3) return null;
    final day = int.tryParse(parts[0]);
    final month = int.tryParse(parts[1]);
    final year = int.tryParse(parts[2]);
    if (day == null || month == null || year == null) return null;
    return DateTime(year, month, day);
  }

  int _toInt(dynamic value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '') ?? 0;
  }

  double _toDouble(dynamic value) {
    if (value is double) return value;
    if (value is num) return value.toDouble();
    return double.tryParse(value?.toString() ?? '') ?? 0;
  }

  int get feeAmount => int.tryParse(feeAmountController.text.trim()) ?? 0;

  int get initialPaidAmount {
    final value = int.tryParse(initialPaidController.text.trim()) ?? 0;

    if (value < 0) return 0;

    if (value > feeAmount) return feeAmount;

    return value;
  }

  int get validityDays {
    final days = int.tryParse(validityDaysController.text.trim()) ?? 30;
    return days <= 0 ? 30 : days;
  }

  String get resolvedFeeMode {
    return resolveStudentFeeMode(
      studentFeeAmount: feeAmount.toDouble(),
      shiftDefaultMonthlyFee:
          isSeatBookedStudent ? selectedShiftDefaultMonthlyFee : null,
    );
  }

  DateTime get nextDueDate {
    final cycleDays = validityDays <= 0 ? 30 : validityDays;

    final cleanJoinDate = DateTime(
      joinDate.year,
      joinDate.month,
      joinDate.day,
    );

    return cleanJoinDate.add(Duration(days: cycleDays));
  }

  double get dailyFee {
    if (feeAmount <= 0) return 0;
    return feeAmount / validityDays;
  }

  int get overdueDays {
    final trustedNow = TrustedTimeService.instance.nowUtc;
    if (trustedNow == null) return 0;
    return overdueDaysAt(
      dueDate: nextDueDate,
      trustedNowUtc: trustedNow,
    );
  }

  int get currentTotalPending {
    if (selectedStudentType == 'Demo') return 0;

    final pending = feeAmount - initialPaidAmount;
    return pending < 0 ? 0 : pending;
  }

  bool get isSeatBookedStudent => selectedStudentType == 'Seat Booked';

  bool get isFeePaid => currentTotalPending <= 0;

  bool get isPartialPaid => initialPaidAmount > 0 && currentTotalPending > 0;

  String? requiredValidator(String? value, String message) {
    if (value == null || value.trim().isEmpty) return message;
    return null;
  }

  String? phoneValidator(String? value, {required bool requiredField}) {
    final text = value?.trim() ?? '';
    if (text.isEmpty) return requiredField ? 'Phone number is required' : null;
    if (text.length < 10) return 'Enter valid phone number';
    return null;
  }

  void showMsg(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  void nextField(FocusNode node) {
    FocusScope.of(context).requestFocus(node);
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
        borderRadius: BorderRadius.circular(24),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(24),
        borderSide: const BorderSide(color: Color(0xff7c3aed), width: 1.8),
      ),
    );
  }

  Widget fieldBox({required Widget child}) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        boxShadow: const [
          BoxShadow(
            color: Color(0x204f46e5),
            blurRadius: 18,
            offset: Offset(0, 10),
          ),
        ],
      ),
      child: child,
    );
  }

  Future<void> _logActivity({
    required String action,
    required String module,
    String? recordId,
    Map<String, dynamic>? data,
  }) async {
    final logRef = activityLogsRef.doc();
    await SafeFirestoreWriteService.instance.create(logRef, {
      'id': logRef.id,
      'action': action,
      'module': module,
      'recordId': recordId,
      'data': data ?? {},
      'ownerUid': uid,
      'libraryId': 'default_library',
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  void _startPhotoPreparation(File source) {
    _discardPreparedPhoto();
    final generation = ++_photoPrepGeneration;
    _preparedPhotoSource = source;

    final future = StudentPhotoService.instance.prepareForUpload(source).then(
      (prepared) {
        if (!mounted || generation != _photoPrepGeneration) {
          if (prepared.path != source.path) {
            unawaited(_deleteTempFileIfNeeded(prepared));
          }
          return prepared;
        }
        _preparedPhotoFile = prepared;
        return prepared;
      },
    );

    unawaited(
      future.then<void>(
        (_) {},
        onError: (_) {
          if (generation == _photoPrepGeneration &&
              identical(_preparedPhotoFuture, future)) {
            _preparedPhotoFuture = null;
            _preparedPhotoSource = null;
          }
        },
      ),
    );
    _preparedPhotoFuture = future;
  }

  void _discardPreparedPhoto({bool deleteFile = true}) {
    _photoPrepGeneration++;
    _preparedPhotoSource = null;
    _preparedPhotoFuture = null;
    final cached = _preparedPhotoFile;
    _preparedPhotoFile = null;
    if (deleteFile &&
        cached != null &&
        cached.path != selectedPhotoFile?.path) {
      unawaited(_deleteTempFileIfNeeded(cached));
    }
  }

  Future<void> _deleteTempFileIfNeeded(File file) async {
    try {
      if (await file.exists()) {
        await file.delete();
      }
    } catch (_) {}
  }

  Future<void> pickPhoto(ImageSource source) async {
    try {
      final cropped = await PersonPhotoCropService.instance.pickAndCrop(
        context: context,
        source: source,
        maxOutputSize: 1600,
        outputQuality: 95,
      );

      if (cropped == null) return;

      setState(() {
        selectedPhotoFile = cropped;
        isPhotoUploading = false;
      });
      // Compress in the background while the user fills the remaining fields.
      _startPhotoPreparation(cropped);

      showMsg('Photo selected.');
    } catch (e) {
      if (!mounted) return;
      setState(() => isPhotoUploading = false);
      showMsg(friendlyErrorMessage(e, fallback: 'Photo selection failed.'));
    }
  }

  Future<String> uploadPhotoIfSelected(String studentId) async {
    final sourceFile = selectedPhotoFile;
    if (sourceFile == null) {
      return uploadedPhotoUrl;
    }

    File? optimizedPhoto;
    final preparedFuture = _preparedPhotoSource?.path == sourceFile.path
        ? _preparedPhotoFuture
        : null;
    // Consume the one-shot prepared cache so repeated retries start cleanly if needed.
    _preparedPhotoSource = null;
    _preparedPhotoFuture = null;
    _preparedPhotoFile = null;

    try {
      setState(() {
        isPhotoUploading = true;
      });

      optimizedPhoto = preparedFuture != null
          ? await preparedFuture
          : await StudentPhotoService.instance.prepareForUpload(sourceFile);

      final fileName = 'profile_${DateTime.now().millisecondsSinceEpoch}.jpg';

      final ref = FirebaseStorage.instance
          .ref()
          .child('users')
          .child(uid)
          .child('libraries')
          .child('default_library')
          .child('students')
          .child(studentId)
          .child('profile')
          .child(fileName);

      await ref.putFile(
        optimizedPhoto,
        SettableMetadata(
          contentType: 'image/jpeg',
        ),
      );

      final url = await ref.getDownloadURL();

      if (mounted) {
        setState(() {
          uploadedPhotoUrl = url;
          isPhotoUploading = false;
        });
      }

      return url;
    } catch (e) {
      if (mounted) {
        setState(() {
          isPhotoUploading = false;
        });

        showMsg(
          'Photo optimize/upload failed. Existing photo kept.',
        );
      }

      // Edit mode me upload fail ho to purani photo remove nahi hogi.
      return uploadedPhotoUrl;
    } finally {
      if (optimizedPhoto != null && optimizedPhoto.path != sourceFile.path) {
        await _deleteTempFileIfNeeded(optimizedPhoto);
      }
    }
  }

  Future<void> _deleteOldStudentPhoto(String oldPhotoUrl) async {
    final url = oldPhotoUrl.trim();

    if (url.isEmpty) return;

    try {
      final oldRef = FirebaseStorage.instance.refFromURL(url);
      await oldRef.delete();
    } catch (e) {
      // Old photo cleanup fail hone se student save fail nahi hoga.
      debugPrint('Old student photo delete failed: $e');
    }
  }

  void showPhotoOptions() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (_) {
        return Container(
          padding: const EdgeInsets.all(18),
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 55,
                height: 5,
                decoration: BoxDecoration(
                  color: const Color(0xffc7d2fe),
                  borderRadius: BorderRadius.circular(50),
                ),
              ),
              const SizedBox(height: 18),
              const Text(
                'Add Student Photo',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w900,
                  color: Color(0xff111827),
                ),
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: () {
                        Navigator.pop(context);
                        pickPhoto(ImageSource.camera);
                      },
                      icon: const Icon(Icons.camera_alt_rounded),
                      label: const Text('Camera'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xff4f46e5),
                        foregroundColor: Colors.white,
                        minimumSize: const Size.fromHeight(54),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(18),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: () {
                        Navigator.pop(context);
                        pickPhoto(ImageSource.gallery);
                      },
                      icon: const Icon(Icons.photo_library_rounded),
                      label: const Text('Gallery'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xff7c3aed),
                        foregroundColor: Colors.white,
                        minimumSize: const Size.fromHeight(54),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(18),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              if (selectedPhotoFile != null || uploadedPhotoUrl.isNotEmpty) ...[
                const SizedBox(height: 12),
                TextButton.icon(
                  onPressed: () {
                    setState(() {
                      selectedPhotoFile = null;
                      uploadedPhotoUrl = '';
                      _discardPreparedPhoto();
                    });
                    Navigator.pop(context);
                  },
                  icon: const Icon(Icons.delete_outline_rounded),
                  label: const Text('Remove Photo'),
                ),
              ],
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );
  }

  void goNext() {
    FocusScope.of(context).unfocus();

    if (isPhotoUploading) {
      showMsg('Please wait. Photo is uploading.');
      return;
    }

    if (currentStep == 1) {
      if (!_formKey.currentState!.validate()) return;
      setState(() => currentStep = 2);
      return;
    }

    if (currentStep == 2) {
      if (isSeatBookedStudent && selectedSeatDocId == null) {
        showMsg('Please choose an available seat.');
        return;
      }

      if (isSeatBookedStudent && selectedShiftId == null) {
        showMsg('Please assign a shift.');
        return;
      }

      if (isSeatBookedStudent && feeAmount <= 0) {
        showMsg('Please enter monthly fee.');
        return;
      }

      if (validityDaysController.text.trim().isEmpty) {
        showMsg('Please enter validity days.');
        return;
      }

      setState(() => currentStep = 3);
      return;
    }

    saveStudent();
  }

  void goBack() {
    FocusScope.of(context).unfocus();

    if (currentStep > 1) {
      setState(() => currentStep--);
      return;
    }

    Navigator.pop(context, true);
  }

  Future<void> chooseAvailableSheet() async {
    if (selectedShiftId == null) {
      showMsg('Please select a Shift before choosing a Seat.');
      return;
    }
    final shiftId = selectedShiftId!;
    final excludeAssignmentId = isEditMode
        ? (widget.student?.shiftId.isNotEmpty == true &&
                widget.student?.seatDocId.isNotEmpty == true
            ? '${widget.student!.shiftId}__${widget.student!.seatDocId}'
            : '')
        : '';

    final selectedSeat = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => AvailableSeatPickerSheet(
        loadAvailableSeats: () =>
            SeatAssignmentService().availableSeatsForShift(
          ownerUid: uid,
          libraryId: 'default_library',
          shiftId: shiftId,
          excludeAssignmentId: excludeAssignmentId,
        ),
        onAddRoom: (sheetContext) async {
          final created = await showAddRoomDialog(sheetContext);
          if (created != null) {
            await _recordCreatedRoom(created, showSnackBar: false);
          }
          return created;
        },
      ),
    );

    if (!mounted || selectedSeat == null) return;

    final roomName = selectedSeat['roomName']?.toString() ?? 'Room';
    final seatNo = _toInt(selectedSeat['seatNo'] ?? selectedSeat['sheetNo']);
    setState(() {
      hasRooms = true;
      selectedRoomId = selectedSeat['roomId']?.toString();
      selectedRoomName = roomName;
      selectedSeatDocId = selectedSeat['seatDocId']?.toString();
      selectedSheetNo = seatNo;
      seatIdController.text =
          '$roomName - S-${seatNo.toString().padLeft(2, '0')}';
    });
  }

  void resetForm() {
    studentNameController.clear();
    fatherNameController.clear();
    phoneNumberController.clear();
    homePhoneController.clear();
    addressController.clear();
    seatIdController.clear();
    feeAmountController.clear();

    validityDaysController.text = '30';
    initialPaidController.clear();

    selectedPhotoFile = null;
    uploadedPhotoUrl = '';
    isPhotoUploading = false;
    _discardPreparedPhoto();

    currentStep = 1;
    selectedGender = 'Male';
    selectedStudentType = 'Seat Booked';
    selectedFeeStatus = 'Pending';
    selectedShiftDefaultMonthlyFee = null;
    selectedShiftDefaultBillingCycleDays = null;
    joinDate = DateTime.now();
    _joinDateChosenByUser = false;
  }

  Map<String, dynamic> _studentData({
    required String studentId,
    required String finalPhotoUrl,
    required DateTime trustedNowUtc,
  }) {
    final paidAmount = initialPaidAmount;
    final pendingAmount = currentTotalPending;

    return {
      'id': studentId,
      'ownerUid': uid,
      'libraryId': 'default_library',
      'studentName': studentNameController.text.trim(),
      'studentNameLower': studentNameController.text.trim().toLowerCase(),
      'fatherName': fatherNameController.text.trim(),
      'gender': selectedGender,
      'photoUrl': finalPhotoUrl,
      'phoneNumber': phoneNumberController.text.trim(),
      'phoneNumberSearch': phoneNumberController.text.trim(),
      'mobile': phoneNumberController.text.trim(),
      'homePhone': homePhoneController.text.trim(),
      'address': addressController.text.trim(),
      'seatId': seatIdController.text.trim(),
      'seatIdLower': seatIdController.text.trim().toLowerCase(),
      'roomId': selectedRoomId ?? '',
      'roomName': selectedRoomName ?? '',
      'seatDocId': selectedSeatDocId ?? '',
      'sheetNo': selectedSheetNo ?? 0,
      'shiftId': selectedShiftId ?? '',
      'shiftName': selectedShiftName ?? '',
      'shiftStartTime': selectedShiftStartTime ?? '',
      'shiftEndTime': selectedShiftEndTime ?? '',
      'studentType': selectedStudentType,
      'status': selectedStudentType == 'Demo' ? 'demo' : 'booked',
      'feeStatus': isFeePaid ? 'paid' : 'pending',
      'feeAmount': feeAmount.toDouble(),
      'currentCycleFee': feeAmount.toDouble(),
      if (isSeatBookedStudent) 'feeMode': resolvedFeeMode,
      'paidFee': paidAmount.toDouble(),
      'totalPaid': paidAmount.toDouble(),
      'pendingFee': pendingAmount.toDouble(),
      'totalPending': pendingAmount.toDouble(),
      'dailyFee': double.parse(dailyFee.toStringAsFixed(2)),
      'overdueDays': overdueDaysAt(
        dueDate: nextDueDate,
        trustedNowUtc: trustedNowUtc,
      ),
      'validityDays': validityDays,
      'joinDate': Timestamp.fromDate(joinDate),
      'joinDateText': _dateText(joinDate),
      'dueDate': _dateText(nextDueDate),
      'nextDueDate': Timestamp.fromDate(nextDueDate),
      'isPending': pendingAmount > 0,
      'isDeleted': false,
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    };
  }

  String _seatStatusFromForm() => isFeePaid ? 'paid' : 'pending';

  Future<void> saveStudent() async {
    if (isLoading) return;

    if (isSeatBookedStudent && selectedSeatDocId == null) {
      showMsg('Please choose an available seat.');
      return;
    }

    if (isSeatBookedStudent && selectedShiftId == null) {
      showMsg('Please assign a shift.');
      return;
    }

    setState(() => isLoading = true);

    final timing = StudentSaveTiming();
    try {
      final trustedNow = await timing.measure(
        'trusted_time',
        TrustedTimeService.instance.requireFreshUtc,
      );
      if (!isEditMode && !_joinDateChosenByUser) {
        joinDate = trustedNow;
      }
      final studentDoc =
          isEditMode ? studentsRef.doc(widget.student!.id) : studentsRef.doc();

      final oldStudentSnap = isEditMode ? await studentDoc.get() : null;
      final oldStudentData = oldStudentSnap?.data() ?? {};

      final oldSeatDocId = oldStudentData['seatDocId']?.toString() ??
          (isEditMode ? widget.student!.seatId : '');
      final oldRoomId = oldStudentData['roomId']?.toString() ??
          (isEditMode ? widget.student!.roomId : '');
      final oldFeeAmount = _toDouble(oldStudentData['feeAmount']);
      final oldPending = _toDouble(oldStudentData['pendingFee']);
      final oldStudentType = oldStudentData['studentType']?.toString() ??
          (isEditMode ? widget.student!.studentType : '');
      final oldShiftId = oldStudentData['shiftId']?.toString() ?? '';
      final oldWasBooked = oldStudentType.toLowerCase() != 'demo' &&
          (oldSeatDocId.isNotEmpty || oldRoomId.isNotEmpty);

      final newHasSeat = isSeatBookedStudent && selectedSeatDocId != null;
      final newSeatStatus = newHasSeat
          ? isEditMode
              ? oldPending > 0
                  ? 'pending'
                  : 'paid'
              : _seatStatusFromForm()
          : 'empty';

      final previousPhotoUrl = isEditMode ? uploadedPhotoUrl.trim() : '';
      final hasNewPhotoSelected = selectedPhotoFile != null;

      final finalPhotoUrl = await timing.measure(
        'photo_upload',
        () => uploadPhotoIfSelected(studentDoc.id),
      );
      if (!mounted) return;

      final data = _studentData(
        studentId: studentDoc.id,
        finalPhotoUrl: finalPhotoUrl,
        trustedNowUtc: trustedNow,
      );

      if (isEditMode) {
        const protectedCurrentCycleFields = <String>[
          'currentCycleFee',
          'pendingFee',
          'pendingAmount',
          'totalPending',
          'nextDueDate',
          'dueDate',
          'dueDateKey',
          'validityDays',
          'paidFee',
          'totalPaid',
          'initialPaid',
          'advanceBalance',
          'walletBalance',
          'feeStatus',
          'isPending',
          'lastBillingCycleKey',
          'lastCycleFeeAdded',
          'lastWalletAdjusted',
          'lastBillingProcessedAt',
        ];
        for (final field in protectedCurrentCycleFields) {
          if (oldStudentData.containsKey(field)) {
            data[field] = oldStudentData[field];
          } else {
            data.remove(field);
          }
        }
        data.remove('createdAt');
      }
      final assignment = newHasSeat
          ? SeatAssignmentDraft(
              seatId: selectedSeatDocId!,
              shiftId: selectedShiftId!,
            )
          : null;
      final assignmentService = SeatAssignmentService();

      if (!isEditMode) {
        final feeDoc = initialPaidAmount > 0 ? feeTransactionsRef.doc() : null;
        await assignmentService.createStudentWithEntitlement(
          ownerUid: uid,
          libraryId: 'default_library',
          studentRef: studentDoc,
          studentData: data,
          assignment: assignment,
          writeExistingBusinessData: (transaction, context) {
            transaction.set(
              dashboardStatsDoc,
              {
                'studentCount': FieldValue.increment(1),
                'totalStudents': FieldValue.increment(1),
                'activeStudents':
                    FieldValue.increment(isSeatBookedStudent ? 1 : 0),
                'availableSeats': FieldValue.increment(
                  context.physicalSeatBecameOccupied ? -1 : 0,
                ),
                'totalFee':
                    FieldValue.increment(isSeatBookedStudent ? feeAmount : 0),
                'pending': FieldValue.increment(currentTotalPending),
                'revenue': FieldValue.increment(initialPaidAmount),
                'earning': FieldValue.increment(initialPaidAmount),
                'updatedAt': FieldValue.serverTimestamp(),
              },
              SetOptions(merge: true),
            );
            final roomId = (context.studentData['roomId'] ?? '').toString();
            if (context.physicalSeatBecameOccupied && roomId.isNotEmpty) {
              transaction.set(
                roomsRef.doc(roomId),
                {
                  'occupiedSeats': FieldValue.increment(1),
                  'vacantSeats': FieldValue.increment(-1),
                  if (newSeatStatus == 'pending')
                    'pendingSeats': FieldValue.increment(1),
                  'updatedAt': FieldValue.serverTimestamp(),
                },
                SetOptions(merge: true),
              );
            }
            if (selectedShiftId != null) {
              transaction.set(
                shiftsRef.doc(selectedShiftId),
                {
                  'studentsCount': FieldValue.increment(1),
                  'updatedAt': FieldValue.serverTimestamp(),
                },
                SetOptions(merge: true),
              );
            }
            if (feeDoc != null) {
              transaction.set(feeDoc, {
                'id': feeDoc.id,
                'ownerUid': uid,
                'libraryId': 'default_library',
                'studentId': studentDoc.id,
                'studentCode': context.code.code,
                'studentName': studentNameController.text.trim(),
                'fatherName': fatherNameController.text.trim(),
                'phoneNumber': phoneNumberController.text.trim(),
                'seatId': seatIdController.text.trim(),
                'studentType': selectedStudentType,
                'amount': initialPaidAmount.toDouble(),
                'feeAmount': feeAmount.toDouble(),
                'paymentStatus': isFeePaid ? 'full' : 'partial',
                'remainingPending': currentTotalPending.toDouble(),
                'validityDays': validityDays,
                'beforeDueDate': _dateText(joinDate),
                'nextDueDate': _dateText(nextDueDate),
                'paymentDate': trustedNow.toIso8601String(),
                'createdAt': FieldValue.serverTimestamp(),
              });
            }
          },
        );
      } else {
        final activeDelta =
            (isSeatBookedStudent ? 1 : 0) - (oldWasBooked ? 1 : 0);
        final totalFeeDelta = (isSeatBookedStudent ? feeAmount.toDouble() : 0) -
            (oldWasBooked ? oldFeeAmount : 0);
        final newShiftId = isSeatBookedStudent ? (selectedShiftId ?? '') : '';
        await assignmentService.changeStudentAssignment(
          ownerUid: uid,
          libraryId: 'default_library',
          studentId: studentDoc.id,
          newAssignment: assignment,
          studentAssignmentPatch: data,
          writeExistingBusinessData: (transaction, context) {
            final availableDelta = (context.oldSeatBecameVacant ? 1 : 0) -
                (context.newSeatBecameOccupied ? 1 : 0);
            transaction.set(
              dashboardStatsDoc,
              {
                if (activeDelta != 0)
                  'activeStudents': FieldValue.increment(activeDelta),
                if (availableDelta != 0)
                  'availableSeats': FieldValue.increment(availableDelta),
                if (totalFeeDelta != 0)
                  'totalFee': FieldValue.increment(totalFeeDelta),
                'updatedAt': FieldValue.serverTimestamp(),
              },
              SetOptions(merge: true),
            );
            if (context.oldSeatBecameVacant && context.oldRoomId.isNotEmpty) {
              transaction.set(
                roomsRef.doc(context.oldRoomId),
                {
                  'occupiedSeats': FieldValue.increment(-1),
                  'vacantSeats': FieldValue.increment(1),
                  'updatedAt': FieldValue.serverTimestamp(),
                },
                SetOptions(merge: true),
              );
            }
            if (context.newSeatBecameOccupied && context.newRoomId.isNotEmpty) {
              transaction.set(
                roomsRef.doc(context.newRoomId),
                {
                  'occupiedSeats': FieldValue.increment(1),
                  'vacantSeats': FieldValue.increment(-1),
                  'updatedAt': FieldValue.serverTimestamp(),
                },
                SetOptions(merge: true),
              );
            }
            if (oldShiftId != newShiftId) {
              if (oldShiftId.isNotEmpty) {
                transaction.set(
                  shiftsRef.doc(oldShiftId),
                  {
                    'studentsCount': FieldValue.increment(-1),
                    'updatedAt': FieldValue.serverTimestamp(),
                  },
                  SetOptions(merge: true),
                );
              }
              if (newShiftId.isNotEmpty) {
                transaction.set(
                  shiftsRef.doc(newShiftId),
                  {
                    'studentsCount': FieldValue.increment(1),
                    'updatedAt': FieldValue.serverTimestamp(),
                  },
                  SetOptions(merge: true),
                );
              }
            }
          },
        );
      }

      if (isEditMode &&
          hasNewPhotoSelected &&
          previousPhotoUrl.isNotEmpty &&
          finalPhotoUrl.isNotEmpty &&
          finalPhotoUrl != previousPhotoUrl) {
        await _deleteOldStudentPhoto(previousPhotoUrl);
      }

      timing.runActivity(() => _logActivity(
        action: isEditMode ? 'update' : 'create',
        module: 'students',
        recordId: studentDoc.id,
        data: {
          'studentName': studentNameController.text.trim(),
          'seatId': seatIdController.text.trim(),
          'roomId': selectedRoomId ?? '',
          'seatDocId': selectedSeatDocId ?? '',
        },
      ));

      if (newHasSeat) {
        OwnerDataChangeNotifier.instance.notifySeatAssignmentChanged(
          ownerUid: uid,
          studentId: studentDoc.id,
          seatId: selectedSeatDocId,
          shiftId: selectedShiftId,
          changeId:
              'student-save:${studentDoc.id}:${trustedNow.microsecondsSinceEpoch}',
        );
      } else {
        OwnerDataChangeNotifier.instance.notifyStudentChanged(
          ownerUid: uid,
          studentId: studentDoc.id,
        );
      }

      if (!mounted) return;

      if (!isEditMode) {
        final addedStudentName = studentNameController.text.trim();
        final addedSeatNo = selectedSheetNo != null
            ? selectedSheetNo.toString()
            : (seatIdController.text.trim().isNotEmpty
                ? seatIdController.text.trim()
                : 'N/A');
        unawaited(NotificationService.instance.showStudentAdded(
          studentName: addedStudentName.isNotEmpty ? addedStudentName : 'Student',
          seatNo: addedSeatNo,
        ));
      }

      showMsg(isEditMode
          ? 'Student updated successfully.'
          : 'Student saved successfully.');

      if (isEditMode) {
        Navigator.pop(context, true);
      } else if (widget.returnCreatedStudentId) {
        Navigator.pop(context, studentDoc.id);
      } else {
        setState(resetForm);
      }
    } catch (e) {
      if (!mounted) return;
      showMsg(friendlyErrorMessage(e, fallback: 'Failed to save student.'));
    } finally {
      timing.finish();
      if (mounted) setState(() => isLoading = false);
    }
  }

  Widget _buildProgress() {
    return Row(
      children: [
        _stepDot(1, 'Details'),
        _line(currentStep >= 2),
        _stepDot(2, 'Fee'),
        _line(currentStep >= 3),
        _stepDot(3, 'Review'),
      ],
    );
  }

  Widget _line(bool active) {
    return Expanded(
      child: Container(
        height: 4,
        margin: const EdgeInsets.symmetric(horizontal: 6),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          color: active ? const Color(0xff7c3aed) : const Color(0xffc7d2fe),
        ),
      ),
    );
  }

  Widget _stepDot(int step, String title) {
    final active = currentStep >= step;

    return Column(
      children: [
        Container(
          width: 42,
          height: 42,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: active
                ? const LinearGradient(
                    colors: [Color(0xff4f46e5), Color(0xff7c3aed)],
                  )
                : null,
            color: active ? null : Colors.white,
            boxShadow: const [
              BoxShadow(
                color: Color(0x224f46e5),
                blurRadius: 12,
                offset: Offset(0, 6),
              ),
            ],
          ),
          child: Text(
            '$step',
            style: TextStyle(
              color: active ? Colors.white : const Color(0xff4f46e5),
              fontWeight: FontWeight.w900,
            ),
          ),
        ),
        const SizedBox(height: 5),
        Text(
          title,
          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800),
        ),
      ],
    );
  }

  Widget _headerCard() {
    final title = currentStep == 1
        ? 'Student Details'
        : currentStep == 2
            ? 'Seat & Fee Details'
            : 'Review & Save';

    final icon = currentStep == 1
        ? Icons.person_add_alt_1_rounded
        : currentStep == 2
            ? Icons.event_seat_rounded
            : Icons.fact_check_rounded;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(30),
        gradient: const LinearGradient(
          colors: [Color(0xff4f46e5), Color(0xff7c3aed), Color(0xff2563eb)],
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x454f46e5),
            blurRadius: 22,
            offset: Offset(0, 12),
          ),
        ],
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 30,
            backgroundColor: Colors.white24,
            child: Icon(icon, color: Colors.white, size: 30),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Text(
              'Step $currentStep: $title',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 23,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _choiceButton({
    required String title,
    required bool selected,
    required VoidCallback onTap,
    required IconData icon,
  }) {
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(22),
        child: Container(
          constraints: const BoxConstraints(minHeight: 58),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            color: selected ? null : const Color(0xfff3f4f6),
            gradient: selected
                ? const LinearGradient(
                    colors: [Color(0xff4f46e5), Color(0xff7c3aed)],
                  )
                : null,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon,
                  color: selected ? Colors.white : const Color(0xff374151)),
              const SizedBox(width: 7),
              Flexible(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: selected ? Colors.white : const Color(0xff374151),
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _photoBox() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(28),
        boxShadow: const [
          BoxShadow(
            color: Color(0x16000000),
            blurRadius: 16,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 42,
            backgroundColor: const Color(0xffede9fe),
            backgroundImage: selectedPhotoFile != null
                ? FileImage(selectedPhotoFile!)
                : uploadedPhotoUrl.isNotEmpty
                    ? NetworkImage(uploadedPhotoUrl) as ImageProvider
                    : null,
            child: selectedPhotoFile == null && uploadedPhotoUrl.isEmpty
                ? const Icon(Icons.person, size: 44, color: Color(0xff7c3aed))
                : null,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Student Photo',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w900,
                    color: Color(0xff111827),
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  isPhotoUploading
                      ? 'Uploading photo...'
                      : selectedPhotoFile == null
                          ? 'Optional photo from camera/gallery'
                          : 'Photo selected',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: Color(0xff64748b),
                  ),
                ),
                const SizedBox(height: 10),
                ElevatedButton.icon(
                  onPressed: isPhotoUploading ? null : showPhotoOptions,
                  icon: const Icon(Icons.add_a_photo_rounded),
                  label: Text(
                      selectedPhotoFile == null ? 'Add Photo' : 'Change Photo'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xff4f46e5),
                    foregroundColor: Colors.white,
                    elevation: 5,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _step1() {
    return Column(
      children: [
        _photoBox(),
        const SizedBox(height: 15),
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(26),
            boxShadow: const [
              BoxShadow(
                color: Color(0x12000000),
                blurRadius: 14,
                offset: Offset(0, 7),
              ),
            ],
          ),
          child: Row(
            children: [
              _choiceButton(
                title: 'Male',
                icon: Icons.male_rounded,
                selected: selectedGender == 'Male',
                onTap: () => setState(() => selectedGender = 'Male'),
              ),
              const SizedBox(width: 10),
              _choiceButton(
                title: 'Female',
                icon: Icons.female_rounded,
                selected: selectedGender == 'Female',
                onTap: () => setState(() => selectedGender = 'Female'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 15),
        fieldBox(
          child: TextFormField(
            controller: studentNameController,
            focusNode: studentNameFocus,
            textInputAction: TextInputAction.next,
            onFieldSubmitted: (_) => nextField(fatherNameFocus),
            textCapitalization: TextCapitalization.words,
            decoration: fieldDecoration(
                hint: 'Student Name', icon: Icons.person_outline),
            validator: (v) => requiredValidator(v, 'Student name is required'),
          ),
        ),
        const SizedBox(height: 15),
        fieldBox(
          child: TextFormField(
            controller: fatherNameController,
            focusNode: fatherNameFocus,
            textInputAction: TextInputAction.next,
            onFieldSubmitted: (_) => nextField(phoneFocus),
            textCapitalization: TextCapitalization.words,
            decoration: fieldDecoration(
                hint: 'Father Name', icon: Icons.badge_outlined),
            validator: (v) => requiredValidator(v, 'Father name is required'),
          ),
        ),
        const SizedBox(height: 15),
        fieldBox(
          child: TextFormField(
            controller: phoneNumberController,
            focusNode: phoneFocus,
            keyboardType: TextInputType.phone,
            textInputAction: TextInputAction.next,
            onFieldSubmitted: (_) => nextField(homePhoneFocus),
            decoration: fieldDecoration(
                hint: 'Phone Number', icon: Icons.call_outlined),
            validator: (v) => phoneValidator(v, requiredField: true),
          ),
        ),
        const SizedBox(height: 15),
        fieldBox(
          child: TextFormField(
            controller: homePhoneController,
            focusNode: homePhoneFocus,
            keyboardType: TextInputType.phone,
            textInputAction: TextInputAction.next,
            onFieldSubmitted: (_) => nextField(addressFocus),
            decoration: fieldDecoration(
              hint: 'Home Phone (Optional)',
              icon: Icons.phone_in_talk_outlined,
            ),
            validator: (v) => phoneValidator(v, requiredField: false),
          ),
        ),
        const SizedBox(height: 15),
        fieldBox(
          child: TextFormField(
            controller: addressController,
            focusNode: addressFocus,
            maxLines: 2,
            textInputAction: TextInputAction.done,
            textCapitalization: TextCapitalization.sentences,
            decoration: fieldDecoration(
                hint: 'Address', icon: Icons.location_on_outlined),
            validator: (v) => requiredValidator(v, 'Address is required'),
          ),
        ),
      ],
    );
  }

  Widget _sheetChooser() {
    if (hasRooms == false && seatIdController.text.trim().isEmpty) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: const Color(0xfffffbeb),
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: const Color(0xfffde68a)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'No rooms available',
              style: TextStyle(
                color: Color(0xff92400e),
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(height: 4),
            const Text(
              'Create a room and seats before assigning a seat.',
              style: TextStyle(
                color: Color(0xff92400e),
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: _createRoomFromStep2,
                icon: const Icon(Icons.add_rounded),
                label: const Text('Add Room'),
              ),
            ),
          ],
        ),
      );
    }

    return InkWell(
      onTap: chooseAvailableSheet,
      borderRadius: BorderRadius.circular(24),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 20),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(
            color: selectedSeatDocId == null
                ? const Color(0xffddd6fe)
                : const Color(0xff22c55e),
            width: 1.8,
          ),
          boxShadow: const [
            BoxShadow(
              color: Color(0x12000000),
              blurRadius: 14,
              offset: Offset(0, 7),
            ),
          ],
        ),
        child: Row(
          children: [
            const Icon(Icons.chair_alt_rounded, color: Color(0xff4f46e5)),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                seatIdController.text.trim().isEmpty
                    ? 'Choose Available Seat'
                    : seatIdController.text.trim(),
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
            const Icon(Icons.keyboard_arrow_down_rounded),
          ],
        ),
      ),
    );
  }

  Widget _shiftChooser() {
    if (isShiftLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (shiftLoadError != null) {
      return Text(
        'Shift load error: $shiftLoadError',
        style: const TextStyle(color: Colors.red, fontWeight: FontWeight.bold),
      );
    }

    if (shiftDocs.isEmpty) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: const Color(0xfffffbeb),
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: const Color(0xfffde68a)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'No shifts available',
              style: TextStyle(
                color: Color(0xff92400e),
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(height: 4),
            const Text(
              'Create a shift before assigning a seat.',
              style: TextStyle(
                color: Color(0xff92400e),
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () async {
                  final changed = await Navigator.push<bool>(
                    context,
                    MaterialPageRoute(builder: (_) => const AddShiftScreen()),
                  );
                  if (changed == true && mounted) {
                    await loadShiftsOnce();
                  }
                },
                icon: const Icon(Icons.add_rounded),
                label: const Text('Create Shift'),
              ),
            ),
          ],
        ),
      );
    }

    final dropdownValue = shiftDocs.any((doc) => doc.id == selectedShiftId)
        ? selectedShiftId
        : null;

    return fieldBox(
      child: DropdownButtonFormField<String>(
        initialValue: dropdownValue,
        isExpanded: true,
        decoration: fieldDecoration(
          hint: 'Assign Shift',
          icon: Icons.schedule_rounded,
        ),
        items: shiftDocs.map((doc) {
          final data = doc.data();
          final name = (data['shiftName'] ?? 'Shift').toString();
          final start = (data['startTime'] ?? '').toString();
          final end = (data['endTime'] ?? '').toString();

          return DropdownMenuItem<String>(
            value: doc.id,
            child: Text(
              '$name  $start - $end',
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
          );
        }).toList(),
        onChanged: (value) {
          if (value == null) return;

          final doc = shiftDocs.firstWhere((e) => e.id == value);
          final data = doc.data();
          final defaults = ShiftFeeDefaults.fromMap(data);

          setState(() {
            if (selectedShiftId != doc.id) {
              selectedRoomId = null;
              selectedRoomName = null;
              selectedSeatDocId = null;
              selectedSheetNo = null;
              seatIdController.clear();
            }
            selectedShiftId = doc.id;
            selectedShiftName = (data['shiftName'] ?? '').toString();
            selectedShiftStartTime = (data['startTime'] ?? '').toString();
            selectedShiftEndTime = (data['endTime'] ?? '').toString();
            selectedShiftDefaultMonthlyFee = defaults.monthlyFee;
            selectedShiftDefaultBillingCycleDays = defaults.billingCycleDays;
            if (!isEditMode && defaults.monthlyFee != null) {
              feeAmountController.text =
                  formatShiftFeeInput(defaults.monthlyFee!);
            }
            if (!isEditMode && defaults.billingCycleDays != null) {
              validityDaysController.text =
                  defaults.billingCycleDays.toString();
            }
          });
        },
      ),
    );
  }

  Widget _step2() {
    return Column(
      children: [
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(26),
            boxShadow: const [
              BoxShadow(
                color: Color(0x12000000),
                blurRadius: 14,
                offset: Offset(0, 7),
              ),
            ],
          ),
          child: Row(
            children: [
              _choiceButton(
                title: 'Demo',
                icon: Icons.timer_outlined,
                selected: selectedStudentType == 'Demo',
                onTap: () {
                  setState(() {
                    selectedStudentType = 'Demo';
                    selectedFeeStatus = 'Pending';
                    feeAmountController.text = '0';
                    selectedRoomId = null;
                    selectedRoomName = null;
                    selectedSeatDocId = null;
                    selectedSheetNo = null;
                    selectedShiftId = null;
                    selectedShiftName = null;
                    selectedShiftStartTime = null;
                    selectedShiftEndTime = null;
                    selectedShiftDefaultMonthlyFee = null;
                    selectedShiftDefaultBillingCycleDays = null;
                    seatIdController.clear();
                  });
                },
              ),
              const SizedBox(width: 10),
              _choiceButton(
                title: 'Seat Booked',
                icon: Icons.event_seat_rounded,
                selected: selectedStudentType == 'Seat Booked',
                onTap: () =>
                    setState(() => selectedStudentType = 'Seat Booked'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 15),
        _shiftChooser(),
        const SizedBox(height: 15),
        _sheetChooser(),
        const SizedBox(height: 15),
        InkWell(
          onTap: () async {
            final picked = await showDatePicker(
              context: context,
              initialDate: joinDate,
              firstDate: DateTime(2020),
              lastDate: DateTime(2100),
            );
            if (picked != null) {
              setState(() {
                joinDate = picked;
                _joinDateChosenByUser = true;
              });
            }
          },
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(24),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x12000000),
                  blurRadius: 14,
                  offset: Offset(0, 7),
                ),
              ],
            ),
            child: Row(
              children: [
                const Icon(Icons.calendar_month, color: Color(0xff4f46e5)),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(
                    _dateText(joinDate),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 15),
        fieldBox(
          child: TextFormField(
            controller: feeAmountController,
            focusNode: feeFocus,
            enabled: selectedStudentType != 'Demo',
            keyboardType: TextInputType.number,
            textInputAction: TextInputAction.next,
            onFieldSubmitted: (_) => nextField(validityFocus),
            onChanged: (_) => setState(() {}),
            decoration: fieldDecoration(
              hint: 'Monthly Fee Amount',
              icon: Icons.currency_rupee,
            ),
          ),
        ),
        const SizedBox(height: 15),
        fieldBox(
          child: TextFormField(
            controller: initialPaidController,
            enabled: selectedStudentType != 'Demo',
            keyboardType: TextInputType.number,
            onChanged: (_) => setState(() {}),
            decoration: fieldDecoration(
              hint: 'Initial Paid Amount',
              icon: Icons.payments_rounded,
            ),
          ),
        ),
        const SizedBox(height: 15),
        fieldBox(
          child: TextFormField(
            controller: validityDaysController,
            focusNode: validityFocus,
            keyboardType: TextInputType.number,
            textInputAction: TextInputAction.done,
            onChanged: (_) => setState(() {}),
            decoration: fieldDecoration(
              hint: 'Validity Days',
              icon: Icons.access_time,
            ),
          ),
        ),
      ],
    );
  }

  Widget reviewRow(String title, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 11),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: const TextStyle(
                  fontWeight: FontWeight.w800, color: Color(0xff64748b)),
            ),
          ),
          Flexible(
            child: Text(
              value.isEmpty ? '-' : value,
              textAlign: TextAlign.right,
              style: const TextStyle(
                  fontWeight: FontWeight.w900, color: Color(0xff111827)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _reviewCard(String title, List<Widget> children) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 15),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(26),
        boxShadow: const [
          BoxShadow(
            color: Color(0x14000000),
            blurRadius: 16,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title,
              style:
                  const TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
          const Divider(height: 24),
          ...children,
        ],
      ),
    );
  }

  Widget _step3() {
    return Column(
      children: [
        _reviewCard(
          'Student Details',
          [
            if (selectedPhotoFile != null || uploadedPhotoUrl.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: Center(
                  child: CircleAvatar(
                    radius: 46,
                    backgroundImage: selectedPhotoFile != null
                        ? FileImage(selectedPhotoFile!)
                        : NetworkImage(uploadedPhotoUrl) as ImageProvider,
                  ),
                ),
              ),
            reviewRow('Name', studentNameController.text.trim()),
            reviewRow('Father Name', fatherNameController.text.trim()),
            reviewRow('Gender', selectedGender),
            reviewRow('Phone', phoneNumberController.text.trim()),
            reviewRow('Home Phone', homePhoneController.text.trim()),
            reviewRow('Address', addressController.text.trim()),
            reviewRow(
                'Photo', selectedPhotoFile == null ? 'No Photo' : 'Selected'),
          ],
        ),
        _reviewCard(
          'Seat & Fee Details',
          [
            reviewRow('Student Type', selectedStudentType),
            reviewRow('Seat', seatIdController.text.trim()),
            reviewRow(
              'Shift',
              selectedShiftName == null
                  ? ''
                  : '$selectedShiftName ($selectedShiftStartTime - $selectedShiftEndTime)',
            ),
            reviewRow('Join Date', _dateText(joinDate)),
            reviewRow('Monthly Fee', '₹ $feeAmount'),
            reviewRow('Validity Days', '$validityDays'),
            reviewRow('Daily Fee', '₹ ${dailyFee.toStringAsFixed(2)}'),
            reviewRow(
              'Fee Status',
              isFeePaid ? 'Paid' : 'Pending',
            ),
            reviewRow('Total Pending', '₹ $currentTotalPending'),
            reviewRow('Next Due Date', _dateText(nextDueDate)),
          ],
        ),
      ],
    );
  }

  Widget _bottomButton() {
    final text = currentStep == 1
        ? 'Next: Fee Details'
        : currentStep == 2
            ? 'Next: Review'
            : 'Save Student';

    return SizedBox(
      width: double.infinity,
      height: 62,
      child: ElevatedButton.icon(
        onPressed: isLoading ? null : goNext,
        icon: isLoading
            ? const SizedBox(
                height: 22,
                width: 22,
                child: CircularProgressIndicator(
                    strokeWidth: 2, color: Colors.white),
              )
            : Icon(currentStep == 3
                ? Icons.save_alt_rounded
                : Icons.arrow_forward_rounded),
        label: Text(
          isLoading ? 'Saving...' : text,
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
        ),
        style: ElevatedButton.styleFrom(
          backgroundColor: const Color(0xff4f46e5),
          foregroundColor: Colors.white,
          elevation: 8,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final stepWidget = currentStep == 1
        ? _step1()
        : currentStep == 2
            ? _step2()
            : _step3();

    return Scaffold(
      backgroundColor: const Color(0xfff3f4ff),
      appBar: AppBar(
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: goBack,
        ),
        title: Text(
          isEditMode ? 'Edit Student' : 'Add Student',
          style: const TextStyle(fontWeight: FontWeight.w900),
        ),
        flexibleSpace: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              colors: [Color(0xff4f46e5), Color(0xff7c3aed), Color(0xff2563eb)],
            ),
          ),
        ),
      ),
      body: SafeArea(
        child: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              colors: [Color(0xfff8f7ff), Color(0xffeef2ff)],
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
            ),
          ),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final maxWidth =
                  constraints.maxWidth > 650 ? 620.0 : double.infinity;

              return SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Center(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: maxWidth),
                    child: Form(
                      key: _formKey,
                      child: Column(
                        children: [
                          _buildProgress(),
                          const SizedBox(height: 16),
                          _headerCard(),
                          const SizedBox(height: 18),
                          stepWidget,
                          const SizedBox(height: 24),
                          _bottomButton(),
                          const SizedBox(height: 20),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
