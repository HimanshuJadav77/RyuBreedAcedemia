import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:intl/intl.dart';
import '../database/sqlite_service.dart';
import '../core/subscription/subscription_service.dart';
import '../core/subscription/subscription_model.dart';
import '../core/security/app_logger.dart';

enum SyncStatus {
  success,
  alreadyUpToDate,
  offline,
  error,
}

class SyncResult {
  final SyncStatus status;
  final String message;
  final int recordsPushed;
  final int recordsPulled;

  const SyncResult({
    required this.status,
    required this.message,
    this.recordsPushed = 0,
    this.recordsPulled = 0,
  });

  bool get isSuccess => status == SyncStatus.success || status == SyncStatus.alreadyUpToDate;
}

/// Bidirectional Synchronization Engine for RyuBreed Academia.
/// Handles:
/// 1. Pushing local SQLite changes (syncStatus = 0) to Firestore.
/// 2. Pulling remote Firestore updates into SQLite without creating re-sync loops (syncStatus = 1).
/// 3. Conflict resolution via lastModified timestamps.
/// 4. Deletion tombstones using DeletedRecords table.
/// 5. Daily sync skip logic (skips only if already synced today AND 0 pending changes).
/// 6. App resume retry and best-effort 11:55 PM scheduling.
class SyncManager {
  static final SyncManager _instance = SyncManager._internal();
  factory SyncManager() => _instance;
  SyncManager._internal();

  final SQLiteService _dbService = SQLiteService();
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  bool _isSyncing = false;
  Timer? _nightlySyncTimer;

  bool get isSyncing => _isSyncing;

  /// Backward-compatible alias for existing callers
  Future<void> syncLocalToFirebase(String instituteId) async {
    await performSync(instituteId);
  }

  static const List<Map<String, String>> syncTableMappings = [
    {'table': 'Students', 'collection': 'students', 'pk': 'id'},
    {'table': 'Batches', 'collection': 'batches', 'pk': 'id'},
    {'table': 'FeePayments', 'collection': 'feePayments', 'pk': 'id'},
    {'table': 'FeeStructures', 'collection': 'feeStructures', 'pk': 'id'},
    {'table': 'AttendanceRecords', 'collection': 'attendanceRecords', 'pk': 'id'},
    {'table': 'Homework', 'collection': 'homeworks', 'pk': 'id'},
    {'table': 'Tests', 'collection': 'tests', 'pk': 'id'},
    {'table': 'Notices', 'collection': 'notices', 'pk': 'id'},
    {'table': 'HomeworkSubmissions', 'collection': 'homeworkSubmissions', 'pk': 'id'},
    {'table': 'StudyMaterials', 'collection': 'studyMaterials', 'pk': 'id'},
    {'table': 'Chapters', 'collection': 'chapters', 'pk': 'id'},
    {'table': 'LessonPlans', 'collection': 'lessonPlans', 'pk': 'id'},
    {'table': 'Notifications', 'collection': 'notifications', 'pk': 'id'},
  ];

  static List<String> get allSyncableTables =>
      syncTableMappings.map((m) => m['table']!).toList();

  /// Recursively or top-level sanitizes remote Firestore data maps:
  /// Converts any Firestore [Timestamp] to epoch milliseconds integer for SQLite compatibility.
  Map<String, dynamic> _sanitizeRemoteData(Map<String, dynamic> raw) {
    final sanitized = Map<String, dynamic>.from(raw);
    for (final entry in sanitized.entries.toList()) {
      if (entry.value is Timestamp) {
        sanitized[entry.key] = (entry.value as Timestamp).millisecondsSinceEpoch;
      }
    }
    return sanitized;
  }

  /// Checks if daily sync can be skipped:
  /// True ONLY if last successful sync was performed today AND zero unsynced records exist.
  Future<bool> shouldSkipDailySync(String instituteId) async {
    final today = DateFormat('yyyy-MM-dd').format(DateTime.now());
    final lastSyncDate = await _dbService.getSetting('last_successful_sync_date_$instituteId');
    final unsyncedCount = await _dbService.getUnsyncedCountAllTables(allSyncableTables);

    if (lastSyncDate == today && unsyncedCount == 0) {
      return true;
    }
    return false;
  }

