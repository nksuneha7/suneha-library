import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

import '../models/shift_fee_models.dart';
import '../models/student_model.dart';
import 'friendly_error_message.dart';
import 'owner_data_change_notifier.dart';
import 'seat_assignment_service.dart';
import 'trusted_due_date_policy.dart';
import 'trusted_time_service.dart';

@immutable
class ShiftListingOption {
  const ShiftListingOption({
    required this.id,
    required this.shiftName,
    this.startTime = '',
    this.endTime = '',
    this.timings = '',
    this.monthlyFee,
    this.billingCycleDays = 30,
  });

  final String id;
  final String shiftName;
  final String startTime;
  final String endTime;
  final String timings;
  final int? monthlyFee;
  final int billingCycleDays;

  factory ShiftListingOption.fromMap(Map<String, dynamic> json) {
    int? asIntOrNull(dynamic val) {
      if (val == null) return null;
      if (val is int) return val;
      if (val is num) return val.toInt();
      return int.tryParse(val.toString().trim());
    }

    final fee = asIntOrNull(json['monthlyFee']);
    return ShiftListingOption(
      id: (json['id'] ?? '').toString().trim(),
      shiftName: (json['shiftName'] ?? 'Shift').toString().trim(),
      startTime: (json['startTime'] ?? '').toString().trim(),
      endTime: (json['endTime'] ?? '').toString().trim(),
      timings: (json['timings'] ?? '').toString().trim(),
      monthlyFee: fee != null && fee > 0 ? fee : null,
      billingCycleDays:
          (asIntOrNull(json['billingCycleDays']) ?? 30).clamp(1, 3660),
    );
  }
}

@immutable
class RoomListingOption {
  const RoomListingOption({
    required this.id,
    required this.roomName,
    this.roomCode = '',
    this.totalSeats = 0,
    this.vacantSeats = 0,
    this.seatCountForShifts = const <String, int>{},
  });

  final String id;
  final String roomName;
  final String roomCode;
  final int totalSeats;
  final int vacantSeats;
  final Map<String, int> seatCountForShifts;

  int vacantForShift(String? shiftId) {
    final cleanShift = shiftId?.trim() ?? '';
    if (cleanShift.isNotEmpty && seatCountForShifts.containsKey(cleanShift)) {
      return seatCountForShifts[cleanShift] ?? 0;
    }
    return vacantSeats;
  }

  factory RoomListingOption.fromMap(Map<String, dynamic> json) {
    int asInt(dynamic val) {
      if (val == null) return 0;
      if (val is int) return val;
      if (val is num) return val.toInt();
      return int.tryParse(val.toString().trim()) ?? 0;
    }

    final rawCounts = json['seatCountForShifts'];
    final counts = <String, int>{};
    if (rawCounts is Map) {
      rawCounts.forEach((key, value) {
        counts[key.toString()] = asInt(value);
      });
    }
    return RoomListingOption(
      id: (json['id'] ?? '').toString().trim(),
      roomName: (json['roomName'] ?? 'Hall').toString().trim(),
      roomCode: (json['roomCode'] ?? '').toString().trim(),
      totalSeats: asInt(json['totalSeats']),
      vacantSeats: asInt(json['vacantSeats']),
      seatCountForShifts: counts,
    );
  }
}

@immutable
class StudentAppSetupConfig {
  const StudentAppSetupConfig({
    this.publicLibraryId = '',
    this.libraryCode = '',
    this.isPublished = false,
    this.shareShifts = true,
    this.shareRooms = true,
    this.acceptingJoinRequests = true,
    this.showLiveSeatAvailability = true,
    this.subscriptionActive = false,
    this.planIncludesStudentApp = true,
    this.effectiveVisibleInStudentApp = false,
    this.planName = '',
    this.subscriptionStatus = 'none',
    this.subscriptionEndDate,
    this.name = '',
    this.description = '',
    this.address = '',
    this.city = '',
    this.state = '',
    this.pincode = '',
    this.contactPhone = '',
    this.timings = '6:00 AM – 10:00 PM',
    this.monthlyFee,
    this.lat,
    this.lng,
    this.facilities = const <String>[],
    this.coverPhotoUrl = '',
    this.photoUrls = const <String>[],
    this.shifts = const <String>[],
    this.shiftOptions = const <ShiftListingOption>[],
    this.roomOptions = const <RoomListingOption>[],
    this.vacantSeatsCount = 0,
    this.totalSeats = 0,
    this.availableSeats = 0,
  });

