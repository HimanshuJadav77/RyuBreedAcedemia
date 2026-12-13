import 'package:sqflite/sqflite.dart';
import '../database/sqlite_service.dart';
import '../core/security/app_logger.dart';

/// Modes for restoring backups into SQLite.
enum BackupRestoreMode {
  /// Upserts records from the backup into existing database state without wiping unmentioned rows.
  merge,

  /// Clears existing data for the institute across all 13 tables before importing the backup.
  replace,
}

/// Explicit exception thrown when backup export fails to query a required table.
class BackupExportException implements Exception {
  final String message;
  final String table;
  final dynamic cause;

  const BackupExportException(this.message, this.table, [this.cause]);

  @override
  String toString() => 'BackupExportException: $message';
}

/// Result object for backup import operations.
class BackupImportResult {
  final bool success;
  final String message;
  final int totalRecordsImported;
  final Map<String, int> tableCounts;

  const BackupImportResult({
    required this.success,
    required this.message,
    this.totalRecordsImported = 0,
    this.tableCounts = const {},
  });
}

/// Authoritative offline database backup and restore service for RyuBreed Academia.
/// Supports full JSON serialization/deserialization across all 13 local SQLite tables
/// and essential Settings keys (staff directory, timetable slots, holidays, app_theme, notification_preferences, sync_config, etc.).
/// Records restore audit history without any quota enforcement.
class BackupService {
  static final BackupService instance = BackupService._internal();
  factory BackupService() => instance;
  BackupService._internal();

  final SQLiteService _dbService = SQLiteService();

  static const List<String> exportTables = [
    'Batches',
    'Students',
    'FeeStructures',
    'FeePayments',
    'AttendanceRecords',
    'Homework',
    'HomeworkSubmissions',
    'Tests',
    'Notices',
    'StudyMaterials',
    'Chapters',
    'LessonPlans',
    'Notifications',
  ];

  /// Expanded settings keys to preserve during backup/restore
  /// Includes: staff directory, timetable, holidays, app theme, notification preferences, sync config, FCM, etc.
  static const List<String> settingsKeysToPreserve = [
    // Legacy/v1 keys
    'staff_directory_v1',
    'timetable_slots_v1',
    'holidays_v1',
    'fcm',
    // App settings
    'app_theme',
    'notification_preferences',
    'sync_config',
    'auto_backup_enabled',
    'auto_backup_frequency',
    'auto_backup_last_run',
    'biometric_enabled',
    'language_code',
    'date_format',
    'currency_symbol',
    'invoice_template',
    'fee_reminder_days',
    'attendance_default_status',
    'homework_reminder_enabled',
    'test_reminder_enabled',
    'notice_push_enabled',
    'data_retention_days',
    'offline_mode_enabled',
    'analytics_opt_in',
    'crash_reporting_opt_in',
  ];

  /// Canonical settings base keys used by StaffRepository and SchedulingRepository.
  static const List<String> instituteScopedSettingsKeys = [
    'staff_directory',
    'institute_timetable',
    'institute_holidays',
  ];

  /// Exports the complete local SQLite database state for the given institute into a structured JSON map.
  Future<Map<String, dynamic>> exportFullBackup({
    required String instituteId,
    String? instituteName,
    String? instituteEmail,
    String? planTier,
  }) async {
    final db = await _dbService.database;
    final tableData = <String, List<Map<String, dynamic>>>{};
    final stats = <String, int>{};
    int totalCount = 0;

    for (final table in exportTables) {
      try {
        final rows = await db.query(
          table,
          where: instituteId.isNotEmpty ? 'instituteId = ?' : null,
          whereArgs: instituteId.isNotEmpty ? [instituteId] : null,
        );
        tableData[table] = rows.map((r) => Map<String, dynamic>.from(r)).toList();
        stats[table] = rows.length;
        totalCount += rows.length;
      } catch (e) {
        AppLogger.error('Critical: Backup export failed to query required table "$table": $e');
        throw BackupExportException('Failed to export required table "$table": $e', table, e);
      }
    }

    // Export custom settings (Staff, Timetable, Holidays, App Preferences, etc.)
    final exportedSettings = <String, dynamic>{};
    for (final key in settingsKeysToPreserve) {
      try {
        final rows = await db.query('Settings', where: 'key = ?', whereArgs: [key], limit: 1);
        if (rows.isNotEmpty && rows.first['value'] != null) {
          exportedSettings[key] = rows.first['value'];
        }
      } catch (_) {}
    }

    for (final baseKey in instituteScopedSettingsKeys) {
      try {
        final scopedKey = instituteId.isNotEmpty ? '${baseKey}_$instituteId' : baseKey;
        var rows = await db.query('Settings', where: 'key = ?', whereArgs: [scopedKey], limit: 1);
        if ((rows.isEmpty || rows.first['value'] == null) && instituteId.isNotEmpty) {
          final ownerRows = await db.query(
            'Settings',
            where: 'key = ?',
            whereArgs: ['${baseKey}_legacy_owner'],
            limit: 1,
          );
          final owner = ownerRows.isNotEmpty ? ownerRows.first['value']?.toString() : null;
          if (owner == null || owner.isEmpty || owner == instituteId) {
            rows = await db.query('Settings', where: 'key = ?', whereArgs: [baseKey], limit: 1);
          }
        }
        if (rows.isNotEmpty && rows.first['value'] != null) {
          exportedSettings[baseKey] = rows.first['value'];
        }
      } catch (_) {}
    }

    return {
      'format': 'ryubreed_backup_v2',
      'version': 2,
      'exportedAt': DateTime.now().toIso8601String(),
      'institute': {
        'id': instituteId,
        'name': instituteName ?? 'RyuBreed Institute',
        'email': instituteEmail ?? '',
        'planTier': planTier ?? 'Core',
      },
      'stats': {
        'totalRecords': totalCount,
        ...stats,
      },
      'data': tableData,
      'settings': exportedSettings,
    };
  }

