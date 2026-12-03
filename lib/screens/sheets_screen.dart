import '../widgets/global_search_button.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../services/safe_firestore_write_service.dart';
import '../services/seat_assignment_service.dart';
import '../services/seat_entitlement_service.dart';
import '../widgets/add_room_dialog.dart';
import '../widgets/seat_detail_sheet.dart';
import 'add_student_screen.dart';
import 'change_seat_screen.dart';
import 'student_view_screen.dart';



class SheetsScreen extends StatefulWidget {
  const SheetsScreen({super.key});

  @override
  State<SheetsScreen> createState() => _SheetsScreenState();
}
class _SheetsScreenState extends State<SheetsScreen> {
  String selectedRoomId = 'all';


  String selectedStatus = 'all';
  String searchText = '';
  bool gridView = true;
  bool isWorking = false;

  String get uid => FirebaseAuth.instance.currentUser!.uid;

  DocumentReference<Map<String, dynamic>> get libraryDoc => FirebaseFirestore
      .instance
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

  CollectionReference<Map<String, dynamic>> get deletedRecordsRef =>
      libraryDoc.collection('deleted_records');

  CollectionReference<Map<String, dynamic>> get activityLogsRef =>
      libraryDoc.collection('activity_logs');

  DocumentReference<Map<String, dynamic>> get dashboardStatsDoc =>
      libraryDoc.collection('dashboard_stats').doc('current');

  Query<Map<String, dynamic>> get activeSeatsQuery {
    return seatsRef.orderBy('seatNo', descending: false);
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

  bool _isBookedType(String type) {
    final t = type.trim().toLowerCase();
    return t == 'booked' || t == 'seat booked';
  }

  bool isOccupied(String status) {
    final s = status.trim().toLowerCase();

    return s == 'paid' ||
        s == 'booked' ||
        s == 'seat booked' ||
        s == 'occupied';
  }

  bool isPending(String status) => status.trim().toLowerCase() == 'pending';

  Color statusColor(String status) {
    final s = status.trim().toLowerCase();

    if (s == 'pending') {
      return const Color(0xffef4444); // Red
    }

    if (s == 'paid' ||
        s == 'booked' ||
        s == 'occupied' ||
        s == 'seat booked') {
      return const Color(0xff16a34a); // Green
    }

    return const Color(0xffff9800); // Orange
  }

  String statusText(String status) {
    final s = status.trim().toLowerCase();
    if (s == 'pending') return 'Pending';
    if (isOccupied(s)) return 'Occupied';
    return 'Vacant';
  }


  String _dateText() {
    final d = DateTime.now();
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
    ];
    return '${d.day.toString().padLeft(2, '0')} ${months[d.month - 1]} ${d.year}';
  }

