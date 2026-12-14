import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'dart:convert';
import '../database/sqlite_service.dart';
import '../state/app_state.dart';
import '../repositories/notice_repository.dart';
import '../sync/sync_manager.dart';

class HomeworksNotifier extends AsyncNotifier<List<HomeworkModel>> {
  @override
  Future<List<HomeworkModel>> build() async {
    final remoteSub = SyncManager()
        .onRemoteDataChanged
        .where((tables) => tables.contains('Homework'))
        .listen((_) => ref.invalidateSelf());
    ref.onDispose(remoteSub.cancel);
    final dbService = SQLiteService();
    final data = await dbService.queryAll('Homework');
    return data.map((e) => HomeworkModel(
      id: e['id'] ?? '',
      title: e['title'] ?? '',
      batch: e['batch'] ?? '',
      subject: e['subject'] ?? '',
      deadline: e['deadline'] ?? '',
      submitted: e['submitted'] ?? 0,
      total: e['total'] ?? 0,
      attachments: ((e['attachments'] as String?) ?? '').split(',').where((String a) => a.isNotEmpty).toList(),
      isCompleted: (e['isCompleted'] ?? 0) == 1,
    )).toList();
  }

  Future<void> refresh() async {
    state = const AsyncValue.loading();
    state = await AsyncValue.guard(build);
  }

  Future<void> addHomework(HomeworkModel hw) async {
    final current = state.valueOrNull ?? [];
    state = AsyncValue.data([hw, ...current]);
    await SQLiteService().insert('Homework', {
      'id': hw.id,
      'title': hw.title,
      'batch': hw.batch,
      'subject': hw.subject,
      'deadline': hw.deadline,
      'submitted': hw.submitted,
      'total': hw.total,
      'isCompleted': hw.isCompleted ? 1 : 0,
      'attachments': jsonEncode(hw.attachments),
      'syncStatus': 0,
      'lastModified': DateTime.now().millisecondsSinceEpoch,
    });
  }

  Future<void> updateHomework(HomeworkModel hw) async {
    final current = state.valueOrNull ?? [];
    final index = current.indexWhere((h) => h.id == hw.id);
    if (index != -1) {
      current[index] = hw;
      state = AsyncValue.data(List.from(current));
    }
    await SQLiteService().update('Homework', {
      'title': hw.title,
      'batch': hw.batch,
      'subject': hw.subject,
      'deadline': hw.deadline,
      'submitted': hw.submitted,
      'total': hw.total,
      'isCompleted': hw.isCompleted ? 1 : 0,
      'attachments': jsonEncode(hw.attachments),
      'syncStatus': 0,
      'lastModified': DateTime.now().millisecondsSinceEpoch,
    }, 'id', hw.id);
  }

  Future<void> deleteHomework(String id) async {
    final current = state.valueOrNull ?? [];
    current.removeWhere((h) => h.id == id);
    state = AsyncValue.data(List.from(current));
    await SQLiteService().deleteWithSyncTombstone('Homework', 'id', id);
  }

  Future<void> toggleHomeworkStatus(String id) async {
    final current = state.valueOrNull ?? [];
    final index = current.indexWhere((h) => h.id == id);
    if (index != -1) {
      final hw = current[index];
      final updated = HomeworkModel(
        id: hw.id,
        title: hw.title,
        batch: hw.batch,
        subject: hw.subject,
        deadline: hw.deadline,
        submitted: hw.submitted,
        total: hw.total,
        attachments: hw.attachments,
        isCompleted: !hw.isCompleted,
      );
      current[index] = updated;
      state = AsyncValue.data(List.from(current));
      await SQLiteService().update('Homework', {
        'isCompleted': updated.isCompleted ? 1 : 0,
        'syncStatus': 0,
        'lastModified': DateTime.now().millisecondsSinceEpoch,
      }, 'id', id);
    }
  }
}

