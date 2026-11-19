import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:intl/intl.dart';
import '../database/sqlite_service.dart';
import '../core/subscription/subscription_service.dart';
import '../core/subscription/subscription_model.dart';
import '../core/security/app_logger.dart';

enum SyncStatus {
  success,
  partial,
  alreadyUpToDate,
  offline,
  error,
}

/// Detailed outcome for a single table synchronization (push and pull).
class TableSyncOutcome {
  final String table;
  final bool pushSuccess;
  final int pushedCount;
  final String? pushError;
  final bool pullSuccess;
  final int pulledCount;
  final String? pullError;

  const TableSyncOutcome({
    required this.table,
    this.pushSuccess = true,
    this.pushedCount = 0,
    this.pushError,
    this.pullSuccess = true,
    this.pulledCount = 0,
    this.pullError,
  });

  bool get isSuccess => pushSuccess && pullSuccess;
}

class SyncResult {
  final SyncStatus status;
  final String message;
  final int recordsPushed;
  final int recordsPulled;
  final Map<String, TableSyncOutcome> tableOutcomes;
  final bool tombstonesSuccess;
  final String? tombstoneError;

  const SyncResult({
    required this.status,
    required this.message,
    this.recordsPushed = 0,
    this.recordsPulled = 0,
    this.tableOutcomes = const {},
    this.tombstonesSuccess = true,
    this.tombstoneError,
  });

  bool get isSuccess => status == SyncStatus.success || status == SyncStatus.alreadyUpToDate;
  bool get hasFailures => status == SyncStatus.error || status == SyncStatus.partial;
}

/// Bidirectional Synchronization Engine for RyuBreed Academia.
/// Handles:
/// 1. Pushing local SQLite changes (syncStatus = 0) to Firestore with per-table outcome tracking.
/// 2. Pulling remote Firestore updates into SQLite without creating re-sync loops (syncStatus = 1).
/// 3. Conflict resolution via lastModified timestamps.
/// 4. Safe tombstone batching below Firestore's 500-write limit.
/// 5. Daily sync skip logic (skips only if already synced today AND 0 pending changes).
/// 6. Independent trial retry execution decoupled from daily sync skips.
/// 7. Checkpoint protection: advancing sync timestamps only on complete success.
class SyncManager {
  static final SyncManager _instance = SyncManager._internal();
  factory SyncManager() => _instance;
  SyncManager._internal();

  SQLiteService? _customDb;
  FirebaseFirestore? _customFirestore;
  bool _bypassAuthForTesting = false;

  SQLiteService get _dbService => _customDb ?? SQLiteService();
  FirebaseFirestore get _firestore => _customFirestore ?? FirebaseFirestore.instance;

  @visibleForTesting
  void setDependenciesForTesting({
    FirebaseFirestore? firestore,
    SQLiteService? dbService,
    bool bypassAuthForTesting = false,
  }) {
    _customFirestore = firestore;
    _customDb = dbService;
    _bypassAuthForTesting = bypassAuthForTesting;
  }

  bool _isSyncing = false;
  Timer? _nightlySyncTimer;

  bool get isSyncing => _isSyncing;

  /// Backward-compatible alias for existing callers
  Future<void> syncLocalToFirebase(String instituteId) async {
    await performSync(instituteId);
  }

