/// Academic curriculum and classroom content models.
library;

class HomeworkSubmissionModel {
  final String id;
  final String homeworkId;
  final String studentId;
  final String studentName;
  final String batch;
  final DateTime submittedAt;
  final List<String> attachmentPaths; // Local file paths
  final String status; // 'submitted', 'graded', 'returned'
  final double? marks;
  final String? feedback;
  final String? gradedBy;
  final DateTime? gradedAt;

  HomeworkSubmissionModel({
    required this.id,
    required this.homeworkId,
    required this.studentId,
    required this.studentName,
    required this.batch,
    required this.submittedAt,
    required this.attachmentPaths,
    this.status = 'submitted',
    this.marks,
    this.feedback,
    this.gradedBy,
    this.gradedAt,
  });

  HomeworkSubmissionModel copyWith({
    String? id,
    String? homeworkId,
    String? studentId,
    String? studentName,
    String? batch,
    DateTime? submittedAt,
    List<String>? attachmentPaths,
    String? status,
    double? marks,
    String? feedback,
    String? gradedBy,
    DateTime? gradedAt,
  }) {
    return HomeworkSubmissionModel(
      id: id ?? this.id,
      homeworkId: homeworkId ?? this.homeworkId,
      studentId: studentId ?? this.studentId,
      studentName: studentName ?? this.studentName,
      batch: batch ?? this.batch,
      submittedAt: submittedAt ?? this.submittedAt,
      attachmentPaths: attachmentPaths ?? this.attachmentPaths,
      status: status ?? this.status,
      marks: marks ?? this.marks,
      feedback: feedback ?? this.feedback,
      gradedBy: gradedBy ?? this.gradedBy,
      gradedAt: gradedAt ?? this.gradedAt,
    );
  }
}

class StudyMaterialModel {
  final String id;
  final String title;
  final String batch;
  final String subject;
  final String chapter;
  final String topic;
  final List<String> attachmentPaths; // Local file paths (PDF, images, etc.)
  final String description;
  final DateTime createdAt;
  final String createdBy;
  final bool isPublished;

  StudyMaterialModel({
    required this.id,
    required this.title,
    required this.batch,
    required this.subject,
    required this.chapter,
    required this.topic,
    required this.attachmentPaths,
    required this.description,
    required this.createdAt,
    required this.createdBy,
    this.isPublished = true,
  });

  StudyMaterialModel copyWith({
    String? id,
    String? title,
    String? batch,
    String? subject,
    String? chapter,
    String? topic,
    List<String>? attachmentPaths,
    String? description,
    DateTime? createdAt,
    String? createdBy,
    bool? isPublished,
  }) {
    return StudyMaterialModel(
      id: id ?? this.id,
      title: title ?? this.title,
      batch: batch ?? this.batch,
      subject: subject ?? this.subject,
      chapter: chapter ?? this.chapter,
      topic: topic ?? this.topic,
      attachmentPaths: attachmentPaths ?? this.attachmentPaths,
      description: description ?? this.description,
      createdAt: createdAt ?? this.createdAt,
      createdBy: createdBy ?? this.createdBy,
      isPublished: isPublished ?? this.isPublished,
    );
  }
}

class ChapterModel {
  final String id;
  final String batch;
  final String subject;
  final String name;
  final String description;
  final int orderIndex; // Aligned with SQLite column 'orderIndex'
  final List<String> topics; // Topic names in this chapter
  final bool isCompleted;
  final DateTime? completedAt;

  // Backward compatibility getter/setter for 'order'
  int get order => orderIndex;
  set order(int value) => throw UnsupportedError('Use orderIndex instead');

  ChapterModel({
    required this.id,
    required this.batch,
    required this.subject,
    required this.name,
    required this.description,
    required this.orderIndex,
    required this.topics,
    this.isCompleted = false,
    this.completedAt,
  });

  ChapterModel copyWith({
    String? id,
    String? batch,
    String? subject,
    String? name,
    String? description,
    int? orderIndex,
    List<String>? topics,
    bool? isCompleted,
    DateTime? completedAt,
  }) {
    return ChapterModel(
      id: id ?? this.id,
      batch: batch ?? this.batch,
      subject: subject ?? this.subject,
      name: name ?? this.name,
      description: description ?? this.description,
      orderIndex: orderIndex ?? this.orderIndex,
      topics: topics ?? this.topics,
      isCompleted: isCompleted ?? this.isCompleted,
      completedAt: completedAt ?? this.completedAt,
    );
  }
}

class LessonPlanModel {
  final String id;
  final String batch;
  final String subject;
  final String chapter;
  final String topic;
  final String title;
  final String objectives;
  final String activities;
  final String resources;
  final String assessment;
  final DateTime plannedDate;
  final int durationMinutes;
  final String status; // 'planned', 'in_progress', 'completed', 'cancelled'
  final String createdBy;
  final DateTime createdAt;

  LessonPlanModel({
    required this.id,
    required this.batch,
    required this.subject,
    required this.chapter,
    required this.topic,
    required this.title,
    required this.objectives,
    required this.activities,
    required this.resources,
    required this.assessment,
    required this.plannedDate,
    required this.durationMinutes,
    this.status = 'planned',
    required this.createdBy,
    required this.createdAt,
  });

  LessonPlanModel copyWith({
    String? id,
    String? batch,
    String? subject,
    String? chapter,
    String? topic,
    String? title,
    String? objectives,
    String? activities,
    String? resources,
    String? assessment,
    DateTime? plannedDate,
    int? durationMinutes,
    String? status,
    String? createdBy,
    DateTime? createdAt,
  }) {
    return LessonPlanModel(
      id: id ?? this.id,
      batch: batch ?? this.batch,
      subject: subject ?? this.subject,
      chapter: chapter ?? this.chapter,
      topic: topic ?? this.topic,
      title: title ?? this.title,
      objectives: objectives ?? this.objectives,
      activities: activities ?? this.activities,
      resources: resources ?? this.resources,
      assessment: assessment ?? this.assessment,
      plannedDate: plannedDate ?? this.plannedDate,
      durationMinutes: durationMinutes ?? this.durationMinutes,
      status: status ?? this.status,
      createdBy: createdBy ?? this.createdBy,
      createdAt: createdAt ?? this.createdAt,
    );
  }
}

class NotificationModel {
  final String id;
  final String title;
  final String message;
  final String type; // 'fee_reminder', 'homework_reminder', 'absence_alert', 'test_notification', 'custom'
  final String target; // 'all', 'batch:BATCH_ID', 'student:STUDENT_ID', 'role:ROLE'
  final DateTime? scheduledAt; // For scheduled notifications
  final bool isRead;
  final DateTime createdAt;
  final Map<String, DateTime> readBy; // studentId -> read timestamp

  NotificationModel({
    required this.id,
    required this.title,
    required this.message,
    required this.type,
    required this.target,
    this.scheduledAt,
    this.isRead = false,
    required this.createdAt,
    this.readBy = const {},
  });

  NotificationModel copyWith({
    String? id,
    String? title,
    String? message,
    String? type,
    String? target,
    DateTime? scheduledAt,
    bool? isRead,
    DateTime? createdAt,
    Map<String, DateTime>? readBy,
  }) {
    return NotificationModel(
      id: id ?? this.id,
      title: title ?? this.title,
      message: message ?? this.message,
      type: type ?? this.type,
      target: target ?? this.target,
      scheduledAt: scheduledAt ?? this.scheduledAt,
      isRead: isRead ?? this.isRead,
      createdAt: createdAt ?? this.createdAt,
      readBy: readBy ?? this.readBy,
    );
  }
}