  final String publicLibraryId;
  final String libraryCode;
  final bool isPublished;
  final bool shareShifts;
  final bool shareRooms;
  final bool acceptingJoinRequests;
  final bool showLiveSeatAvailability;
  final bool subscriptionActive;
  final bool planIncludesStudentApp;
  final bool effectiveVisibleInStudentApp;
  final String planName;
  final String subscriptionStatus;
  final DateTime? subscriptionEndDate;
  final String name;
  final String description;
  final String address;
  final String city;
  final String state;
  final String pincode;
  final String contactPhone;
  final String timings;
  final int? monthlyFee;
  final double? lat;
  final double? lng;
  final List<String> facilities;
  final String coverPhotoUrl;
  final List<String> photoUrls;

  bool get hasPhotos => coverPhotoUrl.trim().isNotEmpty || photoUrls.isNotEmpty;
  final List<String> shifts;
  final List<ShiftListingOption> shiftOptions;
  final List<RoomListingOption> roomOptions;
  final int vacantSeatsCount;
  final int totalSeats;
  final int availableSeats;

  static final RegExp _libraryCodePattern =
      RegExp(r'^[A-Za-z0-9][A-Za-z0-9_-]{1,22}[A-Za-z0-9]$');
  static const Set<String> _reservedLibraryCodes = <String>{
    'default_library',
    'admin',
    'super_admin',
    'null',
    'undefined',
  };

  /// Returns a validation error if a non-empty [rawCode] is invalid, or `null`
  /// when valid (including empty, which preserves/falls back to default ID).
  static String? validateLibraryCode(String rawCode) {
    final clean = rawCode.trim();
    if (clean.isEmpty) return null;
    if (!_libraryCodePattern.hasMatch(clean) ||
        _reservedLibraryCodes.contains(clean.toLowerCase())) {
      return 'Library ID must be 3–24 characters using letters, numbers, - or _.';
    }
    return null;
  }

  static const List<String> facilityCatalog = <String>[
    'Wi-Fi',
    'Air conditioning',
    'Power backup',
    '24x7',
    'Lockers',
    'RO Water',
    'CCTV',
    'Separate for Girls',
    'Discussion Room',
    'Parking',
    'Cafeteria',
    'Newspaper/Magazines',
  ];

  StudentAppSetupConfig copyWith({
    String? libraryCode,
    bool? isPublished,
    bool? shareShifts,
    bool? shareRooms,
    bool? acceptingJoinRequests,
    bool? showLiveSeatAvailability,
    String? name,
    String? description,
    String? address,
    String? city,
    String? state,
    String? pincode,
    String? contactPhone,
    String? timings,
    int? monthlyFee,
    bool clearMonthlyFee = false,
    double? lat,
    double? lng,
    bool clearCoords = false,
    List<String>? facilities,
    String? coverPhotoUrl,
    List<String>? photoUrls,
  }) {
    final resolvedPhotos = photoUrls ?? this.photoUrls;
    final resolvedCover = coverPhotoUrl ??
        (resolvedPhotos.isNotEmpty ? resolvedPhotos.first : this.coverPhotoUrl);
    return StudentAppSetupConfig(
      publicLibraryId: publicLibraryId,
      libraryCode: libraryCode ?? this.libraryCode,
      isPublished: isPublished ?? this.isPublished,
      shareShifts: shareShifts ?? this.shareShifts,
      shareRooms: shareRooms ?? this.shareRooms,
      acceptingJoinRequests:
          acceptingJoinRequests ?? this.acceptingJoinRequests,
      showLiveSeatAvailability:
          showLiveSeatAvailability ?? this.showLiveSeatAvailability,
      subscriptionActive: subscriptionActive,
      planIncludesStudentApp: planIncludesStudentApp,
      effectiveVisibleInStudentApp: effectiveVisibleInStudentApp,
      planName: planName,
      subscriptionStatus: subscriptionStatus,
      subscriptionEndDate: subscriptionEndDate,
      name: name ?? this.name,
      description: description ?? this.description,
      address: address ?? this.address,
      city: city ?? this.city,
      state: state ?? this.state,
      pincode: pincode ?? this.pincode,
      contactPhone: contactPhone ?? this.contactPhone,
      timings: timings ?? this.timings,
      monthlyFee: clearMonthlyFee ? null : (monthlyFee ?? this.monthlyFee),
      lat: clearCoords ? null : (lat ?? this.lat),
      lng: clearCoords ? null : (lng ?? this.lng),
      facilities: facilities ?? this.facilities,
      coverPhotoUrl: resolvedCover,
      photoUrls: resolvedPhotos,
      shifts: shifts,
      shiftOptions: shiftOptions,
      roomOptions: roomOptions,
      vacantSeatsCount: vacantSeatsCount,
      totalSeats: totalSeats,
      availableSeats: availableSeats,
    );
  }

