import 'dart:convert';
import '../database/sqlite_service.dart';
import '../models/notice_model.dart';
import '../core/security/app_logger.dart';

/// Repository contract for managing institutional notices and circulars.
abstract class INoticeRepository {
  Future<List<NoticeModel>> getAllNotices();
  Future<int> insertNotice(NoticeModel notice);
  Future<int> updateNotice(NoticeModel notice);
  Future<int> deleteNotice(String id);
}

/// Concrete SQLite persistence implementation for NoticeRepository.
class NoticeRepository implements INoticeRepository {
  final SQLiteService _dbService;

  NoticeRepository({SQLiteService? dbService}) : _dbService = dbService ?? SQLiteService();

  @override
  Future<List<NoticeModel>> getAllNotices() async {
    try {
      final rows = await _dbService.queryAll('Notices');
      return rows.map((e) {
        final rawAttachments = e['attachments'];
        List<String> attachments = [];
        if (rawAttachments is String) {
          if (rawAttachments.startsWith('[')) {
            try {
              attachments = List<String>.from(jsonDecode(rawAttachments));
            } catch (_) {
              attachments = rawAttachments.split(',').where((a) => a.isNotEmpty).toList();
            }
          } else {
            attachments = rawAttachments.split(',').where((a) => a.isNotEmpty).toList();
          }
        } else if (rawAttachments is List) {
          attachments = List<String>.from(rawAttachments);
        }

        final rawReadBy = e['readBy'];
        Map<String, DateTime> readBy = {};
        if (rawReadBy is String && rawReadBy.isNotEmpty) {
          try {
            final decoded = jsonDecode(rawReadBy) as Map;
            readBy = Map<String, DateTime>.from(
              decoded.map((k, v) => MapEntry(k.toString(), DateTime.fromMillisecondsSinceEpoch(v as int))),
            );
          } catch (_) {}
        } else if (rawReadBy is Map) {
          readBy = Map<String, DateTime>.from(
            rawReadBy.map((k, v) => MapEntry(k.toString(), DateTime.fromMillisecondsSinceEpoch(v as int))),
          );
        }

        return NoticeModel(
          id: e['id'] as String? ?? '',
          title: e['title'] as String? ?? '',
          message: e['message'] as String? ?? '',
          date: e['date'] as String? ?? '',
          target: e['target'] as String? ?? 'all',
          isUrgent: (e['isUrgent'] as num? ?? 0) == 1,
          type: e['type'] as String? ?? 'general',
          attachments: attachments,
          scheduledAt: e['scheduledAt'] != null
              ? DateTime.fromMillisecondsSinceEpoch((e['scheduledAt'] as num).toInt())
              : null,
          isPublished: (e['isPublished'] as num? ?? 1) == 1,
          readBy: readBy,
        );
      }).toList();
    } catch (e) {
      AppLogger.warning('Error reading notices from SQLite: $e');
      return [];
    }
  }

  @override
  Future<int> insertNotice(NoticeModel notice) async {
    return await _dbService.insert('Notices', {
      'id': notice.id,
      'title': notice.title,
      'message': notice.message,
      'date': notice.date,
      'target': notice.target,
      'isUrgent': notice.isUrgent ? 1 : 0,
      'type': notice.type,
      'attachments': jsonEncode(notice.attachments),
      'scheduledAt': notice.scheduledAt?.millisecondsSinceEpoch,
      'isPublished': notice.isPublished ? 1 : 0,
      'readBy': jsonEncode(notice.readBy.map((k, v) => MapEntry(k, v.millisecondsSinceEpoch))),
      'syncStatus': 0,
      'lastModified': DateTime.now().millisecondsSinceEpoch,
    });
  }

  @override
  Future<int> updateNotice(NoticeModel notice) async {
    return await _dbService.update('Notices', {
      'title': notice.title,
      'message': notice.message,
      'date': notice.date,
      'target': notice.target,
      'isUrgent': notice.isUrgent ? 1 : 0,
      'type': notice.type,
      'attachments': jsonEncode(notice.attachments),
      'scheduledAt': notice.scheduledAt?.millisecondsSinceEpoch,
      'isPublished': notice.isPublished ? 1 : 0,
      'readBy': jsonEncode(notice.readBy.map((k, v) => MapEntry(k, v.millisecondsSinceEpoch))),
      'syncStatus': 0,
      'lastModified': DateTime.now().millisecondsSinceEpoch,
    }, 'id', notice.id);
  }

  @override
  Future<int> deleteNotice(String id) async {
    return await _dbService.deleteWithSyncTombstone('Notices', 'id', id);
  }
}
