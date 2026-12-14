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
  final String status; // Active / Inactive / Graduated / Transferred
  final DateTime admissionDate;
  String attendanceToday; // Present / Absent / Late
  final String avatarUrl; // Local placeholder (emoji/initials)
  final String recentRank;
  final String? batchId;
  final DateTime? leftOn;
  final String? academicYear;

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
    this.batchId,
    this.leftOn,
    this.academicYear,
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
    String? batchId,
    DateTime? leftOn,
    bool clearLeftOn = false,
    String? academicYear,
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
      batchId: batchId ?? this.batchId,
      leftOn: clearLeftOn ? null : (leftOn ?? this.leftOn),
      academicYear: academicYear ?? this.academicYear,
    );
  }

  bool get isActive => status.trim().toLowerCase() == 'active';
  bool get isInactive => !isActive;
}
