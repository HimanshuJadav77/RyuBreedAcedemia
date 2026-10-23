import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../database/sqlite_service.dart';
import '../state/app_state.dart';

class BatchesNotifier extends AsyncNotifier<List<BatchModel>> {
  @override
  Future<List<BatchModel>> build() async {
    final dbService = SQLiteService();
    final data = await dbService.queryAll('Batches');
    return data.map((e) => BatchModel(
      id: e['id'] as String? ?? '',
      name: e['name'] as String? ?? '',
      subject: e['subject'] as String? ?? '',
      time: e['time'] as String? ?? '',
      room: e['room'] as String? ?? '',
      capacity: e['capacity'] as int? ?? 0,
      enrolled: e['enrolled'] as int? ?? 0,
      teacher: e['teacher'] as String? ?? '',
      badgeColor: Color(e['badgeColor'] as int? ?? 0xFF10B981),
    )).toList();
  }

  Future<void> refresh() async {
    state = const AsyncValue.loading();
    state = await AsyncValue.guard(build);
  }

  Future<void> addBatch(BatchModel batch) async {
    final current = state.valueOrNull ?? [];
    state = AsyncValue.data([batch, ...current]);
    await SQLiteService().insert('Batches', {
      'id': batch.id,
      'name': batch.name,
      'subject': batch.subject,
      'time': batch.time,
      'room': batch.room,
      'capacity': batch.capacity,
      'enrolled': batch.enrolled,
      'teacher': batch.teacher,
      'badgeColor': batch.badgeColor.toARGB32(),
      'syncStatus': 0,
      'lastModified': DateTime.now().millisecondsSinceEpoch,
    });
  }

  Future<void> updateBatch(BatchModel batch) async {
    final current = state.valueOrNull ?? [];
    final index = current.indexWhere((b) => b.id == batch.id);
    if (index != -1) {
      current[index] = batch;
      state = AsyncValue.data(List.from(current));
    }
    await SQLiteService().update('Batches', {
      'name': batch.name,
      'subject': batch.subject,
      'time': batch.time,
      'room': batch.room,
      'capacity': batch.capacity,
      'enrolled': batch.enrolled,
      'teacher': batch.teacher,
      'badgeColor': batch.badgeColor.toARGB32(),
      'syncStatus': 0,
      'lastModified': DateTime.now().millisecondsSinceEpoch,
    }, 'id', batch.id);
  }

  Future<void> deleteBatch(String batchId, {String? instituteId}) async {
    final current = state.valueOrNull ?? [];
    current.removeWhere((b) => b.id == batchId);
    state = AsyncValue.data(List.from(current));
    if (instituteId != null && instituteId.isNotEmpty) {
      await SQLiteService().recordLocalDeletion('Batches', 'id', batchId, instituteId);
    } else {
      await SQLiteService().delete('Batches', 'id', batchId);
    }
  }

  Future<void> incrementEnrolled(String batchId) async {
    final current = state.valueOrNull ?? [];
    final index = current.indexWhere((b) => b.id == batchId);
    if (index != -1) {
      final b = current[index];
      current[index] = BatchModel(
        id: b.id,
        name: b.name,
        subject: b.subject,
        time: b.time,
        room: b.room,
        capacity: b.capacity,
        enrolled: b.enrolled + 1,
        teacher: b.teacher,
        badgeColor: b.badgeColor,
      );
      state = AsyncValue.data(List.from(current));
      await SQLiteService().update('Batches', {
        'enrolled': b.enrolled + 1,
        'syncStatus': 0,
        'lastModified': DateTime.now().millisecondsSinceEpoch,
      }, 'id', batchId);
    }
  }

  Future<void> decrementEnrolled(String batchId) async {
    final current = state.valueOrNull ?? [];
    final index = current.indexWhere((b) => b.id == batchId);
    if (index != -1) {
      final b = current[index];
      current[index] = BatchModel(
        id: b.id,
        name: b.name,
        subject: b.subject,
        time: b.time,
        room: b.room,
        capacity: b.capacity,
        enrolled: (b.enrolled - 1).clamp(0, b.capacity),
        teacher: b.teacher,
        badgeColor: b.badgeColor,
      );
      state = AsyncValue.data(List.from(current));
      await SQLiteService().update('Batches', {
        'enrolled': (b.enrolled - 1).clamp(0, b.capacity),
        'syncStatus': 0,
        'lastModified': DateTime.now().millisecondsSinceEpoch,
      }, 'id', batchId);
    }
  }
}

final batchesProvider = AsyncNotifierProvider<BatchesNotifier, List<BatchModel>>(() {
  return BatchesNotifier();
});

final batchesCountProvider = Provider<int>((ref) {
  return ref.watch(batchesProvider.select((async) => async.valueOrNull?.length ?? 0));
});

final totalCapacityProvider = Provider<int>((ref) {
  return ref.watch(batchesProvider.select((async) {
    final list = async.valueOrNull;
    if (list == null) return 0;
    return list.fold(0, (sum, b) => sum + b.capacity);
  }));
});

final totalEnrolledProvider = Provider<int>((ref) {
  return ref.watch(batchesProvider.select((async) {
    final list = async.valueOrNull;
    if (list == null) return 0;
    return list.fold(0, (sum, b) => sum + b.enrolled);
  }));
});