  Map<String, dynamic> toSavePayload() => <String, dynamic>{
        'action': 'saveListing',
        if (libraryCode.trim().isNotEmpty) 'libraryCode': libraryCode.trim(),
        'isPublished': isPublished,
        'shareShifts': shareShifts,
        'shareRooms': shareRooms,
        'acceptingJoinRequests': acceptingJoinRequests,
        'showLiveSeatAvailability': showLiveSeatAvailability,
        'name': name.trim(),
        'description': description.trim(),
        'address': address.trim(),
        'city': city.trim(),
        'state': state.trim(),
        'pincode': pincode.trim(),
        'contactPhone': contactPhone.trim(),
        'timings': timings.trim(),
        'monthlyFee': monthlyFee,
        'lat': lat,
        'lng': lng,
        'facilities': facilities,
        'coverPhotoUrl': coverPhotoUrl.trim(),
        'photoUrls': photoUrls,
      };

  factory StudentAppSetupConfig.fromMap(Map<String, dynamic> json) {
    int? asIntOrNull(dynamic val) {
      if (val == null) return null;
      if (val is int) return val;
      if (val is num) return val.toInt();
      return int.tryParse(val.toString().trim());
    }

    double? asDoubleOrNull(dynamic val) {
      if (val == null) return null;
      if (val is num) return val.toDouble();
      return double.tryParse(val.toString().trim());
    }

    final parsedPhotos = <String>[];
    final rawCover = (json['coverPhotoUrl'] ?? '').toString().trim();
    if (rawCover.isNotEmpty) parsedPhotos.add(rawCover);
    for (final raw in (json['photoUrls'] as List? ?? const <dynamic>[])) {
      final url = raw.toString().trim();
      if (url.isNotEmpty && !parsedPhotos.contains(url)) {
        parsedPhotos.add(url);
      }
      if (parsedPhotos.length >= 4) break;
    }

    return StudentAppSetupConfig(
      publicLibraryId: (json['publicLibraryId'] ?? '').toString(),
      libraryCode: (json['libraryCode'] ?? '').toString(),
      isPublished: json['isPublished'] == true,
      shareShifts: json['shareShifts'] != false,
      shareRooms: json['shareRooms'] != false,
      acceptingJoinRequests: json['acceptingJoinRequests'] != false,
      showLiveSeatAvailability: json['showLiveSeatAvailability'] != false,
      subscriptionActive: json['subscriptionActive'] == true,
      planIncludesStudentApp: json['planIncludesStudentApp'] != false,
      effectiveVisibleInStudentApp:
          json['effectiveVisibleInStudentApp'] == true,
      planName: (json['planName'] ?? '').toString(),
      subscriptionStatus: (json['subscriptionStatus'] ?? 'none').toString(),
      subscriptionEndDate: json['subscriptionEndDate'] is String
          ? DateTime.tryParse(json['subscriptionEndDate'] as String)
          : null,
      name: (json['name'] ?? '').toString(),
      description: (json['description'] ?? '').toString(),
      address: (json['address'] ?? '').toString(),
      city: (json['city'] ?? '').toString(),
      state: (json['state'] ?? '').toString(),
      pincode: (json['pincode'] ?? '').toString(),
      contactPhone: (json['contactPhone'] ?? '').toString(),
      timings: (json['timings'] ?? '6:00 AM – 10:00 PM').toString(),
      monthlyFee: asIntOrNull(json['monthlyFee']),
      lat: asDoubleOrNull(json['lat']),
      lng: asDoubleOrNull(json['lng']),
      facilities: (json['facilities'] as List? ?? const <dynamic>[])
          .map((e) => e.toString())
          .where((e) => e.trim().isNotEmpty)
          .toList(growable: false),
      coverPhotoUrl: parsedPhotos.isNotEmpty ? parsedPhotos.first : '',
      photoUrls: List<String>.unmodifiable(parsedPhotos),
      shifts: (json['shifts'] as List? ?? const <dynamic>[])
          .map((e) => e.toString())
          .where((e) => e.trim().isNotEmpty)
          .toList(growable: false),
      shiftOptions: (json['shiftOptions'] as List? ?? const <dynamic>[])
          .whereType<Map>()
          .map(
            (e) => ShiftListingOption.fromMap(
              e.map((k, v) => MapEntry(k.toString(), v)),
            ),
          )
          .where((e) => e.id.isNotEmpty || e.shiftName.isNotEmpty)
          .toList(growable: false),
      roomOptions: (json['roomOptions'] as List? ?? const <dynamic>[])
          .whereType<Map>()
          .map(
            (e) => RoomListingOption.fromMap(
              e.map((k, v) => MapEntry(k.toString(), v)),
            ),
          )
          .where((e) => e.id.isNotEmpty || e.roomName.isNotEmpty)
          .toList(growable: false),
      vacantSeatsCount: asIntOrNull(json['vacantSeatsCount']) ?? 0,
      totalSeats: asIntOrNull(json['totalSeats']) ?? 0,
      availableSeats: asIntOrNull(json['availableSeats']) ?? 0,
    );
  }
}