  void showMsg(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  void _setWorking(bool value) {
    if (!mounted) return;
    setState(() => isWorking = value);
  }

  Future<void> _logActivity({
    required String action,
    required String module,
    String? recordId,
    Map<String, dynamic>? data,
  }) async {
    try {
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
    } catch (_) {}
  }

  Map<String, String> _roomNameMap(
      List<QueryDocumentSnapshot<Map<String, dynamic>>> rooms,
      ) {
    return {
      for (final r in rooms) r.id: r.data()['roomName']?.toString() ?? 'Room',
    };
  }
  List<Map<String, dynamic>> _buildSeats(
      List<QueryDocumentSnapshot<Map<String, dynamic>>> rooms,
      List<QueryDocumentSnapshot<Map<String, dynamic>>> seatDocs,
      ) {
    final names = _roomNameMap(rooms);

    final codes = {
      for (final r in rooms)
        r.id: r.data()['roomCode']?.toString().trim().toUpperCase() ?? ''
    };

    final seats = seatDocs.map((doc) {
      final data = Map<String, dynamic>.from(doc.data());

      final roomId = data['roomId']?.toString() ?? '';
      final roomName = data['roomName']?.toString() ?? names[roomId] ?? 'Room';

      final seatNo = _toInt(data['seatNo'] ?? data['sheetNo']);
      final roomCodeFromSeat =
          data['roomCode']?.toString().trim().toUpperCase() ?? '';
      final roomCodeFromRoom = codes[roomId] ?? '';

      final finalRoomCode =
      roomCodeFromSeat.isNotEmpty ? roomCodeFromSeat : roomCodeFromRoom;

      final oldSeatCode = data['seatCode']?.toString().trim() ?? '';
      final studentId = data['studentId']?.toString() ?? '';
      final studentName = data['studentName']?.toString() ?? '';

      final pendingFee = studentId.isNotEmpty || studentName.isNotEmpty
          ? _toDouble(data['pendingFee'])
          : 0.0;

      String finalStatus = data['status']?.toString() ?? 'empty';

      if (pendingFee > 0) {
        finalStatus = 'pending';
      } else if (finalStatus.trim().toLowerCase() == 'pending') {
        finalStatus = 'paid';
      }

      final seatCode = oldSeatCode.isNotEmpty
          ? oldSeatCode
          : finalRoomCode.isNotEmpty
          ? '$finalRoomCode-$seatNo'
          : 'S-$seatNo';

      return {
        ...data,
        'seatDocId': doc.id,
        'roomId': roomId,
        'roomName': roomName,
        'roomCode': finalRoomCode,
        'seatNo': seatNo,
        'sheetNo': _toInt(data['sheetNo'] ?? data['seatNo']),
        'seatCode': seatCode,
        'seatLabel': seatCode,
        'status': finalStatus,
        'studentId': studentId,
        'studentName': studentName,
        'fatherName': data['fatherName']?.toString() ?? '',
        'mobile':
        data['mobile']?.toString() ?? data['phoneNumber']?.toString() ?? '',
        'pendingFee': pendingFee,
      };

    }).toList();

    seats.sort((a, b) {
      final roomCompare =
      a['roomName'].toString().compareTo(b['roomName'].toString());
      if (roomCompare != 0) return roomCompare;

      return _toInt(a['seatNo']).compareTo(_toInt(b['seatNo']));
    });

    return seats;
  }

  List<Map<String, dynamic>> _filterSeats(List<Map<String, dynamic>> seats) {
    return seats.where((seat) {
      final status = seat['status']?.toString() ?? 'empty';
      final q = searchText.trim().toLowerCase();

      final studentName = (seat['studentName'] ?? '').toString().toLowerCase();
      final mobile = (seat['mobile'] ?? '').toString().toLowerCase();
      final roomName = (seat['roomName'] ?? '').toString().toLowerCase();
      final roomCode = (seat['roomCode'] ?? '').toString().toLowerCase();
      final seatCode = (seat['seatCode'] ?? '').toString().toLowerCase();

      if (selectedRoomId != 'all') {
        final selectedRoom = seat['roomId']?.toString() ?? '';
        final selectedRoomName = roomName;

        if (selectedRoom != selectedRoomId &&
            selectedRoomName != selectedRoomId.toLowerCase()) {
          return false;
        }
      }

      if (selectedStatus == 'occupied' && !isOccupied(status)) return false;
      if (selectedStatus == 'vacant' && status != 'empty') return false;
      if (selectedStatus == 'pending' && status != 'pending') return false;

      if (q.isNotEmpty) {
        return studentName.contains(q) ||
            mobile.contains(q) ||
            roomName.contains(q) ||
            roomCode.contains(q) ||
            seatCode.contains(q);
      }

      return true;
    }).toList();
  }

  bool _isLegacyOccupiedSeat(Map<String, dynamic> seat) {
    final status = (seat['status'] ?? '').toString();
    final rawCount = seat['activeAssignmentCount'];
    final assignmentCount = rawCount is num
        ? rawCount.toInt()
        : int.tryParse(rawCount?.toString() ?? '') ?? 0;
    return assignmentCount > 0 || isOccupied(status);
  }

  Map<String, int> _statusDelta(String oldStatus, String newStatus) {
    final oldOccupied = isOccupied(oldStatus);
    final newOccupied = isOccupied(newStatus);
    final oldPending = isPending(oldStatus);
    final newPending = isPending(newStatus);

    return {
      'occupiedSeats': (newOccupied ? 1 : 0) - (oldOccupied ? 1 : 0),
      'vacantSeats': (!newOccupied ? 1 : 0) - (!oldOccupied ? 1 : 0),
      'pendingSeats': (newPending ? 1 : 0) - (oldPending ? 1 : 0),
      'availableSeats': (!newOccupied ? 1 : 0) - (!oldOccupied ? 1 : 0),
    };
  }

  Map<String, FieldValue> _roomStatusIncrement(Map<String, int> delta) {
    final map = <String, FieldValue>{};
    if ((delta['occupiedSeats'] ?? 0) != 0) {
      map['occupiedSeats'] = FieldValue.increment(delta['occupiedSeats']!);
    }
    if ((delta['vacantSeats'] ?? 0) != 0) {
      map['vacantSeats'] = FieldValue.increment(delta['vacantSeats']!);
    }
    if ((delta['pendingSeats'] ?? 0) != 0) {
      map['pendingSeats'] = FieldValue.increment(delta['pendingSeats']!);
    }
    return map;
  }

  Map<String, FieldValue> _dashboardStatusIncrement(Map<String, int> delta) {
    final map = <String, FieldValue>{};
    if ((delta['availableSeats'] ?? 0) != 0) {
      map['availableSeats'] = FieldValue.increment(delta['availableSeats']!);
    }
    return map;
  }


  Future<void> addRoom() async {
    final created = await showAddRoomDialog(context);
    if (!mounted || created == null) {
      return;
    }

    _setWorking(true);
    try {
      if (created.roomId.isNotEmpty) {
        await _logActivity(
          action: 'create',
          module: 'rooms',
          recordId: created.roomId,
          data: created.toActivityData(),
        );
      }

      if (!mounted) {
        return;
      }

      showMsg(created.successMessage);
    } finally {
      _setWorking(false);
    }
  }
  Future<void> addSeatToSelectedRoom(
      List<QueryDocumentSnapshot<Map<String, dynamic>>> rooms,
      ) async {
    if (selectedRoomId == 'all') {
      showMsg(
        'Please select a single room first.',
      );
      return;
    }

    final selectedRooms = rooms
        .where(
          (room) => room.id == selectedRoomId,
    )
        .toList();

    if (selectedRooms.isEmpty) {
      showMsg(
        'Selected room not found.',
      );
      return;
    }

    _setWorking(true);

    try {
      final result =
      await SeatEntitlementService.instance
          .addSeatToRoom(
        roomId: selectedRoomId,
      );

      final seatId =
          result['seatId']?.toString() ?? '';

      final seatNo =
      _toInt(result['seatNo']);

      if (seatId.isNotEmpty) {
        await _logActivity(
          action: 'create',
          module: 'seats',
          recordId: seatId,
          data: {
            'roomId': selectedRoomId,
            'seatNo': seatNo,
          },
        );
      }

      if (!mounted) {
        return;
      }

      final remaining =
      result['remainingSeats'];

      if (remaining is num) {
        showMsg(
          'Seat added successfully. '
              '${remaining.toInt()} seat(s) remaining in your plan.',
        );
      } else {
        showMsg(
          'Seat added successfully.',
        );
      }
    } on SeatEntitlementException catch (e) {
      if (!mounted) {
        return;
      }

      showMsg(e.message);
    } catch (e) {
      if (!mounted) {
        return;
      }

      showMsg(
        'Failed to add seat: $e',
      );
    } finally {
      _setWorking(false);
    }
  }

  Future<void> editRoom(String roomId, String currentName) async {
    final ctrl = TextEditingController(text: currentName);
    final save = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Edit Room'),
        content: TextField(
          controller: ctrl,
          decoration: const InputDecoration(labelText: 'Room Name'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Save'),
          ),
        ],
      ),
    );

