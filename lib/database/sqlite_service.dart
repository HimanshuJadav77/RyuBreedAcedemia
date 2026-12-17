import 'dart:async';
import 'dart:convert';
import 'package:sqflite/sqflite.dart';
import 'package:flutter/foundation.dart';
import 'platform/database_factory_provider.dart';
import '../core/security/app_logger.dart';

class SQLiteService {
  static final SQLiteService _instance = SQLiteService._internal();
  factory SQLiteService() => _instance;
  SQLiteService._internal();

  Database? _database;
  String? activeInstituteId;
  String? _openedForInstituteId;
  Future<Database>? _openingFuture;
  String? _openingForInstituteId;
  bool _testingDatabaseInjected = false;
  static bool _factoryInitialized = false;
  final StreamController<String> _localDataChangedController =
      StreamController<String>.broadcast();

  /// Broadcast stream emitting the mutated table/key whenever local syncable
  /// SQLite data changes. Does not emit on remote cloud pulls (`syncStatus = 1`).
  Stream<String> get onLocalDataChanged => _localDataChangedController.stream;

  void _notifyLocalDataChanged(String source) {
    if (!_localDataChangedController.isClosed) {
      _localDataChangedController.add(source);
    }
  }

  static final RegExp _safeSqlIdentifier = RegExp(r'^[A-Za-z_][A-Za-z0-9_]*$');

