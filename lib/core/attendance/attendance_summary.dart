import '../../models/attendance_model.dart';
import '../../models/student_model.dart';

class AttendanceHistoryEntry {
  final String id;
  final String date;
  final String status;
  final String batch;
  final String markedBy;
  final int markedAtMs;

  const AttendanceHistoryEntry({
    required this.id,
    required this.date,
    required this.status,
    required this.batch,
    required this.markedBy,
    required this.markedAtMs,
  });
}

class AttendanceSummary {
  final int presentCount;
  final int absentCount;
  final int lateCount;
  final int excusedCount;
  final int totalSessions;
  final double? attendancePct;
  final String? latestStatus;
  final String? latestDate;
  final List<AttendanceHistoryEntry> recentHistory;

  const AttendanceSummary({
    required this.presentCount,
    required this.absentCount,
    required this.lateCount,
    required this.excusedCount,
    required this.totalSessions,
    required this.attendancePct,
    required this.latestStatus,
    required this.latestDate,
    required this.recentHistory,
  });

  bool get hasData => totalSessions > 0 || excusedCount > 0;

  String get formattedPercentage =>
      attendancePct == null ? 'No attendance recorded' : '${attendancePct!.toStringAsFixed(1)}%';
}

class AttendanceAccounting {
  AttendanceAccounting._();

  static final RegExp _isoDayRegex = RegExp(r'^(\d{4})-(\d{2})-(\d{2})');

  static String? normalizeCanonicalDate(String? raw) {
    if (raw == null) return null;
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;

    final match = _isoDayRegex.firstMatch(trimmed);
    if (match != null) {
      final y = int.tryParse(match.group(1)!);
      final m = int.tryParse(match.group(2)!);
      final d = int.tryParse(match.group(3)!);
      if (y != null && m != null && d != null && m >= 1 && m <= 12 && d >= 1 && d <= 31) {
        final dt = DateTime.utc(y, m, d);
        if (dt.year == y && dt.month == m && dt.day == d) {
          return '${y.toString().padLeft(4, '0')}-${m.toString().padLeft(2, '0')}-${d.toString().padLeft(2, '0')}';
        }
      }
      return null;
    }

    if (RegExp(r'^\d+$').hasMatch(trimmed)) {
      final ms = int.tryParse(trimmed);
      if (ms == null) return null;
      final dt = DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true);
      return '${dt.year.toString().padLeft(4, '0')}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
    }

    final parsed = DateTime.tryParse(trimmed);
    if (parsed == null) return null;
    final utc = parsed.toUtc();
    return '${utc.year.toString().padLeft(4, '0')}-${utc.month.toString().padLeft(2, '0')}-${utc.day.toString().padLeft(2, '0')}';
  }

  static String? normalizeStatus(String? raw) {
    if (raw == null) return null;
    switch (raw.trim().toLowerCase()) {
      case 'present':
        return 'Present';
      case 'absent':
        return 'Absent';
      case 'late':
        return 'Late';
      case 'excused':
        return 'Excused';
      default:
        return null;
    }
  }

  static AttendanceSummary calculate({
    required StudentModel student,
    required List<AttendanceRecordModel> records,
    int recentLimit = 20,
  }) {
    final docId = student.id.trim();
    final altId = student.studentId.trim();

    // Deduplicate by (canonicalDate, normalizedBatch) keeping the latest markedAt.
    final deduped = <String, AttendanceHistoryEntry>{};

    for (final r in records) {
      final rSid = r.studentId.trim();
      if (rSid != docId && (altId.isEmpty || rSid != altId)) continue;

      final date = normalizeCanonicalDate(r.date);
      final status = normalizeStatus(r.status);
      if (date == null || status == null) continue;

      final batchNorm = r.batch.trim().toLowerCase();
      final sessionKey = '$date|$batchNorm';
      final markedAtMs = r.markedAt.millisecondsSinceEpoch;

      final existing = deduped[sessionKey];
      if (existing == null || markedAtMs >= existing.markedAtMs) {
        deduped[sessionKey] = AttendanceHistoryEntry(
          id: r.id,
          date: date,
          status: status,
          batch: r.batch.trim(),
          markedBy: r.markedBy.trim(),
          markedAtMs: markedAtMs,
        );
      }
    }

    final sorted = deduped.values.toList()
      ..sort((a, b) {
        final dateCmp = b.date.compareTo(a.date);
        if (dateCmp != 0) return dateCmp;
        return b.markedAtMs.compareTo(a.markedAtMs);
      });

    int present = 0;
    int absent = 0;
    int late = 0;
    int excused = 0;

    for (final item in sorted) {
      switch (item.status) {
        case 'Present':
          present++;
          break;
        case 'Absent':
          absent++;
          break;
        case 'Late':
          late++;
          break;
        case 'Excused':
          excused++;
          break;
      }
    }

    final totalSessions = present + late + absent;
    final double? pct = totalSessions > 0
        ? (((present + late) * 1000) / totalSessions).round() / 10.0
        : null;

    return AttendanceSummary(
      presentCount: present,
      absentCount: absent,
      lateCount: late,
      excusedCount: excused,
      totalSessions: totalSessions,
      attendancePct: pct,
      latestStatus: sorted.isNotEmpty ? sorted.first.status : null,
      latestDate: sorted.isNotEmpty ? sorted.first.date : null,
      recentHistory: sorted.take(recentLimit).toList(),
    );
  }
}

