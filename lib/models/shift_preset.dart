import 'package:flutter/material.dart';

/// Default quick-fill shift preset shown on the Add Shift screen.
class ShiftPreset {
  const ShiftPreset({
    required this.id,
    required this.name,
    required this.startTime,
    required this.endTime,
    this.defaultBillingCycleDays = 30,
  });

  final String id;
  final String name;
  final String startTime;
  final String endTime;
  final int defaultBillingCycleDays;
}

/// Standard library shift presets that prefill fields while staying editable.
const List<ShiftPreset> defaultShiftPresets = <ShiftPreset>[
  ShiftPreset(
    id: 'morning',
    name: 'Morning',
    startTime: '7:00 AM',
    endTime: '12:30 PM',
  ),
  ShiftPreset(
    id: 'evening',
    name: 'Evening',
    startTime: '12:30 PM',
    endTime: '7:00 PM',
  ),
  ShiftPreset(
    id: 'full_day',
    name: 'Full Day',
    startTime: '7:00 AM',
    endTime: '7:00 PM',
  ),
  ShiftPreset(
    id: 'night',
    name: 'Night',
    startTime: '7:00 PM',
    endTime: '7:00 AM',
  ),
  ShiftPreset(
    id: 'day_night',
    name: 'Day Night',
    startTime: '12:00 AM',
    endTime: '11:59 PM',
  ),
];

/// Parses 12-hour (`7:00 AM`) or 24-hour (`19:00`) time strings to [TimeOfDay].
TimeOfDay? parseShiftTimeOfDay(String raw) {
  final text = raw.trim().toUpperCase();
  final match = RegExp(r'^(\d{1,2}):(\d{2})(?:\s*([AP]M))?$').firstMatch(text);
  if (match == null) return null;

  var hour = int.parse(match.group(1)!);
  final minute = int.parse(match.group(2)!);
  final period = match.group(3);
  if (minute < 0 || minute > 59) return null;

  if (period == null) {
    if (hour < 0 || hour > 23) return null;
  } else {
    if (hour < 1 || hour > 12) return null;
    if (period == 'AM') {
      if (hour == 12) hour = 0;
    } else if (hour != 12) {
      hour += 12;
    }
  }

  return TimeOfDay(hour: hour, minute: minute);
}