  /// Restores database state from a backup JSON map.
  /// Executes inside an atomic SQLite transaction to guarantee data integrity.
  /// Supports [BackupRestoreMode.merge] (upserting rows) and [BackupRestoreMode.replace] (wiping institute data first).
  /// Records restore audit history in Settings without any quota enforcement.
  Future<BackupImportResult> importFullBackup(
    Map<String, dynamic> backupData, {
    required String instituteId,
    BackupRestoreMode mode = BackupRestoreMode.merge,
    bool allowCrossInstitute = true,
  }) async {
    final version = backupData['version'];
    if (version != null && version != 1 && version != 2) {
      return BackupImportResult(
        success: false,
        message: 'Unsupported backup schema version: $version.',
      );
    }

    final backupInstId = (backupData['institute'] is Map)
        ? backupData['institute']['id']?.toString().trim() ?? ''
        : '';
    if (!allowCrossInstitute &&
        instituteId.isNotEmpty &&
        backupInstId.isNotEmpty &&
        backupInstId != instituteId) {
      return BackupImportResult(
        success: false,
        message:
            'Cross-institute restore blocked: backup belongs to "$backupInstId", current institute is "$instituteId".',
      );
    }

    final rawData = backupData['data'];
    if (rawData == null || rawData is! Map) {
      return const BackupImportResult(
        success: false,
        message: 'Invalid backup format: missing root "data" object.',
      );
    }

    final db = await _dbService.database;
    final tableCounts = <String, int>{};
    int totalImported = 0;

    try {
      await db.transaction((txn) async {
        // Ensure instituteId key is present in Settings to maintain foreign key integrity
        if (instituteId.isNotEmpty) {
          final instName = (backupData['institute'] is Map && backupData['institute']['name'] != null)
              ? backupData['institute']['name'].toString()
              : 'Institute';
          await txn.insert(
            'Settings',
            {
              'key': instituteId,
              'value': instName,
              'lastUpdated': DateTime.now().millisecondsSinceEpoch,
            },
            conflictAlgorithm: ConflictAlgorithm.ignore,
          );
        }

        // In replace mode, delete existing institute records in reverse foreign-key order
        if (mode == BackupRestoreMode.replace && instituteId.isNotEmpty) {
          final reverseTables = exportTables.reversed.toList();
          for (final table in reverseTables) {
            await txn.delete(table, where: 'instituteId = ?', whereArgs: [instituteId]);
          }
        }

        // 1. Process standard tables
        for (final table in exportTables) {
          final rows = rawData[table];
          if (rows == null || rows is! List || rows.isEmpty) {
            tableCounts[table] = 0;
            continue;
          }

          // Fetch valid table columns to prevent schema injection
          final colInfo = await txn.rawQuery('PRAGMA table_info($table)');
          final validCols = colInfo.map((c) => c['name'] as String).toSet();

          int countForTable = 0;
          for (final rawRow in rows) {
            if (rawRow is! Map) continue;
            var sanitized = <String, dynamic>{};
            for (final entry in rawRow.entries) {
              final col = entry.key.toString();
              if (validCols.contains(col)) {
                sanitized[col] = entry.value;
              }
            }

            if (sanitized.isEmpty) continue;

            // Ensure instituteId is bound to the importing user if not empty
            if (validCols.contains('instituteId') && instituteId.isNotEmpty) {
              sanitized['instituteId'] = instituteId;
            }

            // Flag as unsynced so local-first engine can propagate if online
            if (validCols.contains('syncStatus')) {
              sanitized['syncStatus'] = 0;
            }
            if (validCols.contains('lastModified')) {
              sanitized['lastModified'] = DateTime.now().millisecondsSinceEpoch;
            }

            sanitized = SQLiteService.normalizeRowForTable(table, sanitized);

            await txn.insert(
              table,
              sanitized,
              conflictAlgorithm: ConflictAlgorithm.replace,
            );
            countForTable++;
          }

          tableCounts[table] = countForTable;
          totalImported += countForTable;
        }

        // 2. Restore settings keys (Staff, Timetable, Holidays, App Preferences, etc.)
        final rawSettings = backupData['settings'];
        if (rawSettings != null && rawSettings is Map) {
          final nowMs = DateTime.now().millisecondsSinceEpoch;
          for (final key in settingsKeysToPreserve) {
            final val = rawSettings[key];
            if (val != null) {
              await txn.insert(
                'Settings',
                {
                  'key': key,
                  'value': val.toString(),
                  'lastUpdated': nowMs,
                },
                conflictAlgorithm: ConflictAlgorithm.replace,
              );
            }
          }

          final sourceInstId = (backupData['institute'] is Map)
              ? (backupData['institute']['id']?.toString() ?? '')
              : '';
          for (final baseKey in instituteScopedSettingsKeys) {
            final val = rawSettings[baseKey] ??
                (instituteId.isNotEmpty ? rawSettings['${baseKey}_$instituteId'] : null) ??
                (sourceInstId.isNotEmpty ? rawSettings['${baseKey}_$sourceInstId'] : null);
            if (val != null) {
              final targetKey = instituteId.isNotEmpty ? '${baseKey}_$instituteId' : baseKey;
              await txn.insert(
                'Settings',
                {
                  'key': targetKey,
                  'value': val.toString(),
                  'lastUpdated': nowMs,
                },
                conflictAlgorithm: ConflictAlgorithm.replace,
              );
              if (instituteId.isNotEmpty) {
                await txn.insert(
                  'Settings',
                  {
                    'key': '${baseKey}_dirty_$instituteId',
                    'value': '1',
                    'lastUpdated': nowMs,
                  },
                  conflictAlgorithm: ConflictAlgorithm.replace,
                );
                await txn.insert(
                  'Settings',
                  {
                    'key': '${baseKey}_${instituteId}_lastModified',
                    'value': nowMs.toString(),
                    'lastUpdated': nowMs,
                  },
                  conflictAlgorithm: ConflictAlgorithm.replace,
                );
              }
            }
          }
        }

        // 3. Record restore audit history (no quota enforcement)
        final auditTimestamp = DateTime.now().millisecondsSinceEpoch;
        final auditKey = 'backup_restore_audit_$auditTimestamp';
        final auditData = {
          'timestamp': DateTime.now().toIso8601String(),
          'instituteId': instituteId,
          'backupVersion': version ?? 0,
          'backupInstituteId': backupInstId,
          'mode': mode.name,
          'totalRecordsImported': totalImported,
          'tableCounts': tableCounts,
          'success': true,
        };
        await txn.insert(
          'Settings',
          {
            'key': auditKey,
            'value': auditData.toString(),
            'lastUpdated': auditTimestamp,
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      });

      return BackupImportResult(
        success: true,
        message: 'Successfully imported $totalImported records across ${tableCounts.length} tables. Restore audit recorded.',
        totalRecordsImported: totalImported,
        tableCounts: tableCounts,
      );
    } catch (e) {
      AppLogger.error('Backup import transaction failed: $e');
      // Record failed restore audit
      try {
        final db = await _dbService.database;
        final auditKey = 'backup_restore_audit_${DateTime.now().millisecondsSinceEpoch}';
        final auditData = {
          'timestamp': DateTime.now().toIso8601String(),
          'instituteId': instituteId,
          'backupVersion': version ?? 0,
          'backupInstituteId': backupInstId,
          'mode': mode.name,
          'totalRecordsImported': 0,
          'tableCounts': <String, int>{},
          'success': false,
          'error': e.toString(),
        };
        await db.insert(
          'Settings',
          {
            'key': auditKey,
            'value': auditData.toString(),
            'lastUpdated': DateTime.now().millisecondsSinceEpoch,
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      } catch (_) {}
      
      return BackupImportResult(
        success: false,
        message: 'Database import failed: $e',
      );
    }
  }
}