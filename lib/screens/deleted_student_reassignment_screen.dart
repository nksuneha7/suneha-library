import 'package:flutter/material.dart';

import '../models/student_model.dart';
import '../services/deleted_student_restore_service.dart';
import '../services/friendly_error_message.dart';

class DeletedStudentReassignmentScreen extends StatefulWidget {
  const DeletedStudentReassignmentScreen({
    super.key,
    required this.student,
    required this.dataSource,
  });

  final StudentModel student;
  final DeletedStudentRestoreDataSource dataSource;

  @override
  State<DeletedStudentReassignmentScreen> createState() =>
      _DeletedStudentReassignmentScreenState();
}

class _DeletedStudentReassignmentScreenState
    extends State<DeletedStudentReassignmentScreen> {
  List<RestoreShiftOption> _shifts = const [];
  List<RestoreRoomOption> _rooms = const [];
  List<RestoreSeatOption> _seats = const [];
  RestoreShiftOption? _selectedShift;
  RestoreRoomOption? _selectedRoom;
  RestoreSeatOption? _selectedSeat;
  bool _loadingOptions = true;
  bool _loadingSeats = false;
  bool _saving = false;
  String? _loadError;
  int _seatRequest = 0;

  @override
  void initState() {
    super.initState();
    _loadOptions();
  }

  Future<void> _loadOptions() async {
    setState(() {
      _loadingOptions = true;
      _loadError = null;
    });
    try {
      final shiftsFuture = widget.dataSource.loadActiveShifts();
      final roomsFuture = widget.dataSource.loadRooms();
      final shifts = await shiftsFuture;
      final rooms = await roomsFuture;
      if (!mounted) return;
      setState(() {
        _shifts = shifts;
        _rooms = rooms;
        _loadingOptions = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loadingOptions = false;
        _loadError = friendlyErrorMessage(
          error,
          fallback: 'Assignment options could not be loaded.',
        );
      });
    }
  }

  Future<void> _loadSeats() async {
    final shift = _selectedShift;
    final room = _selectedRoom;
    final request = ++_seatRequest;
    setState(() {
      _selectedSeat = null;
      _seats = const [];
      _loadingSeats = shift != null && room != null;
    });
    if (shift == null || room == null) return;
    try {
      final seats = await widget.dataSource.loadAvailableSeats(
        roomId: room.id,
        shiftId: shift.id,
      );
      if (!mounted || request != _seatRequest) return;
      setState(() {
        _seats = seats.where((seat) => seat.roomId == room.id).toList();
        _loadingSeats = false;
      });
    } catch (error) {
      if (!mounted || request != _seatRequest) return;
      setState(() => _loadingSeats = false);
      _showError(
        friendlyErrorMessage(
          error,
          fallback: 'Available Seats could not be loaded.',
        ),
      );
    }
  }

  Future<void> _save() async {
    final shift = _selectedShift;
    final room = _selectedRoom;
    final seat = _selectedSeat;
    if (_saving) return;
    if (shift == null || room == null || seat == null) {
      _showError('Select an active Shift, Room and available Seat.');
      return;
    }
    setState(() => _saving = true);
    try {
      final authoritative = await widget.dataSource.assignRestoredStudent(
        student: widget.student,
        shift: shift,
        room: room,
        seat: seat,
      );
      if (!mounted) return;
      final student = authoritative ??
          widget.student.copyWith(
            seatId: seat.label,
            seatDocId: seat.id,
            roomId: room.id,
            roomName: room.name,
            shiftId: shift.id,
            shiftName: shift.name,
            shiftStartTime: shift.startTime,
            shiftEndTime: shift.endTime,
          );
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Student restored and assigned successfully.'),
          backgroundColor: Color(0xff15803d),
        ),
      );
      Navigator.pop(context, student);
    } catch (error) {
      if (!mounted) return;
      final text = error.toString().toLowerCase();
      final conflict = text.contains('already assigned') ||
          text.contains('unavailable') ||
          text.contains('conflict') ||
          text.contains('overlap');
      _showError(
        conflict
            ? 'This Seat was just assigned to another Student. Select another Seat.'
            : friendlyErrorMessage(
                error,
                fallback: 'Assignment could not be saved.',
              ),
      );
      if (conflict) await _loadSeats();
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _showError(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), backgroundColor: Colors.red),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xfff8fafc),
      appBar: AppBar(
        title: const Text('Complete Assignment'),
        backgroundColor: const Color(0xff5b35f5),
        foregroundColor: Colors.white,
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: _loadingOptions
                ? const Center(child: CircularProgressIndicator())
                : _loadError != null
                    ? _errorState()
                    : ListView(
                        padding: const EdgeInsets.all(16),
                        children: [
                          _warningCard(),
                          const SizedBox(height: 16),
                          _selectorCard(),
                          const SizedBox(height: 16),
                          _summaryCard(),
                          const SizedBox(height: 24),
                          SizedBox(
                            height: 52,
                            child: FilledButton.icon(
                              key: const Key('save-restored-assignment'),
                              onPressed: _saving ? null : _save,
                              icon: _saving
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.white,
                                      ),
                                    )
                                  : const Icon(Icons.verified_rounded),
                              label: Text(
                                _saving ? 'Saving...' : 'Save Assignment',
                              ),
                              style: FilledButton.styleFrom(
                                backgroundColor: const Color(0xff5b35f5),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(16),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
          ),
        ),
      ),
    );
  }

  Widget _errorState() {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.error_outline_rounded, color: Colors.red, size: 52),
          const SizedBox(height: 12),
          Text(_loadError!, textAlign: TextAlign.center),
          const SizedBox(height: 16),
          OutlinedButton(onPressed: _loadOptions, child: const Text('Retry')),
        ],
      ),
    );
  }

  Widget _warningCard() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xfffffbeb),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xfffde68a)),
      ),
      child: const Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.info_outline_rounded, color: Color(0xffb45309)),
          SizedBox(width: 12),
          Expanded(
            child: Text(
              'Student restored, but the previous Seat or Shift is no longer available. Select a new assignment.',
              style: TextStyle(
                color: Color(0xff78350f),
                fontWeight: FontWeight.w700,
                height: 1.35,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _selectorCard() {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        boxShadow: const [
          BoxShadow(
              color: Color(0x100f172a), blurRadius: 18, offset: Offset(0, 8)),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            widget.student.studentName,
            style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 4),
          Text(
            widget.student.studentCode.trim().isEmpty
                ? 'Student Code unavailable'
                : widget.student.studentCode,
            style: const TextStyle(color: Color(0xff64748b)),
          ),
          const SizedBox(height: 18),
          DropdownButtonFormField<RestoreShiftOption>(
            key: const Key('restore-shift-selector'),
            initialValue: _selectedShift,
            isExpanded: true,
            decoration: _decoration('Active Shift', Icons.schedule_rounded),
            items: _shifts
                .map(
                  (shift) => DropdownMenuItem(
                    value: shift,
                    child: Text(shift.label, overflow: TextOverflow.ellipsis),
                  ),
                )
                .toList(),
            onChanged: _saving
                ? null
                : (value) {
                    setState(() => _selectedShift = value);
                    _loadSeats();
                  },
          ),
          if (_shifts.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text(
                'No active manually-created Shift is available.',
                style: TextStyle(color: Colors.red),
              ),
            ),
          const SizedBox(height: 14),
          DropdownButtonFormField<RestoreRoomOption>(
            key: const Key('restore-room-selector'),
            initialValue: _selectedRoom,
            isExpanded: true,
            decoration: _decoration('Room', Icons.meeting_room_rounded),
            items: _rooms
                .map(
                  (room) => DropdownMenuItem(
                    value: room,
                    child: Text(room.name, overflow: TextOverflow.ellipsis),
                  ),
                )
                .toList(),
            onChanged: _saving
                ? null
                : (value) {
                    setState(() => _selectedRoom = value);
                    _loadSeats();
                  },
          ),
          const SizedBox(height: 14),
          DropdownButtonFormField<RestoreSeatOption>(
            key: const Key('restore-seat-selector'),
            initialValue: _selectedSeat,
            isExpanded: true,
            decoration: _decoration(
              _loadingSeats ? 'Loading Seats...' : 'Available Seat',
              Icons.event_seat_rounded,
            ),
            items: _seats
                .map(
                  (seat) => DropdownMenuItem(
                    value: seat,
                    child: Text('Seat ${seat.label}'),
                  ),
                )
                .toList(),
            onChanged: _saving || _loadingSeats
                ? null
                : (value) => setState(() => _selectedSeat = value),
          ),
          if (!_loadingSeats &&
              _selectedShift != null &&
              _selectedRoom != null &&
              _seats.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text(
                'No Seat is available for this Room and Shift.',
                style: TextStyle(color: Color(0xffb45309)),
              ),
            ),
        ],
      ),
    );
  }

  InputDecoration _decoration(String label, IconData icon) {
    return InputDecoration(
      labelText: label,
      prefixIcon: Icon(icon, color: const Color(0xff5b35f5)),
      filled: true,
      fillColor: const Color(0xfff8fafc),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(15),
        borderSide: const BorderSide(color: Color(0xffe2e8f0)),
      ),
    );
  }

  Widget _summaryCard() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xfff5f3ff),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Assignment summary',
            style: TextStyle(fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 10),
          _summaryRow('Shift', _selectedShift?.label ?? 'Not selected'),
          _summaryRow('Room', _selectedRoom?.name ?? 'Not selected'),
          _summaryRow(
            'Seat',
            _selectedSeat == null
                ? 'Not selected'
                : 'Seat ${_selectedSeat!.label}',
          ),
          const Divider(height: 22),
          const Text(
            'Student Code, fees, wallet, due date and payment history will remain unchanged.',
            style: TextStyle(color: Color(0xff5b21b6), fontSize: 12),
          ),
        ],
      ),
    );
  }

  Widget _summaryRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 58,
            child:
                Text(label, style: const TextStyle(color: Color(0xff64748b))),
          ),
          Expanded(
            child: Text(value,
                style: const TextStyle(fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
  }
}
