import '../../providers/scheduling_provider.dart' show TimetableSlotModel;

class ScheduleSlotValidationException implements Exception {
  final String message;
  const ScheduleSlotValidationException(this.message);
  @override
  String toString() => 'ScheduleSlotValidationException: $message';
}

class TimeWindow {
  final int startMinutes;
  final int? endMinutes;

  const TimeWindow({required this.startMinutes, this.endMinutes});
}

class ComputedScheduleSlot {
  final int index;
  final int startMinutes;
  final int endMinutes;
  final String startFormatted;
  final String endFormatted;

  const ComputedScheduleSlot({
    required this.index,
    required this.startMinutes,
    required this.endMinutes,
    required this.startFormatted,
    required this.endFormatted,
  });

  int get durationMinutes => endMinutes - startMinutes;
}

class ScheduleTiming {
  ScheduleTiming._();

  /// Parses `"09:00"`, `"09:00 AM"`, `"14:30"`, `"02:30 PM"` into minutes since midnight (0..1439).
  static int? parseTimeToMinutes(String? raw) {
    if (raw == null) return null;
    final clean = raw.trim().toUpperCase();
    if (clean.isEmpty) return null;

    final match = RegExp(r'^(\d{1,2}):(\d{2})(?:\s*(AM|PM))?$').firstMatch(clean);
    if (match == null) return null;

    var hour = int.parse(match.group(1)!);
    final minute = int.parse(match.group(2)!);
    final amPm = match.group(3);

    if (minute < 0 || minute >= 60) return null;

    if (amPm != null) {
      if (hour < 1 || hour > 12) return null;
      if (amPm == 'AM' && hour == 12) hour = 0;
      if (amPm == 'PM' && hour != 12) hour += 12;
    } else {
      if (hour < 0 || hour >= 24) return null;
    }

    return hour * 60 + minute;
  }

  /// Formats minutes since midnight as 24-hour `"HH:mm"`.
  static String formatMinutes24(int minutes) {
    final hh = (minutes ~/ 60).toString().padLeft(2, '0');
    final mm = (minutes % 60).toString().padLeft(2, '0');
    return '$hh:$mm';
  }

  /// Parses `"09:00 - 12:00"`, `"09:00–12:00"`, `"09:00 AM - 12:00 PM"`, or single start time `"09:00 AM"`.
  static TimeWindow? parseBatchTimeRange(String? batchTime) {
    if (batchTime == null || batchTime.trim().isEmpty) return null;
    final parts = batchTime.split(RegExp(r'\s*[-–]\s*'));
    final start = parseTimeToMinutes(parts.first);
    if (start == null) return null;
    if (parts.length == 1) {
      return TimeWindow(startMinutes: start);
    }
    final end = parseTimeToMinutes(parts[1]);
    if (end == null || end <= start) {
      return null;
    }
    return TimeWindow(startMinutes: start, endMinutes: end);
  }

  /// Generates sequential slots where:
  /// - Slot 1 starts at batch start time.
  /// - Every subsequent slot starts at previous slot's end time (+ optional breakMinutes).
  /// - Validates all durations > 0 and total span within batch end time (if configured).
  static List<ComputedScheduleSlot> generateSequentialSlots({
    required String batchTime,
    required List<int> durationsMinutes,
    int breakMinutes = 0,
  }) {
    if (breakMinutes < 0) {
      throw const ScheduleSlotValidationException('Break duration cannot be negative.');
    }
    final window = parseBatchTimeRange(batchTime);
    if (window == null) {
      throw ScheduleSlotValidationException('Invalid batch time format: "$batchTime".');
    }
    if (durationsMinutes.isEmpty) return const [];

    final result = <ComputedScheduleSlot>[];
    var cursor = window.startMinutes;

    for (var i = 0; i < durationsMinutes.length; i++) {
      final dur = durationsMinutes[i];
      if (dur <= 0) {
        throw ScheduleSlotValidationException(
          'Slot ${i + 1} duration must be greater than 0 minutes (got $dur).',
        );
      }
      if (i > 0 && breakMinutes > 0) {
        cursor += breakMinutes;
      }
      final end = cursor + dur;
      if (end > 24 * 60) {
        throw const ScheduleSlotValidationException(
          'Schedule slot exceeds midnight boundary.',
        );
      }
      if (window.endMinutes != null && end > window.endMinutes!) {
        throw ScheduleSlotValidationException(
          'Slot ${i + 1} (${formatMinutes24(cursor)}–${formatMinutes24(end)}) exceeds batch end time (${formatMinutes24(window.endMinutes!)}).',
        );
      }
      result.add(
        ComputedScheduleSlot(
          index: i + 1,
          startMinutes: cursor,
          endMinutes: end,
          startFormatted: formatMinutes24(cursor),
          endFormatted: formatMinutes24(end),
        ),
      );
      cursor = end;
    }
    return result;
  }

