import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../database/sqlite_service.dart';
import '../repositories/student_repository.dart';
import '../state/app_state.dart';

class StudentsNotifier extends AsyncNotifier<List<StudentModel>> {
  @override
  Future<List<StudentModel>> build() async {
    final dbService = SQLiteService();
    final data = await dbService.queryAll('Students');
    return data.map((e) => StudentModel(
      id: e['id'] as String? ?? '',
      studentId: e['studentId'] as String? ?? '',
      name: e['name'] as String? ?? '',
      batch: e['batch'] as String? ?? '',
      rollNo: e['rollNo'] as String? ?? '',
      phone: e['phone'] as String? ?? '',
      parentName: e['parentName'] as String? ?? '',
      parentPhone: e['parentPhone'] as String? ?? '',
      attendancePct: (e['attendancePct'] as num? ?? 0).toDouble(),
      feeDue: (e['feeDue'] as num? ?? 0).toDouble(),
      feePaid: (e['feePaid'] as num? ?? 0).toDouble(),
      status: e['status'] as String? ?? 'Active',
      admissionDate: e['admissionDate'] != null 
          ? DateTime.fromMillisecondsSinceEpoch(e['admissionDate'] as int)
          : DateTime.now(),
      attendanceToday: e['attendanceToday'] as String? ?? 'Present',
      avatarUrl: e['avatarUrl'] as String? ?? '👨‍🎓',
      recentRank: e['recentRank'] as String? ?? '#-',
    )).toList();
  }

  Future<void> refresh() async {
    state = const AsyncValue.loading();
    state = await AsyncValue.guard(build);
  }

  Future<void> addStudent(StudentModel student) async {
    final current = state.valueOrNull ?? [];
    state = AsyncValue.data([student, ...current]);
    await SQLiteService().insert('Students', {
      'id': student.id,
      'studentId': student.studentId,
      'name': student.name,
      'batch': student.batch,
      'rollNo': student.rollNo,
      'phone': student.phone,
      'parentName': student.parentName,
      'parentPhone': student.parentPhone,
      'attendancePct': student.attendancePct,
      'feeDue': student.feeDue,
      'feePaid': student.feePaid,
      'status': student.status,
      'admissionDate': student.admissionDate.millisecondsSinceEpoch,
      'attendanceToday': student.attendanceToday,
      'avatarUrl': student.avatarUrl,
      'recentRank': student.recentRank,
      'syncStatus': 0,
      'lastModified': DateTime.now().millisecondsSinceEpoch,
    });
  }

  Future<void> addStudents(List<StudentModel> newStudents) async {
    if (newStudents.isEmpty) return;
    final current = state.valueOrNull ?? [];
    state = AsyncValue.data([...newStudents, ...current]);
    await StudentRepository().admitMultipleStudents(newStudents);
  }

  Future<void> updateStudent(String studentId, Map<String, dynamic> updates) async {
    final current = state.valueOrNull ?? [];
    final index = current.indexWhere((s) => s.id == studentId);
    if (index != -1) {
      final s = current[index];
      final updated = StudentModel(
        id: s.id,
        studentId: s.studentId,
        name: updates['name'] ?? s.name,
        batch: updates['batch'] ?? s.batch,
        rollNo: updates['rollNo'] ?? s.rollNo,
        phone: updates['phone'] ?? s.phone,
        parentName: updates['parentName'] ?? s.parentName,
        parentPhone: updates['parentPhone'] ?? s.parentPhone,
        attendancePct: updates['attendancePct'] ?? s.attendancePct,
        feeDue: updates['feeDue'] ?? s.feeDue,
        feePaid: updates['feePaid'] ?? s.feePaid,
        status: updates['status'] ?? s.status,
        admissionDate: s.admissionDate,
        attendanceToday: updates['attendanceToday'] ?? s.attendanceToday,
        avatarUrl: updates['avatarUrl'] ?? s.avatarUrl,
        recentRank: updates['recentRank'] ?? s.recentRank,
      );
      current[index] = updated;
      state = AsyncValue.data(List.from(current));
    }
    await SQLiteService().update('Students', {
      ...updates,
      'syncStatus': 0,
      'lastModified': DateTime.now().millisecondsSinceEpoch,
    }, 'id', studentId);
  }

  Future<void> deleteStudent(String studentId, {String? instituteId}) async {
    final current = state.valueOrNull ?? [];
    current.removeWhere((s) => s.id == studentId);
    state = AsyncValue.data(List.from(current));
    if (instituteId != null && instituteId.isNotEmpty) {
      await SQLiteService().recordLocalDeletion('Students', 'id', studentId, instituteId);
    } else {
      await SQLiteService().delete('Students', 'id', studentId);
    }
  }

