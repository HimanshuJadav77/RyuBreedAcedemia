/// Canonical domain model representing a student daily attendance mark.
class AttendanceRecordModel {
  final String id;
  final String studentId;
  final String studentName;
  final String batch;
  final String date;
  final String status;
  final String markedBy;
  final DateTime markedAt;

  AttendanceRecordModel({
    required this.id,
    required this.studentId,
    required this.studentName,
    required this.batch,
    required this.date,
    required this.status,
    required this.markedBy,
    required this.markedAt,
  });

  AttendanceRecordModel copyWith({
    String? id,
    String? studentId,
    String? studentName,
    String? batch,
    String? date,
    String? status,
    String? markedBy,
    DateTime? markedAt,
  }) {
    return AttendanceRecordModel(
      id: id ?? this.id,
      studentId: studentId ?? this.studentId,
      studentName: studentName ?? this.studentName,
      batch: batch ?? this.batch,
      date: date ?? this.date,
      status: status ?? this.status,
      markedBy: markedBy ?? this.markedBy,
      markedAt: markedAt ?? this.markedAt,
    );
  }
}