  /// Validates an ordered list of slots for gaps, overlaps, invalid durations, and batch bounds.
  static void validateSlotSequence(
    List<({int startMinutes, int endMinutes})> slots, {
    String? batchTime,
    bool allowGaps = false,
  }) {
    final window = batchTime != null ? parseBatchTimeRange(batchTime) : null;
    for (var i = 0; i < slots.length; i++) {
      final s = slots[i];
      if (s.endMinutes <= s.startMinutes) {
        throw ScheduleSlotValidationException(
          'Slot ${i + 1} end time must be after start time.',
        );
      }
      if (window != null) {
        if (s.startMinutes < window.startMinutes) {
          throw ScheduleSlotValidationException(
            'Slot ${i + 1} starts before batch start time.',
          );
        }
        if (window.endMinutes != null && s.endMinutes > window.endMinutes!) {
          throw ScheduleSlotValidationException(
            'Slot ${i + 1} ends after batch end time.',
          );
        }
      }
      if (i > 0) {
        final prev = slots[i - 1];
        if (s.startMinutes < prev.endMinutes) {
          throw ScheduleSlotValidationException(
            'Slot ${i + 1} overlaps with Slot $i.',
          );
        }
        if (!allowGaps && s.startMinutes > prev.endMinutes) {
          throw ScheduleSlotValidationException(
            'Accidental gap detected between Slot $i and Slot ${i + 1}.',
          );
        }
      }
    }
  }

  /// Synchronizes non-custom timetable slots for [batchId] when [newBatchTime] changes.
  /// Returns the updated full slot list and the count of synchronized slots.
  static ({List<TimetableSlotModel> slots, int updatedCount}) synchronizeBatchSlots({
    required List<TimetableSlotModel> allSlots,
    required String batchId,
    required String newBatchTime,
    bool overwriteCustom = false,
  }) {
    final window = parseBatchTimeRange(newBatchTime);
    if (window == null) {
      throw ScheduleSlotValidationException('Invalid batch time: "$newBatchTime".');
    }

    // Group target batch slots by dayOfWeek so each day chains sequentially from batch start
    final byDay = <String, List<TimetableSlotModel>>{};
    for (final s in allSlots) {
      if (s.batchId == batchId) {
        byDay.putIfAbsent(s.dayOfWeek, () => []).add(s);
      }
    }

    final updatedById = <String, TimetableSlotModel>{};
    var updatedCount = 0;

    for (final entry in byDay.entries) {
      final daySlots = entry.value;
      var cursor = window.startMinutes;

      for (final slot in daySlots) {
        final oldStart = parseTimeToMinutes(slot.startTime);
        final oldEnd = parseTimeToMinutes(slot.endTime);
        final duration = (oldStart != null && oldEnd != null && oldEnd > oldStart)
            ? (oldEnd - oldStart)
            : 45;

        // Preserve manually customized slots outside sequential chain unless overwriteCustom is true
        final isCustom = slot.id.contains('_custom_');
        if (isCustom && !overwriteCustom) {
          continue;
        }

        final nextEnd = cursor + duration;
        if (window.endMinutes != null && nextEnd > window.endMinutes!) {
          // Do not silently overflow past batch end time; stop shifting remaining slots
          break;
        }

        updatedById[slot.id] = slot.copyWith(
          startTime: formatMinutes24(cursor),
          endTime: formatMinutes24(nextEnd),
        );
        updatedCount++;
        cursor = nextEnd;
      }
    }

    final merged = allSlots.map((s) => updatedById[s.id] ?? s).toList();
    return (slots: merged, updatedCount: updatedCount);
  }
}

