import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../database/sqlite_service.dart';
import '../repositories/student_repository.dart';
import '../state/app_state.dart';
import '../sync/sync_manager.dart';
import '../core/validation/validators.dart';

class StudentsNotifier extends AsyncNotifier<List<StudentModel>> {
  void setInjectedSubscription(SubscriptionModel? sub) {
    // Kept for backward-compatible test injection; StudentRepository enforces quota.
  }

  @override
  Future<List<StudentModel>> build() async {
    final remoteSub = SyncManager()
        .onRemoteDataChanged
        .where((tables) => tables.contains('Students'))
        .listen((_) => ref.invalidateSelf());
    ref.onDispose(remoteSub.cancel);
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
          ? DateTime.fromMillisecondsSinceEpoch((e['admissionDate'] as num).toInt())
          : DateTime.now(),
      attendanceToday: e['attendanceToday'] as String? ?? 'Present',
      avatarUrl: e['avatarUrl'] as String? ?? '👨‍🎓',
      recentRank: e['recentRank'] as String? ?? '#-',
      batchId: e['batchId'] as String?,
      leftOn: e['leftOn'] != null
          ? DateTime.fromMillisecondsSinceEpoch((e['leftOn'] as num).toInt())
          : null,
      academicYear: e['academicYear'] as String?,
    )).toList();
  }

  Future<void> refresh() async {
    state = const AsyncValue.loading();
    state = await AsyncValue.guard(build);
  }

  Future<void> addStudent(StudentModel student) async {
    // Persist to SQLite FIRST, then update Riverpod state
    final repo = StudentRepository();
    await repo.insert(student);
    final current = state.valueOrNull ?? [];
    state = AsyncValue.data([student, ...current]);
  }

  Future<void> addStudents(List<StudentModel> newStudents) async {
    if (newStudents.isEmpty) return;
    // Persist to SQLite FIRST via repository (handles quota + transaction)
    await StudentRepository().admitMultipleStudents(newStudents);
    final current = state.valueOrNull ?? [];
    state = AsyncValue.data([...newStudents, ...current]);
  }

  Future<void> updateStudent(String studentId, Map<String, dynamic> updates) async {
    final normalizedUpdates = Map<String, dynamic>.from(updates);
    if (normalizedUpdates.containsKey('phone')) {
      final raw = normalizedUpdates['phone']?.toString() ?? '';
      if (raw.trim().isEmpty) {
        normalizedUpdates['phone'] = '';
      } else {
        final err = Validators.indianMobile(raw, isRequired: false, fieldName: 'student phone');
        if (err != null) throw ArgumentError(err);
        normalizedUpdates['phone'] = Validators.normalizeIndianMobile(raw);
      }
    }
    if (normalizedUpdates.containsKey('parentPhone')) {
      final raw = normalizedUpdates['parentPhone']?.toString() ?? '';
      if (raw.trim().isEmpty) {
        normalizedUpdates['parentPhone'] = '';
      } else {
        final err = Validators.indianMobile(raw, isRequired: false, fieldName: 'parent phone');
        if (err != null) throw ArgumentError(err);
        normalizedUpdates['parentPhone'] = Validators.normalizeIndianMobile(raw);
      }
    }
    if (normalizedUpdates.containsKey('admissionDate') && normalizedUpdates['admissionDate'] != null) {
      final normAdm = SQLiteService.normalizeAdmissionDateMs(normalizedUpdates['admissionDate']);
      if (normAdm != null) {
        normalizedUpdates['admissionDate'] = normAdm;
      }
    }

    final current = state.valueOrNull ?? [];
    final index = current.indexWhere((s) => s.id == studentId);
    final repo = StudentRepository();
    final db = await SQLiteService().database;
    final scopeId = SQLiteService().activeInstituteId;

    await db.transaction((txn) async {
      final rows = await txn.query(
        'Students',
        where: 'id = ?',
        whereArgs: [studentId],
        limit: 1,
      );
      if (rows.isNotEmpty) {
        final existingRow = rows.first;
        final nextStatus = (normalizedUpdates['status'] ?? existingRow['status'] ?? 'active').toString();
        final nextBatch = (normalizedUpdates['batch'] ?? existingRow['batch'] ?? '').toString();
        final nextRoll = (normalizedUpdates['rollNo'] ?? existingRow['rollNo'] ?? '').toString();
        if (nextStatus.trim().toLowerCase() == 'active') {
          await repo.assertActiveRollUniqueInTxn(
            txn,
            instituteId: (existingRow['instituteId'] as String?) ?? scopeId,
            batch: nextBatch,
            rollNo: nextRoll,
            excludeStudentId: studentId,
          );
        }
      }
      final payload = SQLiteService.normalizeRowForTable('Students', {
        ...normalizedUpdates,
        'syncStatus': 0,
        'lastModified': DateTime.now().millisecondsSinceEpoch,
      });
      await txn.update('Students', payload, where: 'id = ?', whereArgs: [studentId]);
    });

    if (index != -1) {
      final s = current[index];
      final rawLeftOn = normalizedUpdates['leftOn'];
      final DateTime? nextLeftOn = normalizedUpdates.containsKey('leftOn')
          ? (rawLeftOn is int
              ? DateTime.fromMillisecondsSinceEpoch(rawLeftOn)
              : (rawLeftOn is DateTime ? rawLeftOn : null))
          : s.leftOn;
      final rawAdm = normalizedUpdates['admissionDate'];
      final DateTime nextAdmDate = rawAdm is int
          ? DateTime.fromMillisecondsSinceEpoch(rawAdm)
          : (rawAdm is DateTime ? rawAdm : s.admissionDate);
      final updated = StudentModel(
        id: s.id,
        studentId: s.studentId,
        name: normalizedUpdates['name'] ?? s.name,
        batch: normalizedUpdates['batch'] ?? s.batch,
        rollNo: normalizedUpdates['rollNo'] ?? s.rollNo,
        phone: normalizedUpdates['phone'] ?? s.phone,
        parentName: normalizedUpdates['parentName'] ?? s.parentName,
        parentPhone: normalizedUpdates['parentPhone'] ?? s.parentPhone,
        attendancePct: normalizedUpdates['attendancePct'] ?? s.attendancePct,
        feeDue: normalizedUpdates['feeDue'] ?? s.feeDue,
        feePaid: normalizedUpdates['feePaid'] ?? s.feePaid,
        status: normalizedUpdates['status'] ?? s.status,
        admissionDate: nextAdmDate,
        attendanceToday: normalizedUpdates['attendanceToday'] ?? s.attendanceToday,
        avatarUrl: normalizedUpdates['avatarUrl'] ?? s.avatarUrl,
        recentRank: normalizedUpdates['recentRank'] ?? s.recentRank,
        batchId: normalizedUpdates.containsKey('batchId') ? normalizedUpdates['batchId'] as String? : s.batchId,
        leftOn: nextLeftOn,
        academicYear: normalizedUpdates.containsKey('academicYear') ? normalizedUpdates['academicYear'] as String? : s.academicYear,
      );
      current[index] = updated;
      state = AsyncValue.data(List.from(current));
    }
  }

  /// Marks a student as left/inactive with leftOn date while preserving all history.
  Future<void> markStudentLeft(
    String studentId, {
    String? instituteId,
    DateTime? leftOn,
    String leftStatus = 'Inactive',
  }) async {
    final leaveDate = leftOn ?? DateTime.now();
    final updated = await StudentRepository().markStudentLeft(
      studentId,
      instituteId: instituteId,
      leftOn: leaveDate,
      leftStatus: leftStatus,
    );
    final current = state.valueOrNull ?? [];
    final idx = current.indexWhere((s) => s.id == studentId);
    if (idx != -1 && updated != null) {
      current[idx] = updated;
      state = AsyncValue.data(List.from(current));
    }
  }

  Future<void> deleteStudent(String studentId, {String? instituteId}) async {
    final current = state.valueOrNull ?? [];
    current.removeWhere((s) => s.id == studentId);
    state = AsyncValue.data(List.from(current));
    await SQLiteService().deleteWithSyncTombstone(
      'Students',
      'id',
      studentId,
      instituteId: instituteId,
    );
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