  /// Rejects unsafe SQL identifiers (table/column names) that must be
  /// interpolated into statements. All values are bound with `?` placeholders.
  static void _requireSafeIdentifier(String identifier, String label) {
    if (!_safeSqlIdentifier.hasMatch(identifier)) {
      throw ArgumentError.value(identifier, label, 'Invalid SQL identifier');
    }
  }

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
    if (_testingDatabaseInjected && _database != null) {
      return _database!;
    }
    while (true) {
      if (_database != null && _openedForInstituteId == activeInstituteId) {
        return _database!;
      }
      final pending = _openingFuture;
      if (pending != null) {
        if (_openingForInstituteId == activeInstituteId) {
          return await pending;
        }
        // Wait for the previous institute's open to finish before switching files.
        try {
          await pending;
        } catch (_) {}
        continue;
      }
      _openingForInstituteId = activeInstituteId;
      final future = _openForCurrentInstitute();
      _openingFuture = future;
      try {
        return await future;
      } finally {
        if (identical(_openingFuture, future)) {
          _openingFuture = null;
          _openingForInstituteId = null;
        }
      }
    }
  }

  Future<Database> _openForCurrentInstitute() async {
    if (_database != null && _openedForInstituteId != activeInstituteId) {
      await _database!.close();
      _database = null;
      _openedForInstituteId = null;
    }
    final targetInstId = activeInstituteId;
    final db = await _initDatabase(instituteId: targetInstId);
    _database = db;
    _openedForInstituteId = targetInstId;
    return db;
  }

  Future<void> closeDatabase() async {
    _testingDatabaseInjected = false;
    if (_openingFuture != null) {
      try {
        await _openingFuture;
      } catch (_) {}
    }
    _openingForInstituteId = null;
    if (_database != null) {
      await _database!.close();
      _database = null;
      _openedForInstituteId = null;
    }
  }

  Future<void> switchInstituteDatabase(String? instituteId) async {
    final normalized = (instituteId != null && instituteId.trim().isNotEmpty)
        ? instituteId.trim()
        : null;
    if (_testingDatabaseInjected && _database != null) {
      activeInstituteId = normalized;
      _openedForInstituteId = normalized;
      return;
    }
    activeInstituteId = normalized;
    if (normalized == null) {
      await closeDatabase();
      return;
    }
    // The lazy getter closes the previous institute's file and opens the new one.
    await database;
  }

  @visibleForTesting
  void setDatabaseForTesting(Database? db) {
    _database = db;
    _testingDatabaseInjected = db != null;
    _openedForInstituteId = activeInstituteId;
  }

  @visibleForTesting
  Future<void> createAllTablesForTesting(Database db) async {
    await _onCreate(db, 7);
    await _createIndexes(db);
  }

  Future<Database> _initDatabase({String? instituteId}) async {
    ensureFactoryInitialized();
    final path = await getPlatformDatabasePath(instituteId: instituteId);

    return await openDatabase(
      path,
      version: 9,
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
      try {
        await db.execute('''
          CREATE UNIQUE INDEX IF NOT EXISTS idx_students_active_roll
          ON Students(instituteId, LOWER(TRIM(batch)), LOWER(TRIM(rollNo)))
          WHERE LOWER(TRIM(status)) = 'active';
        ''');
      } catch (idxErr) {
        AppLogger.warning('Active roll unique index deferred due to existing duplicates: $idxErr');
      }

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
        status TEXT DEFAULT 'active' CHECK (lower(status) IN ('active', 'inactive', 'graduated', 'transferred')),
        admissionDate INTEGER NOT NULL,
        attendanceToday TEXT DEFAULT 'Present',
        avatarUrl TEXT,
        recentRank TEXT,
        batchId TEXT,
        leftOn INTEGER,
        academicYear TEXT,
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
        startTime TEXT,
        endTime TEXT,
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
        description TEXT DEFAULT '',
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
        status TEXT DEFAULT 'scheduled' CHECK (lower(status) IN ('scheduled', 'completed', 'cancelled')),
        description TEXT DEFAULT '',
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
        frequency TEXT NOT NULL CHECK (lower(frequency) IN ('monthly', 'quarterly', 'annually', 'one-time')),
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
        paymentMethod TEXT NOT NULL CHECK (lower(paymentMethod) IN ('cash', 'upi', 'card', 'bank_transfer', 'razorpay', 'other')),
        receiptNo TEXT NOT NULL,
        paymentDate INTEGER NOT NULL,
        notes TEXT,
        receiptUrl TEXT,
        status TEXT DEFAULT 'pending' CHECK (lower(status) IN ('pending', 'completed', 'success', 'failed', 'refunded')),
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
        status TEXT DEFAULT 'submitted' CHECK (lower(status) IN ('submitted', 'graded', 'late', 'missing')),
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
        status TEXT DEFAULT 'planned' CHECK (lower(status) IN ('planned', 'completed', 'cancelled')),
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
      // 3. Backfill without blind multiplication: compute integer paise via CAST(ROUND(val * 100 + 1e-9) AS INTEGER).
      //    The +1e-9 epsilon corrects for floating-point representation errors (e.g., 29.9999999 * 100 = 2999.99999 -> 3000).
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

      // Backfill and sanitize floating-point values with +1e-9 epsilon for precision
      await db.execute('''
        UPDATE Students 
        SET feeDue = ROUND(feeDue, 2),
            feePaid = ROUND(feePaid, 2),
            feeDuePaise = CAST(ROUND(feeDue * 100.0 + 1e-9) AS INTEGER),
            feePaidPaise = CAST(ROUND(feePaid * 100.0 + 1e-9) AS INTEGER);
      ''');
      await db.execute('''
        UPDATE FeeStructures 
        SET amount = ROUND(amount, 2),
            amountPaise = CAST(ROUND(amount * 100.0 + 1e-9) AS INTEGER);
      ''');
      await db.execute('''
        UPDATE FeePayments 
        SET amount = ROUND(amount, 2),
            amountPaise = CAST(ROUND(amount * 100.0 + 1e-9) AS INTEGER);
      ''');
    }
    if (oldVersion < 7) {
      // Version 7 Migration:
      // Roll-number history & leaving metadata:
      // 1. Add leftOn (epoch ms), batchId, and academicYear without overwriting existing rows.
      // 2. Unambiguously backfill batchId only when exactly 1 matching Batches row exists.
      try {
        await db.execute('ALTER TABLE Students ADD COLUMN batchId TEXT;');
      } catch (_) {}
      try {
        await db.execute('ALTER TABLE Students ADD COLUMN leftOn INTEGER;');
      } catch (_) {}
      try {
        await db.execute('ALTER TABLE Students ADD COLUMN academicYear TEXT;');
      } catch (_) {}
      await db.execute('''
        UPDATE Students
        SET batchId = (
          SELECT b.id FROM Batches b
          WHERE b.instituteId = Students.instituteId
            AND LOWER(TRIM(b.name)) = LOWER(TRIM(Students.batch))
          LIMIT 1
        )
        WHERE (batchId IS NULL OR TRIM(batchId) = '')
          AND (
            SELECT COUNT(*) FROM Batches b
            WHERE b.instituteId = Students.instituteId
              AND LOWER(TRIM(b.name)) = LOWER(TRIM(Students.batch))
          ) = 1;
      ''');
    }
    if (oldVersion < 8) {
      // Version 8 Migration:
      // Add structured startTime and endTime columns to Batches without inventing
      // or overwriting historical time values.
      try {
        await db.execute('ALTER TABLE Batches ADD COLUMN startTime TEXT;');
      } catch (_) {}
      try {
        await db.execute('ALTER TABLE Batches ADD COLUMN endTime TEXT;');
      } catch (_) {}
    }
    if (oldVersion < 9) {
      // Version 9 Migration:
      // Add description column to Homework and Tests tables.
      try {
        await db.execute("ALTER TABLE Homework ADD COLUMN description TEXT DEFAULT '';");
      } catch (_) {}
      try {
        await db.execute("ALTER TABLE Tests ADD COLUMN description TEXT DEFAULT '';");
      } catch (_) {}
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
  
  /// Parses admissionDate from epoch ms, DateTime, YYYY-MM-DD, or ISO string
  /// into a timezone-safe epoch ms integer without shifting calendar dates.
  static int? normalizeAdmissionDateMs(dynamic raw) {
    if (raw == null) return null;
    if (raw is DateTime) {
      return DateTime.utc(raw.year, raw.month, raw.day).millisecondsSinceEpoch;
    }
    if (raw is num) {
      return raw.toInt();
    }
    if (raw is String) {
      final trimmed = raw.trim();
      if (trimmed.isEmpty) return null;
      final dateOnly = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(trimmed);
      if (dateOnly != null) {
        final y = int.parse(dateOnly.group(1)!);
        final m = int.parse(dateOnly.group(2)!);
        final d = int.parse(dateOnly.group(3)!);
        return DateTime.utc(y, m, d).millisecondsSinceEpoch;
      }
      final parsedInt = int.tryParse(trimmed);
      if (parsedInt != null) return parsedInt;
      final parsedDt = DateTime.tryParse(trimmed);
      if (parsedDt != null) {
        final local = parsedDt.isUtc ? parsedDt : parsedDt.toLocal();
        return DateTime.utc(local.year, local.month, local.day).millisecondsSinceEpoch;
      }
    }
    return null;
  }

  /// Normalizes row data against SQLite CHECK constraints, case sensitivity,
  /// numeric bounds, and boolean integer encodings before database writes.
  static Map<String, dynamic> normalizeRowForTable(String table, Map<String, dynamic> input) {
    final map = Map<String, dynamic>.from(input);

    switch (table) {
      case 'Students':
        if (map.containsKey('status') && map['status'] != null) {
          final s = map['status'].toString().trim().toLowerCase();
          if (const {'active', 'inactive', 'graduated', 'transferred'}.contains(s)) {
            map['status'] = s;
          } else {
            map['status'] = 'active';
          }
        }
        if (map.containsKey('attendancePct') && map['attendancePct'] is num) {
          final num val = map['attendancePct'] as num;
          map['attendancePct'] = val.clamp(0.0, 100.0);
        }
        if (map.containsKey('feeDue') && map['feeDue'] is num) {
          final num val = map['feeDue'] as num;
          map['feeDue'] = val < 0 ? 0.0 : val;
        }
        if (map.containsKey('feePaid') && map['feePaid'] is num) {
          final num val = map['feePaid'] as num;
          map['feePaid'] = val < 0 ? 0.0 : val;
        }
        if (map.containsKey('feeDuePaise') && map['feeDuePaise'] is num) {
          final num val = map['feeDuePaise'] as num;
          map['feeDuePaise'] = val < 0 ? 0 : val.toInt();
        }
        if (map.containsKey('feePaidPaise') && map['feePaidPaise'] is num) {
          final num val = map['feePaidPaise'] as num;
          map['feePaidPaise'] = val < 0 ? 0 : val.toInt();
        }
        if (map.containsKey('leftOn') && map['leftOn'] != null) {
          final rawLeft = map['leftOn'];
          if (rawLeft is num) {
            map['leftOn'] = rawLeft.toInt();
          } else if (rawLeft is String && rawLeft.trim().isNotEmpty) {
            final parsed = DateTime.tryParse(rawLeft.trim());
            map['leftOn'] = parsed?.millisecondsSinceEpoch;
          } else {
            map['leftOn'] = null;
          }
        }
        if (map.containsKey('admissionDate') && map['admissionDate'] != null) {
          final normAdm = normalizeAdmissionDateMs(map['admissionDate']);
          if (normAdm != null) {
            map['admissionDate'] = normAdm;
          }
        }
        break;

      case 'Batches':
        if (map.containsKey('startTime') && map['startTime'] != null) {
          map['startTime'] = map['startTime'].toString().trim();
        }
        if (map.containsKey('endTime') && map['endTime'] != null) {
          map['endTime'] = map['endTime'].toString().trim();
        }
        final st = (map['startTime'] ?? '').toString().trim();
        final et = (map['endTime'] ?? '').toString().trim();
        final t = (map['time'] ?? '').toString().trim();
        if (t.isEmpty && st.isNotEmpty && et.isNotEmpty) {
          map['time'] = '$st - $et';
        }
        if (map.containsKey('capacity') && map['capacity'] is num) {
          final num val = map['capacity'] as num;
          map['capacity'] = val <= 0 ? 30 : val.toInt();
        }
        if (map.containsKey('enrolled') && map['enrolled'] is num) {
          final num val = map['enrolled'] as num;
          map['enrolled'] = val < 0 ? 0 : val.toInt();
        }
        break;

      case 'Tests':
        if (map.containsKey('status') && map['status'] != null) {
          final s = map['status'].toString().trim().toLowerCase();
          if (const {'scheduled', 'completed', 'cancelled'}.contains(s)) {
            map['status'] = s;
          } else {
            map['status'] = 'scheduled';
          }
        }
        if (map.containsKey('totalMarks') && map['totalMarks'] is num) {
          final num val = map['totalMarks'] as num;
          map['totalMarks'] = val <= 0 ? 100 : val.toInt();
        }
        if (map.containsKey('avgScore') && map['avgScore'] is num) {
          final num val = map['avgScore'] as num;
          final total = (map['totalMarks'] as num?)?.toDouble() ?? 100.0;
          map['avgScore'] = val < 0 ? 0.0 : (val > total ? total : val.toDouble());
        }
        break;

      case 'FeeStructures':
        if (map.containsKey('frequency') && map['frequency'] != null) {
          final s = map['frequency'].toString().trim().toLowerCase();
          if (const {'monthly', 'quarterly', 'annually', 'one-time'}.contains(s)) {
            map['frequency'] = s;
          } else {
            map['frequency'] = 'monthly';
          }
        }
        if (map.containsKey('amount') && map['amount'] is num) {
          final num val = map['amount'] as num;
          map['amount'] = val < 0 ? 0.0 : val.toDouble();
        }
        if (map.containsKey('amountPaise') && map['amountPaise'] is num) {
          final num val = map['amountPaise'] as num;
          map['amountPaise'] = val < 0 ? 0 : val.toInt();
        }
        if (map.containsKey('dueDay') && map['dueDay'] is num) {
          final num val = map['dueDay'] as num;
          map['dueDay'] = val < 1 ? 1 : (val > 31 ? 31 : val.toInt());
        }
        if (map.containsKey('isActive')) {
          map['isActive'] = (map['isActive'] == 1 || map['isActive'] == true) ? 1 : 0;
        }
        break;

      case 'FeePayments':
        if (map.containsKey('paymentMethod') && map['paymentMethod'] != null) {
          final s = map['paymentMethod'].toString().trim().toLowerCase();
          if (const {'cash', 'upi', 'card', 'bank_transfer', 'razorpay', 'other'}.contains(s)) {
            map['paymentMethod'] = s;
          } else {
            map['paymentMethod'] = 'cash';
          }
        }
        if (map.containsKey('status') && map['status'] != null) {
          final s = map['status'].toString().trim().toLowerCase();
          if (const {'pending', 'completed', 'success', 'failed', 'refunded'}.contains(s)) {
            map['status'] = s;
          } else {
            map['status'] = 'pending';
          }
        }
        if (map.containsKey('amount') && map['amount'] is num) {
          final num val = map['amount'] as num;
          map['amount'] = val <= 0 ? 0.01 : val.toDouble();
        }
        if (map.containsKey('amountPaise') && map['amountPaise'] is num) {
          final num val = map['amountPaise'] as num;
          map['amountPaise'] = val < 0 ? 0 : val.toInt();
        }
        break;

      case 'AttendanceRecords':
        if (map.containsKey('status') && map['status'] != null) {
          final s = map['status'].toString().trim().toLowerCase();
          switch (s) {
            case 'present':
              map['status'] = 'Present';
              break;
            case 'absent':
              map['status'] = 'Absent';
              break;
            case 'late':
              map['status'] = 'Late';
              break;
            case 'excused':
              map['status'] = 'Excused';
              break;
            default:
              map['status'] = 'Present';
          }
        }
        break;

      case 'Homework':
        if (map.containsKey('submitted') && map['submitted'] is num) {
          final num val = map['submitted'] as num;
          map['submitted'] = val < 0 ? 0 : val.toInt();
        }
        if (map.containsKey('total') && map['total'] is num) {
          final num val = map['total'] as num;
          map['total'] = val < 0 ? 0 : val.toInt();
        }
        if (map.containsKey('isCompleted')) {
          map['isCompleted'] = (map['isCompleted'] == 1 || map['isCompleted'] == true) ? 1 : 0;
        }
        break;

      case 'HomeworkSubmissions':
        if (map.containsKey('status') && map['status'] != null) {
          final s = map['status'].toString().trim().toLowerCase();
          if (const {'submitted', 'graded', 'late', 'missing'}.contains(s)) {
            map['status'] = s;
          } else {
            map['status'] = 'submitted';
          }
        }
        if (map.containsKey('marks') && map['marks'] is num) {
          final num val = map['marks'] as num;
          map['marks'] = val < 0 ? 0.0 : val.toDouble();
        }
        break;

      case 'Notices':
        if (map.containsKey('isUrgent')) {
          map['isUrgent'] = (map['isUrgent'] == 1 || map['isUrgent'] == true) ? 1 : 0;
        }
        if (map.containsKey('isPublished')) {
          map['isPublished'] = (map['isPublished'] == 1 || map['isPublished'] == true) ? 1 : 0;
        }
        break;

      case 'StudyMaterials':
        if (map.containsKey('isPublished')) {
          map['isPublished'] = (map['isPublished'] == 1 || map['isPublished'] == true) ? 1 : 0;
        }
        break;

      case 'Chapters':
        if (map.containsKey('orderIndex') && map['orderIndex'] is num) {
          final num val = map['orderIndex'] as num;
          map['orderIndex'] = val < 0 ? 0 : val.toInt();
        }
        if (map.containsKey('isCompleted')) {
          map['isCompleted'] = (map['isCompleted'] == 1 || map['isCompleted'] == true) ? 1 : 0;
        }
        break;

      case 'LessonPlans':
        if (map.containsKey('durationMinutes') && map['durationMinutes'] is num) {
          final num val = map['durationMinutes'] as num;
          map['durationMinutes'] = val <= 0 ? 60 : val.toInt();
        }
        if (map.containsKey('status') && map['status'] != null) {
          final s = map['status'].toString().trim().toLowerCase();
          if (const {'planned', 'completed', 'cancelled'}.contains(s)) {
            map['status'] = s;
          } else {
            map['status'] = 'planned';
          }
        }
        break;

      case 'Notifications':
        if (map.containsKey('isRead')) {
          map['isRead'] = (map['isRead'] == 1 || map['isRead'] == true) ? 1 : 0;
        }
        break;
    }

    if (map.containsKey('syncStatus')) {
      map['syncStatus'] = (map['syncStatus'] == 1 || map['syncStatus'] == true) ? 1 : 0;
    }

    return map;
  }

  /// Strict insert that never overwrites existing rows (throws on PK conflict).
  /// Use for normal local creates where the ID is newly generated.
  Future<int> insertStrict(String table, Map<String, dynamic> data) async {
    _requireSafeIdentifier(table, 'table');
    final db = await database;
    var map = Map<String, dynamic>.from(data);
    if (syncableTables.contains(table)) {
      if (!map.containsKey('instituteId') || map['instituteId'] == null) {
        if (activeInstituteId != null && activeInstituteId!.isNotEmpty) {
          map['instituteId'] = activeInstituteId;
        } else {
          final settings = await db.query(
            'Settings',
            where: "value LIKE '%\"id\":%'",
            limit: 1,
          );
          if (settings.isNotEmpty) {
            map['instituteId'] = settings.first['key'] as String;
          }
        }
      }
      final instId = map['instituteId']?.toString();
      if (instId != null && instId.isNotEmpty) {
        await ensureInstituteExists(instId);
      }
      map['lastModified'] = DateTime.now().millisecondsSinceEpoch;
      map['syncStatus'] = 0;
    } else if (table == 'Settings') {
      map.putIfAbsent('lastUpdated', () => DateTime.now().millisecondsSinceEpoch);
    }
    map = normalizeRowForTable(table, map);
    final result = await db.insert(
      table,
      map,
      conflictAlgorithm: ConflictAlgorithm.abort,
    );
    if (syncableTables.contains(table)) {
      _notifyLocalDataChanged(table);
    }
    return result;
  }

  /// Explicit upsert that replaces on PK conflict. Use ONLY for remote pulls or deliberate overwrites.
  /// Set [notify] to false for remote cloud pulls to prevent sync loops.
  Future<int> upsert(String table, Map<String, dynamic> data, {bool notify = true}) async {
    _requireSafeIdentifier(table, 'table');
    final db = await database;
    var map = Map<String, dynamic>.from(data);
    if (syncableTables.contains(table)) {
      if (!map.containsKey('instituteId') || map['instituteId'] == null) {
        if (activeInstituteId != null && activeInstituteId!.isNotEmpty) {
          map['instituteId'] = activeInstituteId;
        }
      }
      final instId = map['instituteId']?.toString();
      if (instId != null && instId.isNotEmpty) {
        await ensureInstituteExists(instId);
      }
      map['lastModified'] = DateTime.now().millisecondsSinceEpoch;
      map['syncStatus'] = 1;
    } else if (table == 'Settings') {
      map.putIfAbsent('lastUpdated', () => DateTime.now().millisecondsSinceEpoch);
    }
    map = normalizeRowForTable(table, map);
    final result = await db.insert(
      table,
      map,
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    if (notify && syncableTables.contains(table)) {
      _notifyLocalDataChanged(table);
    }
    return result;
  }

  /// Legacy insert method - delegates to insertStrict for backward compatibility.
  Future<int> insert(String table, Map<String, dynamic> data) async {
    return insertStrict(table, data);
  }

  Future<int> delete(String table, String idColumn, String idValue) async {
    _requireSafeIdentifier(table, 'table');
    _requireSafeIdentifier(idColumn, 'idColumn');
    final db = await database;
    final deleted = await db.delete(table, where: '$idColumn = ?', whereArgs: [idValue]);
    if (deleted > 0 && syncableTables.contains(table)) {
      _notifyLocalDataChanged(table);
    }
    return deleted;
  }

  Future<int> update(String table, Map<String, dynamic> data, String idColumn, String idValue, {bool notify = true}) async {
    _requireSafeIdentifier(table, 'table');
    _requireSafeIdentifier(idColumn, 'idColumn');
    final db = await database;
    var map = Map<String, dynamic>.from(data);
    if (syncableTables.contains(table)) {
      map['lastModified'] = DateTime.now().millisecondsSinceEpoch;
      map['syncStatus'] = 0;
    }
    map = normalizeRowForTable(table, map);
    final updated = await db.update(table, map, where: '$idColumn = ?', whereArgs: [idValue]);
    if (notify && updated > 0 && syncableTables.contains(table)) {
      _notifyLocalDataChanged(table);
    }
    return updated;
  }

  Future<int> markAsSynced(String table, String idColumn, String idValue) async {
    _requireSafeIdentifier(table, 'table');
    _requireSafeIdentifier(idColumn, 'idColumn');
    final db = await database;
    return await db.update(table, {'syncStatus': 1}, where: '$idColumn = ?', whereArgs: [idValue]);
  }

  Future<List<Map<String, dynamic>>> getUnsyncedRecords(String table, {String? instituteId}) async {
    _requireSafeIdentifier(table, 'table');
    final db = await database;
    final scopeId = (instituteId != null && instituteId.isNotEmpty) ? instituteId : activeInstituteId;
    if (syncableTables.contains(table) && scopeId != null && scopeId.isNotEmpty) {
      return await db.query(
        table,
        where: 'syncStatus = ? AND instituteId = ?',
        whereArgs: [0, scopeId],
      );
    }
    return await db.query(table, where: 'syncStatus = ?', whereArgs: [0]);
  }

  Future<List<Map<String, dynamic>>> queryAll(
    String table, {
    String? where,
    List<dynamic>? whereArgs,
    bool enforceTenantScope = true,
  }) async {
    _requireSafeIdentifier(table, 'table');
    final db = await database;
    String? effectiveWhere = where;
    List<dynamic>? effectiveArgs = whereArgs;
    final scopeId = activeInstituteId;
    if (enforceTenantScope && syncableTables.contains(table) && scopeId != null && scopeId.isNotEmpty) {
      if (effectiveWhere == null || effectiveWhere.trim().isEmpty) {
        effectiveWhere = 'instituteId = ?';
        effectiveArgs = [scopeId];
      } else if (!effectiveWhere.contains('instituteId')) {
        effectiveWhere = '($effectiveWhere) AND instituteId = ?';
        effectiveArgs = [...?effectiveArgs, scopeId];
      }
    }
    return await db.query(table, where: effectiveWhere, whereArgs: effectiveArgs);
  }

  final Map<String, Set<String>> _tableColumnsCache = {};

  Future<Set<String>> _getTableColumns(Database db, String table) async {
    _requireSafeIdentifier(table, 'table');
    if (_tableColumnsCache.containsKey(table)) {
      return _tableColumnsCache[table]!;
    }
    final info = await db.rawQuery('PRAGMA table_info($table)');
    final cols = info.map((r) => r['name'] as String).toSet();
    _tableColumnsCache[table] = cols;
    return cols;
  }

  /// JSON fields that need encoding/decoding between Dart objects and SQLite TEXT storage.
  static const Map<String, List<String>> _jsonFieldsByTable = {
    'Homework': ['attachments'],
    'Notices': ['attachments', 'readBy'],
    'HomeworkSubmissions': ['attachmentPaths'],
    'StudyMaterials': ['attachmentPaths'],
    'Chapters': ['topics'],
    'Notifications': ['readBy'],
  };

  /// Encodes JSON array/map fields to TEXT for SQLite storage.
  static Map<String, dynamic> _encodeJsonFields(String table, Map<String, dynamic> data) {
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

  /// Decodes TEXT JSON fields back to Dart List/Map objects.
  static Map<String, dynamic> _decodeJsonFields(String table, Map<String, dynamic> data) {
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

  /// Testing-only access to JSON encoding.
  @visibleForTesting
  static Map<String, dynamic> encodeJsonFieldsForTesting(String table, Map<String, dynamic> data) =>
      _encodeJsonFields(table, data);

  /// Testing-only access to JSON decoding.
  @visibleForTesting
  static Map<String, dynamic> decodeJsonFieldsForTesting(String table, Map<String, dynamic> data) =>
      _decodeJsonFields(table, data);

  /// Inserts or updates a record received from remote Firestore sync.
  /// Resolves conflicts: if the local record has unsynced changes (syncStatus = 0)
  /// and local lastModified > remote lastModified, the local change wins.
  /// Otherwise, updates SQLite and sets syncStatus = 1 (already synced)
  /// preserving remote lastModified.
  Future<void> insertOrUpdateFromRemote(String table, Map<String, dynamic> remoteData, String idColumn) async {
    _requireSafeIdentifier(table, 'table');
    _requireSafeIdentifier(idColumn, 'idColumn');
    final db = await database;
    final idVal = remoteData[idColumn]?.toString();
    if (idVal == null) return;

    final existing = await db.query(table, where: '$idColumn = ?', whereArgs: [idVal], limit: 1);
    final remoteModified = (remoteData['lastModified'] as num?)?.toInt() ?? 0;

    if (existing.isNotEmpty) {
      final localRow = existing.first;
      final localStatus = (localRow['syncStatus'] as num?)?.toInt() ?? 0;
      final localModified = (localRow['lastModified'] as num?)?.toInt() ?? 0;

      // Conflict resolution: Preserve pending local edits (syncStatus == 0) unless remote is strictly newer.
      if (localStatus == 0 && localModified >= remoteModified) {
        AppLogger.info('Sync conflict: Local record $idVal in $table is newer or pending ($localModified >= $remoteModified). Keeping local edit.');
        return;
      }
    }

    final validCols = await _getTableColumns(db, table);
    final preNormalized = Map<String, dynamic>.from(remoteData);
    if (table == 'Students') {
      if ((preNormalized['rollNo'] == null || preNormalized['rollNo'].toString().trim().isEmpty) &&
          preNormalized['rollNumber'] != null) {
        preNormalized['rollNo'] = preNormalized['rollNumber'].toString();
      }
    }
    final sanitizedData = <String, dynamic>{};
    for (final entry in preNormalized.entries) {
      if (validCols.contains(entry.key)) {
        sanitizedData[entry.key] = entry.value;
      }
    }
    // Encode JSON array/map fields from Firestore into TEXT for SQLite storage
    final encodedData = _encodeJsonFields(table, sanitizedData);
    encodedData['syncStatus'] = 1;
    encodedData['lastModified'] = remoteModified > 0 ? remoteModified : DateTime.now().millisecondsSinceEpoch;

    final normalized = normalizeRowForTable(table, encodedData);

    final instId = normalized['instituteId']?.toString();
    if (instId != null && instId.isNotEmpty) {
      await ensureInstituteExists(instId);
    }

    if (table == 'FeePayments' || table == 'AttendanceRecords' || table == 'HomeworkSubmissions') {
      final stuId = normalized['studentId']?.toString();
      if (stuId != null && stuId.isNotEmpty && instId != null && instId.isNotEmpty) {
        await ensureStudentExists(
          stuId,
          instId,
          name: normalized['studentName']?.toString(),
          batch: normalized['batch']?.toString(),
        );
      }
    }
    if (table == 'HomeworkSubmissions') {
      final hwId = normalized['homeworkId']?.toString();
      if (hwId != null && hwId.isNotEmpty && instId != null && instId.isNotEmpty) {
        await ensureHomeworkExists(hwId, instId, batch: normalized['batch']?.toString());
      }
    }

    // Unambiguously resolve batch <-> batchId for remote student records without inventing arbitrary assignments
    if (table == 'Students' && instId != null && instId.isNotEmpty) {
      final hasBatchId = normalized['batchId'] != null &&
          normalized['batchId'].toString().trim().isNotEmpty;
      final hasBatchName = normalized['batch'] != null &&
          normalized['batch'].toString().trim().isNotEmpty;
      if (!hasBatchId && hasBatchName) {
        final bMatches = await db.query(
          'Batches',
          columns: ['id'],
          where: 'instituteId = ? AND LOWER(TRIM(name)) = ?',
          whereArgs: [instId, normalized['batch'].toString().trim().toLowerCase()],
          limit: 2,
        );
        if (bMatches.length == 1) {
          normalized['batchId'] = bMatches.first['id'];
        }
      } else if (hasBatchId && !hasBatchName) {
        final bById = await db.query(
          'Batches',
          columns: ['name'],
          where: 'instituteId = ? AND id = ?',
          whereArgs: [instId, normalized['batchId'].toString().trim()],
          limit: 1,
        );
        if (bById.isNotEmpty) {
          normalized['batch'] = bById.first['name'];
        }
      }
    }

    // Prevent sync from reintroducing duplicate active roll numbers or deleting old student rows via REPLACE
    if (table == 'Students' &&
        (normalized['status']?.toString().trim().toLowerCase() ?? 'active') == 'active' &&
        instId != null &&
        instId.isNotEmpty) {
      final batchVal = (normalized['batch'] ?? '').toString().trim().toLowerCase();
      final rollVal = (normalized['rollNo'] ?? '').toString().trim().toLowerCase();
      if (batchVal.isNotEmpty && rollVal.isNotEmpty) {
        final dupActive = await db.query(
          'Students',
          where: 'instituteId = ? AND LOWER(TRIM(batch)) = ? AND LOWER(TRIM(rollNo)) = ? AND LOWER(TRIM(status)) = ? AND id != ?',
          whereArgs: [instId, batchVal, rollVal, 'active', idVal],
          limit: 1,
        );
        if (dupActive.isNotEmpty) {
          AppLogger.warning(
            'Sync conflict: Remote active student $idVal duplicates roll "$rollVal" in batch "$batchVal" held by ${dupActive.first['id']}. Skipping overwrite to preserve active roll uniqueness.',
          );
          return;
        }
      }
    }

    // Write remote data directly so syncStatus=1 and remote lastModified are preserved
    if (existing.isNotEmpty) {
      await db.update(table, normalized, where: '$idColumn = ?', whereArgs: [idVal]);
    } else {
      await db.insert(
        table,
        normalized,
        conflictAlgorithm: table == 'Students' ? ConflictAlgorithm.abort : ConflictAlgorithm.replace,
      );
    }
  }

  /// Applies a remote Firestore deletion to SQLite without creating a DeletedRecords tombstone
  /// or emitting onLocalDataChanged (preventing listener-triggered sync loops).
  /// Preserves pending local unsynced edits (`syncStatus == 0`) unless [remoteDeletedAtMs] is strictly newer.
  Future<bool> deleteFromRemote(
    String table,
    String idColumn,
    String idVal, {
    int remoteDeletedAtMs = 0,
  }) async {
    _requireSafeIdentifier(table, 'table');
    _requireSafeIdentifier(idColumn, 'idColumn');
    final db = await database;
    final existing = await db.query(table, where: '$idColumn = ?', whereArgs: [idVal], limit: 1);
    if (existing.isEmpty) return false;

    final localRow = existing.first;
    final localStatus = (localRow['syncStatus'] as num?)?.toInt() ?? 0;
    final localModified = (localRow['lastModified'] as num?)?.toInt() ?? 0;
    if (localStatus == 0 && localModified >= remoteDeletedAtMs) {
      AppLogger.info('Sync conflict: Local pending edit for $idVal in $table kept over remote deletion.');
      return false;
    }

    final count = await db.delete(table, where: '$idColumn = ?', whereArgs: [idVal]);
    return count > 0;
  }

  /// Records a local deletion into DeletedRecords so it can be pushed as a tombstone to Firestore,
  /// and then removes the row from the local SQLite table.
  Future<int> recordLocalDeletion(String table, String idColumn, String idValue, String instituteId) async {
    _requireSafeIdentifier(table, 'table');
    _requireSafeIdentifier(idColumn, 'idColumn');
    final db = await database;
    final deleted = await db.transaction((txn) async {
      await txn.insert('DeletedRecords', {
        'tableName': table,
        'recordId': idValue,
        'instituteId': instituteId,
        'deletedAt': DateTime.now().millisecondsSinceEpoch,
      });
      return await txn.delete(table, where: '$idColumn = ?', whereArgs: [idValue]);
    });
    if (syncableTables.contains(table)) {
      _notifyLocalDataChanged(table);
    }
    return deleted;
  }

  /// Queries batch and active student counts directly from SQLite,
  /// scoped to [instituteId] (or [activeInstituteId]) when provided.
  Future<({int batches, int students})> getInstituteCounts({
    String? instituteId,
  }) async {
    final db = await database;
    final scopeId =
        (instituteId != null && instituteId.isNotEmpty) ? instituteId : activeInstituteId;

    int countFromResult(List<Map<String, dynamic>> rows) {
      if (rows.isEmpty) return 0;
      return (rows.first['count'] as num?)?.toInt() ?? 0;
    }

    if (scopeId != null && scopeId.isNotEmpty) {
      final batchRows = await db.rawQuery(
        'SELECT COUNT(*) as count FROM Batches WHERE instituteId = ?',
        [scopeId],
      );
      final studentRows = await db.rawQuery(
        "SELECT COUNT(*) as count FROM Students WHERE instituteId = ? AND LOWER(COALESCE(status, 'active')) = 'active'",
        [scopeId],
      );
      return (
        batches: countFromResult(batchRows),
        students: countFromResult(studentRows),
      );
    }

    final batchRows = await db.rawQuery('SELECT COUNT(*) as count FROM Batches');
    final studentRows = await db.rawQuery(
      "SELECT COUNT(*) as count FROM Students WHERE LOWER(COALESCE(status, 'active')) = 'active'",
    );
    return (
      batches: countFromResult(batchRows),
      students: countFromResult(studentRows),
    );
  }

  /// Deletes a record and records a cloud sync tombstone whenever an institute scope is
  /// provided, active, or stored on the existing row.
  Future<int> deleteWithSyncTombstone(
    String table,
    String idColumn,
    String idValue, {
    String? instituteId,
  }) async {
    _requireSafeIdentifier(table, 'table');
    _requireSafeIdentifier(idColumn, 'idColumn');
    var scopeId = (instituteId != null && instituteId.isNotEmpty)
        ? instituteId
        : activeInstituteId;
    if (scopeId == null || scopeId.isEmpty) {
      try {
        final db = await database;
        final rows = await db.query(
          table,
          columns: ['instituteId'],
          where: '$idColumn = ?',
          whereArgs: [idValue],
          limit: 1,
        );
        if (rows.isNotEmpty) {
          final rowInst = rows.first['instituteId']?.toString();
          if (rowInst != null && rowInst.isNotEmpty) {
            scopeId = rowInst;
          }
        }
      } catch (_) {}
    }
    if (scopeId != null && scopeId.isNotEmpty) {
      return await recordLocalDeletion(table, idColumn, idValue, scopeId);
    }
    return await delete(table, idColumn, idValue);
  }

  /// Returns total count of all unsynced records (syncStatus == 0) across all syncable tables
  /// plus any pending DeletedRecords, scoped cleanly by instituteId when active.
  Future<int> getUnsyncedCountAllTables(List<String> syncableTables, {String? instituteId}) async {
    final db = await database;
    final scopeId = (instituteId != null && instituteId.isNotEmpty) ? instituteId : activeInstituteId;
    int totalUnsynced = 0;
    for (final table in syncableTables) {
      _requireSafeIdentifier(table, 'table');
      try {
        final result = (scopeId != null && scopeId.isNotEmpty)
            ? await db.rawQuery(
                'SELECT COUNT(*) as count FROM $table WHERE syncStatus = 0 AND instituteId = ?',
                [scopeId],
              )
            : await db.rawQuery('SELECT COUNT(*) as count FROM $table WHERE syncStatus = 0');
        if (result.isNotEmpty) {
          totalUnsynced += (result.first['count'] as num?)?.toInt() ?? 0;
        }
      } catch (e) {
        AppLogger.warning('Error querying unsynced count in $table: $e');
      }
    }

    try {
      final delResult = (scopeId != null && scopeId.isNotEmpty)
          ? await db.rawQuery('SELECT COUNT(*) as count FROM DeletedRecords WHERE instituteId = ?', [scopeId])
          : await db.rawQuery('SELECT COUNT(*) as count FROM DeletedRecords');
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

  /// Store or update a setting string in the Settings table without triggering FK cascades.
  Future<void> setSetting(String key, String value) async {
    final db = await database;
    final payload = {
      'value': value,
      'lastUpdated': DateTime.now().millisecondsSinceEpoch,
    };
    final updated = await db.update(
      'Settings',
      payload,
      where: 'key = ?',
      whereArgs: [key],
    );
    if (updated == 0) {
      await db.insert(
        'Settings',
        {'key': key, ...payload},
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
    }
    if ((key.startsWith('staff_directory_dirty_') ||
            key.startsWith('institute_timetable_dirty_') ||
            key.startsWith('institute_holidays_dirty_')) &&
        value == '1') {
      _notifyLocalDataChanged(key);
    }
  }

  /// Ensures that a primary institute setting row exists in Settings(key)
  /// satisfying FOREIGN KEY (instituteId) REFERENCES Settings(key) ON DELETE CASCADE.
  Future<void> ensureInstituteExists(String instituteId, {String? name, String? email}) async {
    if (instituteId.isEmpty) return;
    final db = await database;
    final existing = await db.query('Settings', where: 'key = ?', whereArgs: [instituteId], limit: 1);
    if (existing.isEmpty) {
      final valueMap = {
        'id': instituteId,
        'name': name?.isNotEmpty == true ? name! : 'RyuBreed Institute',
        'email': email ?? '',
        'createdAt': DateTime.now().millisecondsSinceEpoch,
      };
      await db.insert(
        'Settings',
        {
          'key': instituteId,
          'value': jsonEncode(valueMap),
          'lastUpdated': DateTime.now().millisecondsSinceEpoch,
        },
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
    } else if ((name != null && name.isNotEmpty) || (email != null && email.isNotEmpty)) {
      await updateInstituteSetting(instituteId, name: name, email: email);
    }
  }

  /// Updates an existing Settings profile entry for [instituteId] without breaking FK references.
  Future<void> updateInstituteSetting(String instituteId, {String? name, String? email}) async {
    if (instituteId.isEmpty) return;
    final db = await database;
    final existing = await db.query('Settings', where: 'key = ?', whereArgs: [instituteId], limit: 1);
    Map<String, dynamic> map = {'id': instituteId};
    if (existing.isNotEmpty && existing.first['value'] is String) {
      try {
        map = Map<String, dynamic>.from(jsonDecode(existing.first['value'] as String) as Map);
      } catch (_) {}
    }
    if (name != null && name.isNotEmpty) map['name'] = name;
    if (email != null && email.isNotEmpty) map['email'] = email;
    map['updatedAt'] = DateTime.now().millisecondsSinceEpoch;
    final updated = await db.update(
      'Settings',
      {
        'value': jsonEncode(map),
        'lastUpdated': DateTime.now().millisecondsSinceEpoch,
      },
      where: 'key = ?',
      whereArgs: [instituteId],
    );
    if (updated == 0) {
      await db.insert(
        'Settings',
        {
          'key': instituteId,
          'value': jsonEncode(map),
          'lastUpdated': DateTime.now().millisecondsSinceEpoch,
        },
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
    }
  }

  /// Ensures a referenced student exists to prevent foreign key errors on Attendance/Payments/Submissions.
  Future<void> ensureStudentExists(String studentId, String instituteId, {String? name, String? batch}) async {
    if (studentId.isEmpty || instituteId.isEmpty) return;
    final db = await database;
    await ensureInstituteExists(instituteId);
    final existing = await db.query('Students', where: 'id = ?', whereArgs: [studentId], limit: 1);
    if (existing.isEmpty) {
      await db.insert(
        'Students',
        {
          'id': studentId,
          'instituteId': instituteId,
          'studentId': 'STD-AUTO',
          'name': name?.isNotEmpty == true ? name! : 'Student',
          'batch': batch?.isNotEmpty == true ? batch! : 'General',
          'rollNo': '0',
          'attendancePct': 0.0,
          'feeDue': 0.0,
          'feePaid': 0.0,
          'status': 'active',
          'admissionDate': DateTime.now().millisecondsSinceEpoch,
          'attendanceToday': 'Present',
          'avatarUrl': '👨‍🎓',
          'recentRank': '-',
          'syncStatus': 1,
          'lastModified': DateTime.now().millisecondsSinceEpoch,
        },
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
    }
  }

  /// Ensures a referenced homework assignment exists to prevent foreign key errors on HomeworkSubmissions.
  Future<void> ensureHomeworkExists(String homeworkId, String instituteId, {String? batch}) async {
    if (homeworkId.isEmpty || instituteId.isEmpty) return;
    final db = await database;
    await ensureInstituteExists(instituteId);
    final existing = await db.query('Homework', where: 'id = ?', whereArgs: [homeworkId], limit: 1);
    if (existing.isEmpty) {
      await db.insert(
        'Homework',
        {
          'id': homeworkId,
          'instituteId': instituteId,
          'title': 'Restored Assignment',
          'batch': batch?.isNotEmpty == true ? batch! : 'General',
          'subject': 'General',
          'deadline': DateTime.now().toIso8601String(),
          'submitted': 0,
          'total': 0,
          'isCompleted': 0,
          'syncStatus': 1,
          'lastModified': DateTime.now().millisecondsSinceEpoch,
        },
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
    }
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
