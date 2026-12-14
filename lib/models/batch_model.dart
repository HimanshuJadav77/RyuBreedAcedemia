import 'package:flutter/material.dart';

/// Canonical domain model representing a classroom batch.
class BatchModel {
  static final RegExp _hhMmRegex = RegExp(r'^([01]\d|2[0-3]):([0-5]\d)$');

  final String id;
  final String name;
  final String subject;
  final String time;
  final String startTime;
  final String endTime;
  final String room;
  final int capacity;
  final int enrolled;
  final String teacher;
  final Color badgeColor;

  BatchModel({
    required this.id,
    required this.name,
    required this.subject,
    required this.time,
    this.startTime = '',
    this.endTime = '',
    required this.room,
    required this.capacity,
    required this.enrolled,
    required this.teacher,
    required this.badgeColor,
  });

  /// Returns true when [value] is a valid 24-hour `HH:mm` time string.
  static bool isValidHhMm(String value) => _hhMmRegex.hasMatch(value.trim());

  /// Parses a valid `HH:mm` string into minutes since midnight, or null if invalid.
  static int? toMinutes(String value) {
    final m = _hhMmRegex.firstMatch(value.trim());
    if (m == null) return null;
    final h = int.parse(m.group(1)!);
    final min = int.parse(m.group(2)!);
    return h * 60 + min;
  }

  /// Returns true when both times are valid `HH:mm` and [end] is strictly after [start].
  static bool isEndAfterStart(String start, String end) {
    final sMin = toMinutes(start);
    final eMin = toMinutes(end);
    if (sMin == null || eMin == null) return false;
    return eMin > sMin;
  }

  /// Formats [hour] and [minute] into `HH:mm`.
  static String formatHhMm(int hour, int minute) {
    final hh = hour.toString().padLeft(2, '0');
    final mm = minute.toString().padLeft(2, '0');
    return '$hh:$mm';
  }

  /// Readable schedule display: prefers `startTime - endTime`, falls back to legacy `time`.
  String get displayTime {
    final s = startTime.trim();
    final e = endTime.trim();
    if (s.isNotEmpty && e.isNotEmpty) return '$s - $e';
    if (s.isNotEmpty) return s;
    if (e.isNotEmpty) return e;
    return time.trim();
  }

  BatchModel copyWith({
    String? id,
    String? name,
    String? subject,
    String? time,
    String? startTime,
    String? endTime,
    String? room,
    int? capacity,
    int? enrolled,
    String? teacher,
    Color? badgeColor,
  }) {
    return BatchModel(
      id: id ?? this.id,
      name: name ?? this.name,
      subject: subject ?? this.subject,
      time: time ?? this.time,
      startTime: startTime ?? this.startTime,
      endTime: endTime ?? this.endTime,
      room: room ?? this.room,
      capacity: capacity ?? this.capacity,
      enrolled: enrolled ?? this.enrolled,
      teacher: teacher ?? this.teacher,
      badgeColor: badgeColor ?? this.badgeColor,
    );
  }
}