  static const List<Map<String, String>> syncTableMappings = [
    {'table': 'Batches', 'collection': 'batches', 'pk': 'id'},
    {'table': 'Students', 'collection': 'students', 'pk': 'id'},
    {'table': 'FeeStructures', 'collection': 'feeStructures', 'pk': 'id'},
    {'table': 'FeePayments', 'collection': 'feePayments', 'pk': 'id'},
    {'table': 'AttendanceRecords', 'collection': 'attendanceRecords', 'pk': 'id'},
    {'table': 'Homework', 'collection': 'homeworks', 'pk': 'id'},
    {'table': 'HomeworkSubmissions', 'collection': 'homeworkSubmissions', 'pk': 'id'},
    {'table': 'Tests', 'collection': 'tests', 'pk': 'id'},
    {'table': 'Notices', 'collection': 'notices', 'pk': 'id'},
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

    // 1. Auto-retry pending trial provisioning INDEPENDENTLY of daily sync skip path
    await SubscriptionService.instance.checkAndRetryPendingTrial(instituteId);

    // 2. Daily skip logic: skip only if synced today with 0 pending changes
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
    if (!_bypassAuthForTesting) {
      final currentUser = FirebaseAuth.instance.currentUser;
      if (currentUser == null) {
        AppLogger.info('Sync notice: No active Firebase Auth session. Local SQLite is active.');
        return const SyncResult(
          status: SyncStatus.offline,
          message: 'Cloud sync requires an active login session. Changes saved locally in SQLite.',
        );
      }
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
    await _dbService.ensureInstituteExists(instituteId);

    int pushedCount = 0;
    int pulledCount = 0;
    bool hasAnyPushFailure = false;
    bool hasAnyPullFailure = false;
    bool tombstonesSuccess = true;
    String? tombstoneError;
    final tableOutcomes = <String, TableSyncOutcome>{};
    final syncStartTimeMs = DateTime.now().millisecondsSinceEpoch;

    try {
      // Pre-flight check to verify Firestore connectivity before attempting batch writes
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

        bool pushSuccess = true;
        String? pushError;
        int tablePushed = 0;

        try {
          final unsynced = await _dbService.getUnsyncedRecords(table);
          if (unsynced.isNotEmpty) {
            // Process in batches of at most 400 to respect Firestore batch limits (max 500)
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

              // Mark chunk as synced in SQLite only upon successful batch commit
              for (final row in chunk) {
                final docId = row[pk]?.toString();
                if (docId != null) {
                  await _dbService.markAsSynced(table, pk, docId);
                  pushedCount++;
                  tablePushed++;
                }
              }
            }
          }
        } catch (tablePushErr) {
          pushSuccess = false;
          hasAnyPushFailure = true;
          pushError = tablePushErr.toString();
          AppLogger.error('Sync failure: Table $table failed to push to cloud: $tablePushErr');
        }

        tableOutcomes[table] = TableSyncOutcome(
          table: table,
          pushSuccess: pushSuccess,
          pushedCount: tablePushed,
          pushError: pushError,
        );
      }

      // Handle local deletions (tombstones) with safe batching below 500 writes
      try {
        final deletedRecords = await _dbService.queryAll(
          'DeletedRecords',
          where: 'instituteId = ?',
          whereArgs: [instituteId],
        );

        if (deletedRecords.isNotEmpty) {
          final nowMs = DateTime.now().millisecondsSinceEpoch;

          // Safe chunking below Firestore 500 limit: batches of at most 400
          for (var i = 0; i < deletedRecords.length; i += 400) {
            final chunk = deletedRecords.sublist(
              i,
              (i + 400 > deletedRecords.length) ? deletedRecords.length : i + 400,
            );
            final deleteBatch = _firestore.batch();
            final processedIds = <int>[];

            for (final del in chunk) {
              final rowId = del['id'] as int?;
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

              deleteBatch.set(docRef, {
                'isDeleted': true,
                'deletedAt': del['deletedAt'] ?? nowMs,
                'lastModified': del['deletedAt'] ?? nowMs,
                'instituteId': instituteId,
              }, SetOptions(merge: true));

              if (rowId != null) {
                processedIds.add(rowId);
              }
              pushedCount++;
            }

            await deleteBatch.commit().timeout(const Duration(seconds: 15));

            // Delete ONLY the successfully committed chunk of tombstones from SQLite
            final db = await _dbService.database;
            if (processedIds.isNotEmpty) {
              final placeholders = List.filled(processedIds.length, '?').join(',');
              await db.delete(
                'DeletedRecords',
                where: 'id IN ($placeholders)',
                whereArgs: processedIds,
              );
            }
          }
        }
      } catch (delErr) {
        tombstonesSuccess = false;
        tombstoneError = delErr.toString();
        AppLogger.error('Sync failure: Failed to commit tombstone deletion batch: $delErr');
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

        bool pullSuccess = true;
        String? pullError;
        int tablePulled = 0;

        try {
          Query query = _firestore
              .collection('institutes')
              .doc(instituteId)
              .collection(collection);

          // Prevent checkpoint gaps & timestamp collisions: query with isGreaterThanOrEqualTo
          if (lastSyncTs > 0) {
            query = query.where('lastModified', isGreaterThanOrEqualTo: lastSyncTs);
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
                    // Local edit happened strictly AFTER remote deletion: local edit wins
                    AppLogger.info('Conflict: Local edit on ${doc.id} in $table is newer than remote deletion ($localModified > $remoteDeletedAt). Preserving local edit.');
                    continue;
                  }
                }
                await _dbService.delete(table, pk, doc.id);
                pulledCount++;
                tablePulled++;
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

              // Insert or update safely with timestamp conflict resolution
              await _dbService.insertOrUpdateFromRemote(table, data, pk);
              pulledCount++;
              tablePulled++;
            } catch (docErr) {
              AppLogger.warning('Notice: Error updating local record ${doc.id} in $table: $docErr');
            }
          }
        } catch (colErr) {
          pullSuccess = false;
          hasAnyPullFailure = true;
          pullError = colErr.toString();
          AppLogger.error('Sync failure: Failed to download collection $collection: $colErr');
        }

        final existingOutcome = tableOutcomes[table];
        tableOutcomes[table] = TableSyncOutcome(
          table: table,
          pushSuccess: existingOutcome?.pushSuccess ?? true,
          pushedCount: existingOutcome?.pushedCount ?? 0,
          pushError: existingOutcome?.pushError,
          pullSuccess: pullSuccess,
          pulledCount: tablePulled,
          pullError: pullError,
        );
      }

      // -------------------------------------------------------------
      // PHASE 3: RECORD SYNC STATE WITH CHECKPOINT INTEGRITY
      // -------------------------------------------------------------
      final hasFailures = hasAnyPushFailure || !tombstonesSuccess || hasAnyPullFailure;

      if (!hasFailures) {
        // Advance checkpoint ONLY when all operations have completed successfully
        final now = DateTime.now();
        final today = DateFormat('yyyy-MM-dd').format(now);
        await _dbService.setSetting('last_successful_sync_date_$instituteId', today);
        await _dbService.setSetting('last_sync_timestamp_$instituteId', syncStartTimeMs.toString());
        await _logSync(true, 'Bidirectional sync complete: uploaded $pushedCount, downloaded $pulledCount.');

        return SyncResult(
          status: SyncStatus.success,
          message: 'Sync complete. (Uploaded: $pushedCount, Downloaded: $pulledCount)',
          recordsPushed: pushedCount,
          recordsPulled: pulledCount,
          tableOutcomes: tableOutcomes,
          tombstonesSuccess: tombstonesSuccess,
        );
      } else {
        // Incomplete / partial sync: DO NOT advance checkpoints so un-synced data remains retryable
        final failedTables = tableOutcomes.values
            .where((o) => !o.isSuccess)
            .map((o) => o.table)
            .toList();
        final failureDetails = StringBuffer('Sync partially failed.');
        if (failedTables.isNotEmpty) {
          failureDetails.write(' Tables with errors: ${failedTables.join(', ')}.');
        }
        if (!tombstonesSuccess) {
          failureDetails.write(' Tombstones failed: $tombstoneError.');
        }
        failureDetails.write(' Checkpoint not advanced to permit safe retry.');

        await _logSync(false, failureDetails.toString());

        return SyncResult(
          status: SyncStatus.partial,
          message: failureDetails.toString(),
          recordsPushed: pushedCount,
          recordsPulled: pulledCount,
          tableOutcomes: tableOutcomes,
          tombstonesSuccess: tombstonesSuccess,
          tombstoneError: tombstoneError,
        );
      }
    } catch (e) {
      AppLogger.error('Bidirectional Sync Critical Error: $e');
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
          tableOutcomes: tableOutcomes,
        );
      }

      if (isNetworkError) {
        return SyncResult(
          status: SyncStatus.offline,
          message: 'Offline mode: Changes saved locally. Sync when connected.',
          recordsPushed: pushedCount,
          recordsPulled: pulledCount,
          tableOutcomes: tableOutcomes,
        );
      }

      return SyncResult(
        status: SyncStatus.error,
        message: 'Sync failed: $e. Checkpoint not advanced.',
        recordsPushed: pushedCount,
        recordsPulled: pulledCount,
        tableOutcomes: tableOutcomes,
      );
    } finally {
      _isSyncing = false;
    }
  }

  /// Explicitly pulls all remote cloud data for the institute from Firebase into SQLite,
  /// tracking all 13 collection restore outcomes. Never advances checkpoints if any collection fails.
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

    if (!_bypassAuthForTesting) {
      final currentUser = FirebaseAuth.instance.currentUser;
      if (currentUser == null) {
        AppLogger.info('Cloud restore skipped: No active Firebase Auth session. Operating in local mode.');
        return const SyncResult(
          status: SyncStatus.offline,
          message: 'No active cloud session. Local database active.',
        );
      }
    }

    _isSyncing = true;
    AppLogger.info('Fetching all existing data from cloud for institute: $instituteId');
    await _dbService.ensureInstituteExists(instituteId);
    int pulledCount = 0;
    int permissionDeniedCount = 0;
    final collectionOutcomes = <String, TableSyncOutcome>{};
    final failedCollections = <String>[];
    final restoreStartTimeMs = DateTime.now().millisecondsSinceEpoch;

    try {
      // Pre-flight check to verify Firestore connectivity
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
        int colPulled = 0;
        bool colSuccess = true;
        String? colError;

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
              if (rawData == null || rawData['isDeleted'] == true) continue;

              final data = _sanitizeRemoteData(rawData);
              data[pk] = doc.id;
              data['instituteId'] = instituteId;
              await _dbService.insertOrUpdateFromRemote(table, data, pk);
              pulledCount++;
              colPulled++;
            } catch (docErr) {
              AppLogger.warning('Notice: Error restoring doc ${doc.id} in $table: $docErr');
            }
          }
        } catch (colErr) {
          colSuccess = false;
          colError = colErr.toString();
          failedCollections.add(collection);
          final errStr = colErr.toString();
          if (errStr.contains('permission-denied') || errStr.contains('PERMISSION_DENIED')) {
            permissionDeniedCount++;
          }
          AppLogger.error('Cloud restore failure: Collection $collection failed: $colErr');
        }

        collectionOutcomes[table] = TableSyncOutcome(
          table: table,
          pullSuccess: colSuccess,
          pulledCount: colPulled,
          pullError: colError,
        );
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

      if (failedCollections.isNotEmpty) {
        // DO NOT advance checkpoints if ANY required collection failed!
        await _logSync(false, 'Incomplete cloud restore: Collections ${failedCollections.join(', ')} failed.');
        final isAllDenied = permissionDeniedCount == syncTableMappings.length;
        return SyncResult(
          status: isAllDenied ? SyncStatus.error : SyncStatus.partial,
          message: isAllDenied
              ? 'Cloud access restricted. Verify you are logged into the institute account that owns these records and that your subscription is active.'
              : 'Cloud restore incomplete. Collections failed: ${failedCollections.join(', ')}. Checkpoint not advanced to permit retry.',
          recordsPulled: pulledCount,
          tableOutcomes: collectionOutcomes,
        );
      }

      // ONLY advance checkpoints when ALL 13 collections succeeded
      final now = DateTime.now();
      final today = DateFormat('yyyy-MM-dd').format(now);
      await _dbService.setSetting('last_successful_sync_date_$instituteId', today);
      await _dbService.setSetting('last_sync_timestamp_$instituteId', restoreStartTimeMs.toString());
      await _logSync(true, 'Initial cloud data restore complete. Pulled $pulledCount records across all 13 collections.');

      return SyncResult(
        status: SyncStatus.success,
        message: pulledCount > 0
            ? 'Successfully restored $pulledCount existing record(s) from Firebase across all 13 collections.'
            : 'No previous cloud records found in Firebase for this account.',
        recordsPulled: pulledCount,
        tableOutcomes: collectionOutcomes,
      );
    } catch (e) {
      AppLogger.error('Cloud data restore error: $e');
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
        message: 'Could not restore cloud data: $e. Checkpoint not advanced.',
        tableOutcomes: collectionOutcomes,
      );
    } finally {
      _isSyncing = false;
    }
  }

  /// App Resume Handler:
  /// Retries pending trial provisioning and triggers sync if unsynced records exist.
  Future<SyncResult?> checkAndSyncOnResume(String instituteId) async {
    if (instituteId.isEmpty) return null;
    await SubscriptionService.instance.checkAndRetryPendingTrial(instituteId);
    final unsynced = await _dbService.getUnsyncedCountAllTables(allSyncableTables);
    if (unsynced > 0) {
      return await performSync(instituteId);
    }
    return null;
  }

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