@immutable
class OwnerJoinRequestItem {
  const OwnerJoinRequestItem({
    required this.id,
    required this.publicLibraryId,
    required this.studentUid,
    required this.globalStudentCode,
    required this.studentEmail,
    required this.studentName,
    required this.studentPhone,
    required this.requestedShift,
    required this.status,
    this.requestType = 'new_admission',
    this.claimedStudentCode = '',
    this.claimedSeatNumber = '',
    this.claimMatchLevel = 'none',
    this.matchedStudentDocId = '',
    this.matchedStudentName = '',
    this.matchedStudentCode = '',
    this.matchedSeatNumber = '',
    this.matchedRoomName = '',
    this.matchedPhoneHint = '',
    this.matchedFields = const <String>[],
    this.fatherName = '',
    this.address = '',
    this.gender = '',
    this.studentPhotoUrl = '',
    this.requestedShiftId = '',
    this.requestedFee,
    this.requestedBillingCycleDays = 30,
    this.requestedRoomId = '',
    this.requestedRoomName = '',
    this.requestedSeatDocId = '',
    this.requestedSeatNumber = '',
    this.notes = '',
    this.ownerNote = '',
    this.requestedAt,
    this.assignedStudentDocId = '',
    this.assignedStudentCode = '',
    this.assignedSeatNumber = '',
    this.assignedRoomName = '',
  });

  final String id;
  final String publicLibraryId;
  final String studentUid;
  final String globalStudentCode;
  final String studentEmail;
  final String studentName;
  final String studentPhone;
  final String requestedShift;
  final String status;
  final String fatherName;
  final String address;
  final String gender;
  final String studentPhotoUrl;
  final String requestedShiftId;
  final int? requestedFee;
  final int requestedBillingCycleDays;
  final String requestedRoomId;
  final String requestedRoomName;
  final String requestedSeatDocId;
  final String requestedSeatNumber;
  final String notes;
  final String ownerNote;
  final DateTime? requestedAt;
  final String assignedStudentDocId;
  final String assignedStudentCode;
  final String assignedSeatNumber;
  final String assignedRoomName;
  final String requestType;
  final String claimedStudentCode;
  final String claimedSeatNumber;
  final String claimMatchLevel;
  final String matchedStudentDocId;
  final String matchedStudentName;
  final String matchedStudentCode;
  final String matchedSeatNumber;
  final String matchedRoomName;
  final String matchedPhoneHint;
  final List<String> matchedFields;

  bool get isPending => status.toLowerCase() == 'pending';
  bool get isApproved => status.toLowerCase() == 'approved';
  bool get isRejected => status.toLowerCase() == 'rejected';
  bool get isSeatClaim => requestType.toLowerCase() == 'seat_claim';
  bool get hasExactClaimMatch =>
      isSeatClaim &&
      claimMatchLevel.toLowerCase() == 'exact' &&
      matchedStudentDocId.trim().isNotEmpty;
  bool get hasAnyClaimMatch =>
      isSeatClaim &&
      matchedStudentDocId.trim().isNotEmpty &&
      (claimMatchLevel.toLowerCase() == 'exact' ||
          claimMatchLevel.toLowerCase() == 'partial');
  bool get hasDirectSeatSelection =>
      !isSeatClaim &&
      requestedShiftId.trim().isNotEmpty &&
      requestedSeatDocId.trim().isNotEmpty;

