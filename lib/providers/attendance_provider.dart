import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../database/sqlite_service.dart';
import '../state/app_state.dart';
import '../sync/sync_manager.dart';
import '../repositories/attendance_repository.dart';

class AttendanceRecordsNotifier extends AsyncNotifier<List<AttendanceRecordModel>> {
  @override
  Future<List<AttendanceRecordModel>> build() async {
    final remoteSub = SyncManager()
        .onRemoteDataChanged
        .where((tables) => tables.contains('AttendanceRecords'))
        .listen((_) => ref.invalidateSelf());
    ref.onDispose(remoteSub.cancel);
    final dbService = SQLiteService();
    final data = await dbService.queryAll('AttendanceRecords');
    return data.map((e) => AttendanceRecordModel(
      id: e['id'] ?? '',
      studentId: e['studentId'] ?? '',
      studentName: e['studentName'] ?? '',
      batch: e['batch'] ?? '',
      date: e['date'] ?? '',
      status: e['status'] ?? 'Present',
      markedBy: e['markedBy'] ?? '',
      markedAt: e['markedAt'] != null
          ? DateTime.fromMillisecondsSinceEpoch(e['markedAt'] as int)
          : DateTime.now(),
    )).toList();
  }

  Future<void> refresh() async {
    state = const AsyncValue.loading();
    state = await AsyncValue.guard(build);
  }

  Future<void> addAttendanceRecord(AttendanceRecordModel record) async {
    final current = state.valueOrNull ?? [];
    state = AsyncValue.data([record, ...current]);
    await SQLiteService().insert('AttendanceRecords', {
      'id': record.id,
      'studentId': record.studentId,
      'studentName': record.studentName,
      'batch': record.batch,
      'date': record.date,
      'status': record.status,
      'markedBy': record.markedBy,
      'markedAt': record.markedAt.millisecondsSinceEpoch,
      'syncStatus': 0,
      'lastModified': DateTime.now().millisecondsSinceEpoch,
    });
  }

  Future<void> saveBatchAttendance({
    required List<AttendanceRecordModel> records,
    required String instituteId,
  }) async {
    await AttendanceRepository().saveBatchAttendance(
      records: records,
      instituteId: instituteId,
    );
    await refresh();
  }
}

final attendanceRecordsProvider = AsyncNotifierProvider<AttendanceRecordsNotifier, List<AttendanceRecordModel>>(() {
  return AttendanceRecordsNotifier();
});

final attendanceRecordsByStudentProvider = Provider.family<List<AttendanceRecordModel>, String>((ref, studentId) {
  return ref.watch(attendanceRecordsProvider.select((async) {
    final list = async.valueOrNull;
    if (list == null) return [];
    return list.where((r) => r.studentId == studentId).toList();
  }));
});

/// Targeted per-student attendance provider backed by indexed SQLite `getByStudent`,
/// while still reacting to `attendanceRecordsProvider` invalidations (local saves & real-time sync).
final studentAttendanceProvider = FutureProvider.family
    .autoDispose<List<AttendanceRecordModel>, ({String id, String studentId})>((ref, key) async {
  final allAsync = ref.watch(attendanceRecordsProvider);
  final inMemory = allAsync.valueOrNull;
  final instId = SQLiteService().activeInstituteId;
  if (instId != null && instId.isNotEmpty) {
    try {
      final dbRows = await AttendanceRepository().getByStudent(
        key.id,
        studentCode: key.studentId,
      );
      if (dbRows.isNotEmpty || inMemory == null || inMemory.isEmpty) {
        return dbRows;
      }
    } catch (_) {
      // Fallback to in-memory records in isolated widget tests
    }
  }
  if (inMemory != null) {
    return inMemory
        .where((r) =>
            r.studentId == key.id ||
            (key.studentId.isNotEmpty && r.studentId == key.studentId))
        .toList();
  }
  return const [];
});

final attendanceRecordsByBatchProvider = Provider.family<List<AttendanceRecordModel>, String>((ref, batchId) {
  return ref.watch(attendanceRecordsProvider.select((async) {
    final list = async.valueOrNull;
    if (list == null) return [];
    return list.where((r) => r.batch == batchId).toList();
  }));
});

final attendanceRecordsByDateProvider = Provider.family<List<AttendanceRecordModel>, String>((ref, date) {
  return ref.watch(attendanceRecordsProvider.select((async) {
    final list = async.valueOrNull;
    if (list == null) return [];
    return list.where((r) => r.date == date).toList();
  }));
});

final attendanceStatsProvider = Provider.family<Map<String, int>, String>((ref, batchId) {
  return ref.watch(attendanceRecordsProvider.select((async) {
    final list = async.valueOrNull;
    if (list == null) return {'Present': 0, 'Absent': 0, 'Late': 0};
    final batchRecords = list.where((r) => r.batch == batchId);
    return {
      'Present': batchRecords.where((r) => r.status == 'Present').length,
      'Absent': batchRecords.where((r) => r.status == 'Absent').length,
      'Late': batchRecords.where((r) => r.status == 'Late').length,
    };
  }));
});