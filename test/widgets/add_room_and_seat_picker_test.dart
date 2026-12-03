import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my123/services/seat_entitlement_service.dart';
import 'package:my123/widgets/add_room_dialog.dart';
import 'package:my123/widgets/available_seat_picker_sheet.dart';

void main() {
  group('AddRoomDialog', () {
    testWidgets('validates required inputs and returns CreatedRoomResult',
        (tester) async {
      CreatedRoomResult? dialogResult;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () async {
                  dialogResult = await showAddRoomDialog(
                    context,
                    createRoom: ({
                      required String roomName,
                      required String roomCode,
                      required int startSeat,
                      required int endSeat,
                    }) async {
                      return {
                        'roomId': 'room_1',
                        'remainingSeats': 40,
                      };
                    },
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Add'));
      await tester.pump();
      expect(find.text('Please enter room name.'), findsOneWidget);

      await tester.enterText(
        find.widgetWithText(TextField, 'Room Name'),
        'Hall A',
      );
      await tester.tap(find.text('Add'));
      await tester.pump();
      expect(find.text('Please enter room code.'), findsOneWidget);

      await tester.enterText(
        find.widgetWithText(TextField, 'Room Code'),
        'a',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'From Seat No.'),
        '10',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'To Seat No.'),
        '5',
      );
      await tester.tap(find.text('Add'));
      await tester.pump();
      expect(
        find.text('End seat must be greater than or equal to start seat.'),
        findsOneWidget,
      );

      await tester.enterText(
        find.widgetWithText(TextField, 'To Seat No.'),
        '19',
      );
      await tester.pump();
      expect(find.text('Total Seats: 10 (A-10 to A-19)'), findsOneWidget);

      await tester.tap(find.text('Add'));
      await tester.pumpAndSettle();

      expect(dialogResult, isNotNull);
      expect(dialogResult!.roomId, 'room_1');
      expect(dialogResult!.roomName, 'Hall A');
      expect(dialogResult!.roomCode, 'A');
      expect(dialogResult!.startSeat, 10);
      expect(dialogResult!.endSeat, 19);
      expect(dialogResult!.totalSeats, 10);
      expect(dialogResult!.remainingSeats, 40);
    });

    testWidgets('keeps dialog open and shows SeatEntitlementException inline',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () => showAddRoomDialog(
                  context,
                  createRoom: ({
                    required String roomName,
                    required String roomCode,
                    required int startSeat,
                    required int endSeat,
                  }) async {
                    throw const SeatEntitlementException(
                      'Seat limit reached. Only 5 seat(s) remaining in your plan.',
                    );
                  },
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextField, 'Room Name'),
        'Hall B',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Room Code'),
        'B',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'From Seat No.'),
        '1',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'To Seat No.'),
        '20',
      );

      await tester.tap(find.text('Add'));
      await tester.pumpAndSettle();

      expect(find.text('Add Room'), findsOneWidget);
      expect(
        find.text(
          'Seat limit reached. Only 5 seat(s) remaining in your plan.',
        ),
        findsOneWidget,
      );
    });
  });

  group('AvailableSeatPickerSheet', () {
    testWidgets(
        'allows creating a room from empty state, refreshes seats, and selects a seat',
        (tester) async {
      var roomCreated = false;
      Map<String, dynamic>? selectedSeat;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () async {
                  selectedSeat =
                      await showModalBottomSheet<Map<String, dynamic>>(
                    context: context,
                    isScrollControlled: true,
                    builder: (_) => AvailableSeatPickerSheet(
                      loadAvailableSeats: () async {
                        if (!roomCreated) return [];
                        return [
                          {
                            'seatDocId': 'room_1_1',
                            'roomId': 'room_1',
                            'roomName': 'Hall A',
                            'seatNo': 1,
                          },
                        ];
                      },
                      onAddRoom: (sheetContext) async {
                        roomCreated = true;
                        return const CreatedRoomResult(
                          roomId: 'room_1',
                          roomName: 'Hall A',
                          roomCode: 'A',
                          startSeat: 1,
                          endSeat: 1,
                          totalSeats: 1,
                          remainingSeats: 29,
                        );
                      },
                    ),
                  );
                },
                child: const Text('Pick Seat'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Pick Seat'));
      await tester.pumpAndSettle();

      expect(
        find.text(
          'No available seats found. Please add rooms and seats first.',
        ),
        findsOneWidget,
      );
      expect(find.text('Add Room'), findsNWidgets(2));

      await tester.tap(find.widgetWithText(ElevatedButton, 'Add Room'));
      await tester.pumpAndSettle();

      expect(
        find.text(
          'Room created successfully. 29 seat(s) remaining in your plan.',
        ),
        findsOneWidget,
      );
      expect(find.text('Hall A'), findsOneWidget);
      expect(find.text('S-1'), findsOneWidget);

      await tester.tap(find.text('S-1'));
      await tester.pumpAndSettle();

      expect(selectedSeat, isNotNull);
      expect(selectedSeat!['roomId'], 'room_1');
      expect(selectedSeat!['roomName'], 'Hall A');
      expect(selectedSeat!['seatDocId'], 'room_1_1');
      expect(selectedSeat!['seatNo'], 1);
    });

    testWidgets(
        'header Add Room button adds another room when seats already exist',
        (tester) async {
      var secondRoomAdded = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AvailableSeatPickerSheet(
              loadAvailableSeats: () async {
                final seats = <Map<String, dynamic>>[
                  {
                    'seatDocId': 'room_1_1',
                    'roomId': 'room_1',
                    'roomName': 'Hall A',
                    'seatNo': 1,
                  },
                ];
                if (secondRoomAdded) {
                  seats.add({
                    'seatDocId': 'room_2_1',
                    'roomId': 'room_2',
                    'roomName': 'Hall B',
                    'seatNo': 1,
                  });
                }
                return seats;
              },
              onAddRoom: (sheetContext) async {
                secondRoomAdded = true;
                return const CreatedRoomResult(
                  roomId: 'room_2',
                  roomName: 'Hall B',
                  roomCode: 'B',
                  startSeat: 1,
                  endSeat: 1,
                  totalSeats: 1,
                );
              },
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();
      expect(find.text('Hall A'), findsOneWidget);
      expect(find.text('Hall B'), findsNothing);

      await tester.tap(find.text('Add Room'));
      await tester.pumpAndSettle();

      expect(find.text('Room created successfully.'), findsOneWidget);
      expect(find.text('Hall A'), findsOneWidget);
      expect(find.text('Hall B'), findsOneWidget);
    });
  });
}
