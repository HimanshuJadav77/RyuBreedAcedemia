import '../database/sqlite_service.dart';
import '../state/app_state.dart';
import 'base_repository.dart';
import '../core/security/app_logger.dart';

class StudentRepository implements BaseRepository<StudentModel> {
  @override
  final SQLiteService dbService = SQLiteService();

  @override
  String get tableName => 'Students';

  @override
  String get primaryKey => 'id';

  @override
  Future<List<StudentModel>> getAll() async {
    final rows = await dbService.queryAll(tableName);
    return rows.map((e) => _fromMap(e)).toList();
  }

  @override
  Future<StudentModel?> getById(String id) async {
    final rows = await dbService.queryAll(tableName, where: '$primaryKey = ?', whereArgs: [id]);
    if (rows.isEmpty) return null;
    return _fromMap(rows.first);
  }

  @override
  Future<int> insert(StudentModel student) async {
    return await dbService.insert(tableName, _toMap(student));
  }

  @override
  Future<int> update(StudentModel student) async {
    return await dbService.update(tableName, _toMap(student), primaryKey, student.id);
  }

  @override
  Future<int> delete(String id, {String? instituteId}) async {
    if (instituteId != null && instituteId.isNotEmpty) {
      return await dbService.recordLocalDeletion(tableName, primaryKey, id, instituteId);
    }
    return await dbService.delete(tableName, primaryKey, id);
  }

  /// Atomic student admission: inserts student and increments batch enrollment in a single SQLite transaction
  Future<void> admitStudentWithBatchUpdate(StudentModel student, String? batchId) async {
    final db = await dbService.database;
    await db.transaction((txn) async {
      final data = _toMap(student);
      data['lastModified'] = DateTime.now().millisecondsSinceEpoch;
      data['syncStatus'] = 0;
      await txn.insert(tableName, data);

      if (batchId != null && batchId.isNotEmpty) {
        await txn.rawUpdate(
          'UPDATE Batches SET enrolled = enrolled + 1, syncStatus = 0, lastModified = ? WHERE id = ?',
          [DateTime.now().millisecondsSinceEpoch, batchId],
        );
      }
    });
  }

  /// Atomic multi-student admission: inserts all students and updates batch enrollment counts
  /// within a single SQLite transaction to ensure ACID safety.
  Future<void> admitMultipleStudents(List<StudentModel> students) async {
    if (students.isEmpty) return;
    final db = await dbService.database;
    await db.transaction((txn) async {
      final now = DateTime.now().millisecondsSinceEpoch;
      final batchCounts = <String, int>{};

      for (final student in students) {
        final data = _toMap(student);
        data['lastModified'] = now;
        data['syncStatus'] = 0;
        await txn.insert(tableName, data);

        if (student.status.trim().toLowerCase() == 'active' && student.batch.trim().isNotEmpty) {
          final bName = student.batch.trim().toLowerCase();
          batchCounts[bName] = (batchCounts[bName] ?? 0) + 1;
        }
      }

      for (final entry in batchCounts.entries) {
        await txn.rawUpdate(
          'UPDATE Batches SET enrolled = enrolled + ?, syncStatus = 0, lastModified = ? WHERE LOWER(name) = ?',
          [entry.value, now, entry.key],
        );
      }
    });
  }


  /// Secure student deletion verifying institute admin credentials
  Future<bool> deleteStudentWithAdminPassword({
    required String studentId,
    required String instituteId,
    required String enteredPassword,
    required String expectedPassword,
    String? batchId,
  }) async {
    if (enteredPassword.trim() != expectedPassword.trim()) {
      AppLogger.warning('Admin password mismatch for student deletion.');
      return false;
    }

    final db = await dbService.database;
    await db.transaction((txn) async {
      // Record tombstone
      await txn.insert('DeletedRecords', {
        'tableName': tableName,
        'recordId': studentId,
        'instituteId': instituteId,
        'deletedAt': DateTime.now().millisecondsSinceEpoch,
      });

      // Delete student row
      await txn.delete(tableName, where: '$primaryKey = ?', whereArgs: [studentId]);

      // Decrement batch enrollment if batch provided
      if (batchId != null && batchId.isNotEmpty) {
        await txn.rawUpdate(
          'UPDATE Batches SET enrolled = CASE WHEN enrolled > 0 THEN enrolled - 1 ELSE 0 END, syncStatus = 0, lastModified = ? WHERE id = ?',
          [DateTime.now().millisecondsSinceEpoch, batchId],
        );
      }
    });

    return true;
  }

  StudentModel _fromMap(Map<String, dynamic> e) {
    return StudentModel(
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
    );
  }

  Map<String, dynamic> _toMap(StudentModel s) {
    return {
      'id': s.id,
      'studentId': s.studentId,
      'name': s.name,
      'batch': s.batch,
      'rollNo': s.rollNo,
      'phone': s.phone,
      'parentName': s.parentName,
      'parentPhone': s.parentPhone,
      'attendancePct': s.attendancePct,
      'feeDue': s.feeDue,
      'feePaid': s.feePaid,
      'status': s.status,
      'admissionDate': s.admissionDate.millisecondsSinceEpoch,
      'attendanceToday': s.attendanceToday,
      'avatarUrl': s.avatarUrl,
      'recentRank': s.recentRank,
    };
  }
}
