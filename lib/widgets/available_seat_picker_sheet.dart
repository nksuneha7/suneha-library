import 'package:flutter/material.dart';

import '../services/friendly_error_message.dart';
import 'add_room_dialog.dart';

/// Bottom-sheet seat selector that also supports inline room creation.
class AvailableSeatPickerSheet extends StatefulWidget {
  final Future<List<Map<String, dynamic>>> Function() loadAvailableSeats;
  final Future<CreatedRoomResult?> Function(BuildContext sheetContext)
      onAddRoom;

  const AvailableSeatPickerSheet({
    super.key,
    required this.loadAvailableSeats,
    required this.onAddRoom,
  });

  @override
  State<AvailableSeatPickerSheet> createState() =>
      _AvailableSeatPickerSheetState();
}

class _AvailableSeatPickerSheetState extends State<AvailableSeatPickerSheet> {
  late Future<List<Map<String, dynamic>>> _seatsFuture;
  bool _isAddingRoom = false;
  String? _statusMessage;

  @override
  void initState() {
    super.initState();
    _seatsFuture = widget.loadAvailableSeats();
  }

  int _toInt(dynamic value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '') ?? 0;
  }

  void _reloadSeats() {
    setState(() {
      _seatsFuture = widget.loadAvailableSeats();
    });
  }

  Future<void> _handleAddRoom() async {
    if (_isAddingRoom) return;
    setState(() => _isAddingRoom = true);

    try {
      final created = await widget.onAddRoom(context);
      if (!mounted || created == null) return;
      setState(() {
        _statusMessage = created.successMessage;
        _seatsFuture = widget.loadAvailableSeats();
      });
    } finally {
      if (mounted) {
        setState(() => _isAddingRoom = false);
      }
    }
  }

  Widget _buildHeader() {
    return Row(
      children: [
        const Expanded(
          child: Text(
            'Choose Available Seat',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w900,
              color: Color(0xff111827),
            ),
          ),
        ),
        const SizedBox(width: 8),
        TextButton.icon(
          onPressed: _isAddingRoom ? null : _handleAddRoom,
          icon: const Icon(Icons.add_rounded, size: 18),
          label: const Text(
            'Add Room',
            style: TextStyle(fontWeight: FontWeight.w800),
          ),
        ),
      ],
    );
  }

  Widget _buildStatusBanner() {
    final message = _statusMessage;
    if (message == null || message.isEmpty) {
      return const SizedBox.shrink();
    }

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xffecfdf5),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xff86efac)),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.check_circle_outline_rounded,
            color: Color(0xff15803d),
            size: 20,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(
                color: Color(0xff166534),
                fontWeight: FontWeight.w700,
                fontSize: 13,
              ),
            ),
          ),
          IconButton(
            onPressed: () => setState(() => _statusMessage = null),
            visualDensity: VisualDensity.compact,
            icon: const Icon(
              Icons.close_rounded,
              size: 18,
              color: Color(0xff15803d),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.meeting_room_outlined,
              size: 48,
              color: Color(0xff4f46e5),
            ),
            const SizedBox(height: 12),
            const Text(
              'No available seats found. Please add rooms and seats first.',
              textAlign: TextAlign.center,
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 16),
            ElevatedButton.icon(
              onPressed: _isAddingRoom ? null : _handleAddRoom,
              icon: const Icon(Icons.add_rounded),
              label: const Text(
                'Add Room',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xff4f46e5),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 12,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRoomList(List<Map<String, dynamic>> seatDocs) {
    final seats = seatDocs.map((data) {
      return {
        ...data,
        'seatDocId': data['seatDocId']?.toString() ?? '',
        'roomName': data['roomName']?.toString() ?? 'Room',
        'roomId': data['roomId']?.toString() ?? '',
        'seatNo': _toInt(data['seatNo'] ?? data['sheetNo']),
      };
    }).toList();

    seats.sort((a, b) {
      final roomCompare =
          a['roomName'].toString().compareTo(b['roomName'].toString());
      if (roomCompare != 0) return roomCompare;
      return _toInt(a['seatNo']).compareTo(_toInt(b['seatNo']));
    });

    final grouped = <String, List<Map<String, dynamic>>>{};
    for (final seat in seats) {
      final roomName = seat['roomName'].toString();
      grouped.putIfAbsent(roomName, () => []);
      grouped[roomName]!.add(seat);
    }

    return ListView(
      children: grouped.entries.map((entry) {
        final roomName = entry.key;
        final roomSeats = entry.value;

        return Container(
          margin: const EdgeInsets.only(bottom: 16),
          padding: const EdgeInsets.all(16),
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
              Text(
                roomName,
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: roomSeats.map((seat) {
                  final seatNo = _toInt(seat['seatNo']);
                  return InkWell(
                    onTap: () => Navigator.of(context).pop(seat),
                    borderRadius: BorderRadius.circular(22),
                    child: Container(
                      width: 92,
                      height: 78,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(22),
                        gradient: const LinearGradient(
                          colors: [
                            Color(0xfff59e0b),
                            Color(0xffffb703),
                          ],
                        ),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(
                            Icons.chair_alt_rounded,
                            color: Colors.white,
                          ),
                          Text(
                            'S-$seatNo',
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          const Text(
                            'Available',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }).toList(),
              ),
            ],
          ),
        );
      }).toList(),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      height: MediaQuery.of(context).size.height * 0.84,
      padding: const EdgeInsets.all(16),
      decoration: const BoxDecoration(
        color: Color(0xfff8fbff),
        borderRadius: BorderRadius.vertical(top: Radius.circular(32)),
      ),
      child: Column(
        children: [
          Container(
            width: 54,
            height: 5,
            decoration: BoxDecoration(
              color: const Color(0xffc7d2fe),
              borderRadius: BorderRadius.circular(50),
            ),
          ),
          const SizedBox(height: 12),
          _buildHeader(),
          const SizedBox(height: 10),
          _buildStatusBanner(),
          Expanded(
            child: FutureBuilder<List<Map<String, dynamic>>>(
              future: _seatsFuture,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator());
                }

                if (snapshot.hasError) {
                  return Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          friendlyErrorMessage(
                            snapshot.error,
                            fallback: 'Available Seats could not be loaded.',
                          ),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 12),
                        TextButton.icon(
                          onPressed: _reloadSeats,
                          icon: const Icon(Icons.refresh_rounded),
                          label: const Text('Retry'),
                        ),
                      ],
                    ),
                  );
                }

                final seatDocs = snapshot.data ?? [];
                if (seatDocs.isEmpty) {
                  return _buildEmptyState();
                }

                return _buildRoomList(seatDocs);
              },
            ),
          ),
        ],
      ),
    );
  }
}
