/// Canonical domain model representing an institute notice or circular.
class NoticeModel {
  final String id;
  final String title;
  final String message;
  final String date;
  final String target; // 'all', 'batch:BATCH_ID', 'student:STUDENT_ID', 'role:ROLE'
  final bool isUrgent;
  final String type; // 'announcement', 'batch_notice', 'important', 'general'
  final List<String> attachments; // Local file paths or URLs
  final DateTime? scheduledAt; // For scheduled publishing
  final bool isPublished;
  final Map<String, DateTime> readBy; // studentId -> read timestamp

  NoticeModel({
    required this.id,
    required this.title,
    required this.message,
    required this.date,
    required this.target,
    this.isUrgent = false,
    this.type = 'general',
    this.attachments = const [],
    this.scheduledAt,
    this.isPublished = true,
    this.readBy = const {},
  });

  NoticeModel copyWith({
    String? id,
    String? title,
    String? message,
    String? date,
    String? target,
    bool? isUrgent,
    String? type,
    List<String>? attachments,
    DateTime? scheduledAt,
    bool? isPublished,
    Map<String, DateTime>? readBy,
  }) {
    return NoticeModel(
      id: id ?? this.id,
      title: title ?? this.title,
      message: message ?? this.message,
      date: date ?? this.date,
      target: target ?? this.target,
      isUrgent: isUrgent ?? this.isUrgent,
      type: type ?? this.type,
      attachments: attachments ?? this.attachments,
      scheduledAt: scheduledAt ?? this.scheduledAt,
      isPublished: isPublished ?? this.isPublished,
      readBy: readBy ?? this.readBy,
    );
  }
}
