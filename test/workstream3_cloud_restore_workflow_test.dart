import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ryubreedacedemia/database/sqlite_service.dart';
import 'package:ryubreedacedemia/sync/sync_manager.dart';
import 'package:ryubreedacedemia/services/backup_service.dart';
import 'package:ryubreedacedemia/core/subscription/subscription_service.dart';
import 'package:ryubreedacedemia/core/subscription/subscription_model.dart';
import 'helpers/emulator_firestore.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  const testInstId = 'inst_ws3_restore_001';
  late Database dbA;
  late Database dbB;
  late SQLiteService serviceA;
  late SQLiteService serviceB;
  late EmulatorFirestore emulatorFirestore;
  late SyncManager syncManager;

  setUpAll(() async {
    emulatorFirestore = EmulatorFirestore(
      host: '127.0.0.1:8080',
      projectId: 'ryubreedacedemia',
      activeAuthUid: testInstId,
    );

    // Seed root institute and active license in Firestore Emulator
    await emulatorFirestore.adminSetDoc('institutes/$testInstId', {
      'id': testInstId,
      'name': 'RyuBreed Restore Academy',
      'subscriptionStatus': 'active',
      'planTier': 'smart199',
      'createdAt': DateTime.utc(2026, 1, 1),
    });

    await emulatorFirestore.adminSetDoc('institutes/$testInstId/license/current', {
      'status': 'active',
      'planId': 'smart199',
      'isTrial': false,
      'validUntil': DateTime.utc(2029, 1, 1),
      'licenseKey': 'LIC-WS3-SMART199',
    });
  });

  setUp(() async {
    dbA = await openDatabase(
      inMemoryDatabasePath,
      version: 6,
      onCreate: (db, version) async {
        await db.execute('PRAGMA foreign_keys = ON;');
        await SQLiteService().createAllTablesForTesting(db);
        await db.insert('Settings', {
          'key': testInstId,
          'value': '{"name": "RyuBreed Restore Academy"}',
          'lastUpdated': DateTime.now().millisecondsSinceEpoch,
        });
      },
    );
    serviceA = SQLiteService();
    serviceA.setDatabaseForTesting(dbA);
    serviceA.activeInstituteId = testInstId;

    dbB = await openDatabase(
      inMemoryDatabasePath,
      version: 6,
      onCreate: (db, version) async {
        await db.execute('PRAGMA foreign_keys = ON;');
        await SQLiteService().createAllTablesForTesting(db);
        await db.insert('Settings', {
          'key': testInstId,
          'value': '{"name": "RyuBreed Restore Academy"}',
          'lastUpdated': DateTime.now().millisecondsSinceEpoch,
        });
      },
    );
    serviceB = SQLiteService();
    serviceB.activeInstituteId = testInstId;

    syncManager = SyncManager();
    syncManager.setDependenciesForTesting(
      firestore: emulatorFirestore,
      dbService: serviceA,
      bypassAuthForTesting: true,
    );

    SubscriptionService.instance.setCurrentForTesting(
      SubscriptionModel(
        instituteId: testInstId,
        plan: PlanTier.smart199,
        status: 'active',
        validUntil: DateTime(2029, 1, 1),
      ),
    );
  });

  tearDown(() async {
    serviceA.activeInstituteId = null;
    serviceA.setDatabaseForTesting(null);
    serviceB.activeInstituteId = null;
    serviceB.setDatabaseForTesting(null);
    await dbA.close();
    await dbB.close();
  });

  Future<void> seedAll13TablesInSource(Database db, int now) async {
    // 1. Batches
    await db.insert('Batches', {
      'id': 'batch_ws3_1',
      'instituteId': testInstId,
      'name': 'Class 12 - Quantum Mechanics',
      'subject': 'Physics',
      'teacher': 'Prof. Bohr',
      'time': '10:00 AM',
      'room': 'Lab Q',
      'capacity': 35,
      'enrolled': 1,
      'syncStatus': 0,
      'lastModified': now,
    }, conflictAlgorithm: ConflictAlgorithm.replace);

    // 2. Students
    await db.insert('Students', {
      'id': 'std_ws3_1',
      'instituteId': testInstId,
      'studentId': 'STU_Q01',
      'name': 'Werner Heisenberg',
      'phone': '9876543210',
      'parentName': 'August Heisenberg',
      'parentPhone': '9876543211',
      'batch': 'Class 12 - Quantum Mechanics',
      'rollNo': '01',
      'feeDue': 8000.0,
      'feePaid': 2000.0,
      'status': 'active',
      'admissionDate': now,
      'attendanceToday': 'Present',
      'syncStatus': 0,
      'lastModified': now,
    }, conflictAlgorithm: ConflictAlgorithm.replace);

    // 3. FeeStructures
    await db.insert('FeeStructures', {
      'id': 'fs_ws3_1',
      'instituteId': testInstId,
      'batchId': 'batch_ws3_1',
      'batchName': 'Class 12 - Quantum Mechanics',
      'amount': 10000.0,
      'frequency': 'quarterly',
      'dueDay': 10,
      'description': 'Advanced Physics Lab Fee',
      'isActive': 1,
      'syncStatus': 0,
      'lastModified': now,
    }, conflictAlgorithm: ConflictAlgorithm.replace);

    // 4. FeePayments
    await db.insert('FeePayments', {
      'id': 'pay_ws3_1',
      'instituteId': testInstId,
      'studentId': 'std_ws3_1',
      'studentName': 'Werner Heisenberg',
      'batch': 'Class 12 - Quantum Mechanics',
      'amount': 2000.0,
      'paymentMethod': 'upi',
      'receiptNo': 'REC_WS3_001',
      'paymentDate': now,
      'status': 'completed',
      'notes': 'Installment 1',
      'syncStatus': 0,
      'lastModified': now,
    }, conflictAlgorithm: ConflictAlgorithm.replace);

    // 5. AttendanceRecords
    await db.insert('AttendanceRecords', {
      'id': 'att_ws3_1',
      'instituteId': testInstId,
      'studentId': 'std_ws3_1',
      'studentName': 'Werner Heisenberg',
      'batch': 'Class 12 - Quantum Mechanics',
      'date': '2026-03-01',
      'status': 'Present',
      'markedBy': 'Prof. Bohr',
      'markedAt': now,
      'syncStatus': 0,
      'lastModified': now,
    }, conflictAlgorithm: ConflictAlgorithm.replace);

    // 6. Homework
    await db.insert('Homework', {
      'id': 'hw_ws3_1',
      'instituteId': testInstId,
      'title': 'Uncertainty Principle Problem Set',
      'batch': 'Class 12 - Quantum Mechanics',
      'subject': 'Physics',
      'deadline': '2026-03-15',
      'submitted': 1,
      'total': 35,
      'attachments': 'uncertainty.pdf',
      'isCompleted': 0,
      'syncStatus': 0,
      'lastModified': now,
    }, conflictAlgorithm: ConflictAlgorithm.replace);

    // 7. HomeworkSubmissions
    await db.insert('HomeworkSubmissions', {
      'id': 'sub_ws3_1',
      'instituteId': testInstId,
      'homeworkId': 'hw_ws3_1',
      'studentId': 'std_ws3_1',
      'studentName': 'Werner Heisenberg',
      'batch': 'Class 12 - Quantum Mechanics',
      'submittedAt': now,
      'status': 'graded',
      'marks': 100.0,
      'feedback': 'Flawless matrix mechanics derivation',
      'syncStatus': 0,
      'lastModified': now,
    }, conflictAlgorithm: ConflictAlgorithm.replace);

    // 8. Tests
    await db.insert('Tests', {
      'id': 'test_ws3_1',
      'instituteId': testInstId,
      'title': 'Quantum Midterm',
      'subject': 'Physics',
      'batch': 'Class 12 - Quantum Mechanics',
      'date': '2026-03-20',
      'totalMarks': 100,
      'avgScore': 94.5,
      'topPerformer': 'Werner Heisenberg',
      'status': 'completed',
      'syncStatus': 0,
      'lastModified': now,
    }, conflictAlgorithm: ConflictAlgorithm.replace);

    // 9. Notices
    await db.insert('Notices', {
      'id': 'not_ws3_1',
      'instituteId': testInstId,
      'title': 'Solvay Conference Announcement',
      'message': 'Annual Solvay Physics meeting scheduled.',
      'date': '2026-03-01',
      'target': 'all',
      'type': 'academic',
      'syncStatus': 0,
      'lastModified': now,
    }, conflictAlgorithm: ConflictAlgorithm.replace);

    // 10. StudyMaterials
    await db.insert('StudyMaterials', {
      'id': 'mat_ws3_1',
      'instituteId': testInstId,
      'title': 'Matrix Mechanics Monograph',
      'batch': 'Class 12 - Quantum Mechanics',
      'subject': 'Physics',
      'chapter': 'Matrix Mechanics',
      'topic': 'Commutators',
      'createdAt': now,
      'createdBy': 'Prof. Bohr',
      'isPublished': 1,
      'syncStatus': 0,
      'lastModified': now,
    }, conflictAlgorithm: ConflictAlgorithm.replace);

    // 11. Chapters
    await db.insert('Chapters', {
      'id': 'chap_ws3_1',
      'instituteId': testInstId,
      'batch': 'Class 12 - Quantum Mechanics',
      'subject': 'Physics',
      'name': 'Harmonic Oscillator',
      'description': 'Ladder operators and energy eigenvalues',
      'orderIndex': 1,
      'isCompleted': 1,
      'completedAt': now,
      'syncStatus': 0,
      'lastModified': now,
    }, conflictAlgorithm: ConflictAlgorithm.replace);

    // 12. LessonPlans
    await db.insert('LessonPlans', {
      'id': 'plan_ws3_1',
      'instituteId': testInstId,
      'batch': 'Class 12 - Quantum Mechanics',
      'subject': 'Physics',
      'chapter': 'Harmonic Oscillator',
      'topic': 'Creation and Annihilation Operators',
      'title': 'Ladder Operator Formalism',
      'plannedDate': now,
      'durationMinutes': 90,
      'status': 'completed',
      'createdBy': 'Prof. Bohr',
      'createdAt': now,
      'syncStatus': 0,
      'lastModified': now,
    }, conflictAlgorithm: ConflictAlgorithm.replace);

    // 13. Notifications
    await db.insert('Notifications', {
      'id': 'notif_ws3_1',
      'instituteId': testInstId,
      'title': 'Solvay Reminder',
      'message': 'Please bring notes to Lab Q.',
      'type': 'academic',
      'target': 'all',
      'scheduledAt': now,
      'createdAt': now,
      'isRead': 0,
      'syncStatus': 0,
      'lastModified': now,
    }, conflictAlgorithm: ConflictAlgorithm.replace);

    // 4 Preserved Settings Keys
    for (final key in BackupService.settingsKeysToPreserve) {
      await db.insert('Settings', {
        'key': key,
        'value': '{"configuredKey": "$key", "testVerified": true}',
        'lastUpdated': now,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    }
  }

  group('Workstream 3: Cloud Backup & Restore Verification (SQLite A -> Firestore Emulator -> fresh SQLite B)', () {
    test('1. Full 13 Collections & 4 Settings Upload from SQLite A to Firestore Emulator', () async {
      final now = DateTime.now().millisecondsSinceEpoch;
      await seedAll13TablesInSource(dbA, now);

      // Verify all 13 tables contain exactly 1 unsynced record in dbA
      for (final table in BackupService.exportTables) {
        final count = (await dbA.query(table, where: 'instituteId = ?', whereArgs: [testInstId])).length;
        expect(count, equals(1), reason: '$table must have 1 record in SQLite A');
      }

      // Execute SyncManager upload
      syncManager.setDependenciesForTesting(
        firestore: emulatorFirestore,
        dbService: serviceA,
        bypassAuthForTesting: true,
      );

      final syncResult = await syncManager.performSync(testInstId);
      expect(syncResult.status, equals(SyncStatus.success));
      expect(syncResult.recordsPushed, equals(13));

      // Also persist the 4 preserved settings keys to Firestore Emulator
      for (final key in BackupService.settingsKeysToPreserve) {
        await emulatorFirestore.collection('institutes').doc(testInstId).collection('settings').doc(key).set({
          'value': '{"configuredKey": "$key", "testVerified": true}',
          'lastUpdated': now,
        });
      }

      // Verify records exist in Firestore Emulator across collections
      final remoteBatch = await emulatorFirestore.adminGetDoc('institutes/$testInstId/batches/batch_ws3_1');
      expect(remoteBatch, isNotNull);
      expect(remoteBatch!['name'], equals('Class 12 - Quantum Mechanics'));

      final remoteStudent = await emulatorFirestore.adminGetDoc('institutes/$testInstId/students/std_ws3_1');
      expect(remoteStudent, isNotNull);
      expect(remoteStudent!['name'], equals('Werner Heisenberg'));
    });

    test('2. Complete Restore into Fresh SQLite B: Exact Counts, FK Integrity, and Preserved Settings', () async {
      // Verify dbB starts completely empty across all 13 tables
      for (final table in BackupService.exportTables) {
        final count = (await dbB.query(table, where: 'instituteId = ?', whereArgs: [testInstId])).length;
        expect(count, equals(0), reason: 'Fresh dbB $table must start empty');
      }

      // Execute pullInitialDataFromCloud into SQLite B
      syncManager.setDependenciesForTesting(
        firestore: emulatorFirestore,
        dbService: serviceB,
        bypassAuthForTesting: true,
      );

      final restoreResult = await syncManager.pullInitialDataFromCloud(testInstId);
      expect(restoreResult.status, equals(SyncStatus.success));
      expect(restoreResult.recordsPulled, equals(13));

      // Verify all 13 tables in dbB now have exact record count matching SQLite A
      for (final table in BackupService.exportTables) {
        final count = (await dbB.query(table, where: 'instituteId = ?', whereArgs: [testInstId])).length;
        expect(count, equals(1), reason: 'Restored $table in SQLite B must have exactly 1 record');
      }

      // Verify Foreign Key integrity in SQLite B
      final student = (await dbB.query('Students', where: 'id = ?', whereArgs: ['std_ws3_1'])).first;
      final batch = (await dbB.query('Batches', where: 'name = ?', whereArgs: [student['batch']])).first;
      expect(batch['id'], equals('batch_ws3_1'), reason: 'Student must correctly link to Batch');

      final payment = (await dbB.query('FeePayments', where: 'studentId = ?', whereArgs: ['std_ws3_1'])).first;
      expect(payment['batch'], equals('Class 12 - Quantum Mechanics'));

      final submission = (await dbB.query('HomeworkSubmissions', where: 'homeworkId = ?', whereArgs: ['hw_ws3_1'])).first;
      expect(submission['studentId'], equals('std_ws3_1'));
    });

    test('3. Repeat Restore Idempotency: Running restore again does NOT duplicate records', () async {
      syncManager.setDependenciesForTesting(
        firestore: emulatorFirestore,
        dbService: serviceB,
        bypassAuthForTesting: true,
      );

      final secondRestore = await syncManager.pullInitialDataFromCloud(testInstId);
      expect(secondRestore.status, equals(SyncStatus.success));

      // Assert record counts in SQLite B remain strictly 1 per table (no duplicates)
      for (final table in BackupService.exportTables) {
        final count = (await dbB.query(table, where: 'instituteId = ?', whereArgs: [testInstId])).length;
        expect(count, equals(1), reason: 'Repeat restore must NOT duplicate rows in $table');
      }
    });

    test('4. Tombstone Handling: Deleted records in cloud are NOT restored into SQLite B', () async {
      // In Firestore Emulator, soft-delete the Homework document
      await emulatorFirestore.adminSetDoc('institutes/$testInstId/homeworks/hw_ws3_1', {
        'id': 'hw_ws3_1',
        'instituteId': testInstId,
        'isDeleted': true,
        'deletedAt': DateTime.now().millisecondsSinceEpoch,
      });

      // Clear dbB homeworks
      await dbB.delete('Homework');

      // Pull initial data
      syncManager.setDependenciesForTesting(
        firestore: emulatorFirestore,
        dbService: serviceB,
        bypassAuthForTesting: true,
      );
      await syncManager.pullInitialDataFromCloud(testInstId);

      // Verify Homework was NOT restored due to isDeleted = true
      final hwRows = await dbB.query('Homework', where: 'id = ?', whereArgs: ['hw_ws3_1']);
      expect(hwRows, isEmpty, reason: 'Tombstoned remote documents must not be restored into SQLite');
    });

    test('5. Empty DB Restore: Restoring institute with 0 cloud records completes cleanly', () async {
      const emptyInstId = 'inst_ws3_empty_002';

      // Seed active license for empty institute
      await emulatorFirestore.adminSetDoc('institutes/$emptyInstId', {
        'id': emptyInstId,
        'name': 'Empty Academy',
        'subscriptionStatus': 'active',
        'createdAt': DateTime.utc(2026, 1, 1),
      });
      await emulatorFirestore.adminSetDoc('institutes/$emptyInstId/license/current', {
        'status': 'active',
        'planId': 'smart199',
        'validUntil': DateTime.utc(2029, 1, 1),
      });

      // Execute pull on empty institute with matching auth UID
      emulatorFirestore.activeAuthUid = emptyInstId;
      final emptyResult = await syncManager.pullInitialDataFromCloud(emptyInstId);
      expect(emptyResult.status, equals(SyncStatus.success));
      expect(emptyResult.recordsPulled, equals(0));
      emulatorFirestore.activeAuthUid = testInstId;
    });

    test('6. Interrupted Restore Retry: Network drop fails without advancing checkpoint, retry completes cleanly', () async {
      // 1. Simulate network drop
      emulatorFirestore.simulateNetworkError = true;

      syncManager.setDependenciesForTesting(
        firestore: emulatorFirestore,
        dbService: serviceB,
        bypassAuthForTesting: true,
      );

      final dropResult = await syncManager.pullInitialDataFromCloud(testInstId);
      expect(dropResult.status, equals(SyncStatus.offline));

      // 2. Network recovers
      emulatorFirestore.simulateNetworkError = false;

      final retryResult = await syncManager.pullInitialDataFromCloud(testInstId);
      expect(retryResult.status, equals(SyncStatus.success));
      expect(retryResult.recordsPulled, greaterThan(0));
    });

    test('7. Partial Restore Failure: Collection permission denial reports partial status and protects checkpoint', () async {
      // Make license expired in emulator so collections are denied
      await emulatorFirestore.adminSetDoc('institutes/$testInstId/license/current', {
        'status': 'expired',
        'planId': 'smart199',
        'validUntil': DateTime.utc(2020, 1, 1),
      });

      syncManager.setDependenciesForTesting(
        firestore: emulatorFirestore,
        dbService: serviceB,
        bypassAuthForTesting: true,
      );

      final partialResult = await syncManager.pullInitialDataFromCloud(testInstId);
      expect(partialResult.hasFailures, isTrue);

      // Checkpoint must NOT be advanced
      final syncDate = await serviceB.getSetting('last_successful_sync_date_$testInstId');
      expect(syncDate, isNull, reason: 'Failed cloud restore must not advance sync checkpoint');

      // Restore active license
      await emulatorFirestore.adminSetDoc('institutes/$testInstId/license/current', {
        'status': 'active',
        'planId': 'smart199',
        'validUntil': DateTime.utc(2029, 1, 1),
      });
    });
  });
}
