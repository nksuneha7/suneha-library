import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/seat_entitlement_service.dart';

/// Result returned when a room and its seats are created successfully.
class CreatedRoomResult {
  final String roomId;
  final String roomName;
  final String roomCode;
  final int startSeat;
  final int endSeat;
  final int totalSeats;
  final int? remainingSeats;

  const CreatedRoomResult({
    required this.roomId,
    required this.roomName,
    required this.roomCode,
    required this.startSeat,
    required this.endSeat,
    required this.totalSeats,
    this.remainingSeats,
  });

  String get successMessage {
    if (remainingSeats != null) {
      return 'Room created successfully. '
          '$remainingSeats seat(s) remaining in your plan.';
    }
    return 'Room created successfully.';
  }

  Map<String, dynamic> toActivityData() {
    return {
      'roomName': roomName,
      'roomCode': roomCode,
      'startSeat': startSeat,
      'endSeat': endSeat,
      'totalSeats': totalSeats,
    };
  }
}

typedef CreateRoomWithSeatsCallback = Future<Map<String, dynamic>> Function({
  required String roomName,
  required String roomCode,
  required int startSeat,
  required int endSeat,
});

/// Opens the Add Room dialog and returns [CreatedRoomResult] on success.
Future<CreatedRoomResult?> showAddRoomDialog(
  BuildContext context, {
  CreateRoomWithSeatsCallback? createRoom,
}) {
  return showDialog<CreatedRoomResult>(
    context: context,
    builder: (_) => AddRoomDialog(createRoom: createRoom),
  );
}

/// Reusable dialog to create a room with a numbered range of seats.
class AddRoomDialog extends StatefulWidget {
  final CreateRoomWithSeatsCallback? createRoom;

  const AddRoomDialog({
    super.key,
    this.createRoom,
  });

  @override
  State<AddRoomDialog> createState() => _AddRoomDialogState();
}

class _AddRoomDialogState extends State<AddRoomDialog> {
  final _roomNameController = TextEditingController();
  final _roomCodeController = TextEditingController();
  final _startSeatController = TextEditingController();
  final _endSeatController = TextEditingController();

  String? _dialogError;
  bool _isSubmitting = false;

  @override
  void dispose() {
    _roomNameController.dispose();
    _roomCodeController.dispose();
    _startSeatController.dispose();
    _endSeatController.dispose();
    super.dispose();
  }

  void _clearError() {
    if (_dialogError != null) {
      setState(() => _dialogError = null);
    } else {
      setState(() {});
    }
  }

  Future<void> _submit() async {
    if (_isSubmitting) return;

    final roomName = _roomNameController.text.trim();
    final roomCode = _roomCodeController.text.trim().toUpperCase();
    final startSeat = int.tryParse(_startSeatController.text.trim()) ?? 0;
    final endSeat = int.tryParse(_endSeatController.text.trim()) ?? 0;

    if (roomName.isEmpty) {
      setState(() => _dialogError = 'Please enter room name.');
      return;
    }
    if (roomCode.isEmpty) {
      setState(() => _dialogError = 'Please enter room code.');
      return;
    }
    if (startSeat <= 0) {
      setState(() => _dialogError = 'Please enter a valid start seat number.');
      return;
    }
    if (endSeat < startSeat) {
      setState(
        () => _dialogError =
            'End seat must be greater than or equal to start seat.',
      );
      return;
    }

    setState(() {
      _isSubmitting = true;
      _dialogError = null;
    });

    try {
      final creator = widget.createRoom ??
          SeatEntitlementService.instance.createRoomWithSeats;
      final result = await creator(
        roomName: roomName,
        roomCode: roomCode,
        startSeat: startSeat,
        endSeat: endSeat,
      );

      if (!mounted) return;

      final remaining = result['remainingSeats'];
      final created = CreatedRoomResult(
        roomId: result['roomId']?.toString() ?? '',
        roomName: roomName,
        roomCode: roomCode,
        startSeat: startSeat,
        endSeat: endSeat,
        totalSeats: (endSeat - startSeat) + 1,
        remainingSeats: remaining is num ? remaining.toInt() : null,
      );

      Navigator.of(context).pop(created);
    } on SeatEntitlementException catch (e) {
      if (!mounted) return;
      setState(() {
        _isSubmitting = false;
        _dialogError = e.message;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isSubmitting = false;
        _dialogError = 'Failed to create room: $e';
      });
    }
  }

