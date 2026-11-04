import 'dart:async';
import 'package:sqflite/sqflite.dart';
import 'package:flutter/foundation.dart';
import 'platform/database_factory_provider.dart';
import '../core/security/app_logger.dart';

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

  @visibleForTesting
  void setDatabaseForTesting(Database? db) {
    _database = db;
  }

  Future<Database> _initDatabase() async {
    ensureFactoryInitialized();
    final path = await getPlatformDatabasePath();

    return await openDatabase(
      path,
      version: 6,
      onCreate: _onCreate,
      onUpgrade: _onUpgrade,
      onOpen: _onOpen,
      onConfigure: _onConfigure,
    );
  }

  Future<void> _onConfigure(Database db) async {
    // Enable foreign key constraints for data integrity
    await db.execute('PRAGMA foreign_keys = ON;');
    // Use WAL mode for better concurrency
    await db.execute('PRAGMA journal_mode = WAL;');
    // Synchronous mode for durability
    await db.execute('PRAGMA synchronous = NORMAL;');
    // Cache size
    await db.execute('PRAGMA cache_size = -32768;'); // 32MB cache
  }

  Future<void> _onOpen(Database db) async {
    await _createIndexes(db);
  }

  Future<void> _createIndexes(Database db) async {
    try {
      // Students indexes
      await db.execute('CREATE INDEX IF NOT EXISTS idx_students_institute ON Students(instituteId);');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_students_batch ON Students(batch);');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_students_batch_roll ON Students(batch, rollNo);');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_students_studentId ON Students(studentId);');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_students_feeDue ON Students(feeDue);');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_students_status ON Students(status);');

      // Batches indexes
      await db.execute('CREATE INDEX IF NOT EXISTS idx_batches_institute ON Batches(instituteId);');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_batches_teacher ON Batches(teacher);');

      // AttendanceRecords indexes
      await db.execute('CREATE INDEX IF NOT EXISTS idx_attendance_student_date ON AttendanceRecords(studentId, date);');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_attendance_batch_date ON AttendanceRecords(batch, date);');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_attendance_institute ON AttendanceRecords(instituteId);');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_attendance_status ON AttendanceRecords(status);');

      // FeePayments indexes
      await db.execute('CREATE INDEX IF NOT EXISTS idx_fee_payments_student ON FeePayments(studentId);');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_fee_payments_student_date ON FeePayments(studentId, paymentDate);');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_fee_payments_status ON FeePayments(status);');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_fee_payments_institute ON FeePayments(instituteId);');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_fee_payments_receipt ON FeePayments(receiptNo);');

      // FeeStructures indexes
      await db.execute('CREATE INDEX IF NOT EXISTS idx_fee_structures_institute ON FeeStructures(instituteId);');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_fee_structures_batch ON FeeStructures(batchId);');

      // Homework indexes
      await db.execute('CREATE INDEX IF NOT EXISTS idx_homework_batch ON Homework(batch);');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_homework_institute ON Homework(instituteId);');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_homework_deadline ON Homework(deadline);');

      // Tests indexes
      await db.execute('CREATE INDEX IF NOT EXISTS idx_tests_batch ON Tests(batch);');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_tests_institute ON Tests(instituteId);');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_tests_date ON Tests(date);');

      // Notices indexes
      await db.execute('CREATE INDEX IF NOT EXISTS idx_notices_target ON Notices(target);');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_notices_institute ON Notices(instituteId);');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_notices_date ON Notices(date);');

      // Notifications indexes
      await db.execute('CREATE INDEX IF NOT EXISTS idx_notifications_institute ON Notifications(instituteId);');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_notifications_scheduled ON Notifications(scheduledAt);');

      // Other indexes
      await db.execute('CREATE INDEX IF NOT EXISTS idx_homework_submissions_student ON HomeworkSubmissions(studentId);');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_homework_submissions_homework ON HomeworkSubmissions(homeworkId);');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_study_materials_batch ON StudyMaterials(batch);');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_chapters_batch_subject ON Chapters(batch, subject);');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_lesson_plans_batch_date ON LessonPlans(batch, plannedDate);');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_deleted_records_institute ON DeletedRecords(instituteId);');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_deleted_records_table ON DeletedRecords(tableName);');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_sync_logs_time ON SyncLogs(syncTime);');
    } catch (e) {
      AppLogger.info('Index creation notice: $e');
    }
  }


  Future<void> _onCreate(Database db, int version) async {
    AppLogger.info('Creating SQLite Database tables...');
    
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
        instituteId TEXT NOT NULL,
        studentId TEXT NOT NULL,
        name TEXT NOT NULL,
        batch TEXT NOT NULL,
        rollNo TEXT NOT NULL,
        phone TEXT,
        parentName TEXT,
        parentPhone TEXT,
        attendancePct REAL DEFAULT 0 CHECK (attendancePct >= 0 AND attendancePct <= 100),
        feeDue REAL DEFAULT 0 CHECK (feeDue >= 0),
        feePaid REAL DEFAULT 0 CHECK (feePaid >= 0),
        feeDuePaise INTEGER DEFAULT 0 CHECK (feeDuePaise >= 0),
        feePaidPaise INTEGER DEFAULT 0 CHECK (feePaidPaise >= 0),
        status TEXT DEFAULT 'active' CHECK (status IN ('active', 'inactive', 'graduated', 'transferred')),
        admissionDate INTEGER NOT NULL,
        attendanceToday TEXT DEFAULT 'Present',
        avatarUrl TEXT,
        recentRank TEXT,
        syncStatus INTEGER DEFAULT 0 CHECK (syncStatus IN (0, 1)),
        lastModified INTEGER NOT NULL,
        FOREIGN KEY (instituteId) REFERENCES Settings(key) ON DELETE CASCADE,
        UNIQUE (instituteId, studentId)
      )
    ''');

    // Batches Table
    await db.execute('''
      CREATE TABLE Batches (
        id TEXT PRIMARY KEY,
        instituteId TEXT NOT NULL,
        name TEXT NOT NULL,
        subject TEXT NOT NULL,
        time TEXT NOT NULL,
        room TEXT,
        capacity INTEGER DEFAULT 30 CHECK (capacity > 0),
        enrolled INTEGER DEFAULT 0 CHECK (enrolled >= 0),
        teacher TEXT,
        badgeColor INTEGER,
        syncStatus INTEGER DEFAULT 0 CHECK (syncStatus IN (0, 1)),
        lastModified INTEGER NOT NULL,
        FOREIGN KEY (instituteId) REFERENCES Settings(key) ON DELETE CASCADE,
        UNIQUE (instituteId, name)
      )
    ''');

    // Add other tables (Homework, Tests, Notices, AttendanceRecords)
    await db.execute('''
      CREATE TABLE Homework (
        id TEXT PRIMARY KEY,
        instituteId TEXT NOT NULL,
        title TEXT NOT NULL,
        batch TEXT NOT NULL,
        subject TEXT NOT NULL,
        deadline TEXT NOT NULL,
        submitted INTEGER DEFAULT 0 CHECK (submitted >= 0),
        total INTEGER DEFAULT 0 CHECK (total >= 0),
        isCompleted INTEGER DEFAULT 0 CHECK (isCompleted IN (0, 1)),
        attachments TEXT,
        syncStatus INTEGER DEFAULT 0 CHECK (syncStatus IN (0, 1)),
        lastModified INTEGER NOT NULL,
        FOREIGN KEY (instituteId) REFERENCES Settings(key) ON DELETE CASCADE
      )
    ''');
    
    await db.execute('''
      CREATE TABLE Tests (
        id TEXT PRIMARY KEY,
        instituteId TEXT NOT NULL,
        title TEXT NOT NULL,
        subject TEXT NOT NULL,
        batch TEXT NOT NULL,
        date TEXT NOT NULL,
        totalMarks INTEGER DEFAULT 100 CHECK (totalMarks > 0),
        avgScore REAL DEFAULT 0 CHECK (avgScore >= 0 AND avgScore <= totalMarks),
        topPerformer TEXT,
        status TEXT DEFAULT 'scheduled' CHECK (status IN ('scheduled', 'completed', 'cancelled')),
        syncStatus INTEGER DEFAULT 0 CHECK (syncStatus IN (0, 1)),
        lastModified INTEGER NOT NULL,
        FOREIGN KEY (instituteId) REFERENCES Settings(key) ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE TABLE Notices (
        id TEXT PRIMARY KEY,
        instituteId TEXT NOT NULL,
        title TEXT NOT NULL,
        message TEXT NOT NULL,
        date TEXT NOT NULL,
        target TEXT NOT NULL,
        isUrgent INTEGER DEFAULT 0 CHECK (isUrgent IN (0, 1)),
        type TEXT DEFAULT 'general',
        attachments TEXT,
        scheduledAt INTEGER,
        isPublished INTEGER DEFAULT 1 CHECK (isPublished IN (0, 1)),
        readBy TEXT,
        syncStatus INTEGER DEFAULT 0 CHECK (syncStatus IN (0, 1)),
        lastModified INTEGER NOT NULL,
        FOREIGN KEY (instituteId) REFERENCES Settings(key) ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE TABLE FeeStructures (
        id TEXT PRIMARY KEY,
        instituteId TEXT NOT NULL,
        batchId TEXT NOT NULL,
        batchName TEXT NOT NULL,
        amount REAL NOT NULL CHECK (amount >= 0),
        amountPaise INTEGER DEFAULT 0 CHECK (amountPaise >= 0),
        frequency TEXT NOT NULL CHECK (frequency IN ('monthly', 'quarterly', 'annually', 'one-time')),
        dueDay INTEGER NOT NULL CHECK (dueDay >= 1 AND dueDay <= 31),
        description TEXT,
        isActive INTEGER DEFAULT 1 CHECK (isActive IN (0, 1)),
        syncStatus INTEGER DEFAULT 0 CHECK (syncStatus IN (0, 1)),
        lastModified INTEGER NOT NULL,
        FOREIGN KEY (instituteId) REFERENCES Settings(key) ON DELETE CASCADE,
        UNIQUE (instituteId, batchId)
      )
    ''');

    await db.execute('''
      CREATE TABLE FeePayments (
        id TEXT PRIMARY KEY,
        instituteId TEXT NOT NULL,
        studentId TEXT NOT NULL,
        studentName TEXT NOT NULL,
        batch TEXT NOT NULL,
        amount REAL NOT NULL CHECK (amount > 0),
        amountPaise INTEGER DEFAULT 0 CHECK (amountPaise >= 0),
        paymentMethod TEXT NOT NULL CHECK (paymentMethod IN ('cash', 'upi', 'card', 'bank_transfer', 'razorpay', 'other')),
        receiptNo TEXT NOT NULL,
        paymentDate INTEGER NOT NULL,
        notes TEXT,
        receiptUrl TEXT,
        status TEXT DEFAULT 'pending' CHECK (status IN ('pending', 'completed', 'failed', 'refunded')),
        gatewayTxnId TEXT,
        razorpayOrderId TEXT,
        razorpayPaymentId TEXT,
        syncStatus INTEGER DEFAULT 0 CHECK (syncStatus IN (0, 1)),
        lastModified INTEGER NOT NULL,
        FOREIGN KEY (instituteId) REFERENCES Settings(key) ON DELETE CASCADE,
        FOREIGN KEY (studentId) REFERENCES Students(id) ON DELETE CASCADE,
        UNIQUE (instituteId, receiptNo)
      )
    ''');

    await db.execute('''
      CREATE TABLE AttendanceRecords (
        id TEXT PRIMARY KEY,
        instituteId TEXT NOT NULL,
        studentId TEXT NOT NULL,
        studentName TEXT NOT NULL,
        batch TEXT NOT NULL,
        date TEXT NOT NULL,
        status TEXT NOT NULL CHECK (status IN ('Present', 'Absent', 'Late', 'Excused')),
        markedBy TEXT NOT NULL,
        markedAt INTEGER NOT NULL,
        syncStatus INTEGER DEFAULT 0 CHECK (syncStatus IN (0, 1)),
        lastModified INTEGER NOT NULL,
        FOREIGN KEY (instituteId) REFERENCES Settings(key) ON DELETE CASCADE,
        FOREIGN KEY (studentId) REFERENCES Students(id) ON DELETE CASCADE,
        UNIQUE (instituteId, studentId, date)
      )
    ''');

    // Homework Submissions Table
    await db.execute('''
      CREATE TABLE HomeworkSubmissions (
        id TEXT PRIMARY KEY,
        instituteId TEXT NOT NULL,
        homeworkId TEXT NOT NULL,
        studentId TEXT NOT NULL,
        studentName TEXT NOT NULL,
        batch TEXT NOT NULL,
        submittedAt INTEGER NOT NULL,
        attachmentPaths TEXT,
        status TEXT DEFAULT 'submitted' CHECK (status IN ('submitted', 'graded', 'late', 'missing')),
        marks REAL CHECK (marks >= 0),
        feedback TEXT,
        gradedBy TEXT,
        gradedAt INTEGER,
        syncStatus INTEGER DEFAULT 0 CHECK (syncStatus IN (0, 1)),
        lastModified INTEGER NOT NULL,
        FOREIGN KEY (instituteId) REFERENCES Settings(key) ON DELETE CASCADE,
        FOREIGN KEY (homeworkId) REFERENCES Homework(id) ON DELETE CASCADE,
        FOREIGN KEY (studentId) REFERENCES Students(id) ON DELETE CASCADE,
        UNIQUE (instituteId, homeworkId, studentId)
      )
    ''');

    // Study Materials Table
    await db.execute('''
      CREATE TABLE StudyMaterials (
        id TEXT PRIMARY KEY,
        instituteId TEXT NOT NULL,
        title TEXT NOT NULL,
        batch TEXT NOT NULL,
        subject TEXT NOT NULL,
        chapter TEXT,
        topic TEXT,
        attachmentPaths TEXT,
        description TEXT,
        createdAt INTEGER NOT NULL,
        createdBy TEXT NOT NULL,
        isPublished INTEGER DEFAULT 1 CHECK (isPublished IN (0, 1)),
        syncStatus INTEGER DEFAULT 0 CHECK (syncStatus IN (0, 1)),
        lastModified INTEGER NOT NULL,
        FOREIGN KEY (instituteId) REFERENCES Settings(key) ON DELETE CASCADE
      )
    ''');

    // Chapters Table
    await db.execute('''
      CREATE TABLE Chapters (
        id TEXT PRIMARY KEY,
        instituteId TEXT NOT NULL,
        batch TEXT NOT NULL,
        subject TEXT NOT NULL,
        name TEXT NOT NULL,
        description TEXT,
        orderIndex INTEGER DEFAULT 0 CHECK (orderIndex >= 0),
        topics TEXT,
        isCompleted INTEGER DEFAULT 0 CHECK (isCompleted IN (0, 1)),
        completedAt INTEGER,
        syncStatus INTEGER DEFAULT 0 CHECK (syncStatus IN (0, 1)),
        lastModified INTEGER NOT NULL,
        FOREIGN KEY (instituteId) REFERENCES Settings(key) ON DELETE CASCADE
      )
    ''');

    // Lesson Plans Table
    await db.execute('''
      CREATE TABLE LessonPlans (
        id TEXT PRIMARY KEY,
        instituteId TEXT NOT NULL,
        batch TEXT NOT NULL,
        subject TEXT NOT NULL,
        chapter TEXT NOT NULL,
        topic TEXT NOT NULL,
        title TEXT NOT NULL,
        objectives TEXT,
        activities TEXT,
        resources TEXT,
        assessment TEXT,
        plannedDate INTEGER NOT NULL,
        durationMinutes INTEGER DEFAULT 60 CHECK (durationMinutes > 0),
        status TEXT DEFAULT 'planned' CHECK (status IN ('planned', 'completed', 'cancelled')),
        createdBy TEXT NOT NULL,
        createdAt INTEGER NOT NULL,
        syncStatus INTEGER DEFAULT 0 CHECK (syncStatus IN (0, 1)),
        lastModified INTEGER NOT NULL,
        FOREIGN KEY (instituteId) REFERENCES Settings(key) ON DELETE CASCADE
      )
    ''');

    // Notifications Table
    await db.execute('''
      CREATE TABLE Notifications (
        id TEXT PRIMARY KEY,
        instituteId TEXT NOT NULL,
        title TEXT NOT NULL,
        message TEXT NOT NULL,
        type TEXT NOT NULL,
        target TEXT NOT NULL,
        scheduledAt INTEGER NOT NULL,
        isRead INTEGER DEFAULT 0 CHECK (isRead IN (0, 1)),
        createdAt INTEGER NOT NULL,
        readBy TEXT,
        syncStatus INTEGER DEFAULT 0 CHECK (syncStatus IN (0, 1)),
        lastModified INTEGER NOT NULL,
        FOREIGN KEY (instituteId) REFERENCES Settings(key) ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE TABLE SyncLogs (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        syncTime INTEGER NOT NULL,
        status TEXT NOT NULL CHECK (status IN ('SUCCESS', 'ERROR', 'PARTIAL')),
        details TEXT
      )
    ''');

    await db.execute('''
      CREATE TABLE DeletedRecords (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        tableName TEXT NOT NULL,
        recordId TEXT NOT NULL,
        instituteId TEXT NOT NULL,
        deletedAt INTEGER NOT NULL,
        FOREIGN KEY (instituteId) REFERENCES Settings(key) ON DELETE CASCADE
      )
    ''');
  }

  Future<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    AppLogger.info('Upgrading SQLite Database from v$oldVersion to v$newVersion...');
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
      // Adds Notifications, SyncLogs, and DeletedRecords without duplicating v3 columns.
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
    }
    if (oldVersion < 5) {
      // Version 5 Migration:
      // Adds 'attachments' column to Homework table for assignment attachment paths / URLs
      try {
        await db.execute('ALTER TABLE Homework ADD COLUMN attachments TEXT;');
      } catch (e) {
        AppLogger.info('Notice adding attachments column to Homework: $e');
      }
    }
    if (oldVersion < 6) {
      // Version 6 Migration:
      // Currency Precision & Safe Historical Data Migration:
      // 1. Historical currency unit established: Indian Rupees (INR), where 1 INR = 100 paise.
      // 2. Add integer sub-unit columns to prevent IEEE 754 floating-point drift.
      // 3. Backfill without blind multiplication: compute integer paise via CAST(ROUND(val * 100) AS INTEGER).
      // 4. Sanitize existing REAL values with ROUND(val, 2) to eliminate accumulated float precision errors.
      try {
        await db.execute('ALTER TABLE Students ADD COLUMN feeDuePaise INTEGER DEFAULT 0;');
      } catch (_) {}
      try {
        await db.execute('ALTER TABLE Students ADD COLUMN feePaidPaise INTEGER DEFAULT 0;');
      } catch (_) {}
      try {
        await db.execute('ALTER TABLE FeeStructures ADD COLUMN amountPaise INTEGER DEFAULT 0;');
      } catch (_) {}
      try {
        await db.execute('ALTER TABLE FeePayments ADD COLUMN amountPaise INTEGER DEFAULT 0;');
      } catch (_) {}

      // Backfill and sanitize floating-point values
      await db.execute('''
        UPDATE Students 
        SET feeDue = ROUND(feeDue, 2),
            feePaid = ROUND(feePaid, 2),
            feeDuePaise = CAST(ROUND(feeDue * 100) AS INTEGER),
            feePaidPaise = CAST(ROUND(feePaid * 100) AS INTEGER);
      ''');
      await db.execute('''
        UPDATE FeeStructures 
        SET amount = ROUND(amount, 2),
            amountPaise = CAST(ROUND(amount * 100) AS INTEGER);
      ''');
      await db.execute('''
        UPDATE FeePayments 
        SET amount = ROUND(amount, 2),
            amountPaise = CAST(ROUND(amount * 100) AS INTEGER);
      ''');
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
        AppLogger.info('Sync conflict: Local record $idVal in $table is newer than remote ($localModified > $remoteModified). Keeping local edit.');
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
        AppLogger.warning('Error querying unsynced count in $table: $e');
      }
    }

    try {
      final delResult = await db.rawQuery('SELECT COUNT(*) as count FROM DeletedRecords');
      if (delResult.isNotEmpty) {
        totalUnsynced += (delResult.first['count'] as num?)?.toInt() ?? 0;
      }
    } catch (e) {
      AppLogger.warning('Error querying DeletedRecords count: $e');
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

  /// Performs database integrity check using PRAGMA integrity_check
  /// Returns true if database is healthy, false if corruption detected
  Future<bool> checkIntegrity() async {
    final db = await database;
    try {
      final result = await db.rawQuery('PRAGMA integrity_check');
      final isHealthy = result.isNotEmpty && 
          result.first.values.first == 'ok';
      if (!isHealthy) {
        AppLogger.error('Database integrity check failed: $result');
      }
      return isHealthy;
    } catch (e) {
      AppLogger.error('Integrity check error: $e');
      return false;
    }
  }

  /// Performs database vacuum to reclaim space and defragment
  Future<void> vacuum() async {
    final db = await database;
    try {
      await db.execute('VACUUM');
      AppLogger.info('Database VACUUM completed');
    } catch (e) {
      AppLogger.warning('VACUUM error: $e');
    }
  }

  /// Gets database page count and size info
  Future<Map<String, int>> getDatabaseStats() async {
    final db = await database;
    try {
      final pageCount = await db.rawQuery('PRAGMA page_count');
      final pageSize = await db.rawQuery('PRAGMA page_size');
      final freelist = await db.rawQuery('PRAGMA freelist_count');
      
      return {
        'pageCount': (pageCount.first.values.first as num).toInt(),
        'pageSize': (pageSize.first.values.first as num).toInt(),
        'freelistCount': (freelist.first.values.first as num).toInt(),
        'sizeBytes': (pageCount.first.values.first as num).toInt() * 
                     (pageSize.first.values.first as num).toInt(),
      };
    } catch (e) {
      AppLogger.warning('Database stats error: $e');
      return {};
    }
  }

  /// Executes a query with EXPLAIN QUERY PLAN for performance analysis
  Future<List<Map<String, dynamic>>> explainQueryPlan(String sql, List<dynamic> args) async {
    final db = await database;
    try {
      final planSql = 'EXPLAIN QUERY PLAN $sql';
      return await db.rawQuery(planSql, args);
    } catch (e) {
      AppLogger.warning('EXPLAIN QUERY PLAN error: $e');
      return [];
    }
  }

  /// Checks if foreign keys are enabled
  Future<bool> areForeignKeysEnabled() async {
    final db = await database;
    try {
      final result = await db.rawQuery('PRAGMA foreign_keys');
      return (result.first.values.first as int) == 1;
    } catch (e) {
      AppLogger.warning('Foreign keys check error: $e');
      return false;
    }
  }
}
