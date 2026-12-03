import 'package:cloud_firestore/cloud_firestore.dart';

class StudentModel {
  static const String feeModeShiftDefault = 'shiftDefault';
  static const String feeModeCustom = 'custom';

  final String id;
  final String studentCode;
  final int studentCodeNumber;

  // Step 1
  final String studentName;
  final String fatherName;
  final String phoneNumber;
  final String homePhone;
  final String address;

  // Seat / room details
  final String seatId;
  final String seatDocId;
  final String roomId;
  final String roomName;
  final String previousSeatId;
  final String previousRoomName;
  final DateTime? lastSeatChangedAt;
  final List<Map<String, dynamic>> seatChangeHistory;
  final int sheetNo;
  final String photoUrl;
  final double pendingFeeAmount;

  // Shift details
  final String shiftId;
  final String shiftName;
  final String shiftStartTime;
  final String shiftEndTime;

  // Step 2
  final String studentType; // demo / booked / seat booked
  final int demoDays;
  final double feeAmount;
  final double currentCycleFee;
  final String feeMode;
  final double advanceBalance;
  final double lastWalletAdjusted;
  final String lastBillingCycleKey;
  final Timestamp? nextDueDate;
  final int validityDays;
  final String joinDate;
  final String dueDate;
  final double totalPaid;
  final bool isPending;

  // Optional compatibility / future use
  final String className;
  final String rollNo;
  final String gender;

  final DateTime sortTime;

  StudentModel({
    required this.id,
    this.studentCode = '',
    this.studentCodeNumber = 0,
    required this.studentName,
    required this.fatherName,
    required this.phoneNumber,
    required this.homePhone,
    required this.address,
    required this.seatId,
    required this.seatDocId,
    required this.pendingFeeAmount,
    required this.roomId,
    required this.roomName,
    required this.previousSeatId,
    required this.previousRoomName,
    required this.lastSeatChangedAt,
    required this.seatChangeHistory,
    required this.sheetNo,
    required this.photoUrl,
    required this.shiftId,
    required this.shiftName,
    required this.shiftStartTime,
    required this.shiftEndTime,
    required this.studentType,
    required this.demoDays,
    required this.feeAmount,
    this.currentCycleFee = 0,
    this.feeMode = '',
    required this.nextDueDate,
    required this.advanceBalance,
    this.lastWalletAdjusted = 0,
    this.lastBillingCycleKey = '',
    required this.validityDays,
    required this.joinDate,
    required this.dueDate,
    required this.totalPaid,
    required this.isPending,
    required this.className,
    required this.rollNo,
    required this.gender,
    required this.sortTime,
  });

  bool get isDemo => studentType.trim().toLowerCase() == 'demo';

  bool get isBooked {
    final type = studentType.trim().toLowerCase();
    return type == 'booked' || type == 'seat booked';
  }

  double get pendingFee {
    if (isDemo) return 0;
    return pendingFeeAmount < 0 ? 0 : pendingFeeAmount;
  }

  double get automaticallyAppliedWallet {
    if (pendingFee <= 0 || lastBillingCycleKey.isEmpty) return 0;
    return lastWalletAdjusted < 0 ? 0 : lastWalletAdjusted;
  }

  String get joinDateText => joinDate;
  String get dueDateText => dueDate;

  factory StudentModel.empty() {
    return StudentModel(
      id: '',
      studentCode: '',
      studentCodeNumber: 0,
      studentName: '',
      fatherName: '',
      phoneNumber: '',
      homePhone: '',
      pendingFeeAmount: 0,
      address: '',
      seatId: '',
      seatDocId: '',
      roomId: '',
      roomName: '',
      previousSeatId: '',
      previousRoomName: '',
      lastSeatChangedAt: null,
      seatChangeHistory: const [],
      sheetNo: 0,
      photoUrl: '',
      shiftId: '',
      shiftName: '',
      shiftStartTime: '',
      shiftEndTime: '',
      studentType: 'booked',
      demoDays: 0,
      feeAmount: 0,
      currentCycleFee: 0,
      feeMode: '',
      advanceBalance: 0,
      lastWalletAdjusted: 0,
      lastBillingCycleKey: '',
      nextDueDate: null,
      validityDays: 30,
      joinDate: '',
      dueDate: '',
      totalPaid: 0,
      isPending: false,
      className: '',
      rollNo: '',
      gender: '',
      sortTime: DateTime.fromMillisecondsSinceEpoch(0),
    );
  }

