import 'package:flutter/material.dart';
import '../database/sqlite_service.dart';
import '../state/app_state.dart';
import 'base_repository.dart';

class BatchRepository implements BaseRepository<BatchModel> {
  @override
  final SQLiteService dbService = SQLiteService();

  @override
  String get tableName => 'Batches';

  @override
  String get primaryKey => 'id';

  @override
  Future<List<BatchModel>> getAll() async {
    final rows = await dbService.queryAll(tableName);
    return rows.map((e) => _fromMap(e)).toList();
  }

  @override
  Future<BatchModel?> getById(String id) async {
    final rows = await dbService.queryAll(tableName, where: '$primaryKey = ?', whereArgs: [id]);
    if (rows.isEmpty) return null;
    return _fromMap(rows.first);
  }

  @override
  Future<int> insert(BatchModel batch) async {
    return await dbService.insert(tableName, _toMap(batch));
  }

  @override
  Future<int> update(BatchModel batch) async {
    return await dbService.update(tableName, _toMap(batch), primaryKey, batch.id);
  }

  @override
  Future<int> delete(String id, {String? instituteId}) async {
    if (instituteId != null && instituteId.isNotEmpty) {
      return await dbService.recordLocalDeletion(tableName, primaryKey, id, instituteId);
    }
    return await dbService.delete(tableName, primaryKey, id);
  }

  Future<void> incrementEnrolled(String batchId) async {
    final db = await dbService.database;
    await db.rawUpdate(
      'UPDATE Batches SET enrolled = enrolled + 1, syncStatus = 0, lastModified = ? WHERE id = ?',
      [DateTime.now().millisecondsSinceEpoch, batchId],
    );
  }

  Future<void> decrementEnrolled(String batchId) async {
    final db = await dbService.database;
    await db.rawUpdate(
      'UPDATE Batches SET enrolled = CASE WHEN enrolled > 0 THEN enrolled - 1 ELSE 0 END, syncStatus = 0, lastModified = ? WHERE id = ?',
      [DateTime.now().millisecondsSinceEpoch, batchId],
    );
  }

  BatchModel _fromMap(Map<String, dynamic> e) {
    return BatchModel(
      id: e['id'] as String? ?? '',
      name: e['name'] as String? ?? '',
      subject: e['subject'] as String? ?? '',
      time: e['time'] as String? ?? '',
      room: e['room'] as String? ?? '',
      capacity: (e['capacity'] as num? ?? 0).toInt(),
      enrolled: (e['enrolled'] as num? ?? 0).toInt(),
      teacher: e['teacher'] as String? ?? '',
      badgeColor: Color((e['badgeColor'] as num? ?? 0xFF10B981).toInt()),
    );
  }

  Map<String, dynamic> _toMap(BatchModel b) {
    return {
      'id': b.id,
      'name': b.name,
      'subject': b.subject,
      'time': b.time,
      'room': b.room,
      'capacity': b.capacity,
      'enrolled': b.enrolled,
      'teacher': b.teacher,
      'badgeColor': b.badgeColor.toARGB32(),
    };
  }
}