final homeworksProvider = AsyncNotifierProvider<HomeworksNotifier, List<HomeworkModel>>(() {
  return HomeworksNotifier();
});

class TestsNotifier extends AsyncNotifier<List<TestModel>> {
  @override
  Future<List<TestModel>> build() async {
    final remoteSub = SyncManager()
        .onRemoteDataChanged
        .where((tables) => tables.contains('Tests'))
        .listen((_) => ref.invalidateSelf());
    ref.onDispose(remoteSub.cancel);
    final dbService = SQLiteService();
    final data = await dbService.queryAll('Tests');
    return data.map((e) => TestModel(
      id: e['id'] ?? '',
      title: e['title'] ?? '',
      subject: e['subject'] ?? '',
      batch: e['batch'] ?? '',
      date: e['date'] ?? '',
      totalMarks: e['totalMarks'] ?? 0,
      avgScore: (e['avgScore'] ?? 0).toDouble(),
      topPerformer: e['topPerformer'] ?? '',
      status: e['status'] ?? '',
    )).toList();
  }

  Future<void> refresh() async {
    state = const AsyncValue.loading();
    state = await AsyncValue.guard(build);
  }

  Future<void> addTest(TestModel test) async {
    final current = state.valueOrNull ?? [];
    state = AsyncValue.data([test, ...current]);
    await SQLiteService().insert('Tests', {
      'id': test.id,
      'title': test.title,
      'subject': test.subject,
      'batch': test.batch,
      'date': test.date,
      'totalMarks': test.totalMarks,
      'avgScore': test.avgScore,
      'topPerformer': test.topPerformer,
      'status': test.status,
      'syncStatus': 0,
      'lastModified': DateTime.now().millisecondsSinceEpoch,
    });
  }

  Future<void> updateTest(TestModel test) async {
    final current = state.valueOrNull ?? [];
    final index = current.indexWhere((t) => t.id == test.id);
    if (index != -1) {
      current[index] = test;
      state = AsyncValue.data(List.from(current));
    }
    await SQLiteService().update('Tests', {
      'title': test.title,
      'subject': test.subject,
      'batch': test.batch,
      'date': test.date,
      'totalMarks': test.totalMarks,
      'avgScore': test.avgScore,
      'topPerformer': test.topPerformer,
      'status': test.status,
      'syncStatus': 0,
      'lastModified': DateTime.now().millisecondsSinceEpoch,
    }, 'id', test.id);
  }

  Future<void> deleteTest(String id) async {
    final current = state.valueOrNull ?? [];
    current.removeWhere((t) => t.id == id);
    state = AsyncValue.data(List.from(current));
    await SQLiteService().deleteWithSyncTombstone('Tests', 'id', id);
  }
}

final testsProvider = AsyncNotifierProvider<TestsNotifier, List<TestModel>>(() {
  return TestsNotifier();
});

final noticeRepositoryProvider = Provider<INoticeRepository>((ref) {
  return NoticeRepository();
});

class NoticesNotifier extends AsyncNotifier<List<NoticeModel>> {
  INoticeRepository get _repository => ref.read(noticeRepositoryProvider);

  @override
  Future<List<NoticeModel>> build() async {
    final remoteSub = SyncManager()
        .onRemoteDataChanged
        .where((tables) => tables.contains('Notices'))
        .listen((_) => ref.invalidateSelf());
    ref.onDispose(remoteSub.cancel);
    return _repository.getAllNotices();
  }

  Future<void> refresh() async {
    state = const AsyncValue.loading();
    state = await AsyncValue.guard(build);
  }

  Future<void> addNotice(NoticeModel notice) async {
    final current = state.valueOrNull ?? [];
    state = AsyncValue.data([notice, ...current]);
    await _repository.insertNotice(notice);
  }

  Future<void> updateNotice(NoticeModel notice) async {
    final current = state.valueOrNull ?? [];
    final index = current.indexWhere((n) => n.id == notice.id);
    if (index != -1) {
      current[index] = notice;
      state = AsyncValue.data(List.from(current));
    }
    await _repository.updateNotice(notice);
  }

