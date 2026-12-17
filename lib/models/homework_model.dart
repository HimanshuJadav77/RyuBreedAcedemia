/// Canonical domain model representing an academic homework assignment.
class HomeworkModel {
  final String id;
  final String title;
  final String batch;
  final String subject;
  final String deadline;
  final int submitted;
  final int total;
  final List<String> attachments;
  final bool isCompleted;
  final String description;

  HomeworkModel({
    required this.id,
    required this.title,
    required this.batch,
    required this.subject,
    required this.deadline,
    required this.submitted,
    required this.total,
    required this.attachments,
    this.isCompleted = false,
    this.description = '',
  });

  HomeworkModel copyWith({
    String? id,
    String? title,
    String? batch,
    String? subject,
    String? deadline,
    int? submitted,
    int? total,
    List<String>? attachments,
    bool? isCompleted,
    String? description,
  }) {
    return HomeworkModel(
      id: id ?? this.id,
      title: title ?? this.title,
      batch: batch ?? this.batch,
      subject: subject ?? this.subject,
      deadline: deadline ?? this.deadline,
      submitted: submitted ?? this.submitted,
      total: total ?? this.total,
      attachments: attachments ?? this.attachments,
      isCompleted: isCompleted ?? this.isCompleted,
      description: description ?? this.description,
    );
  }
}
