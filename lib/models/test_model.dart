/// Canonical domain model representing an academic test or exam.
class TestModel {
  final String id;
  final String title;
  final String subject;
  final String batch;
  final String date;
  final int totalMarks;
  final double avgScore;
  final String topPerformer;
  final String status;
  final String description;

  TestModel({
    required this.id,
    required this.title,
    required this.subject,
    required this.batch,
    required this.date,
    required this.totalMarks,
    required this.avgScore,
    required this.topPerformer,
    required this.status,
    this.description = '',
  });

  TestModel copyWith({
    String? id,
    String? title,
    String? subject,
    String? batch,
    String? date,
    int? totalMarks,
    double? avgScore,
    String? topPerformer,
    String? status,
    String? description,
  }) {
    return TestModel(
      id: id ?? this.id,
      title: title ?? this.title,
      subject: subject ?? this.subject,
      batch: batch ?? this.batch,
      date: date ?? this.date,
      totalMarks: totalMarks ?? this.totalMarks,
      avgScore: avgScore ?? this.avgScore,
      topPerformer: topPerformer ?? this.topPerformer,
      status: status ?? this.status,
      description: description ?? this.description,
    );
  }
}