    final newName = ctrl.text.trim();
    ctrl.dispose();

    if (save != true) return;
    if (!mounted) return;
    if (newName.isEmpty) {
      showMsg('Please enter room name.');
      return;
    }
    if (newName == currentName) {
      showMsg('No change found.');
      return;
    }

    _setWorking(true);
    try {
      final seatSnap = await seatsRef.where('roomId', isEqualTo: roomId).get();
      final batch = FirebaseFirestore.instance.batch();

      batch.update(roomsRef.doc(roomId), {
        'roomName': newName,
        'roomNameLower': newName.toLowerCase(),
        'updatedAt': FieldValue.serverTimestamp(),
      });

      for (final seat in seatSnap.docs) {
        batch.update(seat.reference, {
          'roomName': newName,
          'roomNameLower': newName.toLowerCase(),
          'updatedAt': FieldValue.serverTimestamp(),
        });
      }

      await SafeFirestoreWriteService.instance.commitGuardedBatch(batch);
      await _logActivity(
        action: 'update',
        module: 'rooms',
        recordId: roomId,
        data: {'oldName': currentName, 'newName': newName},
      );

      if (!mounted) return;
      showMsg('Room updated successfully.');
    } catch (e) {
      if (!mounted) return;
      showMsg('Failed to update room: $e');
    } finally {
      _setWorking(false);
    }
  }

  Future<void> deleteRoom(String roomId, String roomName) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete Room'),
        content: Text(
          'Deleting "$roomName" will delete all seats in this room. Assigned students will be moved to deleted records. Continue?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.red,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (ok != true) return;
    if (!mounted) return;

    _setWorking(true);
    try {
      final seatSnap = await seatsRef.where('roomId', isEqualTo: roomId).get();
      final studentIds = seatSnap.docs
          .map((s) => s.data()['studentId']?.toString() ?? '')
          .where((id) => id.isNotEmpty)
          .toSet()
          .toList();

      final studentDocs = <DocumentSnapshot<Map<String, dynamic>>>[];
      for (final id in studentIds) {
        studentDocs.add(await studentsRef.doc(id).get());
      }

      final batch = FirebaseFirestore.instance.batch();
      int occupiedCount = 0;
      int pendingSeatCount = 0;
      int activeStudentReduction = 0;
      double pendingReduction = 0;
      double feeReduction = 0;

      for (final seat in seatSnap.docs) {
        final status = seat.data()['status']?.toString() ?? 'empty';
        if (isOccupied(status)) occupiedCount++;
        if (isPending(status)) pendingSeatCount++;
        batch.delete(seat.reference);
      }

      for (final student in studentDocs) {
        if (!student.exists || student.data() == null) continue;
        final data = student.data()!;
        final booked = _isBookedType(data['studentType']?.toString() ?? '');
        if (booked) activeStudentReduction++;
        pendingReduction += _toDouble(data['pendingFee']);
        feeReduction += booked ? _toDouble(data['feeAmount']) : 0;

        batch.set(deletedRecordsRef.doc(student.id), {
          ...data,
          'originalId': student.id,
          'module': 'students',
          'deletedReason': 'Room deleted',
          'deletedAt': FieldValue.serverTimestamp(),
        });
        batch.delete(studentsRef.doc(student.id));
      }

      batch.delete(roomsRef.doc(roomId));

      batch.set(dashboardStatsDoc, {
        'totalSeats': FieldValue.increment(-seatSnap.docs.length),
        'availableSeats': FieldValue.increment(-(seatSnap.docs.length - occupiedCount)),
        'studentCount': FieldValue.increment(-studentDocs.where((e) => e.exists).length),
        'totalStudents': FieldValue.increment(-studentDocs.where((e) => e.exists).length),
        'activeStudents': FieldValue.increment(-activeStudentReduction),
        'pending': FieldValue.increment(-pendingReduction),
        'totalFee': FieldValue.increment(-feeReduction),
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      await SafeFirestoreWriteService.instance.commitGuardedBatch(batch);
      await _logActivity(
        action: 'delete',
        module: 'rooms',
        recordId: roomId,
        data: {
          'roomName': roomName,
          'deletedSeats': seatSnap.docs.length,
          'deletedStudents': studentDocs.where((e) => e.exists).length,
          'occupiedSeats': occupiedCount,
          'pendingSeats': pendingSeatCount,
        },
      );

      if (!mounted) return;
      if (selectedRoomId == roomId) setState(() => selectedRoomId = 'all');
      showMsg('Room deleted successfully.');
    } catch (e) {
      if (!mounted) return;
      showMsg('Failed to delete room: $e');
    } finally {
      _setWorking(false);
    }
  }

  Future<void> markSeatVacant(Map<String, dynamic> seat) async {
    final seatId = seat['seatDocId']?.toString() ?? '';
    final roomId = seat['roomId']?.toString() ?? '';
    final studentId = seat['studentId']?.toString() ?? '';
    final oldStatus = seat['status']?.toString() ?? 'empty';

    if (seatId.isEmpty || roomId.isEmpty) {
      showMsg('Invalid seat data.');
      return;
    }
    if (oldStatus == 'empty' && studentId.isEmpty) {
      showMsg('Seat is already vacant.');
      return;
    }

    _setWorking(true);
    try {
      DocumentSnapshot<Map<String, dynamic>>? student;
      if (studentId.isNotEmpty) {
        student = await studentsRef.doc(studentId).get();
      }

      final batch = FirebaseFirestore.instance.batch();
      final delta = _statusDelta(oldStatus, 'empty');

      if (student != null && student.exists && student.data() != null) {
        final data = student.data()!;
        final booked = _isBookedType(data['studentType']?.toString() ?? '');
        final pending = _toDouble(data['pendingFee']);
        final fee = _toDouble(data['feeAmount']);

        batch.set(deletedRecordsRef.doc(studentId), {
          ...data,
          'originalId': studentId,
          'module': 'students',
          'deletedReason': 'Seat marked vacant',
          'deletedAt': FieldValue.serverTimestamp(),
        });

        batch.delete(studentsRef.doc(studentId));

        batch.set(dashboardStatsDoc, {
          'studentCount': FieldValue.increment(-1),
          'totalStudents': FieldValue.increment(-1),
          'activeStudents': FieldValue.increment(booked ? -1 : 0),
          'pending': FieldValue.increment(-pending),
          'totalFee': FieldValue.increment(booked ? -fee : 0),
          ..._dashboardStatusIncrement(delta),
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      } else {
        batch.set(dashboardStatsDoc, {
          ..._dashboardStatusIncrement(delta),
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      }

      batch.set(seatsRef.doc(seatId), {
        'status': 'empty',
        'studentId': '',
        'studentName': '',
        'fatherName': '',
        'mobile': '',
        'pendingFee': 0,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      batch.update(roomsRef.doc(roomId), {
        ..._roomStatusIncrement(delta),
        'updatedAt': FieldValue.serverTimestamp(),
      });

      await SafeFirestoreWriteService.instance.commitGuardedBatch(batch);
      await _logActivity(
        action: 'update',
        module: 'seats',
        recordId: seatId,
        data: {'oldStatus': oldStatus, 'newStatus': 'empty'},
      );

      if (!mounted) return;
      showMsg('Seat marked as vacant.');
    } catch (e) {
      if (!mounted) return;
      showMsg('Failed to mark seat vacant: $e');
    } finally {
      _setWorking(false);
    }
  }

  Future<void> updateSeatStatus(Map<String, dynamic> seat, String status) async {
    final seatId = seat['seatDocId']?.toString() ?? '';
    final roomId = seat['roomId']?.toString() ?? '';
    final oldStatus = seat['status']?.toString() ?? 'empty';

    if (seatId.isEmpty || roomId.isEmpty) {
      showMsg('Invalid seat data.');
      return;
    }
    if (oldStatus == status) {
      showMsg('No change found.');
      return;
    }

    _setWorking(true);
    try {
      final delta = _statusDelta(oldStatus, status);
      final batch = FirebaseFirestore.instance.batch();

      batch.set(seatsRef.doc(seatId), {
        'status': status,
        'pendingFee': status == 'pending' ? _toDouble(seat['pendingFee']) : 0,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      batch.update(roomsRef.doc(roomId), {
        ..._roomStatusIncrement(delta),
        'updatedAt': FieldValue.serverTimestamp(),
      });

      batch.set(dashboardStatsDoc, {
        ..._dashboardStatusIncrement(delta),
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      await SafeFirestoreWriteService.instance.commitGuardedBatch(batch);
      await _logActivity(
        action: 'update',
        module: 'seats',
        recordId: seatId,
        data: {'oldStatus': oldStatus, 'newStatus': status},
      );

      if (!mounted) return;
      showMsg('Seat status updated successfully.');
    } catch (e) {
      if (!mounted) return;
      showMsg('Failed to update seat status: $e');
    } finally {
      _setWorking(false);
    }
  }

  Future<void> editSeat(Map<String, dynamic> seat) async {
    final nameCtrl = TextEditingController(text: seat['studentName']?.toString() ?? '');
    final fatherCtrl = TextEditingController(text: seat['fatherName']?.toString() ?? '');
    final mobileCtrl = TextEditingController(text: seat['mobile']?.toString() ?? '');
    final pendingCtrl = TextEditingController(text: (_toDouble(seat['pendingFee'])).toString());

    final save = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Edit Seat S-${_toInt(seat['seatNo']).toString().padLeft(2, '0')}'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'Student Name')),
              TextField(controller: fatherCtrl, decoration: const InputDecoration(labelText: 'Father Name')),
              TextField(controller: mobileCtrl, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Mobile')),
              TextField(controller: pendingCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Pending Fee')),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancel')),
          ElevatedButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Save')),
        ],
      ),
    );

    final name = nameCtrl.text.trim();
    final father = fatherCtrl.text.trim();
    final mobile = mobileCtrl.text.trim();
    final pending = double.tryParse(pendingCtrl.text.trim()) ?? 0;

    nameCtrl.dispose();
    fatherCtrl.dispose();
    mobileCtrl.dispose();
    pendingCtrl.dispose();

    if (save != true) return;
    if (!mounted) return;

    final seatId = seat['seatDocId']?.toString() ?? '';
    final roomId = seat['roomId']?.toString() ?? '';
    final oldStatus = seat['status']?.toString() ?? 'empty';
    final newStatus = name.isEmpty ? 'empty' : pending > 0 ? 'pending' : 'paid';

    if (seatId.isEmpty || roomId.isEmpty) {
      showMsg('Invalid seat data.');
      return;
    }

    _setWorking(true);
    try {
      final delta = _statusDelta(oldStatus, newStatus);
      final batch = FirebaseFirestore.instance.batch();

      batch.set(seatsRef.doc(seatId), {
        'studentName': name,
        'fatherName': father,
        'mobile': mobile,
        'pendingFee': pending,
        'status': newStatus,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      final roomInc = _roomStatusIncrement(delta);
      if (roomInc.isNotEmpty) {
        batch.update(roomsRef.doc(roomId), {
          ...roomInc,
          'updatedAt': FieldValue.serverTimestamp(),
        });
      }

      final dashInc = _dashboardStatusIncrement(delta);
      if (dashInc.isNotEmpty) {
        batch.set(dashboardStatsDoc, {
          ...dashInc,
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      }

      await SafeFirestoreWriteService.instance.commitGuardedBatch(batch);
      await _logActivity(
        action: 'update',
        module: 'seats',
        recordId: seatId,
        data: {'oldStatus': oldStatus, 'newStatus': newStatus},
      );

      if (!mounted) return;
      showMsg('Seat updated successfully.');
    } catch (e) {
      if (!mounted) return;
      showMsg('Failed to update seat: $e');
    } finally {
      _setWorking(false);
    }
  }

  Future<void> deleteSeat(Map<String, dynamic> seat) async {
    if (isOccupied(seat['status']?.toString() ?? 'empty')) {
      showMsg('Please mark this seat vacant before deleting it.');
      return;
    }

    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete Seat'),
        content: const Text('Do you want to delete this vacant seat?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red, foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (ok != true) return;
    if (!mounted) return;

    final seatId = seat['seatDocId']?.toString() ?? '';
    final roomId = seat['roomId']?.toString() ?? '';

    if (seatId.isEmpty || roomId.isEmpty) {
      showMsg('Invalid seat data.');
      return;
    }

    _setWorking(true);
    try {
      await SeatAssignmentService().assertSeatCanBeDeleted(
        ownerUid: uid,
        libraryId: 'default_library',
        seatId: seatId,
      );
      final batch = FirebaseFirestore.instance.batch();

      batch.delete(seatsRef.doc(seatId));

      batch.update(roomsRef.doc(roomId), {
        'totalSeats': FieldValue.increment(-1),
        'vacantSeats': FieldValue.increment(-1),
        'updatedAt': FieldValue.serverTimestamp(),
      });

      batch.set(dashboardStatsDoc, {
        'totalSeats': FieldValue.increment(-1),
        'availableSeats': FieldValue.increment(-1),
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      await SafeFirestoreWriteService.instance.commitGuardedBatch(batch);
      await _logActivity(
        action: 'delete',
        module: 'seats',
        recordId: seatId,
        data: {'roomId': roomId, 'seatNo': seat['seatNo']},
      );

      if (!mounted) return;
      showMsg('Seat deleted successfully.');
    } catch (e) {
      if (!mounted) return;
      showMsg('Failed to delete seat: $e');
    } finally {
      _setWorking(false);
    }
  }

  Future<void> openSeat(Map<String, dynamic> seat) async {
    if (!mounted) return;
    final authoritativeSeatId =
        (seat['seatDocId'] ?? '').toString().trim();
    if (authoritativeSeatId.isNotEmpty) {
      final seatNumber = (seat['seatCode'] ??
              seat['seatLabel'] ??
              'S-${_toInt(seat['seatNo']).toString().padLeft(2, '0')}')
          .toString();
      await showModalBottomSheet<void>(
        context: context,
        backgroundColor: Colors.transparent,
        isScrollControlled: true,
        builder: (sheetContext) => SeatDetailSheet(
          ownerUid: uid,
          libraryId: 'default_library',
          seatId: authoritativeSeatId,
          seatNumber: seatNumber,
          roomName: (seat['roomName'] ?? 'Room').toString(),
          legacyStudentId: (seat['studentId'] ?? '').toString().trim().isNotEmpty
              ? (seat['studentId'] ?? '').toString()
              : _isLegacyOccupiedSeat(seat)
                  ? 'unresolved_legacy_occupancy'
                  : '',
          onViewStudent: (_, student) {
            Navigator.pop(sheetContext);
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => StudentViewScreen(student: student),
              ),
            );
          },
          onPayFee: (_, student) {
            Navigator.pop(sheetContext);
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => StudentViewScreen(student: student),
              ),
            );
          },
          onChangeSeat: (_, student) {
            Navigator.pop(sheetContext);
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => ChangeSeatScreen(student: student),
              ),
            );
          },
          onChangeShift: (_, student) {
            Navigator.pop(sheetContext);
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => AddStudentScreen(student: student),
              ),
            );
          },
        ),
      );
      return;
    }
    await showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (sheetContext) => Container(
        padding: const EdgeInsets.all(18),
        decoration: const BoxDecoration(
          color: Color(0xfff8fbff),
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
        child: SafeArea(
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Seat S-${_toInt(seat['seatNo']).toString().padLeft(2, '0')}',
                  style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900),
                ),
                const SizedBox(height: 12),
                _detailTile(Icons.meeting_room, 'Room', seat['roomName'].toString()),
                _detailTile(
                  Icons.person,
                  'Student',
                  (seat['studentName'] ?? '').toString().isEmpty
                      ? 'Vacant Seat'
                      : seat['studentName'].toString(),
                ),
                _detailTile(
                  Icons.phone,
                  'Mobile',
                  (seat['mobile'] ?? '').toString().isEmpty ? 'N/A' : seat['mobile'].toString(),
                ),
                _detailTile(Icons.currency_rupee, 'Pending Fee', '₹ ${seat['pendingFee'] ?? 0}'),
                _actionTile(
                  color: const Color(0xff2563eb),
                  icon: Icons.edit,
                  title: 'Edit Seat Details',
                  onTap: () {
                    Navigator.pop(sheetContext);
                    editSeat(seat);
                  },
                ),
                _actionTile(
                  color: const Color(0xffff9800),
                  icon: Icons.event_seat,
                  title: 'Mark Vacant',
                  onTap: () {
                    Navigator.pop(sheetContext);
                    markSeatVacant(seat);
                  },
                ),
                _actionTile(
                  color: const Color(0xff16a34a),
                  icon: Icons.check_circle,
                  title: 'Mark Occupied',
                  onTap: () {
                    Navigator.pop(sheetContext);
                    updateSeatStatus(seat, 'paid');
                  },
                ),
                _actionTile(
                  color: const Color(0xffef4444),
                  icon: Icons.schedule,
                  title: 'Mark Pending',
                  onTap: () {
                    Navigator.pop(sheetContext);
                    updateSeatStatus(seat, 'pending');
                  },
                ),
                _actionTile(
                  color: Colors.red,
                  icon: Icons.delete,
                  title: 'Delete Seat',
                  onTap: () {
                    Navigator.pop(sheetContext);
                    deleteSeat(seat);
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _detailTile(IconData icon, String title, String value) => Container(
    margin: const EdgeInsets.only(bottom: 9),
    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
    child: ListTile(
      leading: Icon(icon, color: const Color(0xff5b35d5)),
      title: Text(title),
      subtitle: Text(value, style: const TextStyle(fontWeight: FontWeight.w800)),
    ),
  );

  Widget _actionTile({
    required Color color,
    required IconData icon,
    required String title,
    required VoidCallback onTap,
  }) =>
      Container(
        margin: const EdgeInsets.only(bottom: 8),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
        child: ListTile(
          leading: CircleAvatar(
            backgroundColor: color.withOpacity(.15),
            child: Icon(icon, color: color),
          ),
          title: Text(title, style: TextStyle(color: color, fontWeight: FontWeight.w800)),
          onTap: onTap,
        ),
      );

  Widget _header() => Container(
    padding: const EdgeInsets.fromLTRB(14, 14, 14, 34),
    decoration: const BoxDecoration(
      gradient: LinearGradient(colors: [Color(0xff0f172a), Color(0xff312e81), Color(0xff4c1d95)]),
    ),
    child: SafeArea(
      bottom: false,
      child: Row(
        children: [
          IconButton(
            onPressed: () => Navigator.pop(context),
            icon: const Icon(Icons.menu_rounded, color: Colors.white, size: 30),
          ),
          Container(
            height: 52,
            width: 52,
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(.14),
              borderRadius: BorderRadius.circular(16),
            ),
            child: const Icon(Icons.event_seat_rounded, color: Colors.white, size: 31),
          ),
          const SizedBox(width: 12),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Library Seats',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: Colors.white, fontSize: 23, fontWeight: FontWeight.w900),
                ),
                SizedBox(height: 3),
                Text(
                  'Manage library rooms and seats',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: Colors.white70, fontSize: 13, fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
          const Icon(Icons.search_rounded, color: Colors.white, size: 30),
          const SizedBox(width: 12),
          const Icon(Icons.notifications_rounded, color: Colors.white, size: 29),
        ],
      ),
    ),
  );

  Widget _fieldBox({required IconData icon, required Widget child}) => Container(
    height: 52,
    padding: const EdgeInsets.symmetric(horizontal: 9),
    decoration: BoxDecoration(
      border: Border.all(color: const Color(0xffe5e7eb)),
      borderRadius: BorderRadius.circular(14),
    ),
    child: Row(
      children: [
        Icon(icon, color: const Color(0xff5b35d5), size: 22),
        const SizedBox(width: 7),
        Expanded(child: child),
      ],
    ),
  );

  Widget _topFilters(List<QueryDocumentSnapshot<Map<String, dynamic>>> rooms) => Container(
    margin: const EdgeInsets.fromLTRB(16, 0, 16, 0),
    transform: Matrix4.translationValues(0, -22, 0),
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(18),
      boxShadow: const [
        BoxShadow(color: Color(0x18000000), blurRadius: 18, offset: Offset(0, 8)),
      ],
    ),
    child: Row(
      children: [
        Expanded(
          child: _fieldBox(
            icon: Icons.calendar_month_rounded,
            child: Text(
              _dateText(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _fieldBox(
            icon: Icons.apartment_rounded,
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                value: selectedRoomId,
                isExpanded: true,
                items: [
                  const DropdownMenuItem(
                    value: 'all',
                    child: Text('All Rooms', overflow: TextOverflow.ellipsis),
                  ),
                  ...rooms.map(
                        (room) => DropdownMenuItem(
                      value: room.id,
                      child: Text(
                        room.data()['roomName']?.toString() ?? 'Room',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ],
                onChanged: (v) {
                  if (v != null && mounted) {
                    setState(() => selectedRoomId = v);
                  }
                },
              ),
            ),
          ),
        ),
      ],
    ),
  );

  Widget _overviewFromRooms(
      List<QueryDocumentSnapshot<Map<String, dynamic>>> rooms,
      List<Map<String, dynamic>> visibleSeats,
      ) {
    int total = 0;
    int occupied = 0;
    int vacant = 0;
    int pending = 0;

    final seatsForCount = selectedRoomId == 'all'
        ? visibleSeats
        : visibleSeats.where((seat) {
      return (seat['roomId'] ?? '').toString() == selectedRoomId;
    }).toList();

    total = seatsForCount.length;

    occupied = seatsForCount.where((seat) {
      final status = (seat['status'] ?? 'empty').toString();
      return isOccupied(status);
    }).length;

    pending = seatsForCount.where((seat) {
      final fee = _toDouble(seat['pendingFee']);
      final studentId = (seat['studentId'] ?? '').toString().trim();
      final studentName = (seat['studentName'] ?? '').toString().trim();

      return fee > 0 && (studentId.isNotEmpty || studentName.isNotEmpty);
    }).length;

    vacant = total - occupied;

    debugPrint('Pending Seats: $pending');
    debugPrint('Visible Seats: ${seatsForCount.length}');

    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            selectedRoomId == 'all'
                ? 'Overview (All Rooms)'
                : 'Overview (Selected Room)',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Color(0xff5b35d5),
              fontWeight: FontWeight.w900,
              fontSize: 17,
            ),
          ),
          const SizedBox(height: 15),
          SizedBox(
            height: 112,
            child: Row(
              children: [
                Expanded(
                  child: _overviewCard(
                    'Occupied',
                    occupied,
                    total,
                    const Color(0xff16a34a),
                    Icons.event_seat,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _overviewCard(
                    'Vacant',
                    vacant,
                    total,
                    const Color(0xffff9800),
                    Icons.event_seat,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _overviewCard(
                    'Pending',
                    pending,
                    total,
                    const Color(0xffef4444),
                    Icons.schedule,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _overviewCard(
                    'Total',
                    total,
                    total,
                    const Color(0xff2563eb),
                    Icons.groups,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _overviewCard(String title, int value, int total, Color color, IconData icon) {
    final percent = total == 0 ? 0.0 : value / total;

    return Container(
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: color.withOpacity(.05),
        border: Border.all(color: color.withOpacity(.18)),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, color: color, size: 18),
          const SizedBox(height: 3),
          FittedBox(
            child: Text(
              '$value',
              maxLines: 1,
              style: TextStyle(
                color: color,
                fontSize: 20,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 9,
            ),
          ),
          const SizedBox(height: 3),
          ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: LinearProgressIndicator(
              value: percent,
              minHeight: 4,
              backgroundColor: color.withOpacity(.12),
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  Widget _roomsSummary(List<QueryDocumentSnapshot<Map<String, dynamic>>> rooms) {
    final shouldScroll = rooms.length > 3;

    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Rooms Summary',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Color(0xff5b35d5),
                    fontWeight: FontWeight.w900,
                    fontSize: 17,
                  ),
                ),
              ),
              OutlinedButton.icon(
                onPressed: addRoom,
                icon: const Icon(Icons.add, size: 17),
                label: const Text('Add Room'),
              ),
            ],
          ),
          const SizedBox(height: 14),

          SizedBox(
            height: 112,
            child: shouldScroll
                ? ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: rooms.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (_, i) => SizedBox(
                width: 125,
                child: _roomMiniCard(rooms[i]),
              ),
            )
                : Row(
              children: [
                for (int i = 0; i < rooms.length; i++) ...[
                  Expanded(child: _roomMiniCard(rooms[i])),
                  if (i != rooms.length - 1) const SizedBox(width: 8),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
  Widget _roomMiniCard(QueryDocumentSnapshot<Map<String, dynamic>> room) {
    final data = room.data();
    final roomName = data['roomName']?.toString() ?? 'Room';
    final total = _toInt(data['totalSeats']);
    final occupied = _toInt(data['occupiedSeats']);
    final isSelected = selectedRoomId == room.id;

    return InkWell(
      onTap: () => setState(() => selectedRoomId = room.id),
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: isSelected ? const Color(0xff5b35d5).withOpacity(.06) : Colors.white,
          border: Border.all(
            color: isSelected ? const Color(0xff5b35d5) : const Color(0xffe5e7eb),
          ),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    roomName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w900),
                  ),
                ),
                InkWell(
                  onTap: () => editRoom(room.id, roomName),
                  child: const Icon(Icons.edit, size: 16, color: Colors.orange),
                ),
                PopupMenuButton<String>(
                  padding: EdgeInsets.zero,
                  icon: const Icon(Icons.more_vert, size: 18),
                  onSelected: (value) {
                    if (value == 'delete') deleteRoom(room.id, roomName);
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'delete', child: Text('Delete Room')),
                  ],
                ),
              ],
            ),
            const Spacer(),
            FittedBox(
              child: Text(
                '$occupied / $total',
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w900,
                  color: Color(0xff172554),
                ),
              ),
            ),
            const Text(
              'Occupied',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 11),
            ),
          ],
        ),
      ),
    );
  }

  Widget _seatTools(
      List<QueryDocumentSnapshot<Map<String, dynamic>>> rooms,
      ) =>
      Container(
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20)),
        child: Column(
          children: [
            Row(
              children: [
                const Expanded(
                  child: GlobalSearchButton(
                    margin: EdgeInsets.zero,
                  ),
                ),
                const SizedBox(width: 10),
                SizedBox(
                  width: MediaQuery.of(context).size.width * 0.30,
                  child: _fieldBox(
                    icon: Icons.filter_alt_outlined,
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<String>(
                        value: selectedStatus,
                        isExpanded: true,
                        items: const [
                          DropdownMenuItem(value: 'all', child: Text('All')),
                          DropdownMenuItem(value: 'occupied', child: Text('Occupied')),
                          DropdownMenuItem(value: 'vacant', child: Text('Vacant')),
                          DropdownMenuItem(value: 'pending', child: Text('Pending')),
                        ],
                        onChanged: (v) {
                          if (v != null) setState(() => selectedStatus = v);
                        },
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _legend(const Color(0xff16a34a), 'Occupied'),
                  const SizedBox(width: 8),
                  _legend(const Color(0xffff9800), 'Vacant'),
                  const SizedBox(width: 8),
                  _legend(const Color(0xffef4444), 'Pending'),
                  const SizedBox(width: 12),
                  _toggle(Icons.grid_view_rounded, gridView, () => setState(() => gridView = true)),
                  const SizedBox(width: 8),
                  _toggle(Icons.list_rounded, !gridView, () => setState(() => gridView = false)),
                  const SizedBox(width: 8),
                  ElevatedButton.icon(
                    onPressed: () => addSeatToSelectedRoom(rooms),
                    icon: const Icon(Icons.add),
                    label: const Text('Add Seat'),
                  ),
                ],
              ),
            ),
          ],
        ),
      );

  Widget _legend(Color color, String text) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
    decoration: BoxDecoration(color: color.withOpacity(.08), borderRadius: BorderRadius.circular(12)),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        CircleAvatar(radius: 5, backgroundColor: color),
        const SizedBox(width: 7),
        Text(text, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
      ],
    ),
  );

  Widget _toggle(IconData icon, bool active, VoidCallback onTap) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(11),
    child: Container(
      height: 40,
      width: 44,
      decoration: BoxDecoration(
        color: active ? const Color(0xff5b35d5) : Colors.white,
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: const Color(0xffe5e7eb)),
      ),
      child: Icon(icon, color: active ? Colors.white : const Color(0xff64748b)),
    ),
  );

  Widget _seatGrid(List<Map<String, dynamic>> seats) {
    if (seats.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(24),
        child: Center(child: Text('No seats found')),
      );
    }

    if (!gridView) {
      return ListView.builder(
        itemCount: seats.length,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        itemBuilder: (_, i) => _seatListTile(seats[i]),
      );
    }

    return LayoutBuilder(
      builder: (context, box) {
        int count;

        if (box.maxWidth >= 700) {
          count = 7;
        } else if (box.maxWidth >= 500) {
          count = 5;
        } else if (box.maxWidth >= 380) {
          count = 4;
        } else {
          count = 3;
        }

        return GridView.builder(
          itemCount: seats.length,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: count,
            crossAxisSpacing: 8,
            mainAxisSpacing: 8,
            mainAxisExtent: box.maxWidth < 380 ? 78 : 86,
          ),
          itemBuilder: (_, i) => _seatMiniCard(seats[i]),
        );
      },
    );
  }

  Widget _seatMiniCard(Map<String, dynamic> seat) {
    final status = seat['status']?.toString() ?? 'empty';
    final color = statusColor(status);

    final seatCode = (seat['seatCode']?.toString().trim().isNotEmpty ?? false)
        ? seat['seatCode'].toString()
        : 'S-${_toInt(seat['seatNo']).toString().padLeft(2, '0')}';

    return InkWell(
      onTap: () => openSeat(seat),
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(
          color: color.withOpacity(.06),
          border: Border.all(color: color.withOpacity(.25)),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            FittedBox(
              child: Text(
                seatCode,
                maxLines: 1,
                style: TextStyle(
                  color: color,
                  fontWeight: FontWeight.w900,
                  fontSize: 12,
                ),
              ),
            ),
            const SizedBox(height: 4),
            Icon(
              status == 'pending' ? Icons.schedule : Icons.event_seat,
              color: color,
              size: 15,
            ),
          ],
        ),
      ),
    );
  }

  Widget _seatListTile(Map<String, dynamic> seat) {
    final status = seat['status']?.toString() ?? 'empty';
    final color = statusColor(status);
    final name = (seat['studentName'] ?? '').toString();

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
      ),
      child: ListTile(
        onTap: () => openSeat(seat),
        leading: CircleAvatar(
          backgroundColor: color.withOpacity(.12),
          child: Icon(Icons.event_seat, color: color),
        ),
        title: Text(
          'S-${_toInt(seat['seatNo']).toString().padLeft(2, '0')}  ${name.isEmpty ? 'No Student' : name}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.w900),
        ),
        subtitle: Text(
          '${seat['roomName']} • ${statusText(status)}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            '₹ ${seat['pendingFee'] ?? 0}',
            style: const TextStyle(fontWeight: FontWeight.w900),
          ),
        ),
      ),
    );
  }

  Widget _emptyRoomsView() => Column(
    children: [
      _header(),
      Expanded(
        child: Center(
          child: ElevatedButton.icon(
            onPressed: addRoom,
            icon: const Icon(Icons.add),
            label: const Text('Add First Room'),
          ),
        ),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xfff7faff),
      body: Stack(
        children: [
          StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            stream: roomsRef.orderBy('createdAt', descending: false).snapshots(),
            builder: (context, roomSnap) {
              if (roomSnap.connectionState == ConnectionState.waiting) {
                return const Center(child: CircularProgressIndicator());
              }

              final rooms = roomSnap.data?.docs ?? [];

              if (rooms.isEmpty) {
                return _emptyRoomsView();
              }

              final hasSelectedRoom = selectedRoomId == 'all' || rooms.any((room) => room.id == selectedRoomId);
              if (!hasSelectedRoom) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) setState(() => selectedRoomId = 'all');
                });
              }

              return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                key: ValueKey(selectedRoomId),
                stream: activeSeatsQuery.snapshots(),
                builder: (context, seatSnap) {
                  if (seatSnap.connectionState == ConnectionState.waiting) {
                    return const Center(child: CircularProgressIndicator());
                  }

                  final seatDocs = seatSnap.data?.docs ?? [];
                  final allSeats = _buildSeats(rooms, seatDocs);
                  final filteredSeats = _filterSeats(allSeats);

                  return SingleChildScrollView(
                    child: Column(
                      children: [
                        _header(),
                        _topFilters(rooms),
                        _overviewFromRooms(rooms, allSeats),
                        _roomsSummary(rooms),
                        _seatTools(rooms),
                        _seatGrid(filteredSeats),
                      ],
                    ),
                  );
                },
              );
            },
          ),
          if (isWorking)
            Container(
              color: Colors.black26,
              child: const Center(child: CircularProgressIndicator()),
            ),
        ],
      ),
    );
  }
}
