import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:excel/excel.dart';
import 'package:ryubreedacedemia/database/sqlite_service.dart';
import 'package:ryubreedacedemia/services/backup_service.dart';
import 'package:ryubreedacedemia/features/students/services/student_excel_service.dart';
import 'package:ryubreedacedemia/state/app_state.dart';
import 'package:ryubreedacedemia/sync/sync_manager.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Database testDb;
  late SQLiteService dbService;

  setUp(() async {
    dbService = SQLiteService();
    testDb = await openDatabase(
      inMemoryDatabasePath,
      version: 6,
      onCreate: (db, version) async {
        await db.execute('PRAGMA foreign_keys = OFF;');
        await db.execute('''
          CREATE TABLE Settings (
            key TEXT PRIMARY KEY,
            value TEXT,
            lastUpdated INTEGER
          );
        ''');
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
            attendancePct REAL DEFAULT 0,
            feeDue REAL DEFAULT 0,
            feePaid REAL DEFAULT 0,
            feeDuePaise INTEGER DEFAULT 0,
            feePaidPaise INTEGER DEFAULT 0,
            status TEXT DEFAULT 'active',
            admissionDate INTEGER NOT NULL,
            attendanceToday TEXT DEFAULT 'Present',
            avatarUrl TEXT,
            recentRank TEXT,
            syncStatus INTEGER DEFAULT 0,
            lastModified INTEGER NOT NULL
          );
        ''');
        await db.execute('''
          CREATE TABLE Batches (
            id TEXT PRIMARY KEY,
            instituteId TEXT NOT NULL,
            name TEXT NOT NULL,
            subject TEXT NOT NULL,
            time TEXT NOT NULL,
            room TEXT,
            capacity INTEGER DEFAULT 30,
            enrolled INTEGER DEFAULT 0,
            teacher TEXT,
            badgeColor INTEGER,
            syncStatus INTEGER DEFAULT 0,
            lastModified INTEGER NOT NULL
          );
        ''');
        await db.execute('''
          CREATE TABLE FeePayments (
            id TEXT PRIMARY KEY,
            instituteId TEXT NOT NULL,
            studentId TEXT NOT NULL,
            studentName TEXT NOT NULL,
            batch TEXT NOT NULL,
            amount REAL NOT NULL,
            amountPaise INTEGER DEFAULT 0,
            paymentMethod TEXT NOT NULL,
            receiptNo TEXT NOT NULL,
            paymentDate INTEGER NOT NULL,
            notes TEXT,
            status TEXT DEFAULT 'pending',
            syncStatus INTEGER DEFAULT 0,
            lastModified INTEGER NOT NULL
          );
        ''');
        await db.execute('''
          CREATE TABLE FeeStructures (
            id TEXT PRIMARY KEY,
            instituteId TEXT NOT NULL,
            batchId TEXT NOT NULL,
            batchName TEXT NOT NULL,
            amount REAL NOT NULL,
            amountPaise INTEGER DEFAULT 0,
            frequency TEXT NOT NULL,
            dueDay INTEGER NOT NULL,
            description TEXT,
            isActive INTEGER DEFAULT 1,
            syncStatus INTEGER DEFAULT 0,
            lastModified INTEGER NOT NULL
          );
        ''');
        await db.execute('''
          CREATE TABLE AttendanceRecords (
            id TEXT PRIMARY KEY,
            instituteId TEXT NOT NULL,
            studentId TEXT NOT NULL,
            studentName TEXT NOT NULL,
            batch TEXT NOT NULL,
            date TEXT NOT NULL,
            status TEXT DEFAULT 'Present',
            markedBy TEXT,
            markedAt INTEGER,
            syncStatus INTEGER DEFAULT 0,
            lastModified INTEGER NOT NULL
          );
        ''');
        await db.execute('''
          CREATE TABLE Homework (
            id TEXT PRIMARY KEY,
            instituteId TEXT NOT NULL,
            title TEXT NOT NULL,
            batch TEXT NOT NULL,
            subject TEXT NOT NULL,
            deadline TEXT NOT NULL,
            submitted INTEGER DEFAULT 0,
            total INTEGER DEFAULT 0,
            isCompleted INTEGER DEFAULT 0,
            attachments TEXT,
            syncStatus INTEGER DEFAULT 0,
            lastModified INTEGER NOT NULL
          );
        ''');
        await db.execute('''
          CREATE TABLE Tests (
            id TEXT PRIMARY KEY,
            instituteId TEXT NOT NULL,
            title TEXT NOT NULL,
            subject TEXT NOT NULL,
            batch TEXT NOT NULL,
            date TEXT NOT NULL,
            totalMarks INTEGER DEFAULT 100,
            avgScore REAL DEFAULT 0,
            topPerformer TEXT,
            status TEXT DEFAULT 'scheduled',
            syncStatus INTEGER DEFAULT 0,
            lastModified INTEGER NOT NULL
          );
        ''');
        await db.execute('''
          CREATE TABLE Notices (
            id TEXT PRIMARY KEY,
            instituteId TEXT NOT NULL,
            title TEXT NOT NULL,
            message TEXT NOT NULL,
            date TEXT NOT NULL,
            target TEXT NOT NULL,
            isUrgent INTEGER DEFAULT 0,
            type TEXT DEFAULT 'general',
            attachments TEXT,
            scheduledAt INTEGER,
            isPublished INTEGER DEFAULT 1,
            readBy TEXT,
            syncStatus INTEGER DEFAULT 0,
            lastModified INTEGER NOT NULL
          );
        ''');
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
          );
        ''');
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
          );
        ''');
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
          );
        ''');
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
          );
        ''');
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
            readBy TEXT,
            syncStatus INTEGER DEFAULT 0,
            lastModified INTEGER
          );
        ''');
        await db.execute('''
          CREATE TABLE DeletedRecords (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            tableName TEXT,
            recordId TEXT,
            instituteId TEXT,
            deletedAt INTEGER
          );
        ''');
      },
    );
    dbService.setDatabaseForTesting(testDb);
  });

  tearDown(() async {
    await testDb.close();
  });

  group('Phase 3 — Database Integrity & Automated Diagnostics', () {
    test('checkIntegrity() executes PRAGMA integrity_check and confirms database health', () async {
      final isHealthy = await dbService.checkIntegrity();
      expect(isHealthy, isTrue);
    });
  });

  group('Phase 3 — BackupService Full Offline Export & Import', () {
    test('exportFullBackup produces valid schema format with record counts and preserved settings', () async {
      // Seed test data
      await testDb.insert('Students', {
        'id': 'std_1',
        'instituteId': 'inst_apex',
        'studentId': 'STD-001',
        'name': 'Rahul Sharma',
        'batch': 'Batch A',
        'rollNo': '1',
        'admissionDate': 1700000000000,
        'syncStatus': 0,
        'lastModified': 1700000000000,
      });

      await testDb.insert('Batches', {
        'id': 'batch_1',
        'instituteId': 'inst_apex',
        'name': 'Batch A',
        'subject': 'Mathematics',
        'time': '9:00 AM',
        'capacity': 30,
        'enrolled': 1,
        'syncStatus': 0,
        'lastModified': 1700000000000,
      });

      await testDb.insert('Settings', {
        'key': 'staff_directory_v1',
        'value': jsonEncode([{'id': 'st_1', 'name': 'Prof. Gupta', 'role': 'teacher'}]),
        'lastUpdated': 1700000000000,
      });

      final backup = await BackupService.instance.exportFullBackup(
        instituteId: 'inst_apex',
        instituteName: 'Apex Institute',
        instituteEmail: 'apex@example.com',
      );

      expect(backup['format'], equals('ryubreed_backup_v2'));
      expect(backup['version'], equals(2));
      expect(backup['institute']['id'], equals('inst_apex'));
      expect(backup['stats']['Students'], equals(1));
      expect(backup['stats']['Batches'], equals(1));
      expect(backup['data']['Students'].length, equals(1));
      expect(backup['data']['Batches'].length, equals(1));
      expect(backup['settings']['staff_directory_v1'], isNotNull);
    });

    test('importFullBackup validates format, inserts records transactionally, and reports counts', () async {
      final payload = {
        'format': 'ryubreed_backup_v2',
        'version': 2,
        'institute': {'id': 'inst_apex'},
        'data': {
          'Students': [
            {
              'id': 'std_import_1',
              'studentId': 'STD-999',
              'name': 'Imported Student',
              'batch': 'Batch Imported',
              'rollNo': '99',
              'admissionDate': 1700000000000,
            }
          ],
          'Batches': [
            {
              'id': 'batch_import_1',
              'name': 'Batch Imported',
              'subject': 'Physics',
              'time': '11:00 AM',
            }
          ],
          'Notices': [
            {
              'id': 'notice_import_1',
              'title': 'Welcome Notice',
              'message': 'Welcome to imported institute',
              'date': '2026-11-05',
              'target': 'All Students',
            }
          ]
        },
        'settings': {
          'timetable_slots_v1': jsonEncode([{'day': 'Monday', 'subject': 'Physics'}]),
        }
      };

      final result = await BackupService.instance.importFullBackup(
        payload,
        instituteId: 'inst_apex',
      );

      expect(result.success, isTrue);
      expect(result.totalRecordsImported, equals(3));
      expect(result.tableCounts['Students'], equals(1));
      expect(result.tableCounts['Batches'], equals(1));
      expect(result.tableCounts['Notices'], equals(1));

      // Verify in SQLite
      final students = await testDb.query('Students', where: 'id = ?', whereArgs: ['std_import_1']);
      expect(students.isNotEmpty, isTrue);
      expect(students.first['name'], equals('Imported Student'));
      expect(students.first['instituteId'], equals('inst_apex'));
      expect(students.first['syncStatus'], equals(0)); // Marked unsynced for propagation

      final settings = await testDb.query('Settings', where: 'key = ?', whereArgs: ['timetable_slots_v1']);
      expect(settings.isNotEmpty, isTrue);
    });

    test('importFullBackup rejects payload missing data block', () async {
      final invalidPayload = {'format': 'unknown'};
      final result = await BackupService.instance.importFullBackup(
        invalidPayload,
        instituteId: 'inst_apex',
      );
      expect(result.success, isFalse);
      expect(result.message, contains('missing root "data" object'));
    });
  });

  group('Phase 3 — Student Excel Export Workflow', () {
    test('exportStudentsToExcel produces valid spreadsheet with headers and student records', () {
      final sampleStudents = [
        StudentModel(
          id: 's1',
          studentId: 'STD-101',
          name: 'Priya Sharma',
          batch: 'Science 10',
          rollNo: '101',
          phone: '9876543210',
          parentName: 'Ramesh Sharma',
          parentPhone: '9876543211',
          attendancePct: 98.5,
          feeDue: 250.0,
          feePaid: 5000.0,
          status: 'Active',
          admissionDate: DateTime(2025, 6, 1),
          avatarUrl: '👩‍🎓',
          recentRank: '#1',
        ),
      ];

      final excelBytes = StudentExcelService.exportStudentsToExcel(sampleStudents);
      expect(excelBytes, isNotEmpty);

      // Verify workbook content using Excel parser
      final excel = Excel.decodeBytes(excelBytes);
      final defaultSheet = excel.getDefaultSheet() ?? 'Sheet1';
      final sheet = excel[defaultSheet];

      expect(sheet.maxRows, greaterThanOrEqualTo(2)); // Header + 1 row
      final headerRow = sheet.row(0);
      expect(headerRow[0]?.value.toString(), equals('Student ID'));
      expect(headerRow[1]?.value.toString(), equals('Student Name'));
      expect(headerRow[3]?.value.toString(), equals('Batch'));

      final dataRow = sheet.row(1);
      expect(dataRow[0]?.value.toString(), equals('STD-101'));
      expect(dataRow[1]?.value.toString(), equals('Priya Sharma'));
      expect(dataRow[3]?.value.toString(), equals('Science 10'));
    });
  });

  group('Phase 3 — Offline Pending Changes & Sync Consistency', () {
    test('getUnsyncedCountAllTables counts unsynced records and DeletedRecords accurately', () async {
      expect(await dbService.getUnsyncedCountAllTables(SyncManager.allSyncableTables), equals(0));

      await testDb.insert('Students', {
        'id': 's_unsynced_1',
        'instituteId': 'inst_apex',
        'studentId': 'STD-001',
        'name': 'New Student',
        'batch': 'Batch A',
        'rollNo': '1',
        'admissionDate': 1700000000000,
        'syncStatus': 0, // Unsynced
        'lastModified': 1700000000000,
      });

      await testDb.insert('Batches', {
        'id': 'b_synced_1',
        'instituteId': 'inst_apex',
        'name': 'Batch A',
        'subject': 'Math',
        'time': '9:00 AM',
        'syncStatus': 1, // Synced
        'lastModified': 1700000000000,
      });

      await testDb.insert('DeletedRecords', {
        'tableName': 'Students',
        'recordId': 's_old',
        'instituteId': 'inst_apex',
        'deletedAt': 1700000000000,
      });

      final count = await dbService.getUnsyncedCountAllTables(SyncManager.allSyncableTables);
      expect(count, equals(2)); // 1 unsynced student + 1 deleted tombstone
    });

    test('AppState refreshPendingChangesCount persists count across state reload', () async {
      await testDb.insert('Students', {
        'id': 's_persist_1',
        'instituteId': 'inst_test',
        'studentId': 'STD-777',
        'name': 'Persistent Student',
        'batch': 'Batch X',
        'rollNo': '77',
        'admissionDate': 1700000000000,
        'syncStatus': 0,
        'lastModified': 1700000000000,
      });

      final appState = AppState();
      expect(appState.pendingChangesCount, equals(0));

      await appState.refreshPendingChangesCount();
      expect(appState.pendingChangesCount, equals(1));
    });
  });
}
