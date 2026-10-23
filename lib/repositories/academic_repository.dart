import 'dart:convert';
import '../database/sqlite_service.dart';
import '../state/app_state.dart';

class AcademicRepository {
  final SQLiteService dbService = SQLiteService();

  // Homework
  Future<List<HomeworkModel>> getHomeworks() async {
    final rows = await dbService.queryAll('Homework');
    return rows.map((e) => HomeworkModel(
      id: e['id'] as String? ?? '',
      title: e['title'] as String? ?? '',
      batch: e['batch'] as String? ?? '',
      subject: e['subject'] as String? ?? '',
      deadline: e['deadline'] as String? ?? '',
      submitted: (e['submitted'] as num? ?? 0).toInt(),
      total: (e['total'] as num? ?? 0).toInt(),
      attachments: (e['attachments'] as String? ?? '')
          .split(',')
          .where((a) => a.isNotEmpty)
          .toList(),
      isCompleted: (e['isCompleted'] as num? ?? 0) == 1,
    )).toList();
  }

  Future<int> insertHomework(HomeworkModel hw, String instituteId) async {
    return await dbService.insert('Homework', {
      'id': hw.id,
      'instituteId': instituteId,
      'title': hw.title,
      'batch': hw.batch,
      'subject': hw.subject,
      'deadline': hw.deadline,
      'submitted': hw.submitted,
      'total': hw.total,
      'isCompleted': hw.isCompleted ? 1 : 0,
      'attachments': hw.attachments.join(','),
    });
  }

  Future<int> deleteHomework(String id, String instituteId) async {
    return await dbService.recordLocalDeletion('Homework', 'id', id, instituteId);
  }

  // Tests
  Future<List<TestModel>> getTests() async {
    final rows = await dbService.queryAll('Tests');
    return rows.map((e) => TestModel(
      id: e['id'] as String? ?? '',
      title: e['title'] as String? ?? '',
      subject: e['subject'] as String? ?? '',
      batch: e['batch'] as String? ?? '',
      date: e['date'] as String? ?? '',
      totalMarks: (e['totalMarks'] as num? ?? 100).toInt(),
      avgScore: (e['avgScore'] as num? ?? 0).toDouble(),
      topPerformer: e['topPerformer'] as String? ?? '',
      status: e['status'] as String? ?? 'Upcoming',
    )).toList();
  }

  Future<int> insertTest(TestModel test, String instituteId) async {
    return await dbService.insert('Tests', {
      'id': test.id,
      'instituteId': instituteId,
      'title': test.title,
      'subject': test.subject,
      'batch': test.batch,
      'date': test.date,
      'totalMarks': test.totalMarks,
      'avgScore': test.avgScore,
      'topPerformer': test.topPerformer,
      'status': test.status,
    });
  }

  Future<int> deleteTest(String id, String instituteId) async {
    return await dbService.recordLocalDeletion('Tests', 'id', id, instituteId);
  }

  // Homework Submissions
  Future<List<HomeworkSubmissionModel>> getSubmissions(String homeworkId) async {
    final rows = await dbService.queryAll(
      'HomeworkSubmissions',
      where: 'homeworkId = ?',
      whereArgs: [homeworkId],
    );
    return rows.map((e) => HomeworkSubmissionModel(
      id: e['id'] as String? ?? '',
      homeworkId: e['homeworkId'] as String? ?? '',
      studentId: e['studentId'] as String? ?? '',
      studentName: e['studentName'] as String? ?? '',
      batch: e['batch'] as String? ?? '',
      submittedAt: DateTime.fromMillisecondsSinceEpoch((e['submittedAt'] as num? ?? 0).toInt()),
      attachmentPaths: (e['attachmentPaths'] != null && (e['attachmentPaths'] as String).isNotEmpty)
          ? List<String>.from(jsonDecode(e['attachmentPaths'] as String))
          : [],
      status: e['status'] as String? ?? 'submitted',
      marks: (e['marks'] as num? ?? 0).toDouble(),
      feedback: e['feedback'] as String?,
      gradedBy: e['gradedBy'] as String?,
      gradedAt: e['gradedAt'] != null
          ? DateTime.fromMillisecondsSinceEpoch(e['gradedAt'] as int)
          : null,
    )).toList();
  }

  Future<int> insertSubmission(HomeworkSubmissionModel sub, String instituteId) async {
    return await dbService.insert('HomeworkSubmissions', {
      'id': sub.id,
      'instituteId': instituteId,
      'homeworkId': sub.homeworkId,
      'studentId': sub.studentId,
      'studentName': sub.studentName,
      'batch': sub.batch,
      'submittedAt': sub.submittedAt.millisecondsSinceEpoch,
      'attachmentPaths': jsonEncode(sub.attachmentPaths),
      'status': sub.status,
      'marks': sub.marks,
      'feedback': sub.feedback,
      'gradedBy': sub.gradedBy,
      'gradedAt': sub.gradedAt?.millisecondsSinceEpoch,
    });
  }
}
