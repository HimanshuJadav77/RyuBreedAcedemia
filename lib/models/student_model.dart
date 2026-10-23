/// Canonical domain model representing an enrolled student.
class StudentModel {
  final String id;
  final String studentId; // Auto-generated: STD-001, STD-002, etc.
  final String name;
  final String batch;
  final String rollNo;
  final String phone;
  final String parentName;
  final String parentPhone;
  final double attendancePct;
  final double feeDue;
  final double feePaid;
  final String status; // Active / Inactive
  final DateTime admissionDate;
  String attendanceToday; // Present / Absent / Late
  final String avatarUrl; // Local placeholder (emoji/initials)
  final String recentRank;

  StudentModel({
    required this.id,
    required this.studentId,
    required this.name,
    required this.batch,
    required this.rollNo,
    required this.phone,
    required this.parentName,
    required this.parentPhone,
    required this.attendancePct,
    required this.feeDue,
    required this.feePaid,
    this.status = 'Active',
    required this.admissionDate,
    this.attendanceToday = 'Present',
    required this.avatarUrl,
    required this.recentRank,
  });

  StudentModel copyWith({
    String? id,
    String? studentId,
    String? name,
    String? batch,
    String? rollNo,
    String? phone,
    String? parentName,
    String? parentPhone,
    double? attendancePct,
    double? feeDue,
    double? feePaid,
    String? status,
    DateTime? admissionDate,
    String? attendanceToday,
    String? avatarUrl,
    String? recentRank,
  }) {
    return StudentModel(
      id: id ?? this.id,
      studentId: studentId ?? this.studentId,
      name: name ?? this.name,
      batch: batch ?? this.batch,
      rollNo: rollNo ?? this.rollNo,
      phone: phone ?? this.phone,
      parentName: parentName ?? this.parentName,
      parentPhone: parentPhone ?? this.parentPhone,
      attendancePct: attendancePct ?? this.attendancePct,
      feeDue: feeDue ?? this.feeDue,
      feePaid: feePaid ?? this.feePaid,
      status: status ?? this.status,
      admissionDate: admissionDate ?? this.admissionDate,
      attendanceToday: attendanceToday ?? this.attendanceToday,
      avatarUrl: avatarUrl ?? this.avatarUrl,
      recentRank: recentRank ?? this.recentRank,
    );
  }

  bool get isActive => status.trim().toLowerCase() == 'active';
  bool get isInactive => !isActive;
}
