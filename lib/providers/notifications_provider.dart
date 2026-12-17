import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:convert';
import '../database/sqlite_service.dart';
import '../state/app_state.dart';
import '../sync/sync_manager.dart';
import 'app_state_provider.dart';

class NotificationsNotifier extends AsyncNotifier<List<NotificationModel>> {
  static String _clearedKey(String? instituteId) =>
      'cleared_notifications_v1_${(instituteId != null && instituteId.isNotEmpty) ? instituteId : 'global'}';

  static Future<Set<String>> loadClearedIds(String? instituteId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final instList = prefs.getStringList(_clearedKey(instituteId)) ?? const [];
      if (instituteId != null && instituteId.isNotEmpty) {
        final globalList = prefs.getStringList(_clearedKey(null)) ?? const [];
        return {...instList, ...globalList};
      }
      return instList.toSet();
    } catch (_) {
      return const {};
    }
  }

  static Future<bool> isClearedLocally(String? instituteId, String id) async {
    if (id.isEmpty) return false;
    final cleared = await loadClearedIds(instituteId);
    return cleared.contains(id);
  }

  static Future<void> markClearedLocally(
    String? instituteId,
    Iterable<String> ids,
  ) async {
    final cleanIds = ids.where((id) => id.isNotEmpty).toList();
    if (cleanIds.isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final key = _clearedKey(instituteId);
      final current = (prefs.getStringList(key) ?? const []).toSet();
      current.addAll(cleanIds);
      await prefs.setStringList(key, current.toList());
    } catch (_) {}
  }

  @override
  Future<List<NotificationModel>> build() async {
    final remoteSub = SyncManager()
        .onRemoteDataChanged
        .where((tables) => tables.contains('Notifications'))
        .listen((_) => ref.invalidateSelf());
    ref.onDispose(remoteSub.cancel);
    final instituteId = ref.watch(appStateProvider.select((s) => s.instituteId));
    final clearedIds = await loadClearedIds(instituteId);
    final dbService = SQLiteService();
    final data = await dbService.queryAll('Notifications');
    final items = data
        .where((e) {
          final id = e['id']?.toString() ?? '';
          if (id.isEmpty || clearedIds.contains(id)) return false;
          final rowInst = e['instituteId']?.toString() ?? '';
          if (instituteId.isNotEmpty &&
              rowInst.isNotEmpty &&
              rowInst != 'global' &&
              rowInst != instituteId) {
            return false;
          }
          return true;
        })
        .map((e) => NotificationModel(
              id: e['id'] ?? '',
              title: e['title'] ?? '',
              message: e['message'] ?? '',
              type: e['type'] ?? '',
              target: e['target'] ?? '',
              scheduledAt: e['scheduledAt'] != null
                  ? DateTime.fromMillisecondsSinceEpoch((e['scheduledAt'] as num).toInt())
                  : null,
              isRead: (e['isRead'] ?? 0) == 1,
              createdAt: DateTime.fromMillisecondsSinceEpoch((e['createdAt'] as num?)?.toInt() ?? 0),
              readBy: _parseReadBy(e['readBy']),
            ))
        .toList();
    items.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return items;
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
      'scheduledAt': (notification.scheduledAt ?? notification.createdAt).millisecondsSinceEpoch,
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
      'scheduledAt': (notification.scheduledAt ?? notification.createdAt).millisecondsSinceEpoch,
      'isRead': notification.isRead ? 1 : 0,
      'createdAt': notification.createdAt.millisecondsSinceEpoch,
      'readBy': jsonEncode(notification.readBy.map((k, v) => MapEntry(k, v.millisecondsSinceEpoch))),
      'syncStatus': 0,
      'lastModified': DateTime.now().millisecondsSinceEpoch,
    }, 'id', notification.id);
  }

  Future<void> deleteNotification(String id, {String? instituteId}) async {
    await clearNotification(id, instituteId: instituteId);
  }

  Future<void> clearNotification(String id, {String? instituteId}) async {
    if (id.isEmpty) return;
    final inst = instituteId ?? ref.read(appStateProvider).instituteId;
    await markClearedLocally(inst, [id]);
    final current = List<NotificationModel>.from(state.valueOrNull ?? []);
    current.removeWhere((n) => n.id == id);
    state = AsyncValue.data(current);
    if (inst.isNotEmpty) {
      await SQLiteService().deleteWithSyncTombstone(
        'Notifications',
        'id',
        id,
        instituteId: inst,
      );
    } else {
      await SQLiteService().delete('Notifications', 'id', id);
    }
  }

  Future<void> clearAllNotifications(
    Iterable<String> ids, {
    String? instituteId,
  }) async {
    final cleanIds = ids.where((id) => id.isNotEmpty).toList();
    if (cleanIds.isEmpty) return;
    final inst = instituteId ?? ref.read(appStateProvider).instituteId;
    await markClearedLocally(inst, cleanIds);
    final current = List<NotificationModel>.from(state.valueOrNull ?? []);
    final idSet = cleanIds.toSet();
    current.removeWhere((n) => idSet.contains(n.id));
    state = AsyncValue.data(current);
    for (final id in cleanIds) {
      if (inst.isNotEmpty) {
        await SQLiteService().deleteWithSyncTombstone(
          'Notifications',
          'id',
          id,
          instituteId: inst,
        );
      } else {
        await SQLiteService().delete('Notifications', 'id', id);
      }
    }
  }

  Future<void> markNotificationAsRead(String notificationId) async {
    final current = List<NotificationModel>.from(state.valueOrNull ?? []);
    final index = current.indexWhere((n) => n.id == notificationId);
    if (index == -1 || current[index].isRead) return;
    current[index] = current[index].copyWith(isRead: true);
    state = AsyncValue.data(current);
    await SQLiteService().update('Notifications', {
      'isRead': 1,
      'syncStatus': 0,
      'lastModified': DateTime.now().millisecondsSinceEpoch,
    }, 'id', notificationId);
  }

  Future<void> markAllAsRead() async {
    final current = List<NotificationModel>.from(state.valueOrNull ?? []);
    var changed = false;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    for (var i = 0; i < current.length; i++) {
      if (!current[i].isRead) {
        current[i] = current[i].copyWith(isRead: true);
        changed = true;
        await SQLiteService().update('Notifications', {
          'isRead': 1,
          'syncStatus': 0,
          'lastModified': nowMs,
        }, 'id', current[i].id);
      }
    }
    if (changed) {
      state = AsyncValue.data(current);
    }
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