  factory StudentModel.fromMap(String id, Map<String, dynamic> map) {
    final resolvedStudentTypeRaw = _readString(map, [
      'studentType',
      'type',
      'status',
    ]);

    final resolvedStudentType = resolvedStudentTypeRaw.isEmpty
        ? 'booked'
        : resolvedStudentTypeRaw.toLowerCase();

    final resolvedFeeAmount = _readDouble(map, [
      'feeAmount',
      'totalFee',
      'fee',
      'fees',
      'monthlyFee',
    ]);

    final explicitCurrentCycleFee = _readDouble(map, [
      'currentCycleFee',
    ]);
    final lastCycleFeeAdded = _readDouble(map, [
      'lastCycleFeeAdded',
    ]);
    final hasBillingCycleMetadata =
        _readString(map, ['lastBillingCycleKey']).isNotEmpty;
    final resolvedCurrentCycleFee = explicitCurrentCycleFee > 0
        ? explicitCurrentCycleFee
        : hasBillingCycleMetadata && lastCycleFeeAdded > 0
            ? lastCycleFeeAdded
            : resolvedFeeAmount;

    final resolvedPendingFeeAmount = _readDouble(map, [
      'pendingFee',
      'pendingAmount',
      'totalPending',
    ]);

    final resolvedTotalPaid = _readDouble(map, [
      'totalPaid',
      'paidFee',
      'depositedFee',
      'paid',
    ]);

    final dynamic rawPending = map['isPending'];
    final bool resolvedIsPending;

    if (rawPending is bool) {
      resolvedIsPending = rawPending;
    } else {
      if (resolvedStudentType == 'demo') {
        resolvedIsPending = false;
      } else {
        final pendingAmount = _readDouble(map, [
          'pendingFee',
          'totalPending',
          'pending',
        ]);

        resolvedIsPending =
            pendingAmount > 0 || resolvedTotalPaid < resolvedFeeAmount;
      }
    }

    final rawLastSeatChange = map['lastSeatChange'];
    final lastSeatChange = rawLastSeatChange is Map
        ? Map<String, dynamic>.from(rawLastSeatChange)
        : <String, dynamic>{};
    final rawSeatChangeHistory = map['seatChangeHistory'];
    final seatChangeHistory = rawSeatChangeHistory is List
        ? rawSeatChangeHistory
            .whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item))
            .toList(growable: false)
        : <Map<String, dynamic>>[];
    final resolvedSeatChangeHistory = seatChangeHistory.isNotEmpty
        ? seatChangeHistory
        : lastSeatChange.isNotEmpty
            ? <Map<String, dynamic>>[lastSeatChange]
            : <Map<String, dynamic>>[];

    return StudentModel(
      id: id,
      studentCode: _readString(map, ['studentCode']),
      studentCodeNumber: _readInt(map, ['studentCodeNumber']),
      studentName: _readString(map, ['studentName', 'name']),
      fatherName: _readString(map, ['fatherName', 'father']),
      phoneNumber: _readString(map, ['phoneNumber', 'mobile', 'phone']),
      homePhone: _readString(map, ['homePhone', 'altPhone']),
      address: _readString(map, ['address', 'village', 'location']),
      seatId: _readString(map, ['seatId', 'seatNo', 'seatNumber', 'seatLabel']),
      seatDocId: _readString(map, ['seatDocId']),
      roomId: _readString(map, ['roomId']),
      roomName: _readString(map, ['roomName']),
      previousSeatId: _readString(lastSeatChange, [
        'oldSeatCode',
        'oldSeatId',
        'oldSeatNo',
      ]),
      previousRoomName: _readString(lastSeatChange, ['oldRoomName']),
      lastSeatChangedAt: _readTimestamp(lastSeatChange['changedAt']),
      seatChangeHistory: resolvedSeatChangeHistory,
      sheetNo: _readInt(map, ['sheetNo', 'seatNo']),
      photoUrl: _readString(map, ['photoUrl', 'imageUrl', 'studentPhoto']),
      shiftId: _readString(map, ['shiftId']),
      shiftName: _readString(map, ['shiftName']),
      shiftStartTime: _readString(map, ['shiftStartTime', 'startTime']),
      shiftEndTime: _readString(map, ['shiftEndTime', 'endTime']),
      studentType: resolvedStudentType,
      demoDays: _readInt(map, ['demoDays']),
      pendingFeeAmount: resolvedPendingFeeAmount,
      feeAmount: resolvedFeeAmount,
      currentCycleFee: resolvedCurrentCycleFee,
      feeMode: _normalizeFeeMode(_readString(map, ['feeMode'])),
      advanceBalance: _readDouble(map, ['advanceBalance', 'balance']),
      lastWalletAdjusted: _readDouble(map, ['lastWalletAdjusted']),
      lastBillingCycleKey: _readString(map, ['lastBillingCycleKey']),
      nextDueDate: map['nextDueDate'] is Timestamp
          ? map['nextDueDate'] as Timestamp
          : null,
      validityDays: _readInt(map, ['validityDays']) <= 0
          ? 30
          : _readInt(map, ['validityDays']),
      joinDate: _readDateText(map, ['joinDate', 'admissionDate', 'date']),
      dueDate: _readDateText(map, ['dueDate', 'nextDueDate', 'nextDate']),
      totalPaid: resolvedTotalPaid,
      isPending: resolvedIsPending,
      className: _readString(map, ['className', 'class', 'course']),
      rollNo: _readString(map, ['rollNo', 'roll', 'studentId']),
      gender: _readString(map, ['gender']),
      sortTime: _readDateTime(map),
    );
  }

  Map<String, dynamic> toMapForCreate() {
    return {
      'studentName': studentName.trim(),
      'studentNameLower': studentName.trim().toLowerCase(),
      'fatherName': fatherName.trim(),
      'phoneNumber': phoneNumber.trim(),
      'phoneNumberSearch': phoneNumber.trim(),
      'mobile': phoneNumber.trim(),
      'homePhone': homePhone.trim(),
      'address': address.trim(),
      'seatId': seatId.trim(),
      'seatIdLower': seatId.trim().toLowerCase(),
      'seatDocId': seatDocId.trim(),
      'roomId': roomId.trim(),
      'roomName': roomName.trim(),
      'sheetNo': sheetNo,
      'photoUrl': photoUrl.trim(),

      // Shift details
      'shiftId': shiftId.trim(),
      'shiftName': shiftName.trim(),
      'shiftStartTime': shiftStartTime.trim(),
      'shiftEndTime': shiftEndTime.trim(),

      'studentType': studentType.trim().toLowerCase(),
      'demoDays': demoDays,
      'feeAmount': feeAmount,
      'currentCycleFee': currentCycleFee > 0 ? currentCycleFee : feeAmount,
      if (feeMode.isNotEmpty) 'feeMode': feeMode,
      'validityDays': validityDays,
      'joinDate': joinDate.trim(),
      'dueDate': dueDate.trim(),
      'nextDueDate': nextDueDate,
      'totalPaid': totalPaid,
      'pendingFee': pendingFeeAmount,
      'advanceBalance': advanceBalance,
      'isPending': isDemo ? false : isPending,
      'className': className.trim(),
      'rollNo': rollNo.trim(),
      'gender': gender.trim(),
      'isDeleted': false,
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
      if (studentCode.isNotEmpty) 'studentCode': studentCode,
      if (studentCode.isNotEmpty) 'studentCodeLower': studentCode.toLowerCase(),
      if (studentCodeNumber > 0) 'studentCodeNumber': studentCodeNumber,
    };
  }

  Map<String, dynamic> toMapForUpdate() {
    return {
      'studentName': studentName.trim(),
      'studentNameLower': studentName.trim().toLowerCase(),
      'fatherName': fatherName.trim(),
      'phoneNumber': phoneNumber.trim(),
      'phoneNumberSearch': phoneNumber.trim(),
      'mobile': phoneNumber.trim(),
      'homePhone': homePhone.trim(),
      'address': address.trim(),
      'seatId': seatId.trim(),
      'seatDocId': seatDocId.trim(),
      'seatIdLower': seatId.trim().toLowerCase(),
      'roomId': roomId.trim(),
      'roomName': roomName.trim(),
      'sheetNo': sheetNo,
      'photoUrl': photoUrl.trim(),

      // Shift details
      'shiftId': shiftId.trim(),
      'shiftName': shiftName.trim(),
      'shiftStartTime': shiftStartTime.trim(),
      'shiftEndTime': shiftEndTime.trim(),

      'studentType': studentType.trim().toLowerCase(),
      'demoDays': demoDays,
      'feeAmount': feeAmount,
      if (feeMode.isNotEmpty) 'feeMode': feeMode,
      'validityDays': validityDays,
      'joinDate': joinDate.trim(),
      'dueDate': dueDate.trim(),
      'nextDueDate': nextDueDate,
      'advanceBalance': advanceBalance,
      'totalPaid': totalPaid,
      'pendingFee': pendingFeeAmount,
      'isPending': isDemo ? false : isPending,
      'className': className.trim(),
      'rollNo': rollNo.trim(),
      'gender': gender.trim(),
      'updatedAt': FieldValue.serverTimestamp(),
    };
  }

  StudentModel copyWith({
    String? id,
    String? studentCode,
    int? studentCodeNumber,
    String? studentName,
    String? fatherName,
    String? phoneNumber,
    String? homePhone,
    String? address,
    String? seatId,
    String? seatDocId,
    String? roomId,
    String? roomName,
    String? previousSeatId,
    String? previousRoomName,
    DateTime? lastSeatChangedAt,
    List<Map<String, dynamic>>? seatChangeHistory,
    int? sheetNo,
    String? photoUrl,
    String? shiftId,
    String? shiftName,
    String? shiftStartTime,
    String? shiftEndTime,
    String? studentType,
    int? demoDays,
    double? feeAmount,
    double? currentCycleFee,
    String? feeMode,
    Timestamp? nextDueDate,
    double? advanceBalance,
    double? lastWalletAdjusted,
    String? lastBillingCycleKey,
    int? validityDays,
    String? joinDate,
    String? dueDate,
    double? totalPaid,
    bool? isPending,
    double? pendingFeeAmount,
    String? className,
    String? rollNo,
    String? gender,
    DateTime? sortTime,
  }) {
    return StudentModel(
      id: id ?? this.id,
      studentCode: studentCode ?? this.studentCode,
      studentCodeNumber: studentCodeNumber ?? this.studentCodeNumber,
      studentName: studentName ?? this.studentName,
      fatherName: fatherName ?? this.fatherName,
      phoneNumber: phoneNumber ?? this.phoneNumber,
      homePhone: homePhone ?? this.homePhone,
      address: address ?? this.address,
      seatId: seatId ?? this.seatId,
      seatDocId: seatDocId ?? this.seatDocId,
      roomId: roomId ?? this.roomId,
      roomName: roomName ?? this.roomName,
      previousSeatId: previousSeatId ?? this.previousSeatId,
      previousRoomName: previousRoomName ?? this.previousRoomName,
      lastSeatChangedAt: lastSeatChangedAt ?? this.lastSeatChangedAt,
      seatChangeHistory: seatChangeHistory ?? this.seatChangeHistory,
      sheetNo: sheetNo ?? this.sheetNo,
      photoUrl: photoUrl ?? this.photoUrl,
      shiftId: shiftId ?? this.shiftId,
      shiftName: shiftName ?? this.shiftName,
      shiftStartTime: shiftStartTime ?? this.shiftStartTime,
      shiftEndTime: shiftEndTime ?? this.shiftEndTime,
      studentType: studentType ?? this.studentType,
      demoDays: demoDays ?? this.demoDays,
      feeAmount: feeAmount ?? this.feeAmount,
      currentCycleFee: currentCycleFee ?? this.currentCycleFee,
      feeMode: feeMode ?? this.feeMode,
      nextDueDate: nextDueDate ?? this.nextDueDate,
      advanceBalance: advanceBalance ?? this.advanceBalance,
      lastWalletAdjusted: lastWalletAdjusted ?? this.lastWalletAdjusted,
      lastBillingCycleKey: lastBillingCycleKey ?? this.lastBillingCycleKey,
      validityDays: validityDays ?? this.validityDays,
      joinDate: joinDate ?? this.joinDate,
      dueDate: dueDate ?? this.dueDate,
      totalPaid: totalPaid ?? this.totalPaid,
      isPending: isPending ?? this.isPending,
      className: className ?? this.className,
      rollNo: rollNo ?? this.rollNo,
      gender: gender ?? this.gender,
      sortTime: sortTime ?? this.sortTime,
      pendingFeeAmount: pendingFeeAmount ?? this.pendingFeeAmount,
    );
  }

  static String _readString(Map<String, dynamic> map, List<String> keys) {
    for (final key in keys) {
      final value = map[key];
      if (value == null) continue;

      if (value is Timestamp) {
        final date = value.toDate();
        return _formatDate(date);
      }

      if (value.toString().trim().isNotEmpty) {
        return value.toString().trim();
      }
    }
    return '';
  }

  static double _readDouble(Map<String, dynamic> map, List<String> keys) {
    for (final key in keys) {
      final value = map[key];
      if (value == null) continue;
      if (value is num) return value.toDouble();

      final parsed = double.tryParse(value.toString().trim());
      if (parsed != null) return parsed;
    }
    return 0;
  }

  static int _readInt(Map<String, dynamic> map, List<String> keys) {
    for (final key in keys) {
      final value = map[key];
      if (value == null) continue;
      if (value is int) return value;
      if (value is num) return value.toInt();

      final parsed = int.tryParse(value.toString().trim());
      if (parsed != null) return parsed;
    }
    return 0;
  }

  static String _readDateText(Map<String, dynamic> map, List<String> keys) {
    for (final key in keys) {
      final value = map[key];
      if (value == null) continue;

      if (value is Timestamp) {
        return _formatDate(value.toDate());
      }

      if (value is DateTime) {
        return _formatDate(value);
      }

      final text = value.toString().trim();
      if (text.isNotEmpty) {
        final parsed = DateTime.tryParse(text);
        if (parsed != null) return _formatDate(parsed);
        return text;
      }
    }
    return '';
  }

  static DateTime _readDateTime(Map<String, dynamic> map) {
    final dynamic createdAt = map['createdAt'];
    final dynamic updatedAt = map['updatedAt'];
    final dynamic joinDate = map['joinDate'];

    if (createdAt is Timestamp) return createdAt.toDate();
    if (updatedAt is Timestamp) return updatedAt.toDate();
    if (joinDate is Timestamp) return joinDate.toDate();

    if (createdAt is int) {
      return DateTime.fromMillisecondsSinceEpoch(createdAt);
    }

    if (updatedAt is int) {
      return DateTime.fromMillisecondsSinceEpoch(updatedAt);
    }

    if (createdAt is String) {
      final parsed = DateTime.tryParse(createdAt);
      if (parsed != null) return parsed;
    }

    if (updatedAt is String) {
      final parsed = DateTime.tryParse(updatedAt);
      if (parsed != null) return parsed;
    }

    if (joinDate is String) {
      final parsed = DateTime.tryParse(joinDate);
      if (parsed != null) return parsed;
    }

    return DateTime.fromMillisecondsSinceEpoch(0);
  }

  static String _formatDate(DateTime date) {
    return '${date.day.toString().padLeft(2, '0')}/'
        '${date.month.toString().padLeft(2, '0')}/'
        '${date.year}';
  }

  static String _normalizeFeeMode(String value) {
    final normalized = value.trim();
    if (normalized == feeModeShiftDefault || normalized == feeModeCustom) {
      return normalized;
    }
    return '';
  }

  static DateTime? _readTimestamp(dynamic value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    if (value is String) return DateTime.tryParse(value);
    return null;
  }
}