  factory OwnerJoinRequestItem.fromMap(
    String id,
    Map<String, dynamic> json,
  ) {
    DateTime? parseDt(dynamic raw) {
      if (raw is Timestamp) return raw.toDate();
      if (raw is String && raw.trim().isNotEmpty) {
        return DateTime.tryParse(raw.trim());
      }
      if (raw is int) {
        return DateTime.fromMillisecondsSinceEpoch(raw, isUtc: true);
      }
      return null;
    }

    int? parseIntOrNull(dynamic val) {
      if (val == null) return null;
      if (val is int) return val;
      if (val is num) return val.toInt();
      return int.tryParse(val.toString().trim());
    }

    final reqFee = parseIntOrNull(json['requestedFee']);
    final rawMatchedFields = json['matchedFields'];
    final parsedMatchedFields = rawMatchedFields is Iterable
        ? List<String>.unmodifiable(
            rawMatchedFields
                .map((e) => e.toString().trim())
                .where((e) => e.isNotEmpty),
          )
        : const <String>[];
    final rawReqType = (json['requestType'] ?? '').toString().trim();
    return OwnerJoinRequestItem(
      id: id,
      publicLibraryId: (json['publicLibraryId'] ?? '').toString(),
      requestType: rawReqType.isEmpty ? 'new_admission' : rawReqType,
      claimedStudentCode: (json['claimedStudentCode'] ?? '').toString(),
      claimedSeatNumber: (json['claimedSeatNumber'] ?? '').toString(),
      claimMatchLevel:
          (json['claimMatchLevel'] ?? 'none').toString().trim().isEmpty
              ? 'none'
              : (json['claimMatchLevel'] ?? 'none').toString().trim(),
      matchedStudentDocId: (json['matchedStudentDocId'] ?? '').toString(),
      matchedStudentName: (json['matchedStudentName'] ?? '').toString(),
      matchedStudentCode: (json['matchedStudentCode'] ?? '').toString(),
      matchedSeatNumber: (json['matchedSeatNumber'] ?? '').toString(),
      matchedRoomName: (json['matchedRoomName'] ?? '').toString(),
      matchedPhoneHint: (json['matchedPhoneHint'] ?? '').toString(),
      matchedFields: parsedMatchedFields,
      studentUid: (json['studentUid'] ?? '').toString(),
      globalStudentCode: (json['globalStudentCode'] ?? '').toString(),
      studentEmail: (json['studentEmail'] ?? '').toString(),
      studentName: (json['studentName'] ?? '').toString(),
      studentPhone: (json['studentPhone'] ?? '').toString(),
      fatherName: (json['fatherName'] ?? '').toString(),
      address: (json['address'] ?? '').toString(),
      gender: (json['gender'] ?? '').toString(),
      studentPhotoUrl: (json['studentPhotoUrl'] ?? '').toString(),
      requestedShiftId: (json['requestedShiftId'] ?? '').toString(),
      requestedShift: (json['requestedShift'] ?? 'Any Shift').toString(),
      requestedFee: reqFee != null && reqFee > 0 ? reqFee : null,
      requestedBillingCycleDays:
          (parseIntOrNull(json['requestedBillingCycleDays']) ?? 30)
              .clamp(1, 3660),
      requestedRoomId: (json['requestedRoomId'] ?? '').toString(),
      requestedRoomName: (json['requestedRoomName'] ?? '').toString(),
      requestedSeatDocId: (json['requestedSeatDocId'] ?? '').toString(),
      requestedSeatNumber: (json['requestedSeatNumber'] ?? '').toString(),
      status: (json['status'] ?? 'pending').toString(),
      notes: (json['notes'] ?? '').toString(),
      ownerNote: (json['ownerNote'] ?? '').toString(),
      requestedAt: parseDt(json['requestedAt'] ?? json['createdAt']),
      assignedStudentDocId: (json['assignedStudentDocId'] ?? '').toString(),
      assignedStudentCode: (json['assignedStudentCode'] ?? '').toString(),
      assignedSeatNumber: (json['assignedSeatNumber'] ?? '').toString(),
      assignedRoomName: (json['assignedRoomName'] ?? '').toString(),
    );
  }
}

@immutable
class LinkableLibraryStudent {
  const LinkableLibraryStudent({
    required this.id,
    required this.studentName,
    required this.studentCode,
    required this.seatId,
    required this.roomName,
    required this.phoneNumber,
  });

  final String id;
  final String studentName;
  final String studentCode;
  final String seatId;
  final String roomName;
  final String phoneNumber;
}

class StudentAppDirectoryService {
  StudentAppDirectoryService({
    FirebaseFirestore? firestore,
    FirebaseAuth? auth,
    FirebaseFunctions? functions,
  })  : _injectedFirestore = firestore,
        _injectedAuth = auth,
        _injectedFunctions = functions;

  static final StudentAppDirectoryService instance =
      StudentAppDirectoryService();

  static const Duration _timeout = Duration(seconds: 25);
  static const String defaultLibraryId = 'default_library';

  final FirebaseFirestore? _injectedFirestore;
  final FirebaseAuth? _injectedAuth;
  final FirebaseFunctions? _injectedFunctions;

  FirebaseFirestore get _firestore =>
      _injectedFirestore ?? FirebaseFirestore.instance;
  FirebaseAuth get _auth => _injectedAuth ?? FirebaseAuth.instance;
  FirebaseFunctions get _functions =>
      _injectedFunctions ?? FirebaseFunctions.instance;

  String _requireOwnerUid() {
    if (_injectedAuth == null && Firebase.apps.isEmpty) {
      throw Exception('Firebase is not initialized yet.');
    }
    final uid = _auth.currentUser?.uid.trim() ?? '';
    if (uid.isEmpty) {
      throw Exception('Please log in to continue.');
    }
    return uid;
  }

  Map<String, dynamic> _deepStringKeyMap(Map<dynamic, dynamic> raw) {
    final result = <String, dynamic>{};
    raw.forEach((key, value) {
      final k = key.toString();
      if (value is Map) {
        result[k] = _deepStringKeyMap(value);
      } else if (value is List) {
        result[k] = value
            .map((item) => item is Map ? _deepStringKeyMap(item) : item)
            .toList(growable: false);
      } else {
        result[k] = value;
      }
    });
    return result;
  }

