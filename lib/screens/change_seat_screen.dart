import 'package:flutter/material.dart';

import '../models/student_model.dart';
import '../services/firestore_service.dart';
import '../services/friendly_error_message.dart';

class ChangeSeatScreen extends StatefulWidget {
  final StudentModel student;

  const ChangeSeatScreen({
    super.key,
    required this.student,
  });

  @override
  State<ChangeSeatScreen> createState() => _ChangeSeatScreenState();
}

class _ChangeSeatScreenState extends State<ChangeSeatScreen> {
  String? selectedRoomId;
  String? selectedRoomName;
  String? selectedSeatId;
  String? selectedSeatNo;

  bool isSaving = false;
  Future<List<Map<String, dynamic>>>? _availableSeatsFuture;

  Future<void> _changeSeat() async {
    if (selectedRoomId == null ||
        selectedRoomName == null ||
        selectedSeatId == null ||
        selectedSeatNo == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please select room and seat'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    final currentSeatDocId = widget.student.seatDocId.trim().isNotEmpty
        ? widget.student.seatDocId
        : widget.student.seatId;

    if (selectedSeatId == currentSeatDocId &&
        selectedRoomId == widget.student.roomId) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please select a different seat'),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }

    setState(() => isSaving = true);

    try {

      debugPrint('OLD SEAT DOC ID = ${widget.student.seatDocId}');
      debugPrint('OLD SEAT NO = ${widget.student.seatId}');
      debugPrint('NEW SEAT DOC ID = $selectedSeatId');
      debugPrint('NEW SEAT NO = $selectedSeatNo');

      await FirestoreService.instance.changeStudentSeat(
        studentId: widget.student.id,
        studentName: widget.student.studentName,
        studentMobile: widget.student.phoneNumber,
        oldRoomId: widget.student.roomId,
        oldSeatId: widget.student.seatDocId.trim().isNotEmpty
            ? widget.student.seatDocId
            : widget.student.seatId,
        oldSeatNo: widget.student.seatId,
        oldRoomName: widget.student.roomName,
        newRoomId: selectedRoomId!,
        newRoomName: selectedRoomName!,
        newSeatId: selectedSeatId!,
        newSeatNo: selectedSeatNo!,
        shiftId: widget.student.shiftId,
      );

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${widget.student.studentName} shifted to $selectedSeatNo successfully',
          ),
          backgroundColor: Colors.green,
        ),
      );