  Future<void> deleteNotice(String id) async {
    final current = state.valueOrNull ?? [];
    current.removeWhere((n) => n.id == id);
    state = AsyncValue.data(List.from(current));
    await _repository.deleteNotice(id);
  }

  Future<void> markAsRead(String noticeId, String studentId) async {
    final current = state.valueOrNull ?? [];
    final index = current.indexWhere((n) => n.id == noticeId);
    if (index != -1) {
      final notice = current[index];
      final updatedReadBy = Map<String, DateTime>.from(notice.readBy);
      updatedReadBy[studentId] = DateTime.now();
      final updatedNotice = notice.copyWith(readBy: updatedReadBy);
      current[index] = updatedNotice;
      state = AsyncValue.data(List.from(current));
      
      await _repository.updateNotice(updatedNotice);
    }
  }
}

final noticesProvider = AsyncNotifierProvider<NoticesNotifier, List<NoticeModel>>(() {
  return NoticesNotifier();
});

class HomeworkSubmissionsNotifier extends AsyncNotifier<List<HomeworkSubmissionModel>> {
  @override
  Future<List<HomeworkSubmissionModel>> build() async {
    final remoteSub = SyncManager()
        .onRemoteDataChanged
        .where((tables) => tables.contains('HomeworkSubmissions'))
        .listen((_) => ref.invalidateSelf());
    ref.onDispose(remoteSub.cancel);
    final dbService = SQLiteService();
    final data = await dbService.queryAll('HomeworkSubmissions');
    return data.map((e) => HomeworkSubmissionModel(
      id: e['id'] ?? '',
      homeworkId: e['homeworkId'] ?? '',
      studentId: e['studentId'] ?? '',
      studentName: e['studentName'] ?? '',
      batch: e['batch'] ?? '',
      submittedAt: DateTime.fromMillisecondsSinceEpoch(e['submittedAt'] ?? 0),
      attachmentPaths: (e['attachmentPaths'] != null && (e['attachmentPaths'] as String).isNotEmpty)
          ? List<String>.from(jsonDecode(e['attachmentPaths'] as String))
          : [],
      status: e['status'] ?? 'submitted',
      marks: (e['marks'] ?? 0).toDouble(),
      feedback: e['feedback'],
      gradedBy: e['gradedBy'],
      gradedAt: e['gradedAt'] != null ? DateTime.fromMillisecondsSinceEpoch(e['gradedAt'] as int) : null,
    )).toList();
  }

  Future<void> refresh() async {
    state = const AsyncValue.loading();
    state = await AsyncValue.guard(build);
  }

  Future<void> addSubmission(HomeworkSubmissionModel submission) async {
    final current = state.valueOrNull ?? [];
    state = AsyncValue.data([submission, ...current]);
    await SQLiteService().insert('HomeworkSubmissions', {
      'id': submission.id,
      'homeworkId': submission.homeworkId,
      'studentId': submission.studentId,
      'studentName': submission.studentName,
      'batch': submission.batch,
      'submittedAt': submission.submittedAt.millisecondsSinceEpoch,
      'attachmentPaths': jsonEncode(submission.attachmentPaths),
      'status': submission.status,
      'marks': submission.marks,
      'feedback': submission.feedback,
      'gradedBy': submission.gradedBy,
      'gradedAt': submission.gradedAt?.millisecondsSinceEpoch,
      'syncStatus': 0,
      'lastModified': DateTime.now().millisecondsSinceEpoch,
    });
  }