  Future<void> updateAttendance(String studentId, String status) async {
    final current = state.valueOrNull ?? [];
    final index = current.indexWhere((s) => s.id == studentId);
    if (index != -1) {
      final s = current[index];
      current[index] = StudentModel(
        id: s.id,
        studentId: s.studentId,
        name: s.name,
        batch: s.batch,
        rollNo: s.rollNo,
        phone: s.phone,
        parentName: s.parentName,
        parentPhone: s.parentPhone,
        attendancePct: s.attendancePct,
        feeDue: s.feeDue,
        feePaid: s.feePaid,
        status: s.status,
        admissionDate: s.admissionDate,
        attendanceToday: status,
        avatarUrl: s.avatarUrl,
        recentRank: s.recentRank,
      );
      state = AsyncValue.data(List.from(current));
    }
    await SQLiteService().update('Students', {
      'attendanceToday': status,
      'syncStatus': 0,
      'lastModified': DateTime.now().millisecondsSinceEpoch,
    }, 'id', studentId);
  }

  Future<void> markAllAttendanceForBatch(String batchName, String status) async {
    final current = state.valueOrNull ?? [];
    for (int i = 0; i < current.length; i++) {
      if (current[i].batch == batchName) {
        final s = current[i];
        current[i] = StudentModel(
          id: s.id,
          studentId: s.studentId,
          name: s.name,
          batch: s.batch,
          rollNo: s.rollNo,
          phone: s.phone,
          parentName: s.parentName,
          parentPhone: s.parentPhone,
          attendancePct: s.attendancePct,
          feeDue: s.feeDue,
          feePaid: s.feePaid,
          status: s.status,
          admissionDate: s.admissionDate,
          attendanceToday: status,
          avatarUrl: s.avatarUrl,
          recentRank: s.recentRank,
        );
      }
    }
    state = AsyncValue.data(List.from(current));
    
    final db = SQLiteService();
    for (final s in current.where((s) => s.batch == batchName)) {
      await db.update('Students', {
        'attendanceToday': status,
        'syncStatus': 0,
        'lastModified': DateTime.now().millisecondsSinceEpoch,
      }, 'id', s.id);
    }
  }

  Future<void> recordFeePayment(String studentId, double amount) async {
    final current = state.valueOrNull ?? [];
    final index = current.indexWhere((s) => s.id == studentId);
    if (index != -1) {
      final s = current[index];
      final newDue = (s.feeDue - amount).clamp(0.0, double.infinity);
      final newPaid = s.feePaid + amount;
      current[index] = StudentModel(
        id: s.id,
        studentId: s.studentId,
        name: s.name,
        batch: s.batch,
        rollNo: s.rollNo,
        phone: s.phone,
        parentName: s.parentName,
        parentPhone: s.parentPhone,
        attendancePct: s.attendancePct,
        feeDue: newDue,
        feePaid: newPaid,
        status: s.status,
        admissionDate: s.admissionDate,
        attendanceToday: s.attendanceToday,
        avatarUrl: s.avatarUrl,
        recentRank: s.recentRank,
      );
      state = AsyncValue.data(List.from(current));
    }
    await SQLiteService().update('Students', {
      'feeDue': (state.valueOrNull ?? []).firstWhere((s) => s.id == studentId).feeDue,
      'feePaid': (state.valueOrNull ?? []).firstWhere((s) => s.id == studentId).feePaid,
      'syncStatus': 0,
      'lastModified': DateTime.now().millisecondsSinceEpoch,
    }, 'id', studentId);
  }
}

final studentsProvider = AsyncNotifierProvider<StudentsNotifier, List<StudentModel>>(() {
  return StudentsNotifier();
});

// Selector providers for performance
final studentsCountProvider = Provider<int>((ref) {
  return ref.watch(studentsProvider.select((async) => async.valueOrNull?.where((s) => s.isActive).length ?? 0));
});

final studentsByBatchProvider = Provider.family<List<StudentModel>, String>((ref, batchName) {
  return ref.watch(studentsProvider.select((async) => async.valueOrNull?.where((s) => s.isActive && s.batch == batchName).toList() ?? []));
});

final presentStudentsCountProvider = Provider<int>((ref) {
  return ref.watch(studentsProvider.select((async) => async.valueOrNull?.where((s) => s.isActive && s.attendanceToday == 'Present').length ?? 0));
});

final totalFeeDueProvider = Provider<double>((ref) {
  return ref.watch(studentsProvider.select((async) {
    final list = async.valueOrNull;
    if (list == null) return 0.0;
    return list.fold(0.0, (sum, s) => sum + s.feeDue);
  }));
});

final totalFeePaidProvider = Provider<double>((ref) {
  return ref.watch(studentsProvider.select((async) {
    final list = async.valueOrNull;
    if (list == null) return 0.0;
    return list.fold(0.0, (sum, s) => sum + s.feePaid);
  }));
});