      Navigator.pop(context);
    } catch (e, st) {
      debugPrint('CHANGE SEAT ERROR: $e');
      debugPrint('CHANGE SEAT STACK: $st');

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(friendlyErrorMessage(e, fallback: 'Seat change failed.')),
          backgroundColor: Colors.red,
        ),
      );
    }
    finally {
      if (mounted) {
        setState(() => isSaving = false);
      }
    }
  }

  Widget _currentSeatCard() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      margin: const EdgeInsets.fromLTRB(16, 16, 16, 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        boxShadow: const [
          BoxShadow(
            color: Color(0x12000000),
            blurRadius: 14,
            offset: Offset(0, 7),
          ),
        ],
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const CircleAvatar(
            radius: 25,
            backgroundColor: Color(0xffede9fe),
            child: Icon(
              Icons.event_seat_rounded,
              color: Color(0xff5b35f5),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.student.studentName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w900,
                    color: Color(0xff0f172a),
                  ),
                ),
                const SizedBox(height: 4),
                _seatInfoLine(
                  icon: Icons.event_seat_rounded,
                  label: 'Current Seat',
                  value: widget.student.seatId,
                ),
                _seatInfoLine(
                  icon: Icons.meeting_room_rounded,
                  label: 'Room',
                  value: widget.student.roomName,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _seatInfoLine({
    required IconData icon,
    required String label,
    required String value,
  }) {
    final clean = value.trim().isEmpty ? '-' : value.trim();
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: const Color(0xff5b35f5), size: 18),
          const SizedBox(width: 8),
          SizedBox(
            width: 92,
            child: Text(
              label,
              style: const TextStyle(
                color: Color(0xff64748b),
                fontSize: 12,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          Expanded(
            child: Text(
              clean,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Color(0xff334155),
                fontSize: 13,
                height: 1.25,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _roomSelector() {
    return StreamBuilder<List<Map<String, dynamic>>>(
      stream: FirestoreService.instance.activeRoomsStream(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Padding(
            padding: EdgeInsets.all(18),
            child: Center(child: CircularProgressIndicator()),
          );
        }

        if (snapshot.hasError) {
          return Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
              friendlyErrorMessage(
                snapshot.error,
                fallback: 'Rooms load failed.',
              ),
              style: const TextStyle(color: Colors.red),
            ),
          );
        }

        final rooms = snapshot.data ?? [];

        if (rooms.isEmpty) {
          return const Padding(
            padding: EdgeInsets.all(16),
            child: Text(
              'No active rooms found',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
          );
        }

        return Container(
          margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(22),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Select Room',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w900,
                  color: Color(0xff0f172a),
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: rooms.map((room) {
                  final roomId = (room['roomId'] ?? room['id'] ?? '').toString();
                  final roomName = (room['roomName'] ?? 'Room').toString();
                  final active = selectedRoomId == roomId;

                  return GestureDetector(
                    onTap: () {
                      setState(() {
                        selectedRoomId = roomId;
                        selectedRoomName = roomName;
                        selectedSeatId = null;
                        selectedSeatNo = null;
                        _availableSeatsFuture = FirestoreService.instance
                            .availableSeatsForShift(
                          roomId: roomId,
                          shiftId: widget.student.shiftId,
                          excludeAssignmentId:
                              '${widget.student.shiftId}__${widget.student.seatDocId}',
                        );
                      });
                    },
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: MediaQuery.sizeOf(context).width - 92,
                      ),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 12,
                        ),
                        decoration: BoxDecoration(
                          color: active
                              ? const Color(0xff5b35f5)
                              : const Color(0xfff8fafc),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: active
                                ? const Color(0xff5b35f5)
                                : const Color(0xffe2e8f0),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.meeting_room_rounded,
                              size: 18,
                              color: active
                                  ? Colors.white
                                  : const Color(0xff5b35f5),
                            ),
                            const SizedBox(width: 8),
                            Flexible(
                              child: Text(
                                roomName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: active
                                      ? Colors.white
                                      : const Color(0xff334155),
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _seatGrid() {
    if (selectedRoomId == null) {
      return const Padding(
        padding: EdgeInsets.all(16),
        child: Center(
          child: Text(
            'Please select a room first',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
      );
    }

    return FutureBuilder<List<Map<String, dynamic>>>(
      future: _availableSeatsFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Padding(
            padding: EdgeInsets.all(18),
            child: Center(child: CircularProgressIndicator()),
          );
        }

        if (snapshot.hasError) {
          return Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
              friendlyErrorMessage(
                snapshot.error,
                fallback: 'Seats load failed.',
              ),
              style: const TextStyle(color: Colors.red),
            ),
          );
        }

        final seats = snapshot.data ?? [];

        if (seats.isEmpty) {
          return const Padding(
            padding: EdgeInsets.all(16),
            child: Center(
              child: Text(
                'No vacant seats found in this room',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          );
        }

        return Container(
          margin: const EdgeInsets.fromLTRB(16, 0, 16, 100),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(22),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Select Vacant Seat',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w900,
                  color: Color(0xff0f172a),
                ),
              ),
              const SizedBox(height: 14),
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: seats.length,
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 3,
                  mainAxisSpacing: 10,
                  crossAxisSpacing: 10,
                  childAspectRatio: 1.45,
                ),
                itemBuilder: (context, index) {
                  final seat = seats[index];
                  final seatId = (seat['docId'] ?? seat['id'] ?? seat['seatId'] ?? '').toString();
                  final seatNo = (seat['seatCode'] ??
                          seat['seatLabel'] ??
                          seat['seatNo'] ??
                          seatId)
                      .toString();
                  final active = selectedSeatId == seatId;

                  return GestureDetector(
                    onTap: () {
                      setState(() {
                        selectedSeatId = seatId;
                        selectedSeatNo = seatNo;
                      });
                    },
                    child: Container(
                      decoration: BoxDecoration(
                        color: active
                            ? const Color(0xffecfdf5)
                            : const Color(0xfffffbeb),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: active
                              ? const Color(0xff10b981)
                              : const Color(0xfffed7aa),
                          width: active ? 2 : 1,
                        ),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.event_seat_rounded,
                            color: active
                                ? const Color(0xff059669)
                                : const Color(0xfff97316),
                          ),
                          const SizedBox(height: 5),
                          Text(
                            seatNo,
                            style: TextStyle(
                              color: active
                                  ? const Color(0xff059669)
                                  : const Color(0xfff97316),
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _selectionPreview() {
    if (selectedRoomName == null || selectedSeatNo == null) {
      return const SizedBox.shrink();
    }

    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xfff5f3ff),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xffddd6fe)),
      ),
      child: Row(
        children: [
          const CircleAvatar(
            radius: 20,
            backgroundColor: Color(0xff5b35f5),
            child: Icon(Icons.swap_horiz_rounded, color: Colors.white),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'New Seat Selected',
                  style: TextStyle(
                    color: Color(0xff64748b),
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  '${selectedRoomName ?? '-'} • ${selectedSeatNo ?? '-'}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xff0f172a),
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _bottomButton() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: const BoxDecoration(
        color: Colors.white,
        boxShadow: [
          BoxShadow(
            color: Color(0x16000000),
            blurRadius: 16,
            offset: Offset(0, -6),
          ),
        ],
      ),
      child: SafeArea(
        child: SizedBox(
          width: double.infinity,
          height: 54,
          child: ElevatedButton.icon(
            onPressed: isSaving ? null : _changeSeat,
            icon: isSaving
                ? const SizedBox(
              height: 18,
              width: 18,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: Colors.white,
              ),
            )
                : const Icon(Icons.swap_horiz_rounded),
            label: Text(
              isSaving ? 'Changing Seat...' : 'Confirm Change Seat',
              style: const TextStyle(fontWeight: FontWeight.w900),
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xff5b35f5),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xffeef4ff),
      appBar: AppBar(
        title: const Text(
          'Change Seat',
          style: TextStyle(fontWeight: FontWeight.w900),
        ),
        backgroundColor: const Color(0xff5b35f5),
        foregroundColor: Colors.white,
        elevation: 0,
      ),
      bottomNavigationBar: _bottomButton(),
      body: SingleChildScrollView(
        child: Column(
          children: [
            _currentSeatCard(),
            _roomSelector(),
            _selectionPreview(),
            _seatGrid(),
          ],
        ),
      ),
    );
  }
}