  static const Set<String> _rawRpcStatusMessages = <String>{
    'OK',
    'CANCELLED',
    'UNKNOWN',
    'INVALID_ARGUMENT',
    'DEADLINE_EXCEEDED',
    'NOT_FOUND',
    'ALREADY_EXISTS',
    'PERMISSION_DENIED',
    'RESOURCE_EXHAUSTED',
    'FAILED_PRECONDITION',
    'ABORTED',
    'OUT_OF_RANGE',
    'UNIMPLEMENTED',
    'INTERNAL',
    'UNAVAILABLE',
    'DATA_LOSS',
    'UNAUTHENTICATED',
  };

  Future<Map<String, dynamic>> _callDirectory(
    Map<String, dynamic> payload,
  ) async {
    _requireOwnerUid();
    try {
      final result = await _functions
          .httpsCallable(
            'manageStudentAppDirectory',
            options: HttpsCallableOptions(timeout: _timeout),
          )
          .call<dynamic>(payload)
          .timeout(_timeout);
      if (result.data is! Map) {
        throw Exception('Unexpected response from server.');
      }
      return _deepStringKeyMap(result.data as Map);
    } on FirebaseFunctionsException catch (e) {
      final serverMsg = e.message?.trim() ?? '';
      if (serverMsg.isNotEmpty &&
          !_rawRpcStatusMessages.contains(serverMsg.toUpperCase())) {
        throw Exception(serverMsg);
      }
      throw Exception(
        friendlyErrorMessage(e, fallback: 'Student App sync failed.'),
      );
    } catch (e) {
      throw Exception(
        friendlyErrorMessage(e, fallback: 'Student App sync failed.'),
      );
    }
  }

  Future<StudentAppSetupConfig> loadSetup() async {
    final map = await _callDirectory(const <String, dynamic>{
      'action': 'getSetup',
    });
    return StudentAppSetupConfig.fromMap(map);
  }

  Future<StudentAppSetupConfig> saveListing(
      StudentAppSetupConfig config) async {
    await _callDirectory(config.toSavePayload());
    return loadSetup();
  }

  Future<String> uploadLibraryPhoto(String photoBase64) async {
    final clean = photoBase64.trim();
    if (clean.isEmpty) {
      throw Exception('Please select a library photo to upload.');
    }
    final map = await _callDirectory(<String, dynamic>{
      'action': 'uploadLibraryPhoto',
      'photoBase64': clean,
    });
    final url = (map['photoUrl'] ?? '').toString().trim();
    if (url.isEmpty) {
      throw Exception('Photo upload completed without an image URL.');
    }
    return url;
  }

  Future<List<OwnerJoinRequestItem>> loadJoinRequests() async {
    if (_injectedFirestore != null && _injectedFunctions == null) {
      final ownerUid = _requireOwnerUid();
      final snap = await _firestore
          .collection('library_join_requests')
          .where('ownerUid', isEqualTo: ownerUid)
          .get()
          .timeout(_timeout);
      final items = snap.docs
          .map((doc) => OwnerJoinRequestItem.fromMap(doc.id, doc.data()))
          .where((item) => item.status.toLowerCase() != 'cancelled')
          .toList(growable: false);
      items.sort((a, b) {
        final aMs = a.requestedAt?.millisecondsSinceEpoch ?? 0;
        final bMs = b.requestedAt?.millisecondsSinceEpoch ?? 0;
        return bMs.compareTo(aMs);
      });
      return items;
    }

    final map = await _callDirectory(const <String, dynamic>{
      'action': 'listJoinRequests',
    });
    final rawList = map['requests'] as List? ?? const <dynamic>[];
    final items = rawList
        .whereType<Map>()
        .map((item) {
          final json = _deepStringKeyMap(item);
          return OwnerJoinRequestItem.fromMap(
            (json['id'] ?? '').toString(),
            json,
          );
        })
        .where((item) => item.status.toLowerCase() != 'cancelled')
        .toList(growable: false);
    items.sort((a, b) {
      final aMs = a.requestedAt?.millisecondsSinceEpoch ?? 0;
      final bMs = b.requestedAt?.millisecondsSinceEpoch ?? 0;
      return bMs.compareTo(aMs);
    });
    return items;
  }

  Future<void> approveJoinRequest({
    required String requestId,
    required String studentId,
  }) async {
    await _callDirectory(<String, dynamic>{
      'action': 'approveJoinRequest',
      'requestId': requestId.trim(),
      'studentId': studentId.trim(),
    });
  }