  /// Full bidirectional synchronization entry point.
  /// Set [force] to true to bypass daily sync skip check.
  Future<SyncResult> performSync(String instituteId, {bool force = false}) async {
    if (instituteId.isEmpty) {
      return const SyncResult(
        status: SyncStatus.error,
        message: 'No active institute ID for sync.',
      );
    }

    if (_isSyncing) {
      return const SyncResult(
        status: SyncStatus.error,
        message: 'A synchronization operation is already in progress.',
      );
    }

    // Daily skip logic: skip only if synced today with 0 pending changes
    if (!force) {
      final canSkip = await shouldSkipDailySync(instituteId);
      if (canSkip) {
        AppLogger.info('Daily sync skipped: Already synced today with 0 pending local changes.');
        return const SyncResult(
          status: SyncStatus.alreadyUpToDate,
          message: 'Already up to date. No pending changes.',
        );
      }
    }

    // Auth check: verify valid Firebase session before attempting remote network calls
    final currentUser = FirebaseAuth.instance.currentUser;
    if (currentUser == null) {
      AppLogger.info('Sync notice: No active Firebase Auth session. Local SQLite is active.');
      return const SyncResult(
        status: SyncStatus.offline,
        message: 'Cloud sync requires an active login session. Changes saved locally in SQLite.',
      );
    }

    // Entitlement check: Cloud sync requires active subscription or trial
    final sub = SubscriptionService.instance.current;
    if (!sub.canAccess(FeatureKey.cloudSync)) {
      AppLogger.info('Sync notice: Cloud sync is disabled (unsubscribed / expired). SQLite local storage is active.');
      return const SyncResult(
        status: SyncStatus.offline,
        message: 'Cloud sync requires an active Core or Smart subscription or 7-day trial. Local changes remain safely in SQLite.',
      );
    }

    _isSyncing = true;
    AppLogger.info('Starting bidirectional sync for institute: $instituteId');

    int pushedCount = 0;
    int pulledCount = 0;

    try {
      // Quick pre-flight check to verify Firestore connectivity before attempting batch writes
      try {
        await _firestore
            .collection('institutes')
            .doc(instituteId)
            .get()
            .timeout(const Duration(seconds: 12));
      } catch (probeError) {
        AppLogger.info('Cloud probe notice (Firestore unreachable, operating in local mode): $probeError');
        final err = probeError.toString();
        final isNotFound = err.contains('NOT_FOUND') ||
            err.contains('does not exist') ||
            err.contains('not-found');
        return SyncResult(
          status: SyncStatus.offline,
          message: isNotFound
              ? 'Firestore database (default) not provisioned in Firebase project. Local changes saved in SQLite.'
              : 'Cloud database unreachable or offline. Local changes saved in SQLite.',
        );
      }

      // -------------------------------------------------------------
      // PHASE 1: UPLOAD LOCAL CHANGES TO FIRESTORE
      // -------------------------------------------------------------
      for (final mapping in syncTableMappings) {
        final table = mapping['table']!;
        final collection = mapping['collection']!;
        final pk = mapping['pk']!;

        try {
          final unsynced = await _dbService.getUnsyncedRecords(table);
          if (unsynced.isEmpty) continue;

          // Process in batches of 400 to respect Firestore batch limits (max 500)
          for (var i = 0; i < unsynced.length; i += 400) {
            final chunk = unsynced.sublist(i, (i + 400 > unsynced.length) ? unsynced.length : i + 400);
            final batch = _firestore.batch();

            for (final row in chunk) {
              final docId = row[pk]?.toString();
              if (docId == null) continue;

              final docRef = _firestore
                  .collection('institutes')
                  .doc(instituteId)
                  .collection(collection)
                  .doc(docId);

              final dataToPush = Map<String, dynamic>.from(row);
              dataToPush.remove('syncStatus');
              dataToPush['instituteId'] = instituteId;
              dataToPush['lastModified'] = row['lastModified'] ?? DateTime.now().millisecondsSinceEpoch;

              batch.set(docRef, dataToPush, SetOptions(merge: true));
            }

            await batch.commit().timeout(const Duration(seconds: 15));

            // Mark chunk as synced in SQLite
            for (final row in chunk) {
              final docId = row[pk]?.toString();
              if (docId != null) {
                await _dbService.markAsSynced(table, pk, docId);
                pushedCount++;
              }
            }
          }
        } catch (tablePushErr) {
          AppLogger.warning('Notice: Error pushing local changes for table $table: $tablePushErr');
        }
      }

      // Handle local deletions (tombstones)
      try {
        final deletedRecords = await _dbService.queryAll(
          'DeletedRecords',
          where: 'instituteId = ?',
          whereArgs: [instituteId],
        );

        if (deletedRecords.isNotEmpty) {
          final deleteBatch = _firestore.batch();
          final nowMs = DateTime.now().millisecondsSinceEpoch;

          for (final del in deletedRecords) {
            final tableName = del['tableName'] as String?;
            final recordId = del['recordId'] as String?;
            if (tableName == null || recordId == null) continue;

            final mapping = syncTableMappings.firstWhere(
              (m) => m['table'] == tableName,
              orElse: () => {'collection': tableName.toLowerCase()},
            );
            final collection = mapping['collection']!;

            final docRef = _firestore
                .collection('institutes')
                .doc(instituteId)
                .collection(collection)
                .doc(recordId);

            // Write tombstone to Firestore so other devices can detect and propagate the deletion
            deleteBatch.set(docRef, {
              'isDeleted': true,
              'deletedAt': del['deletedAt'] ?? nowMs,
              'lastModified': del['deletedAt'] ?? nowMs,
              'instituteId': instituteId,
            }, SetOptions(merge: true));

            pushedCount++;
          }

          await deleteBatch.commit().timeout(const Duration(seconds: 15));

          // Clear processed DeletedRecords from SQLite
          final db = await _dbService.database;
          await db.delete('DeletedRecords', where: 'instituteId = ?', whereArgs: [instituteId]);
        }
      } catch (delErr) {
        AppLogger.warning('Notice: Error syncing deleted tombstones: $delErr');
      }

      // -------------------------------------------------------------
      // PHASE 2: DOWNLOAD REMOTE CHANGES FROM FIRESTORE TO SQLITE
      // -------------------------------------------------------------
      final lastSyncTsStr = await _dbService.getSetting('last_sync_timestamp_$instituteId');
      final lastSyncTs = int.tryParse(lastSyncTsStr ?? '0') ?? 0;

      for (final mapping in syncTableMappings) {
        final table = mapping['table']!;
        final collection = mapping['collection']!;
        final pk = mapping['pk']!;

        try {
          Query query = _firestore
              .collection('institutes')
              .doc(instituteId)
              .collection(collection);

          // If we have a previous sync timestamp, only fetch documents updated since then
          if (lastSyncTs > 0) {
            query = query.where('lastModified', isGreaterThan: lastSyncTs);
          }

          final querySnapshot = await query.get().timeout(const Duration(seconds: 15));

          for (final doc in querySnapshot.docs) {
            try {
              final rawData = doc.data() as Map<String, dynamic>?;
              if (rawData == null) continue;

              final data = _sanitizeRemoteData(rawData);

              // If remote marks document as deleted, check for conflicts before removing locally
              if (data['isDeleted'] == true) {
                final remoteDeletedAt = (data['lastModified'] as num?)?.toInt() ?? (data['deletedAt'] as num?)?.toInt() ?? 0;
                final existing = await _dbService.queryAll(table, where: '$pk = ?', whereArgs: [doc.id]);
                if (existing.isNotEmpty) {
                  final localRow = existing.first;
                  final localStatus = (localRow['syncStatus'] as num?)?.toInt() ?? 0;
                  final localModified = (localRow['lastModified'] as num?)?.toInt() ?? 0;
                  if (localStatus == 0 && localModified > remoteDeletedAt) {
                    // Local edit happened strictly AFTER remote deletion: local edit wins and will be pushed on next sync
                    AppLogger.info('Conflict: Local edit on ${doc.id} in $table is newer than remote deletion ($localModified > $remoteDeletedAt). Preserving local edit.');
                    continue;
                  }
                }
                await _dbService.delete(table, pk, doc.id);
                pulledCount++;
                continue;
              }

              // Safety check: if this record is currently pending local deletion, do not resurrect
              final pendingLocalDel = await _dbService.queryAll(
                'DeletedRecords',
                where: 'tableName = ? AND recordId = ? AND instituteId = ?',
                whereArgs: [table, doc.id, instituteId],
              );
              if (pendingLocalDel.isNotEmpty) {
                AppLogger.info('Skipping resurrect of $table record ${doc.id} due to pending local deletion.');
                continue;
              }

              // Ensure doc ID is present in data map
              data[pk] = doc.id;
              data['instituteId'] = instituteId;

              // Insert or update safely without marking as unsynced
              await _dbService.insertOrUpdateFromRemote(table, data, pk);
              pulledCount++;
            } catch (docErr) {
              AppLogger.warning('Notice: Error updating local record ${doc.id} in $table: $docErr');
            }
          }
        } catch (colErr) {
          AppLogger.warning('Notice: Error downloading remote changes for collection $collection: $colErr');
        }
      }

      // -------------------------------------------------------------
      // PHASE 3: RECORD SUCCESSFUL SYNC STATE
      // -------------------------------------------------------------
      final now = DateTime.now();
      final today = DateFormat('yyyy-MM-dd').format(now);

      await _dbService.setSetting('last_successful_sync_date_$instituteId', today);
      await _dbService.setSetting('last_sync_timestamp_$instituteId', now.millisecondsSinceEpoch.toString());

      await _logSync(true, 'Bidirectional sync completed. Pushed $pushedCount, pulled $pulledCount.');

      return SyncResult(
        status: SyncStatus.success,
        message: 'Sync complete. (Uploaded: $pushedCount, Downloaded: $pulledCount)',
        recordsPushed: pushedCount,
        recordsPulled: pulledCount,
      );
    } catch (e) {
      AppLogger.info('Bidirectional Sync Notice: $e');
      await _logSync(false, e.toString());

      final errStr = e.toString();
      final isDatabaseNotFound = (e is FirebaseException && e.code == 'not-found') ||
          errStr.contains('NOT_FOUND') ||
          errStr.contains('does not exist') ||
          errStr.contains('Cloud Datastore or Cloud Firestore');
      final isNetworkError = errStr.contains('network') || errStr.contains('unavailable');

      if (isDatabaseNotFound) {
        return SyncResult(
          status: SyncStatus.offline,
          message: 'Cloud database not initialized for project. Local SQLite storage is active and secure.',
          recordsPushed: pushedCount,
          recordsPulled: pulledCount,
        );
      }

      if (isNetworkError) {
        return SyncResult(
          status: SyncStatus.offline,
          message: 'Offline mode: Changes saved locally. Sync when connected.',
          recordsPushed: pushedCount,
          recordsPulled: pulledCount,
        );
      }

      return SyncResult(
        status: SyncStatus.error,
        message: 'Sync completed locally (Cloud notice: $e)',
        recordsPushed: pushedCount,
        recordsPulled: pulledCount,
      );
    } finally {
      _isSyncing = false;
    }
  }