  Future<void> updateSubmission(HomeworkSubmissionModel submission) async {
    final current = state.valueOrNull ?? [];
    final index = current.indexWhere((s) => s.id == submission.id);
    if (index != -1) {
      current[index] = submission;
      state = AsyncValue.data(List.from(current));
    }
    await SQLiteService().update('HomeworkSubmissions', {
      'homeworkId': submission.homeworkId,
      'studentId': submission.studentId,
      'studentName': submission.studentName,
      'batch': submission.batch,
      'submittedAt': submission.submittedAt.millisecondsSinceEpoch,
      'attachmentPaths': jsonEncode(submission.attachmentPaths),
      'status': submission.status,
      'marks': submission.marks,
      'feedback': submission.feedback,
      'gradedBy': submission.gradedBy,
      'gradedAt': submission.gradedAt?.millisecondsSinceEpoch,
      'syncStatus': 0,
      'lastModified': DateTime.now().millisecondsSinceEpoch,
    }, 'id', submission.id);
  }

  Future<void> deleteSubmission(String id) async {
    final current = state.valueOrNull ?? [];
    current.removeWhere((s) => s.id == id);
    state = AsyncValue.data(List.from(current));
    await SQLiteService().deleteWithSyncTombstone('HomeworkSubmissions', 'id', id);
  }
}

final homeworkSubmissionsProvider = AsyncNotifierProvider<HomeworkSubmissionsNotifier, List<HomeworkSubmissionModel>>(() {
  return HomeworkSubmissionsNotifier();
});

class StudyMaterialsNotifier extends AsyncNotifier<List<StudyMaterialModel>> {
  @override
  Future<List<StudyMaterialModel>> build() async {
    final remoteSub = SyncManager()
        .onRemoteDataChanged
        .where((tables) => tables.contains('StudyMaterials'))
        .listen((_) => ref.invalidateSelf());
    ref.onDispose(remoteSub.cancel);
    final dbService = SQLiteService();
    final data = await dbService.queryAll('StudyMaterials');
    return data.map((e) => StudyMaterialModel(
      id: e['id'] ?? '',
      title: e['title'] ?? '',
      batch: e['batch'] ?? '',
      subject: e['subject'] ?? '',
      chapter: e['chapter'] ?? '',
      topic: e['topic'] ?? '',
      attachmentPaths: (e['attachmentPaths'] != null && (e['attachmentPaths'] as String).isNotEmpty)
          ? List<String>.from(jsonDecode(e['attachmentPaths'] as String))
          : [],
      description: e['description'] ?? '',
      createdAt: DateTime.fromMillisecondsSinceEpoch(e['createdAt'] ?? 0),
      createdBy: e['createdBy'] ?? '',
      isPublished: (e['isPublished'] ?? 1) == 1,
    )).toList();
  }

  Future<void> refresh() async {
    state = const AsyncValue.loading();
    state = await AsyncValue.guard(build);
  }

  Future<void> addMaterial(StudyMaterialModel material) async {
    final current = state.valueOrNull ?? [];
    state = AsyncValue.data([material, ...current]);
    await SQLiteService().insert('StudyMaterials', {
      'id': material.id,
      'title': material.title,
      'batch': material.batch,
      'subject': material.subject,
      'chapter': material.chapter,
      'topic': material.topic,
      'attachmentPaths': jsonEncode(material.attachmentPaths),
      'description': material.description,
      'createdAt': material.createdAt.millisecondsSinceEpoch,
      'createdBy': material.createdBy,
      'isPublished': material.isPublished ? 1 : 0,
      'syncStatus': 0,
      'lastModified': DateTime.now().millisecondsSinceEpoch,
    });
  }

  Future<void> updateMaterial(StudyMaterialModel material) async {
    final current = state.valueOrNull ?? [];
    final index = current.indexWhere((m) => m.id == material.id);
    if (index != -1) {
      current[index] = material;
      state = AsyncValue.data(List.from(current));
    }
    await SQLiteService().update('StudyMaterials', {
      'title': material.title,
      'batch': material.batch,
      'subject': material.subject,
      'chapter': material.chapter,
      'topic': material.topic,
      'attachmentPaths': jsonEncode(material.attachmentPaths),
      'description': material.description,
      'createdAt': material.createdAt.millisecondsSinceEpoch,
      'createdBy': material.createdBy,
      'isPublished': material.isPublished ? 1 : 0,
      'syncStatus': 0,
      'lastModified': DateTime.now().millisecondsSinceEpoch,
    }, 'id', material.id);
  }

