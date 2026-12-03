import 'package:cloud_functions/cloud_functions.dart';

class SeatEntitlementException implements Exception {
  const SeatEntitlementException(this.message);

  final String message;

  @override
  String toString() => message;
}

class SeatEntitlementService {
  SeatEntitlementService._();

  static final SeatEntitlementService instance =
  SeatEntitlementService._();

  final FirebaseFunctions _functions =
      FirebaseFunctions.instance;

  Future<Map<String, dynamic>> createRoomWithSeats({
    required String roomName,
    required String roomCode,
    required int startSeat,
    required int endSeat,
  }) async {
    if (startSeat <= 0 || endSeat < startSeat) {
      throw const SeatEntitlementException(
        'Please enter a valid seat range.',
      );
    }

    final seatCount = (endSeat - startSeat) + 1;

    try {
      final callable =
      _functions.httpsCallable('createRoomWithSeats');

      final result = await callable.call({
        'roomName': roomName.trim(),
        'roomCode': roomCode.trim().toUpperCase(),
        'startSeat': startSeat,
        'endSeat': endSeat,
        'seatCount': seatCount,
      });

      return _resultMap(result.data);
    } on FirebaseFunctionsException catch (e) {
      throw SeatEntitlementException(
        _functionsErrorMessage(e),
      );
    } catch (e) {
      if (e is SeatEntitlementException) {
        rethrow;
      }

      throw const SeatEntitlementException(
        'Room could not be created. Please try again.',
      );
    }
  }

  Future<Map<String, dynamic>> addSeatToRoom({
    required String roomId,
  }) async {
    try {
      final callable =
      _functions.httpsCallable('addSeatToRoom');

      final result = await callable.call({
        'roomId': roomId.trim(),
      });

      return _resultMap(result.data);
    } on FirebaseFunctionsException catch (e) {
      throw SeatEntitlementException(
        _functionsErrorMessage(e),
      );
    } catch (e) {
      if (e is SeatEntitlementException) {
        rethrow;
      }

      throw const SeatEntitlementException(
        'Seat could not be added. Please try again.',
      );
    }
  }

  Map<String, dynamic> _resultMap(dynamic value) {
    if (value is Map) {
      return value.map(
            (key, value) => MapEntry(
          key.toString(),
          value,
        ),
      );
    }

    return <String, dynamic>{};
  }

  String _functionsErrorMessage(
      FirebaseFunctionsException exception,
      ) {
    final message = exception.message?.trim() ?? '';

    if (message.isNotEmpty) {
      return message;
    }

    final details = exception.details;

    if (details is Map) {
      final remaining = details['remaining'];

      if (remaining is num) {
        return 'Seat limit reached. '
            'Only ${remaining.toInt()} seat(s) remaining in your plan.';
      }
    }

    return 'Seat operation failed. Please try again.';
  }
}