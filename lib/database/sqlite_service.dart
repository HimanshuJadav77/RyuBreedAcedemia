import 'dart:async';
import 'package:sqflite/sqflite.dart';
import 'package:flutter/foundation.dart';
import 'platform/database_factory_provider.dart';

class SQLiteService {
  static final SQLiteService _instance = SQLiteService._internal();
  factory SQLiteService() => _instance;
  SQLiteService._internal();

  Database? _database;
  static bool _factoryInitialized = false;

  /// Ensures the platform database factory is assigned only once across the application lifecycle.
  static void ensureFactoryInitialized() {
    if (!_factoryInitialized) {
      final factory = getPlatformDatabaseFactory();
      if (factory != null) {
        databaseFactory = factory;
      }
      _factoryInitialized = true;
    }
  }

  Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDatabase();
    return _database!;
  }

  Future<Database> _initDatabase() async {
    ensureFactoryInitialized();
    final path = await getPlatformDatabasePath();

    return await openDatabase(
      path,
      version: 5,
      onCreate: _onCreate,
      onUpgrade: _onUpgrade,
      onOpen: _onOpen,
    );
  }

  Future<void> _onOpen(Database db) async {
    try {
      await db.execute('ALTER TABLE Homework ADD COLUMN attachments TEXT;');
    } catch (_) {}
    await _createIndexes(db);
  }

  Future<void> _createIndexes(Database db) async {
    try {
      await db.execute('CREATE INDEX IF NOT EXISTS idx_students_institute ON Students(instituteId);');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_students_batch ON Students(batch);');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_students_batch_roll ON Students(batch, rollNo);');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_batches_institute ON Batches(instituteId);');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_attendance_student_date ON AttendanceRecords(studentId, date);');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_attendance_batch_date ON AttendanceRecords(batch, date);');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_attendance_institute ON AttendanceRecords(instituteId);');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_fee_payments_student ON FeePayments(studentId);');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_fee_payments_student_date ON FeePayments(studentId, paymentDate);');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_fee_payments_status ON FeePayments(status);');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_fee_payments_institute ON FeePayments(instituteId);');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_homework_batch ON Homework(batch);');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_tests_batch ON Tests(batch);');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_notices_target ON Notices(target);');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_notices_institute ON Notices(instituteId);');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_notifications_institute ON Notifications(instituteId);');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_deleted_records_institute ON DeletedRecords(instituteId);');
    } catch (e) {
      debugPrint('Index creation notice: $e');
    }
  }


  Future<void> _onCreate(Database db, int version) async {
    debugPrint('Creating SQLite Database tables...');
    
    // Core settings table (e.g., active Institute, last sync time)
    await db.execute('''
      CREATE TABLE Settings (
        key TEXT PRIMARY KEY,
        value TEXT,
        lastUpdated INTEGER
      )
    ''');

    // Students Table
    await db.execute('''
      CREATE TABLE Students (
        id TEXT PRIMARY KEY,
        instituteId TEXT,
        studentId TEXT,
        name TEXT,
        batch TEXT,
        rollNo TEXT,
        phone TEXT,
        parentName TEXT,
        parentPhone TEXT,
        attendancePct REAL,
        feeDue REAL,
        feePaid REAL,
        status TEXT,
        admissionDate INTEGER,
        attendanceToday TEXT,
        avatarUrl TEXT,
        recentRank TEXT,
        syncStatus INTEGER DEFAULT 0,
        lastModified INTEGER
      )
    ''');

    // Batches Table
    await db.execute('''
      CREATE TABLE Batches (
        id TEXT PRIMARY KEY,
        instituteId TEXT,
        name TEXT,
        subject TEXT,
        time TEXT,
        room TEXT,
        capacity INTEGER,
        enrolled INTEGER,
        teacher TEXT,
        badgeColor INTEGER,
        syncStatus INTEGER DEFAULT 0,
        lastModified INTEGER
      )
    ''');

    // Add other tables (Homework, Tests, Notices, AttendanceRecords)
    await db.execute('''
      CREATE TABLE Homework (
        id TEXT PRIMARY KEY,
        instituteId TEXT,
        title TEXT,
        batch TEXT,
        subject TEXT,
        deadline TEXT,
        submitted INTEGER,
        total INTEGER,
        isCompleted INTEGER,
        attachments TEXT,
        syncStatus INTEGER DEFAULT 0,
        lastModified INTEGER
      )
    ''');
    
    await db.execute('''
      CREATE TABLE Tests (
        id TEXT PRIMARY KEY,
        instituteId TEXT,
        title TEXT,
        subject TEXT,
        batch TEXT,
        date TEXT,
        totalMarks INTEGER,
        avgScore REAL,
        topPerformer TEXT,
        status TEXT,
        syncStatus INTEGER DEFAULT 0,
        lastModified INTEGER
      )
    ''');

    await db.execute('''
      CREATE TABLE Notices (
        id TEXT PRIMARY KEY,
        instituteId TEXT,
        title TEXT,
        message TEXT,
        date TEXT,
        target TEXT,
        isUrgent INTEGER,
        type TEXT,
        attachments TEXT, -- JSON array
        scheduledAt INTEGER,
        isPublished INTEGER,
        readBy TEXT, -- JSON map studentId -> timestamp
        syncStatus INTEGER DEFAULT 0,
        lastModified INTEGER
      )
    ''');

    await db.execute('''
      CREATE TABLE FeeStructures (
        id TEXT PRIMARY KEY,
        instituteId TEXT,
        batchId TEXT,
        batchName TEXT,
        amount REAL,
        frequency TEXT,
        dueDay INTEGER,
        description TEXT,
        isActive INTEGER,
        syncStatus INTEGER DEFAULT 0,
        lastModified INTEGER
      )
    ''');

    await db.execute('''
      CREATE TABLE FeePayments (
        id TEXT PRIMARY KEY,
        instituteId TEXT,
        studentId TEXT,
        studentName TEXT,
        batch TEXT,
        amount REAL,
        paymentMethod TEXT,
        receiptNo TEXT,
        paymentDate INTEGER,
        notes TEXT,
        receiptUrl TEXT,
        status TEXT DEFAULT 'pending',
        gatewayTxnId TEXT,
        razorpayOrderId TEXT,
        razorpayPaymentId TEXT,
        syncStatus INTEGER DEFAULT 0,
        lastModified INTEGER
      )
    ''');

    await db.execute('''
      CREATE TABLE AttendanceRecords (
        id TEXT PRIMARY KEY,
        instituteId TEXT,
        studentId TEXT,
        studentName TEXT,
        batch TEXT,
        date TEXT,
        status TEXT,
        markedBy TEXT,
        markedAt INTEGER,
        syncStatus INTEGER DEFAULT 0,
        lastModified INTEGER
      )
    ''');

    // Homework Submissions Table
    await db.execute('''
      CREATE TABLE HomeworkSubmissions (
        id TEXT PRIMARY KEY,
        instituteId TEXT,
        homeworkId TEXT,
        studentId TEXT,
        studentName TEXT,
        batch TEXT,
        submittedAt INTEGER,
        attachmentPaths TEXT, -- JSON array
        status TEXT,
        marks REAL,
        feedback TEXT,
        gradedBy TEXT,
        gradedAt INTEGER,
        syncStatus INTEGER DEFAULT 0,
        lastModified INTEGER
      )
    ''');

    // Study Materials Table
    await db.execute('''
      CREATE TABLE StudyMaterials (
        id TEXT PRIMARY KEY,
        instituteId TEXT,
        title TEXT,
        batch TEXT,
        subject TEXT,
        chapter TEXT,
        topic TEXT,
        attachmentPaths TEXT, -- JSON array
        description TEXT,
        createdAt INTEGER,
        createdBy TEXT,
        isPublished INTEGER,
        syncStatus INTEGER DEFAULT 0,
        lastModified INTEGER
      )
    ''');

    // Chapters Table
    await db.execute('''
      CREATE TABLE Chapters (
        id TEXT PRIMARY KEY,
        instituteId TEXT,
        batch TEXT,
        subject TEXT,
        name TEXT,
        description TEXT,
        orderIndex INTEGER,
        topics TEXT, -- JSON array
        isCompleted INTEGER,
        completedAt INTEGER,
        syncStatus INTEGER DEFAULT 0,
        lastModified INTEGER
      )
    ''');

    // Lesson Plans Table
    await db.execute('''
      CREATE TABLE LessonPlans (
        id TEXT PRIMARY KEY,
        instituteId TEXT,
        batch TEXT,
        subject TEXT,
        chapter TEXT,
        topic TEXT,
        title TEXT,
        objectives TEXT,
        activities TEXT,
        resources TEXT,
        assessment TEXT,
        plannedDate INTEGER,
        durationMinutes INTEGER,
        status TEXT,
        createdBy TEXT,
        createdAt INTEGER,
        syncStatus INTEGER DEFAULT 0,
        lastModified INTEGER
      )
    ''');

    // Notifications Table
    await db.execute('''
      CREATE TABLE Notifications (
        id TEXT PRIMARY KEY,
        instituteId TEXT,
        title TEXT,
        message TEXT,
        type TEXT,
        target TEXT,
        scheduledAt INTEGER,
        isRead INTEGER,
        createdAt INTEGER,
        readBy TEXT, -- JSON map studentId -> timestamp
        syncStatus INTEGER DEFAULT 0,
        lastModified INTEGER
      )
    ''');

    await db.execute('''
      CREATE TABLE SyncLogs (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        syncTime INTEGER,
        status TEXT,
        details TEXT
      )
    ''');

    await db.execute('''
      CREATE TABLE DeletedRecords (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        tableName TEXT,
        recordId TEXT,
        instituteId TEXT,
        deletedAt INTEGER
      )
    ''');
  }

  Future<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    debugPrint('Upgrading SQLite Database from v$oldVersion to v$newVersion...');
    if (oldVersion < 2) {
      // Homework Submissions Table
      await db.execute('''
        CREATE TABLE HomeworkSubmissions (
          id TEXT PRIMARY KEY,
          instituteId TEXT,
          homeworkId TEXT,
          studentId TEXT,
          studentName TEXT,
          batch TEXT,
          submittedAt INTEGER,
          attachmentPaths TEXT,
          status TEXT,
          marks REAL,
          feedback TEXT,
          gradedBy TEXT,
          gradedAt INTEGER,
          syncStatus INTEGER DEFAULT 0,
          lastModified INTEGER
        )
      ''');

      // Study Materials Table
      await db.execute('''
        CREATE TABLE StudyMaterials (
          id TEXT PRIMARY KEY,
          instituteId TEXT,
          title TEXT,
          batch TEXT,
          subject TEXT,
          chapter TEXT,
          topic TEXT,
          attachmentPaths TEXT,
          description TEXT,
          createdAt INTEGER,
          createdBy TEXT,
          isPublished INTEGER,
          syncStatus INTEGER DEFAULT 0,
          lastModified INTEGER
        )
      ''');

      // Chapters Table
      await db.execute('''
        CREATE TABLE Chapters (
          id TEXT PRIMARY KEY,
          instituteId TEXT,
          batch TEXT,
          subject TEXT,
          name TEXT,
          description TEXT,
          orderIndex INTEGER,
          topics TEXT,
          isCompleted INTEGER,
          completedAt INTEGER,
          syncStatus INTEGER DEFAULT 0,
          lastModified INTEGER
        )
      ''');

      // Lesson Plans Table
      await db.execute('''
        CREATE TABLE LessonPlans (
          id TEXT PRIMARY KEY,
          instituteId TEXT,
          batch TEXT,
          subject TEXT,
          chapter TEXT,
          topic TEXT,
          title TEXT,
          objectives TEXT,
          activities TEXT,
          resources TEXT,
          assessment TEXT,
          plannedDate INTEGER,
          durationMinutes INTEGER,
          status TEXT,
          createdBy TEXT,
          createdAt INTEGER,
          syncStatus INTEGER DEFAULT 0,
          lastModified INTEGER
        )
      ''');
    }
    if (oldVersion < 3) {
      // Add new columns to FeePayments for Razorpay integration
      try {
        await db.execute("ALTER TABLE FeePayments ADD COLUMN status TEXT DEFAULT 'pending'");
      } catch (_) {}
      try {
        await db.execute("ALTER TABLE FeePayments ADD COLUMN gatewayTxnId TEXT");
      } catch (_) {}
      try {
        await db.execute("ALTER TABLE FeePayments ADD COLUMN razorpayOrderId TEXT");
      } catch (_) {}
      try {
        await db.execute("ALTER TABLE FeePayments ADD COLUMN razorpayPaymentId TEXT");
      } catch (_) {}
    }
    if (oldVersion < 4) {
      // Version 4 Migration:
      // Guarantees existing v3 installations safely receive Notifications, SyncLogs,
      // DeletedRecords, and FeePayments columns without resetting any existing data.
      try {
        await db.execute("ALTER TABLE FeePayments ADD COLUMN status TEXT DEFAULT 'pending'");
      } catch (_) {}
      try {
        await db.execute("ALTER TABLE FeePayments ADD COLUMN gatewayTxnId TEXT");
      } catch (_) {}
      try {
        await db.execute("ALTER TABLE FeePayments ADD COLUMN razorpayOrderId TEXT");
      } catch (_) {}
      try {
        await db.execute("ALTER TABLE FeePayments ADD COLUMN razorpayPaymentId TEXT");
      } catch (_) {}

      await db.execute('''
        CREATE TABLE IF NOT EXISTS Notifications (
          id TEXT PRIMARY KEY,
          instituteId TEXT,
          title TEXT,
          message TEXT,
          type TEXT,
          target TEXT,
          scheduledAt INTEGER,
          isRead INTEGER,
          createdAt INTEGER,
          readBy TEXT,
          syncStatus INTEGER DEFAULT 0,
          lastModified INTEGER
        )
      ''');

      await db.execute('''
        CREATE TABLE IF NOT EXISTS SyncLogs (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          syncTime INTEGER,
          status TEXT,
          details TEXT
        )
      ''');

      await db.execute('''
        CREATE TABLE IF NOT EXISTS DeletedRecords (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          tableName TEXT,
          recordId TEXT,
          instituteId TEXT,
          deletedAt INTEGER
        )
      ''');

      await db.execute('''
        CREATE TABLE IF NOT EXISTS Settings (
          key TEXT PRIMARY KEY,
          value TEXT,
          lastUpdated INTEGER
        )
      ''');
    }
    if (oldVersion < 5) {
      // Version 5 Migration:
      // Adds 'attachments' column to Homework table for assignment attachment paths / URLs
      try {
        await db.execute('ALTER TABLE Homework ADD COLUMN attachments TEXT;');
      } catch (e) {
        debugPrint('Notice adding attachments column to Homework: $e');
      }
    }
  }

  static const Set<String> syncableTables = {
    'Students',
    'Batches',
    'FeePayments',
    'FeeStructures',
    'AttendanceRecords',
    'Homework',
    'Tests',
    'Notices',
    'HomeworkSubmissions',
    'StudyMaterials',
    'Chapters',
    'LessonPlans',
    'Notifications',
  };

  // --- Utility Methods ---
  
  Future<int> insert(String table, Map<String, dynamic> data) async {
    final db = await database;
    final map = Map<String, dynamic>.from(data);
    if (syncableTables.contains(table)) {
      map['lastModified'] = DateTime.now().millisecondsSinceEpoch;
      map['syncStatus'] = 0; // 0 = unsynced, 1 = synced
    } else if (table == 'Settings') {
      map.putIfAbsent('lastUpdated', () => DateTime.now().millisecondsSinceEpoch);
    }
    return await db.insert(table, map, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<int> delete(String table, String idColumn, String idValue) async {
    final db = await database;
    return await db.delete(table, where: '$idColumn = ?', whereArgs: [idValue]);
  }

  Future<int> update(String table, Map<String, dynamic> data, String idColumn, String idValue) async {
    final db = await database;
    final map = Map<String, dynamic>.from(data);
    if (syncableTables.contains(table)) {
      map['lastModified'] = DateTime.now().millisecondsSinceEpoch;
      map['syncStatus'] = 0;
    }
    return await db.update(table, map, where: '$idColumn = ?', whereArgs: [idValue]);
  }

  Future<int> markAsSynced(String table, String idColumn, String idValue) async {
    final db = await database;
    return await db.update(table, {'syncStatus': 1}, where: '$idColumn = ?', whereArgs: [idValue]);
  }

  Future<List<Map<String, dynamic>>> getUnsyncedRecords(String table) async {
    final db = await database;
    return await db.query(table, where: 'syncStatus = ?', whereArgs: [0]);
  }

  Future<List<Map<String, dynamic>>> queryAll(String table, {String? where, List<dynamic>? whereArgs}) async {
    final db = await database;
    return await db.query(table, where: where, whereArgs: whereArgs);
  }

  final Map<String, Set<String>> _tableColumnsCache = {};

  Future<Set<String>> _getTableColumns(Database db, String table) async {
    if (_tableColumnsCache.containsKey(table)) {
      return _tableColumnsCache[table]!;
    }
    final info = await db.rawQuery('PRAGMA table_info($table)');
    final cols = info.map((r) => r['name'] as String).toSet();
    _tableColumnsCache[table] = cols;
    return cols;
  }

  /// Inserts or updates a record received from remote Firestore sync.
  /// Resolves conflicts: if the local record has unsynced changes (syncStatus = 0)
  /// and local lastModified > remote lastModified, the local change wins.
  /// Otherwise, updates SQLite and sets syncStatus = 1 (already synced)
  /// preserving remote lastModified.
  Future<void> insertOrUpdateFromRemote(String table, Map<String, dynamic> remoteData, String idColumn) async {
    final db = await database;
    final idVal = remoteData[idColumn]?.toString();
    if (idVal == null) return;

    final existing = await db.query(table, where: '$idColumn = ?', whereArgs: [idVal], limit: 1);
    final remoteModified = (remoteData['lastModified'] as num?)?.toInt() ?? 0;

    if (existing.isNotEmpty) {
      final localRow = existing.first;
      final localStatus = (localRow['syncStatus'] as num?)?.toInt() ?? 0;
      final localModified = (localRow['lastModified'] as num?)?.toInt() ?? 0;

      // Conflict resolution: If local has unsynced edits that are strictly newer than remote, skip overwriting
      if (localStatus == 0 && localModified > remoteModified) {
        debugPrint('Sync conflict: Local record $idVal in $table is newer than remote ($localModified > $remoteModified). Keeping local edit.');
        return;
      }
    }

    final validCols = await _getTableColumns(db, table);
    final sanitizedData = <String, dynamic>{};
    for (final entry in remoteData.entries) {
      if (validCols.contains(entry.key)) {
        sanitizedData[entry.key] = entry.value;
      }
    }
    sanitizedData['syncStatus'] = 1;
    sanitizedData['lastModified'] = remoteModified > 0 ? remoteModified : DateTime.now().millisecondsSinceEpoch;

    if (existing.isNotEmpty) {
      await db.update(table, sanitizedData, where: '$idColumn = ?', whereArgs: [idVal]);
    } else {
      await db.insert(table, sanitizedData, conflictAlgorithm: ConflictAlgorithm.replace);
    }
  }

  /// Records a local deletion into DeletedRecords so it can be pushed as a tombstone to Firestore,
  /// and then removes the row from the local SQLite table.
  Future<int> recordLocalDeletion(String table, String idColumn, String idValue, String instituteId) async {
    final db = await database;
    await db.insert('DeletedRecords', {
      'tableName': table,
      'recordId': idValue,
      'instituteId': instituteId,
      'deletedAt': DateTime.now().millisecondsSinceEpoch,
    });
    return await db.delete(table, where: '$idColumn = ?', whereArgs: [idValue]);
  }

  /// Returns total count of all unsynced records (syncStatus == 0) across all syncable tables
  /// plus any pending DeletedRecords.
  Future<int> getUnsyncedCountAllTables(List<String> syncableTables) async {
    final db = await database;
    int totalUnsynced = 0;
    for (final table in syncableTables) {
      try {
        final result = await db.rawQuery('SELECT COUNT(*) as count FROM $table WHERE syncStatus = 0');
        if (result.isNotEmpty) {
          totalUnsynced += (result.first['count'] as num?)?.toInt() ?? 0;
        }
      } catch (e) {
        debugPrint('Error querying unsynced count in $table: $e');
      }
    }

    try {
      final delResult = await db.rawQuery('SELECT COUNT(*) as count FROM DeletedRecords');
      if (delResult.isNotEmpty) {
        totalUnsynced += (delResult.first['count'] as num?)?.toInt() ?? 0;
      }
    } catch (e) {
      debugPrint('Error querying DeletedRecords count: $e');
    }

    return totalUnsynced;
  }

  /// Retrieve a setting string from the Settings table
  Future<String?> getSetting(String key) async {
    final db = await database;
    final rows = await db.query('Settings', where: 'key = ?', whereArgs: [key], limit: 1);
    if (rows.isNotEmpty) {
      return rows.first['value'] as String?;
    }
    return null;
  }

  /// Store or update a setting string in the Settings table
  Future<void> setSetting(String key, String value) async {
    final db = await database;
    await db.insert('Settings', {
      'key': key,
      'value': value,
      'lastUpdated': DateTime.now().millisecondsSinceEpoch,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }
}