  /// One-tap Owner admission for join requests where student selected Shift + Vacant Seat.
  ///
  /// Uses [SeatAssignmentService.createStudentWithEntitlement] so seat schedule overlap,
  /// student code counters, room/dashboard/shift counts, and shift pricing rules stay
  /// 100% identical to manual AddStudentScreen admission.
  Future<String> admitAndApproveJoinRequest(OwnerJoinRequestItem req) async {
    final ownerUid = _requireOwnerUid();
    if (!req.hasDirectSeatSelection) {
      throw Exception('Select Shift and Seat first to admit this student.');
    }

    final libRef = _firestore
        .collection('users')
        .doc(ownerUid)
        .collection('libraries')
        .doc(defaultLibraryId);
    final shiftId = req.requestedShiftId.trim();
    final seatDocId = req.requestedSeatDocId.trim();

    final results = await Future.wait([
      libRef.collection('shifts').doc(shiftId).get(),
      libRef.collection('seats').doc(seatDocId).get(),
      TrustedTimeService.instance.requireFreshUtc(),
    ]);

    final shiftSnap = results[0] as DocumentSnapshot<Map<String, dynamic>>;
    final seatSnap = results[1] as DocumentSnapshot<Map<String, dynamic>>;
    final trustedNowUtc = results[2] as DateTime;

    if (!shiftSnap.exists || shiftSnap.data()?['isActive'] != true) {
      throw const SeatAssignmentException(
        'Selected Shift is no longer active. Please edit admission details.',
      );
    }
    if (!seatSnap.exists || seatSnap.data()?['isActive'] == false) {
      throw const SeatAssignmentException(
        'Selected Seat is unavailable. Please choose another seat.',
      );
    }

    final shiftData = shiftSnap.data()!;
    final seatData = seatSnap.data()!;
    final defaults = ShiftFeeDefaults.fromMap(shiftData);
    final feeAmount =
        defaults.monthlyFee ?? (req.requestedFee?.toDouble() ?? 0);
    final validityDays =
        defaults.billingCycleDays ?? req.requestedBillingCycleDays;
    final safeDays = validityDays > 0 ? validityDays : 30;
    final joinDate = trustedNowUtc;
    final nextDueDate = joinDate.add(Duration(days: safeDays));
    final dailyFee = feeAmount > 0 ? feeAmount / safeDays : 0.0;

    final shiftName = (shiftData['shiftName'] ?? '').toString().trim();
    final shiftStartTime = (shiftData['startTime'] ?? '').toString().trim();
    final shiftEndTime = (shiftData['endTime'] ?? '').toString().trim();
    final roomId =
        (seatData['roomId'] ?? req.requestedRoomId).toString().trim();
    final roomName =
        (seatData['roomName'] ?? req.requestedRoomName).toString().trim();
    final seatNumber = (seatData['seatNumber'] ??
            seatData['seatLabel'] ??
            seatData['seatNo'] ??
            seatData['sheetNo'] ??
            req.requestedSeatNumber)
        .toString()
        .trim();
    final sheetNoRaw = seatData['sheetNo'] ?? seatData['seatNo'];
    final sheetNo = sheetNoRaw is num
        ? sheetNoRaw.toInt()
        : int.tryParse(sheetNoRaw?.toString() ?? '') ?? 0;

    String dateText(DateTime date) => '${date.day.toString().padLeft(2, '0')}/'
        '${date.month.toString().padLeft(2, '0')}/'
        '${date.year}';

    final studentDoc = libRef.collection('students').doc();
    final studentName = req.studentName.trim();
    final phone = req.studentPhone.trim();
    final gender = req.gender.trim().isEmpty ? 'Male' : req.gender.trim();
    final studentData = <String, dynamic>{
      'id': studentDoc.id,
      'ownerUid': ownerUid,
      'libraryId': defaultLibraryId,
      'studentName': studentName,
      'studentNameLower': studentName.toLowerCase(),
      'fatherName': req.fatherName.trim(),
      'gender': gender,
      'photoUrl': req.studentPhotoUrl.trim(),
      'phoneNumber': phone,
      'phoneNumberSearch': phone,
      'mobile': phone,
      'homePhone': '',
      'address': req.address.trim(),
      'seatId': seatNumber,
      'seatIdLower': seatNumber.toLowerCase(),
      'roomId': roomId,
      'roomName': roomName,
      'seatDocId': seatDocId,
      'sheetNo': sheetNo,
      'shiftId': shiftId,
      'shiftName': shiftName,
      'shiftStartTime': shiftStartTime,
      'shiftEndTime': shiftEndTime,
      'studentType': 'Seat Booked',
      'status': 'booked',
      'feeStatus': feeAmount > 0 ? 'pending' : 'paid',
      'feeAmount': feeAmount.toDouble(),
      'currentCycleFee': feeAmount.toDouble(),
      'feeMode': StudentModel.feeModeShiftDefault,
      'paidFee': 0.0,
      'totalPaid': 0.0,
      'pendingFee': feeAmount.toDouble(),
      'totalPending': feeAmount.toDouble(),
      'dailyFee': double.parse(dailyFee.toStringAsFixed(2)),
      'overdueDays': overdueDaysAt(
        dueDate: nextDueDate,
        trustedNowUtc: trustedNowUtc,
      ),
      'validityDays': safeDays,
      'joinDate': Timestamp.fromDate(joinDate),
      'joinDateText': dateText(joinDate),
      'dueDate': dateText(nextDueDate),
      'nextDueDate': Timestamp.fromDate(nextDueDate),
      'isPending': feeAmount > 0,
      'isDeleted': false,
      'source': 'student_app_join_request',
      'joinRequestId': req.id,
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    };

    final statsRef = libRef.collection('dashboard_stats').doc('current');
    final creationResult = await SeatAssignmentService(firestore: _firestore)
        .createStudentWithEntitlement(
      ownerUid: ownerUid,
      libraryId: defaultLibraryId,
      studentRef: studentDoc,
      studentData: studentData,
      assignment: SeatAssignmentDraft(seatId: seatDocId, shiftId: shiftId),
      writeExistingBusinessData: (transaction, context) {
        transaction.set(
          statsRef,
          {
            'studentCount': FieldValue.increment(1),
            'totalStudents': FieldValue.increment(1),
            'activeStudents': FieldValue.increment(1),
            'availableSeats': FieldValue.increment(
              context.physicalSeatBecameOccupied ? -1 : 0,
            ),
            'totalFee': FieldValue.increment(feeAmount),
            'pending': FieldValue.increment(feeAmount),
            'revenue': FieldValue.increment(0),
            'earning': FieldValue.increment(0),
            'updatedAt': FieldValue.serverTimestamp(),
          },
          SetOptions(merge: true),
        );
        if (context.physicalSeatBecameOccupied && roomId.isNotEmpty) {
          transaction.set(
            libRef.collection('rooms').doc(roomId),
            {
              'occupiedSeats': FieldValue.increment(1),
              'vacantSeats': FieldValue.increment(-1),
              if (feeAmount > 0) 'pendingSeats': FieldValue.increment(1),
              'updatedAt': FieldValue.serverTimestamp(),
            },
            SetOptions(merge: true),
          );
        }
        transaction.set(
          libRef.collection('shifts').doc(shiftId),
          {
            'studentsCount': FieldValue.increment(1),
            'updatedAt': FieldValue.serverTimestamp(),
          },
          SetOptions(merge: true),
        );
      },
    );

    OwnerDataChangeNotifier.instance.notifySeatAssignmentChanged(
      ownerUid: ownerUid,
      studentId: creationResult.studentId,
      changeId: creationResult.assignmentId.isNotEmpty
          ? creationResult.assignmentId
          : 'admit:${creationResult.studentId}',
      seatId: seatDocId,
      shiftId: shiftId,
    );
    OwnerDataChangeNotifier.instance.notifyStudentChanged(
      ownerUid: ownerUid,
      studentId: creationResult.studentId,
    );

    await approveJoinRequest(
      requestId: req.id,
      studentId: creationResult.studentId,
    );

    return creationResult.studentId;
  }