  Future<void> deleteMaterial(String id) async {
    final current = state.valueOrNull ?? [];
    current.removeWhere((m) => m.id == id);
    state = AsyncValue.data(List.from(current));
    await SQLiteService().deleteWithSyncTombstone('StudyMaterials', 'id', id);
  }
}

final studyMaterialsProvider = AsyncNotifierProvider<StudyMaterialsNotifier, List<StudyMaterialModel>>(() {
  return StudyMaterialsNotifier();
});

class ChaptersNotifier extends AsyncNotifier<List<ChapterModel>> {
  @override
  Future<List<ChapterModel>> build() async {
    final remoteSub = SyncManager()
        .onRemoteDataChanged
        .where((tables) => tables.contains('Chapters'))
        .listen((_) => ref.invalidateSelf());
    ref.onDispose(remoteSub.cancel);
    final dbService = SQLiteService();
    final data = await dbService.queryAll('Chapters');
    return data.map((e) => ChapterModel(
      id: e['id'] ?? '',
      batch: e['batch'] ?? '',
      subject: e['subject'] ?? '',
      name: e['name'] ?? '',
      description: e['description'] ?? '',
      orderIndex: e['orderIndex'] ?? 0,
      topics: (e['topics'] != null && (e['topics'] as String).isNotEmpty)
          ? List<String>.from(jsonDecode(e['topics'] as String))
          : [],
      isCompleted: (e['isCompleted'] ?? 0) == 1,
      completedAt: e['completedAt'] != null ? DateTime.fromMillisecondsSinceEpoch(e['completedAt'] as int) : null,
    )).toList();
  }

  Future<void> refresh() async {
    state = const AsyncValue.loading();
    state = await AsyncValue.guard(build);
  }

  Future<void> addChapter(ChapterModel chapter) async {
    final current = state.valueOrNull ?? [];
    state = AsyncValue.data([chapter, ...current]);
    await SQLiteService().insert('Chapters', {
      'id': chapter.id,
      'batch': chapter.batch,
      'subject': chapter.subject,
      'name': chapter.name,
      'description': chapter.description,
      'orderIndex': chapter.orderIndex,
      'topics': jsonEncode(chapter.topics),
      'isCompleted': chapter.isCompleted ? 1 : 0,
      'completedAt': chapter.completedAt?.millisecondsSinceEpoch,
      'syncStatus': 0,
      'lastModified': DateTime.now().millisecondsSinceEpoch,
    });
  }

  Future<void> updateChapter(ChapterModel chapter) async {
    final current = state.valueOrNull ?? [];
    final index = current.indexWhere((c) => c.id == chapter.id);
    if (index != -1) {
      current[index] = chapter;
      state = AsyncValue.data(List.from(current));
    }
    await SQLiteService().update('Chapters', {
      'batch': chapter.batch,
      'subject': chapter.subject,
      'name': chapter.name,
      'description': chapter.description,
      'orderIndex': chapter.orderIndex,
      'topics': jsonEncode(chapter.topics),
      'isCompleted': chapter.isCompleted ? 1 : 0,
      'completedAt': chapter.completedAt?.millisecondsSinceEpoch,
      'syncStatus': 0,
      'lastModified': DateTime.now().millisecondsSinceEpoch,
    }, 'id', chapter.id);
  }

  Future<void> deleteChapter(String id) async {
    final current = state.valueOrNull ?? [];
    current.removeWhere((c) => c.id == id);
    state = AsyncValue.data(List.from(current));
    await SQLiteService().deleteWithSyncTombstone('Chapters', 'id', id);
  }
}

final chaptersProvider = AsyncNotifierProvider<ChaptersNotifier, List<ChapterModel>>(() {
  return ChaptersNotifier();
});

