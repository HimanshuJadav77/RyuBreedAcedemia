import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'dart:convert';
import '../database/sqlite_service.dart';
import '../state/app_state.dart';
import '../sync/sync_manager.dart';

class NotificationsNotifier extends AsyncNotifier<List<NotificationModel>> {
  @override
  Future<List<NotificationModel>> build() async {
    final remoteSub = SyncManager()
        .onRemoteDataChanged
        .where((tables) => tables.contains('Notifications'))
        .listen((_) => ref.invalidateSelf());
    ref.onDispose(remoteSub.cancel);
    final dbService = SQLiteService();
    final data = await dbService.queryAll('Notifications');
    return data.map((e) => NotificationModel(
      id: e['id'] ?? '',
      title: e['title'] ?? '',
      message: e['message'] ?? '',
      type: e['type'] ?? '',
      target: e['target'] ?? '',
      scheduledAt: e['scheduledAt'] != null ? DateTime.fromMillisecondsSinceEpoch(e['scheduledAt'] as int) : null,
      isRead: (e['isRead'] ?? 0) == 1,
      createdAt: DateTime.fromMillisecondsSinceEpoch(e['createdAt'] ?? 0),
      readBy: _parseReadBy(e['readBy']),
    )).toList();
  }

  static Map<String, DateTime> _parseReadBy(dynamic raw) {
    if (raw == null) return {};
    try {
      final map = raw is String
          ? (raw.trim().isEmpty ? <String, dynamic>{} : jsonDecode(raw) as Map<String, dynamic>)
          : raw is Map
              ? raw
              : null;
      if (map == null) return {};
      final result = <String, DateTime>{};
      map.forEach((k, v) {
        if (v is num) {
          result[k.toString()] = DateTime.fromMillisecondsSinceEpoch(v.toInt());
        }
      });
      return result;
    } catch (_) {
      return {};
    }
  }

  Future<void> refresh() async {
    state = const AsyncValue.loading();
    state = await AsyncValue.guard(build);
  }

  Future<void> addNotification(NotificationModel notification) async {
    final current = state.valueOrNull ?? [];
    state = AsyncValue.data([notification, ...current]);
    await SQLiteService().insert('Notifications', {
      'id': notification.id,
      'title': notification.title,
      'message': notification.message,
      'type': notification.type,
      'target': notification.target,
      'scheduledAt': notification.scheduledAt?.millisecondsSinceEpoch,
      'isRead': notification.isRead ? 1 : 0,
      'createdAt': notification.createdAt.millisecondsSinceEpoch,
      'readBy': jsonEncode(notification.readBy.map((k, v) => MapEntry(k, v.millisecondsSinceEpoch))),
      'syncStatus': 0,
      'lastModified': DateTime.now().millisecondsSinceEpoch,
    });
  }

  Future<void> updateNotification(NotificationModel notification) async {
    final current = state.valueOrNull ?? [];
    final index = current.indexWhere((n) => n.id == notification.id);
    if (index != -1) {
      current[index] = notification;
      state = AsyncValue.data(List.from(current));
    }
    await SQLiteService().update('Notifications', {
      'title': notification.title,
      'message': notification.message,
      'type': notification.type,
      'target': notification.target,
      'scheduledAt': notification.scheduledAt?.millisecondsSinceEpoch,
      'isRead': notification.isRead ? 1 : 0,
      'createdAt': notification.createdAt.millisecondsSinceEpoch,
      'readBy': jsonEncode(notification.readBy.map((k, v) => MapEntry(k, v.millisecondsSinceEpoch))),
      'syncStatus': 0,
      'lastModified': DateTime.now().millisecondsSinceEpoch,
    }, 'id', notification.id);
  }

  Future<void> deleteNotification(String id, {String? instituteId}) async {
    final current = state.valueOrNull ?? [];
    current.removeWhere((n) => n.id == id);
    state = AsyncValue.data(List.from(current));
    await SQLiteService().deleteWithSyncTombstone(
      'Notifications',
      'id',
      id,
      instituteId: instituteId,
    );
  }

  Future<void> markAsRead(String notificationId, String studentId) async {
    final current = state.valueOrNull ?? [];
    final index = current.indexWhere((n) => n.id == notificationId);
    if (index != -1) {
      final notification = current[index];
      final updatedReadBy = Map<String, DateTime>.from(notification.readBy);
      updatedReadBy[studentId] = DateTime.now();
      current[index] = notification.copyWith(readBy: updatedReadBy, isRead: true);
      state = AsyncValue.data(List.from(current));

      // Also update in SQLite
      final updatedNotification = current[index];
      await SQLiteService().update('Notifications', {
        'readBy': jsonEncode(updatedNotification.readBy.map((k, v) => MapEntry(k, v.millisecondsSinceEpoch))),
        'isRead': 1,
        'syncStatus': 0,
        'lastModified': DateTime.now().millisecondsSinceEpoch,
      }, 'id', notificationId);
    }
  }
}

final notificationsProvider = AsyncNotifierProvider<NotificationsNotifier, List<NotificationModel>>(() {
  return NotificationsNotifier();
});