import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:intl/intl.dart';
import '../database/sqlite_service.dart';
import '../core/subscription/subscription_service.dart';
import '../core/subscription/subscription_model.dart';
import '../core/security/app_logger.dart';
import '../providers/notifications_provider.dart';

enum SyncStatus { success, partial, alreadyUpToDate, offline, error }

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
  final bool isQuotaExceeded;

  const SyncResult({
    required this.status,
    required this.message,
    this.recordsPushed = 0,
    this.recordsPulled = 0,
    this.tableOutcomes = const {},
    this.tombstonesSuccess = true,
    this.tombstoneError,
    this.isQuotaExceeded = false,
  });

  bool get isSuccess =>
      status == SyncStatus.success || status == SyncStatus.alreadyUpToDate;
  bool get hasFailures =>
      status == SyncStatus.error || status == SyncStatus.partial;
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
  FirebaseFirestore get _firestore =>
      _customFirestore ?? FirebaseFirestore.instance;

  @visibleForTesting
  void setDependenciesForTesting({
    FirebaseFirestore? firestore,
    SQLiteService? dbService,
    bool bypassAuthForTesting = false,
    bool enforceQuotaInTesting = false,
  }) {
    _customFirestore = firestore;
    _customDb = dbService;
    _bypassAuthForTesting = bypassAuthForTesting;
  }

  static const List<String> _syncedSettingsKeys = [
    'staff_directory',
    'institute_timetable',
    'institute_holidays',
  ];

  /// JSON fields that need encoding/decoding between Dart objects and SQLite TEXT storage.
  static const Map<String, List<String>> _jsonFieldsByTable = {
    'Homework': ['attachments'],
    'Notices': ['attachments', 'readBy'],
    'HomeworkSubmissions': ['attachmentPaths'],
    'StudyMaterials': ['attachmentPaths'],
    'Chapters': ['topics'],
    'Notifications': ['readBy'],
  };

  /// Encodes JSON array/map fields to TEXT for SQLite storage when pushing to Firestore.
  Map<String, dynamic> _encodeJsonFieldsForRemote(String table, Map<String, dynamic> data) {
    final jsonFields = _jsonFieldsByTable[table];
    if (jsonFields == null) return data;
    final result = Map<String, dynamic>.from(data);
    for (final field in jsonFields) {
      if (result[field] != null) {
        if (result[field] is List || result[field] is Map) {
          result[field] = jsonEncode(result[field]);
        }
      }
    }
    return result;
  }

  /// Decodes TEXT JSON fields from SQLite to Dart List/Map when pulling from Firestore.
  Map<String, dynamic> _decodeJsonFieldsFromRemote(String table, Map<String, dynamic> data) {
    final jsonFields = _jsonFieldsByTable[table];
    if (jsonFields == null) return data;
    final result = Map<String, dynamic>.from(data);
    for (final field in jsonFields) {
      if (result[field] is String) {
        final str = result[field] as String;
        if (str.trim().isNotEmpty) {
          try {
            result[field] = jsonDecode(str);
          } catch (_) {
            // Leave as string if not valid JSON
          }
        } else {
          // Empty string -> empty list/map based on field name
          result[field] = field.contains('readBy') ? <String, dynamic>{} : <String>[];
        }
      }
    }
    return result;
  }

  Future<bool> _hasDirtySettings(String instituteId) async {
    for (final baseKey in _syncedSettingsKeys) {
      final dirty = await _dbService.getSetting(
        '${baseKey}_dirty_$instituteId',
      );
      if (dirty == '1') return true;
    }
    return false;
  }

  Future<void> _pushSyncedSettings(String instituteId) async {
    for (final baseKey in _syncedSettingsKeys) {
      try {
        final dirty = await _dbService.getSetting(
          '${baseKey}_dirty_$instituteId',
        );
        if (dirty != '1') continue;
        final scopedKey = '${baseKey}_$instituteId';
        final val =
            await _dbService.getSetting(scopedKey) ??
            await _dbService.getSetting(baseKey);
        if (val == null) continue;
        final tsStr = await _dbService.getSetting(
          '${baseKey}_${instituteId}_lastModified',
        );
        final localTs =
            int.tryParse(tsStr ?? '') ?? DateTime.now().millisecondsSinceEpoch;
        await _firestore
            .collection('institutes')
            .doc(instituteId)
            .collection('settings')
            .doc(baseKey)
            .set({
              'value': val,
              'lastModified': localTs,
              'instituteId': instituteId,
            }, SetOptions(merge: true));
        await _dbService.setSetting('${baseKey}_dirty_$instituteId', '0');
      } catch (e) {
        AppLogger.warning(
          'Notice pushing setting $baseKey for $instituteId: $e',
        );
      }
    }

    // Also push Timetable and Holidays as subcollections (timetables/{id}, holidays/{id})
    // for new installations while keeping Settings for backward compatibility.
    await _pushTimetableSubcollection(instituteId);
    await _pushHolidaysSubcollection(instituteId);
  }

  Future<void> _pullSyncedSettings(String instituteId) async {
    for (final baseKey in _syncedSettingsKeys) {
      try {
        final doc = await _firestore
            .collection('institutes')
            .doc(instituteId)
            .collection('settings')
            .doc(baseKey)
            .get();
        if (!doc.exists) continue;
        final data = doc.data();
        if (data == null || data['value'] == null) continue;
        final remoteVal = data['value'].toString();
        final rawTs = data['lastModified'] ?? data['lastUpdated'];
        final remoteTs = rawTs is Timestamp
            ? rawTs.millisecondsSinceEpoch
            : (rawTs is num ? rawTs.toInt() : 0);
        final isDirty =
            (await _dbService.getSetting('${baseKey}_dirty_$instituteId')) ==
            '1';
        final localTsStr = await _dbService.getSetting(
          '${baseKey}_${instituteId}_lastModified',
        );
        final localTs = int.tryParse(localTsStr ?? '0') ?? 0;
        if (!isDirty || remoteTs > localTs) {
          await _dbService.setSetting('${baseKey}_$instituteId', remoteVal);
          await _dbService.setSetting(
            '${baseKey}_${instituteId}_lastModified',
            remoteTs.toString(),
          );
          await _dbService.setSetting('${baseKey}_dirty_$instituteId', '0');
        }
      } catch (e) {
        AppLogger.warning(
          'Notice pulling setting $baseKey for $instituteId: $e',
        );
      }
    }

    // Also pull Timetable and Holidays from subcollections (timetables/{id}, holidays/{id})
    // with fallback to Settings for backward compatibility.
    await _pullTimetableSubcollection(instituteId);
    await _pullHolidaysSubcollection(instituteId);
  }

  /// Pushes local Timetable to Firestore subcollection timetables/{id}
  Future<void> _pushTimetableSubcollection(String instituteId) async {
    try {
      final dirty = await _dbService.getSetting('institute_timetable_dirty_$instituteId');
      if (dirty != '1') return;
      
      final scopedKey = 'institute_timetable_$instituteId';
      final val = await _dbService.getSetting(scopedKey) ?? await _dbService.getSetting('institute_timetable');
      if (val == null) return;
      
      final tsStr = await _dbService.getSetting('institute_timetable_${instituteId}_lastModified');
      final localTs = int.tryParse(tsStr ?? '') ?? DateTime.now().millisecondsSinceEpoch;
      
      // Parse the timetable JSON to push individual entries
      Map<String, dynamic> timetableData;
      try {
        timetableData = jsonDecode(val) as Map<String, dynamic>;
      } catch (_) {
        return;
      }
      
      // Push each timetable entry as a document in timetables subcollection
      final batch = _firestore.batch();
      for (final entry in timetableData.entries) {
        final docRef = _firestore
            .collection('institutes')
            .doc(instituteId)
            .collection('timetables')
            .doc(entry.key);
        batch.set(docRef, {
          'id': entry.key,
          'data': entry.value,
          'lastModified': localTs,
          'instituteId': instituteId,
        }, SetOptions(merge: true));
      }
      await batch.commit();
      
      // Also keep Settings for backward compatibility
      await _firestore
          .collection('institutes')
          .doc(instituteId)
          .collection('settings')
          .doc('institute_timetable')
          .set({
            'value': val,
            'lastModified': localTs,
            'instituteId': instituteId,
          }, SetOptions(merge: true));
      
      await _dbService.setSetting('institute_timetable_dirty_$instituteId', '0');
    } catch (e) {
      AppLogger.warning('Notice pushing timetable subcollection for $instituteId: $e');
    }
  }

  /// Pulls Timetable from Firestore subcollection timetables/{id} with fallback to Settings
  Future<void> _pullTimetableSubcollection(String instituteId) async {
    try {
      // Try subcollection first (new format)
      final querySnapshot = await _firestore
          .collection('institutes')
          .doc(instituteId)
          .collection('timetables')
          .get();
      
      Map<String, dynamic> mergedTimetable = {};
      int latestTs = 0;
      
      if (querySnapshot.docs.isNotEmpty) {
        for (final doc in querySnapshot.docs) {
          final data = doc.data();
          if (data['data'] != null) {
            mergedTimetable[doc.id] = data['data'];
          }
          final ts = (data['lastModified'] as num?)?.toInt() ?? 0;
          if (ts > latestTs) latestTs = ts;
        }
      } else {
        // Fallback to Settings (legacy format)
        final doc = await _firestore
            .collection('institutes')
            .doc(instituteId)
            .collection('settings')
            .doc('institute_timetable')
            .get();
        if (doc.exists && doc.data()?['value'] != null) {
          final remoteVal = doc.data()!['value'].toString();
          try {
            mergedTimetable = jsonDecode(remoteVal) as Map<String, dynamic>;
          } catch (_) {}
          final rawTs = doc.data()!['lastModified'] ?? doc.data()!['lastUpdated'];
          latestTs = rawTs is Timestamp
              ? rawTs.millisecondsSinceEpoch
              : (rawTs is num ? rawTs.toInt() : 0);
        }
      }
      
      if (mergedTimetable.isNotEmpty) {
        final isDirty = (await _dbService.getSetting('institute_timetable_dirty_$instituteId')) == '1';
        final localTsStr = await _dbService.getSetting('institute_timetable_${instituteId}_lastModified');
        final localTs = int.tryParse(localTsStr ?? '0') ?? 0;
        
        if (!isDirty || latestTs > localTs) {
          await _dbService.setSetting('institute_timetable_$instituteId', jsonEncode(mergedTimetable));
          await _dbService.setSetting('institute_timetable_${instituteId}_lastModified', latestTs.toString());
          await _dbService.setSetting('institute_timetable_dirty_$instituteId', '0');
        }
      }
    } catch (e) {
      AppLogger.warning('Notice pulling timetable subcollection for $instituteId: $e');
    }
  }

  /// Pushes local Holidays to Firestore subcollection holidays/{id}
  Future<void> _pushHolidaysSubcollection(String instituteId) async {
    try {
      final dirty = await _dbService.getSetting('institute_holidays_dirty_$instituteId');
      if (dirty != '1') return;
      
      final scopedKey = 'institute_holidays_$instituteId';
      final val = await _dbService.getSetting(scopedKey) ?? await _dbService.getSetting('institute_holidays');
      if (val == null) return;
      
      final tsStr = await _dbService.getSetting('institute_holidays_${instituteId}_lastModified');
      final localTs = int.tryParse(tsStr ?? '') ?? DateTime.now().millisecondsSinceEpoch;
      
      // Parse the holidays JSON to push individual entries
      List<dynamic> holidaysList;
      try {
        holidaysList = jsonDecode(val) as List<dynamic>;
      } catch (_) {
        return;
      }
      
      // Push each holiday as a document in holidays subcollection
      final batch = _firestore.batch();
      for (final holiday in holidaysList) {
        if (holiday is Map) {
          final holidayMap = Map<String, dynamic>.from(holiday);
          final holidayId = holidayMap['id']?.toString() ?? 'holiday_${DateTime.now().millisecondsSinceEpoch}';
          final docRef = _firestore
              .collection('institutes')
              .doc(instituteId)
              .collection('holidays')
              .doc(holidayId);
          batch.set(docRef, {
            ...holidayMap,
            'id': holidayId,
            'lastModified': localTs,
            'instituteId': instituteId,
          }, SetOptions(merge: true));
        }
      }
      await batch.commit();
      
      // Also keep Settings for backward compatibility
      await _firestore
          .collection('institutes')
          .doc(instituteId)
          .collection('settings')
          .doc('institute_holidays')
          .set({
            'value': val,
            'lastModified': localTs,
            'instituteId': instituteId,
          }, SetOptions(merge: true));
      
      await _dbService.setSetting('institute_holidays_dirty_$instituteId', '0');
    } catch (e) {
      AppLogger.warning('Notice pushing holidays subcollection for $instituteId: $e');
    }
  }

  /// Pulls Holidays from Firestore subcollection holidays/{id} with fallback to Settings
  Future<void> _pullHolidaysSubcollection(String instituteId) async {
    try {
      // Try subcollection first (new format)
      final querySnapshot = await _firestore
          .collection('institutes')
          .doc(instituteId)
          .collection('holidays')
          .get();
      
      List<dynamic> mergedHolidays = [];
      int latestTs = 0;
      
      if (querySnapshot.docs.isNotEmpty) {
        for (final doc in querySnapshot.docs) {
          final data = doc.data();
          final holidayData = Map<String, dynamic>.from(data);
          holidayData.remove('lastModified');
          holidayData.remove('instituteId');
          mergedHolidays.add(holidayData);
          final ts = (data['lastModified'] as num?)?.toInt() ?? 0;
          if (ts > latestTs) latestTs = ts;
        }
      } else {
        // Fallback to Settings (legacy format)
        final doc = await _firestore
            .collection('institutes')
            .doc(instituteId)
            .collection('settings')
            .doc('institute_holidays')
            .get();
        if (doc.exists && doc.data()?['value'] != null) {
          final remoteVal = doc.data()!['value'].toString();
          try {
            mergedHolidays = jsonDecode(remoteVal) as List<dynamic>;
          } catch (_) {}
          final rawTs = doc.data()!['lastModified'] ?? doc.data()!['lastUpdated'];
          latestTs = rawTs is Timestamp
              ? rawTs.millisecondsSinceEpoch
              : (rawTs is num ? rawTs.toInt() : 0);
        }
      }
      
      if (mergedHolidays.isNotEmpty) {
        final isDirty = (await _dbService.getSetting('institute_holidays_dirty_$instituteId')) == '1';
        final localTsStr = await _dbService.getSetting('institute_holidays_${instituteId}_lastModified');
        final localTs = int.tryParse(localTsStr ?? '0') ?? 0;
        
        if (!isDirty || latestTs > localTs) {
          await _dbService.setSetting('institute_holidays_$instituteId', jsonEncode(mergedHolidays));
          await _dbService.setSetting('institute_holidays_${instituteId}_lastModified', latestTs.toString());
          await _dbService.setSetting('institute_holidays_dirty_$instituteId', '0');
        }
      }
    } catch (e) {
      AppLogger.warning('Notice pulling holidays subcollection for $instituteId: $e');
    }
  }

  static const String autoBackupSettingKey = 'auto_cloud_backup_enabled';

  bool _isSyncing = false;
  Timer? _nightlySyncTimer;
  Timer? _autoBackupDebounceTimer;
  StreamSubscription<String>? _localDataSub;
  String? _autoBackupInstituteId;
  void Function(SyncResult result)? _onAutoSyncCompleted;
  Duration _autoBackupDebounce = const Duration(seconds: 6);

  // Real-time Firestore incoming sync state
  final StreamController<Set<String>> _remoteDataChangedController =
      StreamController<Set<String>>.broadcast();
  Stream<Set<String>> get onRemoteDataChanged =>
      _remoteDataChangedController.stream;

  final StreamController<String> _entitlementChangedController =
      StreamController<String>.broadcast();
  Stream<String> get onEntitlementChanged =>
      _entitlementChangedController.stream;

  final List<StreamSubscription<QuerySnapshot<Map<String, dynamic>>>>
      _realtimeCollectionSubs = [];
  final List<StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>>
      _realtimeSettingsSubs = [];
  String? _realtimeInstituteId;
  Timer? _realtimeEmitTimer;
  Timer? _realtimeReconnectTimer;
  int _realtimeReconnectAttempts = 0;
  final Set<String> _pendingChangedTables = {};
  Future<void> _realtimeWriteChain = Future.value();

  bool get isRealtimeListening =>
      _realtimeInstituteId != null && _realtimeCollectionSubs.isNotEmpty;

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
    {
      'table': 'AttendanceRecords',
      'collection': 'attendanceRecords',
      'pk': 'id',
    },
    {'table': 'Homework', 'collection': 'homeworks', 'pk': 'id'},
    {
      'table': 'HomeworkSubmissions',
      'collection': 'homeworkSubmissions',
      'pk': 'id',
    },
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
        sanitized[entry.key] =
            (entry.value as Timestamp).millisecondsSinceEpoch;
      }
    }
    final lm = sanitized['lastModified'];
    if (lm == null || (lm is num && lm <= 0)) {
      final updatedAt = sanitized['updatedAt'];
      if (updatedAt is num && updatedAt > 0) {
        sanitized['lastModified'] = updatedAt.toInt();
      } else if (updatedAt is String && updatedAt.trim().isNotEmpty) {
        final parsed = DateTime.tryParse(updatedAt.trim());
        if (parsed != null) {
          sanitized['lastModified'] = parsed.millisecondsSinceEpoch;
        }
      }
    }
    return sanitized;
  }

  /// Checks if daily sync can be skipped:
  /// True ONLY if last successful sync was performed today AND zero unsynced records exist.
  Future<bool> shouldSkipDailySync(String instituteId) async {
    final today = DateFormat('yyyy-MM-dd').format(DateTime.now());
    final lastSyncDate = await _dbService.getSetting(
      'last_successful_sync_date_$instituteId',
    );
    final unsyncedCount = await _dbService.getUnsyncedCountAllTables(
      allSyncableTables,
      instituteId: instituteId,
    );
    final dirtySettings = await _hasDirtySettings(instituteId);

    if (lastSyncDate == today && unsyncedCount == 0 && !dirtySettings) {
      return true;
    }
    return false;
  }

  /// Full bidirectional synchronization entry point.
  /// Set [force] to true to bypass daily sync skip check.
  Future<SyncResult> performSync(
    String instituteId, {
    bool force = false,
  }) async {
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
        AppLogger.info(
          'Daily sync skipped: Already synced today with 0 pending local changes.',
        );
        return const SyncResult(
          status: SyncStatus.alreadyUpToDate,
          message: 'Already up to date. No pending changes.',
        );
      }
    }

    // Auth check: verify valid Firebase session before attempting remote network calls
    if (!_bypassAuthForTesting) {
      final currentUser =
          Firebase.apps.isNotEmpty ? FirebaseAuth.instance.currentUser : null;
      if (currentUser == null) {
        AppLogger.info(
          'Sync notice: No active Firebase Auth session. Local SQLite is active.',
        );
        return const SyncResult(
          status: SyncStatus.offline,
          message:
              'Cloud sync requires an active login session. Changes saved locally in SQLite.',
        );
      }
    }

    // Entitlement check: Cloud sync requires active subscription or trial
    final sub = SubscriptionService.instance.current;
    if (!sub.canAccess(FeatureKey.cloudSync)) {
      AppLogger.info(
        'Sync notice: Cloud sync is disabled (unsubscribed / expired). SQLite local storage is active.',
      );
      return const SyncResult(
        status: SyncStatus.offline,
        message:
            'Cloud sync requires an active subscription or 7-day trial. Local changes remain safely in SQLite.',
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

    try {
      // Pre-flight check to verify Firestore connectivity before attempting batch writes
      try {
        await _firestore
            .collection('institutes')
            .doc(instituteId)
            .get();
      } catch (probeError) {
        AppLogger.info(
          'Cloud probe notice (Firestore unreachable, operating in local mode): $probeError',
        );
        final err = probeError.toString();
        final isNotFound =
            err.contains('NOT_FOUND') ||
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
              final chunk = unsynced.sublist(
                i,
                (i + 400 > unsynced.length) ? unsynced.length : i + 400,
              );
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
                dataToPush['lastModified'] =
                    row['lastModified'] ??
                    DateTime.now().millisecondsSinceEpoch;

                // Encode JSON array/map fields for Firestore (which stores arrays/maps natively)
                final encodedData = _encodeJsonFieldsForRemote(table, dataToPush);

                batch.set(docRef, encodedData, SetOptions(merge: true));
              }

              await batch.commit();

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
          AppLogger.error(
            'Sync failure: Table $table failed to push to cloud: $tablePushErr',
          );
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
              (i + 400 > deletedRecords.length)
                  ? deletedRecords.length
                  : i + 400,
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

            await deleteBatch.commit();

            // Delete ONLY the successfully committed chunk of tombstones from SQLite
            final db = await _dbService.database;
            if (processedIds.isNotEmpty) {
              final placeholders = List.filled(
                processedIds.length,
                '?',
              ).join(',');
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
        AppLogger.error(
          'Sync failure: Failed to commit tombstone deletion batch: $delErr',
        );
      }

      // -------------------------------------------------------------
      // PHASE 2: DOWNLOAD REMOTE CHANGES FROM FIRESTORE TO SQLITE
      // -------------------------------------------------------------
      final lastSyncTsStr = await _dbService.getSetting(
        'last_sync_timestamp_$instituteId',
      );
      final lastSyncTs = int.tryParse(lastSyncTsStr ?? '0') ?? 0;
      final remoteDeletedKeys = <String>{};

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
            query = query.where(
              'lastModified',
              isGreaterThanOrEqualTo: lastSyncTs,
            );
          }

          final querySnapshot = await query.get();

          for (final doc in querySnapshot.docs) {
            try {
              final rawData = doc.data() as Map<String, dynamic>?;
              if (rawData == null) continue;

              final data = _sanitizeRemoteData(rawData);

              // If remote marks document as deleted, check for conflicts before removing locally
              if (data['isDeleted'] == true) {
                final remoteDeletedAt =
                    (data['lastModified'] as num?)?.toInt() ??
                    (data['deletedAt'] as num?)?.toInt() ??
                    0;
                final existing = await _dbService.queryAll(
                  table,
                  where: '$pk = ?',
                  whereArgs: [doc.id],
                );
                if (existing.isNotEmpty) {
                  final localRow = existing.first;
                  final localStatus =
                      (localRow['syncStatus'] as num?)?.toInt() ?? 0;
                  final localModified =
                      (localRow['lastModified'] as num?)?.toInt() ?? 0;
                  if (localStatus == 0 && localModified > remoteDeletedAt) {
                    // Local edit happened strictly AFTER remote deletion: local edit wins
                    AppLogger.info(
                      'Conflict: Local edit on ${doc.id} in $table is newer than remote deletion ($localModified > $remoteDeletedAt). Preserving local edit.',
                    );
                    continue;
                  }
                }
                await _dbService.delete(table, pk, doc.id);
                remoteDeletedKeys.add('$table:${doc.id}');
                pulledCount++;
                tablePulled++;
                continue;
              }

              // Do not insert child records whose parent was tombstoned remotely in this sync
              if ((table == 'HomeworkSubmissions' &&
                      remoteDeletedKeys.contains(
                        'Homework:${data['homeworkId']}',
                      )) ||
                  ((table == 'FeePayments' ||
                          table == 'AttendanceRecords' ||
                          table == 'HomeworkSubmissions') &&
                      remoteDeletedKeys.contains(
                        'Students:${data['studentId']}',
                      ))) {
                continue;
              }

              // Safety check: if this record is currently pending local deletion, do not resurrect
              final pendingLocalDel = await _dbService.queryAll(
                'DeletedRecords',
                where: 'tableName = ? AND recordId = ? AND instituteId = ?',
                whereArgs: [table, doc.id, instituteId],
              );
              if (pendingLocalDel.isNotEmpty) {
                AppLogger.info(
                  'Skipping resurrect of $table record ${doc.id} due to pending local deletion.',
                );
                continue;
              }

              if (table == 'Notifications' &&
                  await NotificationsNotifier.isClearedLocally(
                    instituteId,
                    doc.id,
                  )) {
                continue;
              }

              // Ensure doc ID is present in data map
              data[pk] = doc.id;
              data['instituteId'] = instituteId;

              // Decode JSON array/map fields from Firestore (native arrays/maps) for SQLite TEXT storage
              final decodedData = _decodeJsonFieldsFromRemote(table, data);

              // Insert or update safely with timestamp conflict resolution
              await _dbService.insertOrUpdateFromRemote(table, decodedData, pk);
              pulledCount++;
              tablePulled++;
            } catch (docErr) {
              AppLogger.warning(
                'Notice: Error updating local record ${doc.id} in $table: $docErr',
              );
            }
          }
        } catch (colErr) {
          pullSuccess = false;
          hasAnyPullFailure = true;
          pullError = colErr.toString();
          AppLogger.error(
            'Sync failure: Failed to download collection $collection: $colErr',
          );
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

      // Sync institute-scoped Settings documents (Staff Directory, Timetable, Holidays)
      await _pushSyncedSettings(instituteId);
      await _pullSyncedSettings(instituteId);

      // -------------------------------------------------------------
      // PHASE 3: RECORD SYNC STATE WITH CHECKPOINT INTEGRITY
      // -------------------------------------------------------------
      final hasFailures =
          hasAnyPushFailure || !tombstonesSuccess || hasAnyPullFailure;

      if (!hasFailures) {
        // Advance checkpoint ONLY when all operations have completed successfully
        final now = DateTime.now();
        final today = DateFormat('yyyy-MM-dd').format(now);
        final syncEndTimeMs = now.millisecondsSinceEpoch;
        await _dbService.setSetting(
          'last_successful_sync_date_$instituteId',
          today,
        );
        await _dbService.setSetting(
          'last_sync_timestamp_$instituteId',
          syncEndTimeMs.toString(),
        );
        await _logSync(
          true,
          'Bidirectional sync complete: uploaded $pushedCount, downloaded $pulledCount.',
        );

        return SyncResult(
          status: SyncStatus.success,
          message:
              'Sync complete. (Uploaded: $pushedCount, Downloaded: $pulledCount)',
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
          failureDetails.write(
            ' Tables with errors: ${failedTables.join(', ')}.',
          );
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
      final isDatabaseNotFound =
          (e is FirebaseException && e.code == 'not-found') ||
          errStr.contains('NOT_FOUND') ||
          errStr.contains('does not exist') ||
          errStr.contains('Cloud Datastore or Cloud Firestore');
      final isNetworkError =
          errStr.contains('network') || errStr.contains('unavailable');

      if (isDatabaseNotFound) {
        return SyncResult(
          status: SyncStatus.offline,
          message:
              'Cloud database not initialized for project. Local SQLite storage is active and secure.',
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
      final currentUser =
          Firebase.apps.isNotEmpty ? FirebaseAuth.instance.currentUser : null;
      if (currentUser == null) {
        AppLogger.info(
          'Cloud restore skipped: No active Firebase Auth session. Operating in local mode.',
        );
        return const SyncResult(
          status: SyncStatus.offline,
          message: 'No active cloud session. Local database active.',
        );
      }
      // Retry pending trial & refresh authoritative subscription state before restoring
      await SubscriptionService.instance.checkAndRetryPendingTrial(instituteId);
      if (!SubscriptionService.instance.current.canAccess(
        FeatureKey.cloudSync,
      )) {
        await SubscriptionService.instance.fetchAndVerifyLicense(instituteId);
      }
      if (!SubscriptionService.instance.current.canAccess(
        FeatureKey.cloudSync,
      )) {
        return const SyncResult(
          status: SyncStatus.error,
          message:
              'Cloud restore requires an active subscription or 7-day trial.',
        );
      }
    }

    _isSyncing = true;
    AppLogger.info(
      'Fetching all existing data from cloud for institute: $instituteId',
    );
    await _dbService.ensureInstituteExists(instituteId);
    int pulledCount = 0;
    int permissionDeniedCount = 0;
    final collectionOutcomes = <String, TableSyncOutcome>{};
    final failedCollections = <String>[];
    final remoteDeletedKeys = <String>{};

    try {
      // Pre-flight check to verify Firestore connectivity
      try {
        await _firestore
            .collection('institutes')
            .doc(instituteId)
            .get();
      } catch (probeError) {
        AppLogger.info(
          'Cloud restore probe notice (Firestore unreachable, using local data): $probeError',
        );
        final err = probeError.toString();
        final isNotFound =
            err.contains('NOT_FOUND') ||
            err.contains('does not exist') ||
            err.contains('not-found');
        return SyncResult(
          status: SyncStatus.offline,
          message: isNotFound
              ? 'Firestore database (default) not provisioned in Firebase project. Local data active.'
              : 'Cloud database unreachable or offline. Local mode active.',
        );
      }

      // Process all collections; individual failures are caught per-collection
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
              .get();

          for (final doc in querySnapshot.docs) {
            try {
              final rawData = doc.data() as Map<String, dynamic>?;
              if (rawData == null) continue;
              if (rawData['isDeleted'] == true) {
                remoteDeletedKeys.add('$table:${doc.id}');
                await _dbService.delete(table, pk, doc.id);
                continue;
              }

              final data = _sanitizeRemoteData(rawData);
              if ((table == 'HomeworkSubmissions' &&
                      remoteDeletedKeys.contains(
                        'Homework:${data['homeworkId']}',
                      )) ||
                  ((table == 'FeePayments' ||
                          table == 'AttendanceRecords' ||
                          table == 'HomeworkSubmissions') &&
                      remoteDeletedKeys.contains(
                        'Students:${data['studentId']}',
                      ))) {
                continue;
              }

              data[pk] = doc.id;
              data['instituteId'] = instituteId;

              // Decode JSON array/map fields from Firestore (native arrays/maps) for SQLite TEXT storage
              final decodedData = _decodeJsonFieldsFromRemote(table, data);

              await _dbService.insertOrUpdateFromRemote(table, decodedData, pk);
              pulledCount++;
              colPulled++;
            } catch (docErr) {
              AppLogger.warning(
                'Notice: Error restoring doc ${doc.id} in $table: $docErr',
              );
            }
          }
        } catch (colErr) {
          colSuccess = false;
          colError = colErr.toString();
          failedCollections.add(collection);
          final errStr = colErr.toString();
          if (errStr.contains('permission-denied') ||
              errStr.contains('PERMISSION_DENIED')) {
            permissionDeniedCount++;
          }
          AppLogger.error(
            'Cloud restore failure: Collection $collection failed: $colErr',
          );
        }

        collectionOutcomes[table] = TableSyncOutcome(
          table: table,
          pullSuccess: colSuccess,
          pulledCount: colPulled,
          pullError: colError,
        );
      }

      // Always pull synced settings (staff directory, timetable, holidays) even if collections failed
      await _pullSyncedSettings(instituteId);

      // Also restore institute profile document if available
      try {
        final profileDoc = await _firestore
            .collection('institutes')
            .doc(instituteId)
            .get();
        final profileData = profileDoc.data();
        if (profileData != null) {
          if (profileData['name'] != null &&
              profileData['name'].toString().isNotEmpty) {
            await _dbService.setSetting(
              'institute_name_$instituteId',
              profileData['name'].toString(),
            );
          }
          if (profileData['planTier'] != null) {
            await _dbService.setSetting(
              'sub_tier_$instituteId',
              profileData['planTier'].toString(),
            );
          }
        }
      } catch (_) {}

      if (failedCollections.isNotEmpty) {
        // DO NOT advance checkpoints if ANY required collection failed!
        await _logSync(
          false,
          'Incomplete cloud restore: Collections ${failedCollections.join(', ')} failed.',
        );
        final isAllDenied = permissionDeniedCount == syncTableMappings.length;
        String deniedMessage =
            'Cloud access restricted. Verify you are logged into the institute account that owns these records and that your subscription is active.';
        if (isAllDenied && !_bypassAuthForTesting) {
          final currentUid = FirebaseAuth.instance.currentUser?.uid;
          if (currentUid != null && currentUid != instituteId) {
            deniedMessage =
                'Cloud access restricted: signed-in account does not match institute $instituteId.';
          } else if (!SubscriptionService.instance.current.canAccess(
            FeatureKey.cloudSync,
          )) {
            deniedMessage =
                'Cloud access restricted: an active Core/Smart subscription or 7-day trial is required to restore cloud records. Start your trial or upgrade in Settings, then retry restore.';
          }
        }
        return SyncResult(
          status: isAllDenied ? SyncStatus.error : SyncStatus.partial,
          message: isAllDenied
              ? deniedMessage
              : 'Cloud restore incomplete. Collections failed: ${failedCollections.join(', ')}. Checkpoint not advanced to permit retry.',
          recordsPulled: pulledCount,
          tableOutcomes: collectionOutcomes,
        );
      }

      // ONLY advance checkpoints when ALL 13 collections succeeded
      final now = DateTime.now();
      final today = DateFormat('yyyy-MM-dd').format(now);
      final restoreEndTimeMs = now.millisecondsSinceEpoch;
      await _dbService.setSetting(
        'last_successful_sync_date_$instituteId',
        today,
      );
      await _dbService.setSetting(
        'last_sync_timestamp_$instituteId',
        restoreEndTimeMs.toString(),
      );
      await _logSync(
        true,
        'Initial cloud data restore complete. Pulled $pulledCount records across all 13 collections.',
      );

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
      final isDatabaseNotFound =
          (e is FirebaseException && e.code == 'not-found') ||
          errStr.contains('NOT_FOUND') ||
          errStr.contains('does not exist') ||
          errStr.contains('Cloud Datastore or Cloud Firestore');

      if (isDatabaseNotFound) {
        return const SyncResult(
          status: SyncStatus.offline,
          message:
              'Cloud database not initialized for project. Local SQLite is active.',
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
    final unsynced = await _dbService.getUnsyncedCountAllTables(
      allSyncableTables,
      instituteId: instituteId,
    );
    final dirtySettings = await _hasDirtySettings(instituteId);
    if (unsynced > 0 || dirtySettings) {
      return await performSync(instituteId);
    }
    return null;
  }

  Future<bool> isAutoBackupEnabled() async {
    try {
      final raw = await _dbService.getSetting(autoBackupSettingKey);
      return raw == null || raw != 'false';
    } catch (_) {
      return true;
    }
  }

  Future<void> setAutoBackupEnabled(bool enabled) async {
    await _dbService.setSetting(
      autoBackupSettingKey,
      enabled ? 'true' : 'false',
    );
    if (!enabled) {
      _autoBackupDebounceTimer?.cancel();
      _autoBackupDebounceTimer = null;
    }
  }

  bool _canScheduleAutoBackup(String instituteId) {
    if (instituteId.isEmpty || instituteId.startsWith('mock-')) {
      return false;
    }
    if (_bypassAuthForTesting) return true;
    if (Firebase.apps.isEmpty) return false;
    return FirebaseAuth.instance.currentUser != null;
  }

  /// Subscribes to local SQLite mutations for [instituteId] and triggers a
  /// debounced automatic cloud backup when records change, while also starting
  /// incoming real-time Firestore listeners for [instituteId].
  void startAutoSyncListener(
    String instituteId, {
    void Function(SyncResult result)? onAutoSyncCompleted,
    Duration debounce = const Duration(seconds: 6),
  }) {
    _autoBackupInstituteId = instituteId;
    _onAutoSyncCompleted = onAutoSyncCompleted;
    _autoBackupDebounce = debounce;
    _localDataSub?.cancel();
    _localDataSub = _dbService.onLocalDataChanged.listen((_) {
      scheduleAutoBackup(instituteId);
    });
    startRealtimeListeners(instituteId);
  }

  void stopAutoSyncListener() {
    _localDataSub?.cancel();
    _localDataSub = null;
    _autoBackupDebounceTimer?.cancel();
    _autoBackupDebounceTimer = null;
    _autoBackupInstituteId = null;
    _onAutoSyncCompleted = null;
    unawaited(stopRealtimeListeners());
  }

  void _enqueueRealtimeChange(String tableName, Future<void> Function() task) {
    _realtimeWriteChain = _realtimeWriteChain.then((_) async {
      try {
        await task();
      } catch (e) {
        AppLogger.warning('Real-time sync write error for $tableName: $e');
      }
    });
  }

  void notifyTableChanged(String tableName) => _scheduleRemoteTablesEmit(tableName);

  void _scheduleRemoteTablesEmit(String tableName) {
    _pendingChangedTables.add(tableName);
    _realtimeEmitTimer?.cancel();
    _realtimeEmitTimer = Timer(const Duration(milliseconds: 120), () {
      if (_pendingChangedTables.isEmpty || _remoteDataChangedController.isClosed) {
        return;
      }
      final batch = Set<String>.from(_pendingChangedTables);
      _pendingChangedTables.clear();
      _remoteDataChangedController.add(batch);
    });
  }

  void _handleRealtimeListenerError(String instituteId, String scope, Object err) {
    AppLogger.warning('Firestore real-time listener error ($scope): $err');
    if (_realtimeInstituteId != instituteId) return;
    if (_realtimeReconnectAttempts >= 3) return;
    _realtimeReconnectTimer?.cancel();
    final delaySecs = 3 * (_realtimeReconnectAttempts + 1);
    _realtimeReconnectTimer = Timer(Duration(seconds: delaySecs), () {
      if (_realtimeInstituteId != instituteId) return;
      _realtimeReconnectAttempts++;
      final target = instituteId;
      stopRealtimeListeners().then((_) => startRealtimeListeners(target));
    });
  }

  /// Starts institute-scoped Firestore `.snapshots()` listeners for all 13 synced
  /// collections and 3 synced settings documents. Safe to call repeatedly.
  Future<void> startRealtimeListeners(String instituteId) async {
    if (!_canScheduleAutoBackup(instituteId)) return;
    if (_realtimeInstituteId == instituteId && _realtimeCollectionSubs.isNotEmpty) {
      return;
    }
    await stopRealtimeListeners();
    _realtimeInstituteId = instituteId;
    _realtimeReconnectAttempts = 0;

    final instDoc = _firestore.collection('institutes').doc(instituteId);

    for (final mapping in syncTableMappings) {
      final table = mapping['table']!;
      final collection = mapping['collection']!;
      final pk = mapping['pk']!;
      final sub = instDoc.collection(collection).snapshots().listen(
        (snapshot) {
          if (_realtimeInstituteId != instituteId) return;
          if (snapshot.docChanges.isEmpty) return;

          for (final change in snapshot.docChanges) {
            final doc = change.doc;
            _enqueueRealtimeChange(table, () async {
              if (_realtimeInstituteId != instituteId) return;
              if (change.type == DocumentChangeType.removed) {
                final tombstones = await _dbService
                    .queryAll(
                      'DeletedRecords',
                      where: 'tableName = ? AND recordId = ? AND instituteId = ?',
                      whereArgs: [table, doc.id, instituteId],
                    )
                    .catchError((_) => <Map<String, dynamic>>[]);
                if (tombstones.isNotEmpty) return;
                final removed = await _dbService.deleteFromRemote(table, pk, doc.id);
                if (removed) {
                  _scheduleRemoteTablesEmit(table);
                }
                return;
              }

              final raw = doc.data();
              if (raw == null || raw.isEmpty) {
                AppLogger.warning('Real-time sync skipped empty/malformed doc ${doc.id} in $collection');
                return;
              }
              if (table == 'Notifications') {
                final pendingDel = await _dbService
                    .queryAll(
                      'DeletedRecords',
                      where: 'tableName = ? AND recordId = ? AND instituteId = ?',
                      whereArgs: [table, doc.id, instituteId],
                    )
                    .catchError((_) => <Map<String, dynamic>>[]);
                if (pendingDel.isNotEmpty ||
                    await NotificationsNotifier.isClearedLocally(
                      instituteId,
                      doc.id,
                    )) {
                  return;
                }
              }
              final data = _sanitizeRemoteData(raw);
              data[pk] = data[pk] ?? doc.id;
              data['instituteId'] = instituteId;
              final decoded = _decodeJsonFieldsFromRemote(table, data);
              await _dbService.insertOrUpdateFromRemote(table, decoded, pk);
              _scheduleRemoteTablesEmit(table);
            });
          }
        },
        onError: (Object err) => _handleRealtimeListenerError(instituteId, collection, err),
      );
      _realtimeCollectionSubs.add(sub);
    }

    const settingsTableMap = {
      'staff_directory': 'Staff',
      'institute_timetable': 'Timetable',
      'institute_holidays': 'Holidays',
    };
    for (final entry in settingsTableMap.entries) {
      final baseKey = entry.key;
      final notifyKey = entry.value;
      final sub = instDoc.collection('settings').doc(baseKey).snapshots().listen(
        (doc) {
          if (_realtimeInstituteId != instituteId || !doc.exists) return;
          final data = doc.data();
          if (data == null || data['value'] == null) return;
          _enqueueRealtimeChange(notifyKey, () async {
            if (_realtimeInstituteId != instituteId) return;
            final dirty = await _dbService.getSetting('${baseKey}_dirty_$instituteId');
            if (dirty == '1') return;
            final rawVal = data['value'];
            final encodedVal = rawVal is String ? rawVal : jsonEncode(rawVal);
            final scopedKey = '${baseKey}_$instituteId';
            final existingVal = await _dbService.getSetting(scopedKey);
            if (existingVal == encodedVal) return;
            await _dbService.setSetting(scopedKey, encodedVal);
            await _dbService.setSetting('${baseKey}_legacy_owner', instituteId);
            _scheduleRemoteTablesEmit(notifyKey);
          });
        },
        onError: (Object err) => _handleRealtimeListenerError(instituteId, 'settings/$baseKey', err),
      );
      _realtimeSettingsSubs.add(sub);
    }

    // Real-time listeners for per-institute restrictions / status and global feature flags
    bool isFirstInstEvent = true;
    final instSub = instDoc.snapshots().listen(
      (doc) {
        if (_realtimeInstituteId != instituteId) return;
        if (isFirstInstEvent) {
          isFirstInstEvent = false;
          return;
        }
        if (!_entitlementChangedController.isClosed) {
          _entitlementChangedController.add(instituteId);
        }
      },
      onError: (Object err) => AppLogger.warning('Institute entitlement listener notice: $err'),
    );
    _realtimeSettingsSubs.add(instSub);

    bool isFirstFeaturesEvent = true;
    final featuresSub = _firestore.collection('system_config').doc('features').snapshots().listen(
      (doc) {
        if (_realtimeInstituteId != instituteId) return;
        if (isFirstFeaturesEvent) {
          isFirstFeaturesEvent = false;
          return;
        }
        if (!_entitlementChangedController.isClosed) {
          _entitlementChangedController.add(instituteId);
        }
      },
      onError: (Object err) => AppLogger.warning('Global features listener notice: $err'),
    );
    _realtimeSettingsSubs.add(featuresSub);

    bool isFirstPlansEvent = true;
    final plansSub = _firestore.collection('system_config').doc('plans').snapshots().listen(
      (doc) {
        if (_realtimeInstituteId != instituteId) return;
        if (isFirstPlansEvent) {
          isFirstPlansEvent = false;
          return;
        }
        if (!_entitlementChangedController.isClosed) {
          _entitlementChangedController.add(instituteId);
        }
      },
      onError: (Object err) => AppLogger.warning('Plan catalog listener notice: $err'),
    );
    _realtimeSettingsSubs.add(plansSub);
  }

  /// Cancels all active Firestore real-time listeners and pending emit/reconnect timers.
  Future<void> stopRealtimeListeners() async {
    _realtimeInstituteId = null;
    _realtimeEmitTimer?.cancel();
    _realtimeEmitTimer = null;
    _realtimeReconnectTimer?.cancel();
    _realtimeReconnectTimer = null;
    _pendingChangedTables.clear();
    for (final sub in _realtimeCollectionSubs) {
      await sub.cancel();
    }
    _realtimeCollectionSubs.clear();
    for (final sub in _realtimeSettingsSubs) {
      await sub.cancel();
    }
    _realtimeSettingsSubs.clear();
  }

  void scheduleAutoBackup([String? instituteIdOverride]) {
    final targetId = instituteIdOverride ?? _autoBackupInstituteId ?? '';
    if (!_canScheduleAutoBackup(targetId)) return;

    _autoBackupDebounceTimer?.cancel();
    _autoBackupDebounceTimer = Timer(_autoBackupDebounce, () {
      runAutoBackupNow(targetId);
    });
  }

  /// Executes an automatic background backup only when enabled,
  /// authenticated, covered by an active cloud-sync subscription,
  /// has actual pending local changes, and has remaining daily backup/restore quota.
  Future<SyncResult?> runAutoBackupNow(String instituteId) async {
    if (!_canScheduleAutoBackup(instituteId)) return null;
    if (_isSyncing) return null;
    if (!await isAutoBackupEnabled()) return null;
    final currentSub = SubscriptionService.instance.current;
    if (!currentSub.canAccess(FeatureKey.cloudSync)) {
      return null;
    }

    final unsyncedCount = await _dbService.getUnsyncedCountAllTables(
      allSyncableTables,
      instituteId: instituteId,
    );
    final dirtySettings = await _hasDirtySettings(instituteId);
    final deletedRows = await _dbService
        .queryAll('DeletedRecords', where: 'instituteId = ?', whereArgs: [instituteId])
        .catchError((_) => <Map<String, dynamic>>[]);
    if (unsyncedCount == 0 && !dirtySettings && deletedRows.isEmpty) {
      return null;
    }

    try {
      final result = await performSync(instituteId, force: true);
      _onAutoSyncCompleted?.call(result);
      return result;
    } catch (e) {
      AppLogger.info('Automatic background backup skipped: $e');
      return null;
    }
  }

  void setupNightlySync({required String instituteId}) {
    _nightlySyncTimer?.cancel();
  }

  void dispose() {
    _nightlySyncTimer?.cancel();
    stopAutoSyncListener();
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