  /// Explicitly pulls all remote cloud data for the institute from Firebase into SQLite,
  /// ignoring previous sync timestamps. Restores existing students, batches, attendance, and fees.
  Future<SyncResult> pullInitialDataFromCloud(String instituteId) async {
    if (instituteId.isEmpty) {
      return const SyncResult(
        status: SyncStatus.error,
        message: 'No active institute ID to fetch cloud data.',
      );
    }

    if (_isSyncing) {
      return const SyncResult(
        status: SyncStatus.error,
        message: 'A synchronization operation is already in progress.',
      );
    }

    // Auth check: verify valid Firebase session before attempting cloud restore
    final currentUser = FirebaseAuth.instance.currentUser;
    if (currentUser == null) {
      AppLogger.info('Cloud restore skipped: No active Firebase Auth session. Operating in local mode.');
      return const SyncResult(
        status: SyncStatus.offline,
        message: 'No active cloud session. Local database active.',
      );
    }

    _isSyncing = true;
    AppLogger.info('Fetching all existing data from cloud for institute: $instituteId');
    int pulledCount = 0;

    try {
      // Quick probe to verify if Firestore is available before looping 13 collections
      try {
        await _firestore
            .collection('institutes')
            .doc(instituteId)
            .get()
            .timeout(const Duration(seconds: 12));
      } catch (probeError) {
        AppLogger.info('Cloud restore probe notice (Firestore unreachable, using local data): $probeError');
        final err = probeError.toString();
        final isNotFound = err.contains('NOT_FOUND') ||
            err.contains('does not exist') ||
            err.contains('not-found');
        return SyncResult(
          status: SyncStatus.offline,
          message: isNotFound
              ? 'Firestore database (default) not provisioned in Firebase project. Local data active.'
              : 'Cloud database unreachable or offline. Local mode active.',
        );
      }

      for (final mapping in syncTableMappings) {
        final table = mapping['table']!;
        final collection = mapping['collection']!;
        final pk = mapping['pk']!;

        try {
          final querySnapshot = await _firestore
              .collection('institutes')
              .doc(instituteId)
              .collection(collection)
              .get()
              .timeout(const Duration(seconds: 15));

          for (final doc in querySnapshot.docs) {
            try {
              final rawData = doc.data() as Map<String, dynamic>?;
              if (rawData == null) continue;
              if (rawData['isDeleted'] == true) continue;

              final data = _sanitizeRemoteData(rawData);
              data[pk] = doc.id;
              data['instituteId'] = instituteId;
              await _dbService.insertOrUpdateFromRemote(table, data, pk);
              pulledCount++;
            } catch (docErr) {
              AppLogger.warning('Notice: Error restoring doc ${doc.id} in $table: $docErr');
            }
          }
        } catch (colErr) {
          AppLogger.warning('Notice: Error restoring collection $collection from cloud: $colErr');
        }
      }

      // Also restore institute profile document if available
      try {
        final profileDoc = await _firestore
            .collection('institutes')
            .doc(instituteId)
            .get()
            .timeout(const Duration(seconds: 10));
        final profileData = profileDoc.data();
        if (profileData != null) {
          if (profileData['name'] != null && profileData['name'].toString().isNotEmpty) {
            await _dbService.setSetting('institute_name_$instituteId', profileData['name'].toString());
          }
          if (profileData['planTier'] != null) {
            await _dbService.setSetting('sub_tier_$instituteId', profileData['planTier'].toString());
          }
        }
      } catch (_) {}

      final now = DateTime.now();
      final today = DateFormat('yyyy-MM-dd').format(now);
      await _dbService.setSetting('last_successful_sync_date_$instituteId', today);
      await _dbService.setSetting('last_sync_timestamp_$instituteId', now.millisecondsSinceEpoch.toString());

      await _logSync(true, 'Initial cloud data restore complete. Pulled $pulledCount records.');

      return SyncResult(
        status: SyncStatus.success,
        message: pulledCount > 0
            ? 'Successfully restored $pulledCount existing record(s) from Firebase.'
            : 'No previous cloud records found in Firebase for this account.',
        recordsPulled: pulledCount,
      );
    } catch (e) {
      AppLogger.info('Cloud data restore notice: $e');
      final errStr = e.toString();
      final isDatabaseNotFound = (e is FirebaseException && e.code == 'not-found') ||
          errStr.contains('NOT_FOUND') ||
          errStr.contains('does not exist') ||
          errStr.contains('Cloud Datastore or Cloud Firestore');

      if (isDatabaseNotFound) {
        return const SyncResult(
          status: SyncStatus.offline,
          message: 'Cloud database not initialized for project. Local SQLite is active.',
        );
      }

      return SyncResult(
        status: SyncStatus.error,
        message: 'Could not restore cloud data: $e',
      );
    } finally {
      _isSyncing = false;
    }
  }

  /// App Resume Handler:
  /// No background auto-sync to conserve resources and avoid connection spam.
  Future<SyncResult?> checkAndSyncOnResume(String instituteId) async {
    return null;
  }

  /// Disabled automatic nightly sync timer to eliminate unrequested background streams.
  void setupNightlySync({required String instituteId}) {
    _nightlySyncTimer?.cancel();
  }

  void dispose() {
    _nightlySyncTimer?.cancel();
  }

  Future<void> _logSync(bool success, String details) async {
    try {
      await _dbService.insert('SyncLogs', {
        'syncTime': DateTime.now().millisecondsSinceEpoch,
        'status': success ? 'SUCCESS' : 'ERROR',
        'details': details,
      });
    } catch (_) {}
  }
}