  Future<void> rejectJoinRequest({
    required String requestId,
    String ownerNote = '',
  }) async {
    await _callDirectory(<String, dynamic>{
      'action': 'rejectJoinRequest',
      'requestId': requestId.trim(),
      'ownerNote': ownerNote.trim(),
    });
  }

  Future<List<LinkableLibraryStudent>> loadExistingStudentsForLink() async {
    final ownerUid = _requireOwnerUid();
    final libRef = _firestore
        .collection('users')
        .doc(ownerUid)
        .collection('libraries')
        .doc(defaultLibraryId);
    final [studentsSnap, linksSnap] = await Future.wait([
      libRef
          .collection('students')
          .where('isDeleted', isEqualTo: false)
          .get()
          .timeout(_timeout),
      libRef.collection('student_app_links').get().timeout(_timeout),
    ]);

    final linkedStudentIds = <String>{};
    for (final doc in linksSnap.docs) {
      final authUid = (doc.data()['studentAuthUid'] ?? '').toString().trim();
      if (authUid.isNotEmpty) {
        linkedStudentIds.add(doc.id);
      }
    }

    final students = <LinkableLibraryStudent>[];
    for (final doc in studentsSnap.docs) {
      if (linkedStudentIds.contains(doc.id)) continue;
      final d = doc.data();
      students.add(
        LinkableLibraryStudent(
          id: doc.id,
          studentName: (d['studentName'] ?? '').toString(),
          studentCode: (d['studentCode'] ?? '').toString(),
          seatId: (d['seatId'] ?? '').toString(),
          roomName: (d['roomName'] ?? '').toString(),
          phoneNumber: (d['phoneNumber'] ?? '').toString(),
        ),
      );
    }
    students.sort(
      (a, b) => a.studentName.toLowerCase().compareTo(
            b.studentName.toLowerCase(),
          ),
    );
    return students;
  }
}