class LessonPlansNotifier extends AsyncNotifier<List<LessonPlanModel>> {
  @override
  Future<List<LessonPlanModel>> build() async {
    final remoteSub = SyncManager()
        .onRemoteDataChanged
        .where((tables) => tables.contains('LessonPlans'))
        .listen((_) => ref.invalidateSelf());
    ref.onDispose(remoteSub.cancel);
    final dbService = SQLiteService();
    final data = await dbService.queryAll('LessonPlans');
    return data.map((e) => LessonPlanModel(
      id: e['id'] ?? '',
      batch: e['batch'] ?? '',
      subject: e['subject'] ?? '',
      chapter: e['chapter'] ?? '',
      topic: e['topic'] ?? '',
      title: e['title'] ?? '',
      objectives: e['objectives'] ?? '',
      activities: e['activities'] ?? '',
      resources: e['resources'] ?? '',
      assessment: e['assessment'] ?? '',
      plannedDate: DateTime.fromMillisecondsSinceEpoch(e['plannedDate'] ?? 0),
      durationMinutes: e['durationMinutes'] ?? 0,
      status: e['status'] ?? 'planned',
      createdBy: e['createdBy'] ?? '',
      createdAt: DateTime.fromMillisecondsSinceEpoch(e['createdAt'] ?? 0),
    )).toList();
  }

  Future<void> refresh() async {
    state = const AsyncValue.loading();
    state = await AsyncValue.guard(build);
  }

  Future<void> addLessonPlan(LessonPlanModel plan) async {
    final current = state.valueOrNull ?? [];
    state = AsyncValue.data([plan, ...current]);
    await SQLiteService().insert('LessonPlans', {
      'id': plan.id,
      'batch': plan.batch,
      'subject': plan.subject,
      'chapter': plan.chapter,
      'topic': plan.topic,
      'title': plan.title,
      'objectives': plan.objectives,
      'activities': plan.activities,
      'resources': plan.resources,
      'assessment': plan.assessment,
      'plannedDate': plan.plannedDate.millisecondsSinceEpoch,
      'durationMinutes': plan.durationMinutes,
      'status': plan.status,
      'createdBy': plan.createdBy,
      'createdAt': plan.createdAt.millisecondsSinceEpoch,
      'syncStatus': 0,
      'lastModified': DateTime.now().millisecondsSinceEpoch,
    });
  }

  Future<void> updateLessonPlan(LessonPlanModel plan) async {
    final current = state.valueOrNull ?? [];
    final index = current.indexWhere((p) => p.id == plan.id);
    if (index != -1) {
      current[index] = plan;
      state = AsyncValue.data(List.from(current));
    }
    await SQLiteService().update('LessonPlans', {
      'batch': plan.batch,
      'subject': plan.subject,
      'chapter': plan.chapter,
      'topic': plan.topic,
      'title': plan.title,
      'objectives': plan.objectives,
      'activities': plan.activities,
      'resources': plan.resources,
      'assessment': plan.assessment,
      'plannedDate': plan.plannedDate.millisecondsSinceEpoch,
      'durationMinutes': plan.durationMinutes,
      'status': plan.status,
      'createdBy': plan.createdBy,
      'createdAt': plan.createdAt.millisecondsSinceEpoch,
      'syncStatus': 0,
      'lastModified': DateTime.now().millisecondsSinceEpoch,
    }, 'id', plan.id);
  }

  Future<void> deleteLessonPlan(String id) async {
    final current = state.valueOrNull ?? [];
    current.removeWhere((p) => p.id == id);
    state = AsyncValue.data(List.from(current));
    await SQLiteService().deleteWithSyncTombstone('LessonPlans', 'id', id);
  }
}

final lessonPlansProvider = AsyncNotifierProvider<LessonPlansNotifier, List<LessonPlanModel>>(() {
  return LessonPlansNotifier();
});