  Widget _seatNumberField({
    required TextEditingController controller,
    required String label,
    required String hint,
    required TextInputAction action,
  }) {
    return TextField(
      controller: controller,
      enabled: !_isSubmitting,
      keyboardType: TextInputType.number,
      textInputAction: action,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      onChanged: (_) => _clearError(),
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final startSeat = int.tryParse(_startSeatController.text.trim()) ?? 0;
    final endSeat = int.tryParse(_endSeatController.text.trim()) ?? 0;
    final hasValidRange = startSeat > 0 && endSeat >= startSeat;
    final previewCount = hasValidRange ? (endSeat - startSeat) + 1 : 0;
    final previewCode = _roomCodeController.text.trim().toUpperCase();
    final prefix = previewCode.isEmpty ? 'S' : previewCode;

    final screenWidth = MediaQuery.sizeOf(context).width;
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    final stackRangeFields = screenWidth < 360 || textScale > 1.25;
    final dialogContentWidth = (screenWidth - 128).clamp(200.0, 380.0);

    final fromField = _seatNumberField(
      controller: _startSeatController,
      label: 'From Seat No.',
      hint: 'e.g. 1',
      action: TextInputAction.next,
    );
    final toField = _seatNumberField(
      controller: _endSeatController,
      label: 'To Seat No.',
      hint: 'e.g. 50',
      action: TextInputAction.done,
    );

    return PopScope(
      canPop: !_isSubmitting,
      child: AlertDialog(
        title: const Text('Add Room'),
        content: SizedBox(
          width: dialogContentWidth,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: _roomNameController,
                  enabled: !_isSubmitting,
                  decoration: const InputDecoration(
                    labelText: 'Room Name',
                  ),
                  textInputAction: TextInputAction.next,
                  onChanged: (_) => _clearError(),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _roomCodeController,
                  enabled: !_isSubmitting,
                  decoration: const InputDecoration(
                    labelText: 'Room Code',
                    hintText: 'Example: S, A, B',
                  ),
                  textCapitalization: TextCapitalization.characters,
                  textInputAction: TextInputAction.next,
                  onChanged: (_) => _clearError(),
                ),
                const SizedBox(height: 12),
                if (stackRangeFields) ...[
                  fromField,
                  const SizedBox(height: 10),
                  toField,
                ] else
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: fromField),
                      const Padding(
                        padding: EdgeInsets.only(
                          left: 8,
                          right: 8,
                          top: 20,
                        ),
                        child: Text(
                          'to',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: Color(0xff64748b),
                          ),
                        ),
                      ),
                      Expanded(child: toField),
                    ],
                  ),
                if (hasValidRange) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xfff5f3ff),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      'Total Seats: $previewCount ($prefix-$startSeat to $prefix-$endSeat)',
                      style: const TextStyle(
                        color: Color(0xff5b35d5),
                        fontWeight: FontWeight.w700,
                        fontSize: 12.5,
                      ),
                    ),
                  ),
                ],
                if (_dialogError != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    _dialogError!,
                    style: const TextStyle(
                      color: Color(0xffdc2626),
                      fontWeight: FontWeight.w600,
                      fontSize: 12.5,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed:
                _isSubmitting ? null : () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: _isSubmitting ? null : _submit,
            child: _isSubmitting
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('Add'),
          ),
        ],
      ),
    );
  }
}
