import 'package:sqflite/sqflite.dart';
import '../database/sqlite_service.dart';
import '../state/app_state.dart';
import 'base_repository.dart';

class AttendanceRepository implements BaseRepository<AttendanceRecordModel> {
  @override
  final SQLiteService dbService = SQLiteService();

  @override
  String get tableName => 'AttendanceRecords';

  @override
  String get primaryKey => 'id';

  @override
  Future<List<AttendanceRecordModel>> getAll() async {
    final rows = await dbService.queryAll(tableName);
    return rows.map((e) => _fromMap(e)).toList();
  }

  @override
  Future<AttendanceRecordModel?> getById(String id) async {
    final rows = await dbService.queryAll(tableName, where: '$primaryKey = ?', whereArgs: [id]);
    if (rows.isEmpty) return null;
    return _fromMap(rows.first);
  }

  /// Targeted indexed query for a single student's attendance records using `idx_attendance_student_date`.
  Future<List<AttendanceRecordModel>> getByStudent(
    String studentDocId, {
    String? studentCode,
  }) async {
    final docId = studentDocId.trim();
    final code = (studentCode ?? '').trim();
    if (docId.isEmpty && code.isEmpty) return [];
    final useBoth = docId.isNotEmpty && code.isNotEmpty && docId != code;
    final rows = await dbService.queryAll(
      tableName,
      where: useBoth ? 'studentId IN (?, ?)' : 'studentId = ?',
      whereArgs: useBoth ? [docId, code] : [docId.isNotEmpty ? docId : code],
    );
    return rows.map((e) => _fromMap(e)).toList()
      ..sort((a, b) {
        final dateCmp = b.date.compareTo(a.date);
        if (dateCmp != 0) return dateCmp;
        return b.markedAt.compareTo(a.markedAt);
      });
  }

  @override
  Future<int> insert(AttendanceRecordModel record) async {
    return await dbService.insert(tableName, _toMap(record));
  }

  @override
  Future<int> update(AttendanceRecordModel record) async {
    return await dbService.update(tableName, _toMap(record), primaryKey, record.id);
  }

  @override
  Future<int> delete(String id, {String? instituteId}) async {
    return await dbService.deleteWithSyncTombstone(
      tableName,
      primaryKey,
      id,
      instituteId: instituteId,
    );
  }

  /// Bulk upsert attendance records for a batch on a given date in a single transaction
  Future<void> saveBatchAttendance({
    required List<AttendanceRecordModel> records,
    required String instituteId,
  }) async {
    final db = await dbService.database;
    final scopeId = instituteId.isNotEmpty
        ? instituteId
        : (dbService.activeInstituteId ?? '');
    await db.transaction((txn) async {
      final now = DateTime.now().millisecondsSinceEpoch;
      for (final r in records) {
        // Record tombstones for any replaced rows that had a different primary key
        final existingRows = await txn.query(
          tableName,
          columns: ['id'],
          where: scopeId.isNotEmpty
              ? 'studentId = ? AND date = ? AND instituteId = ?'
              : 'studentId = ? AND date = ?',
          whereArgs: scopeId.isNotEmpty
              ? [r.studentId, r.date, scopeId]
              : [r.studentId, r.date],
        );
        for (final row in existingRows) {
          final oldId = row['id']?.toString();
          if (oldId != null && oldId.isNotEmpty && oldId != r.id && scopeId.isNotEmpty) {
            await txn.insert('DeletedRecords', {
              'tableName': tableName,
              'recordId': oldId,
              'instituteId': scopeId,
              'deletedAt': now,
            });
          }
        }

        // Prevent duplicate attendance records for the same student on the same date
        await txn.delete(
          tableName,
          where: scopeId.isNotEmpty
              ? 'studentId = ? AND date = ? AND instituteId = ?'
              : 'studentId = ? AND date = ?',
          whereArgs: scopeId.isNotEmpty
              ? [r.studentId, r.date, scopeId]
              : [r.studentId, r.date],
        );

        final data = _toMap(r);
        if (scopeId.isNotEmpty) {
          data['instituteId'] = scopeId;
        }
        data['lastModified'] = now;
        data['syncStatus'] = 0;
        await txn.insert(tableName, data, conflictAlgorithm: ConflictAlgorithm.replace);

        // Recalculate student attendance percentage across all attendance records for this institute
        final studentRecords = await txn.query(
          tableName,
          where: scopeId.isNotEmpty ? 'studentId = ? AND instituteId = ?' : 'studentId = ?',
          whereArgs: scopeId.isNotEmpty ? [r.studentId, scopeId] : [r.studentId],
        );
        final totalCount = studentRecords.length;
        final presentCount = studentRecords.where((row) => row['status'] == 'Present').length;
        final newPct = totalCount > 0 ? (presentCount / totalCount * 100.0) : 100.0;

        // Update the student's attendanceToday and attendancePct in Students table
        if (scopeId.isNotEmpty) {
          await txn.rawUpdate(
            'UPDATE Students SET attendanceToday = ?, attendancePct = ?, lastModified = ?, syncStatus = 0 WHERE id = ? AND instituteId = ?',
            [r.status, newPct, now, r.studentId, scopeId],
          );
        } else {
          await txn.rawUpdate(
            'UPDATE Students SET attendanceToday = ?, attendancePct = ?, lastModified = ?, syncStatus = 0 WHERE id = ?',
            [r.status, newPct, now, r.studentId],
          );
        }
      }
    });
  }

  AttendanceRecordModel _fromMap(Map<String, dynamic> e) {
    return AttendanceRecordModel(
      id: e['id'] as String? ?? '',
      studentId: e['studentId'] as String? ?? '',
      studentName: e['studentName'] as String? ?? '',
      batch: e['batch'] as String? ?? '',
      date: e['date'] as String? ?? '',
      status: e['status'] as String? ?? 'Present',
      markedBy: e['markedBy'] as String? ?? '',
      markedAt: e['markedAt'] != null
          ? DateTime.fromMillisecondsSinceEpoch(e['markedAt'] as int)
          : DateTime.now(),
    );
  }

  Map<String, dynamic> _toMap(AttendanceRecordModel r) {
    return {
      'id': r.id,
      'studentId': r.studentId,
      'studentName': r.studentName,
      'batch': r.batch,
      'date': r.date,
      'status': r.status,
      'markedBy': r.markedBy,
      'markedAt': r.markedAt.millisecondsSinceEpoch,
    };
  }
}
