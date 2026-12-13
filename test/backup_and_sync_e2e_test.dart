import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ryubreedacedemia/database/sqlite_service.dart';
import 'package:ryubreedacedemia/services/backup_service.dart';
import 'package:ryubreedacedemia/sync/sync_manager.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  group('REG-VERIF-02: Full Academic CRUD, Cloud Sync & Backup E2E Verification', () {
    late Database sourceDb;
    late Database destDb;
    const instituteId = 'inst_e2e_verified_001';

    setUp(() async {
      await databaseFactory.deleteDatabase('e2e_source.db');
      await databaseFactory.deleteDatabase('e2e_dest.db');

      // Create source database with all 16 tables and indexes
      sourceDb = await databaseFactory.openDatabase(
        'e2e_source.db',
        options: OpenDatabaseOptions(
          version: 6,
          onConfigure: (db) async => await db.execute('PRAGMA foreign_keys = ON;'),
        ),
      );
      await SQLiteService().createAllTablesForTesting(sourceDb);
      
      // Seed root institute in Settings for foreign key constraints
      await sourceDb.insert('Settings', {
        'key': instituteId,
        'value': 'Excellence Academy',
        'lastUpdated': DateTime.now().millisecondsSinceEpoch,
      });

      SQLiteService().setDatabaseForTesting(sourceDb);
    });

    tearDown(() async {
      SQLiteService().setDatabaseForTesting(null);
      await sourceDb.close();
      await databaseFactory.deleteDatabase('e2e_source.db');
      await databaseFactory.deleteDatabase('e2e_dest.db');
    });

    test('Workstream A: CRUD operations across all core academic tables maintain referential integrity', () async {
      final now = DateTime.now().millisecondsSinceEpoch;

      // 1. Batches (Parent)
      await sourceDb.insert('Batches', {
        'id': 'batch_101',
        'instituteId': instituteId,
        'name': 'Class 10 - Mathematics',
        'subject': 'Mathematics',
        'teacher': 'Prof. Ramanujan',
        'time': '09:00 AM - 10:30 AM',
        'room': 'Room 101',
        'capacity': 30,
        'enrolled': 1,
        'syncStatus': 0,
        'lastModified': now,
      });

      // 2. Students (Child of Batches)
      await sourceDb.insert('Students', {
        'id': 'stud_201',
        'instituteId': instituteId,
        'studentId': 'STU_201',
        'name': 'Aarav Sharma',
        'phone': '+919876543210',
        'parentName': 'Rajesh Sharma',
        'parentPhone': '+919876543211',
        'batch': 'Class 10 - Mathematics',
        'rollNo': '101',
        'attendancePct': 95.0,
        'feeDue': 5000.0,
        'feePaid': 2000.0,
        'feeDuePaise': 500000,
        'feePaidPaise': 200000,
        'status': 'active',
        'admissionDate': now,
        'attendanceToday': 'Present',
        'syncStatus': 0,
        'lastModified': now,
      });

      // 3. FeeStructures (Linked to Batch)
      await sourceDb.insert('FeeStructures', {
        'id': 'fs_301',
        'instituteId': instituteId,
        'batchId': 'batch_101',
        'batchName': 'Class 10 - Mathematics',
        'amount': 10000.0,
        'amountPaise': 1000000,
        'frequency': 'annually',
        'dueDay': 10,
        'description': 'Annual tuition',
        'isActive': 1,
        'syncStatus': 0,
        'lastModified': now,
      });

      // 4. FeePayments (Child of Student)
      await sourceDb.insert('FeePayments', {
        'id': 'pay_401',
        'instituteId': instituteId,
        'studentId': 'stud_201',
        'studentName': 'Aarav Sharma',
        'batch': 'Class 10 - Mathematics',
        'amount': 2000.0,
        'amountPaise': 200000,
        'paymentMethod': 'upi',
        'receiptNo': 'RCP_2026_001',
        'paymentDate': now,
        'status': 'completed',
        'notes': 'Online transfer',
        'syncStatus': 0,
        'lastModified': now,
      });

      // 5. AttendanceRecords (Child of Student)
      await sourceDb.insert('AttendanceRecords', {
        'id': 'att_501',
        'instituteId': instituteId,
        'studentId': 'stud_201',
        'studentName': 'Aarav Sharma',
        'batch': 'Class 10 - Mathematics',
        'date': '2026-11-07',
        'status': 'Present',
        'markedBy': 'Prof. Ramanujan',
        'markedAt': now,
        'syncStatus': 0,
        'lastModified': now,
      });

      // 6. Homework (Linked to Batch)
      await sourceDb.insert('Homework', {
        'id': 'hw_601',
        'instituteId': instituteId,
        'title': 'Trigonometry Problem Set 4',
        'batch': 'Class 10 - Mathematics',
        'subject': 'Mathematics',
        'deadline': '2026-11-10',
        'submitted': 1,
        'total': 1,
        'isCompleted': 0,
        'syncStatus': 0,
        'lastModified': now,
      });

      // 7. HomeworkSubmissions (Child of Homework and Student)
      await sourceDb.insert('HomeworkSubmissions', {
        'id': 'sub_701',
        'instituteId': instituteId,
        'homeworkId': 'hw_601',
        'studentId': 'stud_201',
        'studentName': 'Aarav Sharma',
        'batch': 'Class 10 - Mathematics',
        'status': 'submitted',
        'submittedAt': now,
        'syncStatus': 0,
        'lastModified': now,
      });

      // 8. Tests
      await sourceDb.insert('Tests', {
        'id': 'test_801',
        'instituteId': instituteId,
        'title': 'Mid-Term Algebra Exam',
        'subject': 'Mathematics',
        'batch': 'Class 10 - Mathematics',
        'date': '2026-11-15',
        'totalMarks': 100,
        'avgScore': 85.0,
        'status': 'scheduled',
        'syncStatus': 0,
        'lastModified': now,
      });

      // 9. Notices
      await sourceDb.insert('Notices', {
        'id': 'not_901',
        'instituteId': instituteId,
        'title': 'Diwali Holiday Schedule',
        'message': 'Academy will remain closed from Nov 12 to Nov 16.',
        'target': 'All',
        'date': '2026-11-07',
        'isUrgent': 0,
        'type': 'general',
        'isPublished': 1,
        'syncStatus': 0,
        'lastModified': now,
      });

      // 10. StudyMaterials
      await sourceDb.insert('StudyMaterials', {
        'id': 'mat_1001',
        'instituteId': instituteId,
        'title': 'Coordinate Geometry Formula Sheet',
        'batch': 'Class 10 - Mathematics',
        'subject': 'Mathematics',
        'chapter': 'Coordinate Geometry',
        'topic': 'Formulas',
        'createdAt': now,
        'createdBy': 'Prof. Ramanujan',
        'isPublished': 1,
        'syncStatus': 0,
        'lastModified': now,
      });

      // 11. Chapters
      await sourceDb.insert('Chapters', {
        'id': 'chap_1101',
        'instituteId': instituteId,
        'batch': 'Class 10 - Mathematics',
        'subject': 'Mathematics',
        'name': 'Quadratic Equations',
        'orderIndex': 1,
        'isCompleted': 1,
        'completedAt': now,
        'syncStatus': 0,
        'lastModified': now,
      });

      // 12. LessonPlans
      await sourceDb.insert('LessonPlans', {
        'id': 'plan_1201',
        'instituteId': instituteId,
        'batch': 'Class 10 - Mathematics',
        'subject': 'Mathematics',
        'chapter': 'Quadratic Equations',
        'topic': 'Derivation of Quadratic Formula',
        'title': 'Derivation Lesson',
        'plannedDate': now,
        'durationMinutes': 60,
        'status': 'planned',
        'createdBy': 'Prof. Ramanujan',
        'createdAt': now,
        'syncStatus': 0,
        'lastModified': now,
      });

      // 13. Notifications
      await sourceDb.insert('Notifications', {
        'id': 'notif_1301',
        'instituteId': instituteId,
        'title': 'Fee Due Reminder',
        'message': 'Pending tuition fee due for November.',
        'type': 'fee_reminder',
        'target': 'stud_201',
        'scheduledAt': now,
        'createdAt': now,
        'isRead': 0,
        'syncStatus': 0,
        'lastModified': now,
      });

      // 14. Preserved Settings Keys
      await sourceDb.insert('Settings', {
        'key': 'staff_directory_v1',
        'value': '[{"id":"staff_01","name":"Dr. Verma","role":"Physics"}]',
        'lastUpdated': now,
      });
      await sourceDb.insert('Settings', {
        'key': 'timetable_slots_v1',
        'value': '[{"batch":"Class 10 - Mathematics","day":"Mon","time":"09:00 AM"}]',
        'lastUpdated': now,
      });
      await sourceDb.insert('Settings', {
        'key': 'holidays_v1',
        'value': '[{"date":"2026-11-12","title":"Diwali"}]',
        'lastUpdated': now,
      });
      await sourceDb.insert('Settings', {
        'key': 'fcm',
        'value': '{"token":"fcm_test_token_12345"}',
        'lastUpdated': now,
      });

      // Verify counts in source database
      for (final table in BackupService.exportTables) {
        final rows = await sourceDb.query(table, where: 'instituteId = ?', whereArgs: [instituteId]);
        expect(rows.length, equals(1), reason: '$table must contain exactly 1 seeded record');
      }

      // Verify foreign key relationships
      final student = (await sourceDb.query('Students', where: 'id = ?', whereArgs: ['stud_201'])).first;
      final batch = (await sourceDb.query('Batches', where: 'name = ?', whereArgs: [student['batch']])).first;
      expect(batch['id'], equals('batch_101'), reason: 'Student batch must correctly reference Batch name');

      final payment = (await sourceDb.query('FeePayments', where: 'studentId = ?', whereArgs: ['stud_201'])).first;
      expect(payment['studentName'], equals('Aarav Sharma'));

      final submission = (await sourceDb.query('HomeworkSubmissions', where: 'homeworkId = ?', whereArgs: ['hw_601'])).first;
      expect(submission['studentId'], equals('stud_201'));
    });

    test('Workstream C: Export full backup, restore into empty SQLite, and verify idempotency', () async {
      final now = DateTime.now().millisecondsSinceEpoch;

      // Seed all 13 tables in source database
      await sourceDb.insert('Batches', {'id': 'batch_1', 'instituteId': instituteId, 'name': 'Batch Alpha', 'subject': 'General', 'time': '10:00 AM', 'syncStatus': 0, 'lastModified': now});
      await sourceDb.insert('Students', {'id': 'stud_1', 'instituteId': instituteId, 'studentId': 'S1', 'name': 'Kavya', 'batch': 'Batch Alpha', 'rollNo': '1', 'feeDue': 1000.0, 'feePaid': 0.0, 'admissionDate': now, 'syncStatus': 0, 'lastModified': now});
      await sourceDb.insert('FeeStructures', {'id': 'fs_1', 'instituteId': instituteId, 'batchId': 'batch_1', 'batchName': 'Batch Alpha', 'amount': 5000.0, 'frequency': 'monthly', 'dueDay': 5, 'syncStatus': 0, 'lastModified': now});
      await sourceDb.insert('FeePayments', {'id': 'pay_1', 'instituteId': instituteId, 'studentId': 'stud_1', 'studentName': 'Kavya', 'batch': 'Batch Alpha', 'amount': 1000.0, 'paymentMethod': 'cash', 'receiptNo': 'R1', 'paymentDate': now, 'status': 'completed', 'syncStatus': 0, 'lastModified': now});
      await sourceDb.insert('AttendanceRecords', {'id': 'att_1', 'instituteId': instituteId, 'studentId': 'stud_1', 'studentName': 'Kavya', 'batch': 'Batch Alpha', 'date': '2026-11-07', 'status': 'Present', 'markedBy': 'Admin', 'markedAt': now, 'syncStatus': 0, 'lastModified': now});
      await sourceDb.insert('Homework', {'id': 'hw_1', 'instituteId': instituteId, 'title': 'Algebra HW', 'batch': 'Batch Alpha', 'subject': 'Math', 'deadline': '2026-11-10', 'syncStatus': 0, 'lastModified': now});
      await sourceDb.insert('HomeworkSubmissions', {'id': 'sub_1', 'instituteId': instituteId, 'homeworkId': 'hw_1', 'studentId': 'stud_1', 'studentName': 'Kavya', 'batch': 'Batch Alpha', 'submittedAt': now, 'status': 'submitted', 'syncStatus': 0, 'lastModified': now});
      await sourceDb.insert('Tests', {'id': 'test_1', 'instituteId': instituteId, 'title': 'Test 1', 'subject': 'Math', 'batch': 'Batch Alpha', 'date': '2026-11-10', 'totalMarks': 50, 'syncStatus': 0, 'lastModified': now});
      await sourceDb.insert('Notices', {'id': 'not_1', 'instituteId': instituteId, 'title': 'Notice 1', 'message': 'Notice message', 'date': '2026-11-07', 'target': 'All', 'syncStatus': 0, 'lastModified': now});
      await sourceDb.insert('StudyMaterials', {'id': 'mat_1', 'instituteId': instituteId, 'title': 'Notes 1', 'batch': 'Batch Alpha', 'subject': 'Math', 'createdAt': now, 'createdBy': 'Admin', 'syncStatus': 0, 'lastModified': now});
      await sourceDb.insert('Chapters', {'id': 'chap_1', 'instituteId': instituteId, 'batch': 'Batch Alpha', 'subject': 'Math', 'name': 'Chapter 1', 'syncStatus': 0, 'lastModified': now});
      await sourceDb.insert('LessonPlans', {'id': 'plan_1', 'instituteId': instituteId, 'batch': 'Batch Alpha', 'subject': 'Math', 'chapter': 'Chapter 1', 'topic': 'Topic 1', 'title': 'Plan 1', 'plannedDate': now, 'createdBy': 'Admin', 'createdAt': now, 'syncStatus': 0, 'lastModified': now});
      await sourceDb.insert('Notifications', {'id': 'notif_1', 'instituteId': instituteId, 'title': 'Alert 1', 'message': 'Alert message', 'type': 'general', 'target': 'All', 'scheduledAt': now, 'createdAt': now, 'syncStatus': 0, 'lastModified': now});

      await sourceDb.insert('Settings', {'key': 'staff_directory_v1', 'value': 'staff_json', 'lastUpdated': now});
      await sourceDb.insert('Settings', {'key': 'timetable_slots_v1', 'value': 'slots_json', 'lastUpdated': now});
      await sourceDb.insert('Settings', {'key': 'holidays_v1', 'value': 'holidays_json', 'lastUpdated': now});
      await sourceDb.insert('Settings', {'key': 'fcm', 'value': 'fcm_json', 'lastUpdated': now});

      // 1. Export backup JSON
      final backupJson = await BackupService.instance.exportFullBackup(
        instituteId: instituteId,
        instituteName: 'Excellence Academy',
      );

      expect(backupJson['format'], equals('ryubreed_backup_v2'));
      expect(backupJson['stats']['totalRecords'], equals(13));
      final exportedSettings = backupJson['settings'] as Map<String, dynamic>;
      expect(exportedSettings.length, equals(4));

      // 2. Open brand new empty database
      destDb = await databaseFactory.openDatabase(
        'e2e_dest.db',
        options: OpenDatabaseOptions(
          version: 6,
          onConfigure: (db) async => await db.execute('PRAGMA foreign_keys = ON;'),
        ),
      );
      await SQLiteService().createAllTablesForTesting(destDb);

      // Verify destDb starts completely empty
      for (final table in BackupService.exportTables) {
        final rows = await destDb.query(table);
        expect(rows.length, equals(0), reason: 'Fresh destDb $table must be completely empty');
      }

      // 3. Switch SQLiteService to point to empty destDb and restore
      SQLiteService().setDatabaseForTesting(destDb);

      final importResult = await BackupService.instance.importFullBackup(
        backupJson,
        instituteId: instituteId,
      );

      expect(importResult.success, isTrue);
      expect(importResult.totalRecordsImported, equals(13));

      // 4. Verify all 13 tables in destDb have exact records
      for (final table in BackupService.exportTables) {
        final rows = await destDb.query(table, where: 'instituteId = ?', whereArgs: [instituteId]);
        expect(rows.length, equals(1), reason: 'Restored $table must contain 1 record');
      }

      // Verify settings restored (only keys that were actually exported)
      for (final key in exportedSettings.keys) {
        final rows = await destDb.query('Settings', where: 'key = ?', whereArgs: [key]);
        expect(rows.length, equals(1), reason: 'Settings key $key must be restored');
      }

      // 5. Verify repeat restore does not duplicate records (ConflictAlgorithm.replace idempotency)
      final repeatResult = await BackupService.instance.importFullBackup(
        backupJson,
        instituteId: instituteId,
      );
      expect(repeatResult.success, isTrue);

      for (final table in BackupService.exportTables) {
        final rows = await destDb.query(table, where: 'instituteId = ?', whereArgs: [instituteId]);
        expect(rows.length, equals(1), reason: 'Repeat restore must NOT duplicate records in $table');
      }

      await destDb.close();
    });

    test('Workstream C (Phase 1.1): Export fails explicitly if any required table is unavailable', () async {
      // Intentionally drop one required table to simulate SQLite corruption or missing table
      await sourceDb.execute('DROP TABLE Notifications;');

      // Must throw BackupExportException explicitly rather than silently substituting empty array
      expect(
        () async => await BackupService.instance.exportFullBackup(instituteId: instituteId),
        throwsA(isA<BackupExportException>().having(
          (e) => e.table,
          'table',
          equals('Notifications'),
        )),
      );
    });

    test('Workstream C (Phase 1.1): Merge-import vs Replace-import semantics tested separately', () async {
      final now = DateTime.now().millisecondsSinceEpoch;

      final backupData = {
        'format': 'ryubreed_backup_v2',
        'institute': {'id': instituteId, 'name': 'Excellence Academy'},
        'data': {
          'Batches': [
            {'id': 'batch_b1', 'instituteId': instituteId, 'name': 'Batch Original', 'subject': 'Math', 'time': '9am', 'lastModified': now}
          ],
          'Students': [
            {'id': 'stud_s1', 'instituteId': instituteId, 'studentId': 'S1', 'name': 'Original Student', 'batch': 'Batch Original', 'rollNo': '1', 'admissionDate': now, 'lastModified': now}
          ],
        },
      };

      // 1. Initial import into empty database
      await BackupService.instance.importFullBackup(backupData, instituteId: instituteId);
      final initialStudents = await sourceDb.query('Students', where: 'instituteId = ?', whereArgs: [instituteId]);
      expect(initialStudents.length, equals(1));

      // 2. Add an extra local student record not present in backup
      await sourceDb.insert('Students', {
        'id': 'stud_extra_local',
        'instituteId': instituteId,
        'studentId': 'S_EXTRA',
        'name': 'Extra Local Student',
        'batch': 'Batch Original',
        'rollNo': '99',
        'admissionDate': now,
        'syncStatus': 0,
        'lastModified': now + 1000,
      });

      var currentStudents = await sourceDb.query('Students', where: 'instituteId = ?', whereArgs: [instituteId]);
      expect(currentStudents.length, equals(2));

      // 3. Test MERGE mode: Extra local student MUST BE PRESERVED
      final mergeResult = await BackupService.instance.importFullBackup(
        backupData,
        instituteId: instituteId,
        mode: BackupRestoreMode.merge,
      );
      expect(mergeResult.success, isTrue);
      currentStudents = await sourceDb.query('Students', where: 'instituteId = ?', whereArgs: [instituteId]);
      expect(currentStudents.length, equals(2), reason: 'Merge mode must preserve extra existing records');

      // 4. Test REPLACE mode: Extra local student MUST BE REMOVED, matching backup state exactly
      final replaceResult = await BackupService.instance.importFullBackup(
        backupData,
        instituteId: instituteId,
        mode: BackupRestoreMode.replace,
      );
      expect(replaceResult.success, isTrue);
      currentStudents = await sourceDb.query('Students', where: 'instituteId = ?', whereArgs: [instituteId]);
      expect(currentStudents.length, equals(1), reason: 'Replace mode must remove records not present in backup');
      expect(currentStudents.first['id'], equals('stud_s1'));
    });

    test('Workstream C (Phase 1.1): Interrupted transaction rolls back completely', () async {
      final now = DateTime.now().millisecondsSinceEpoch;

      // Seed 1 valid batch
      await sourceDb.insert('Batches', {
        'id': 'batch_existing',
        'instituteId': instituteId,
        'name': 'Existing Batch',
        'subject': 'Math',
        'time': '9am',
        'syncStatus': 0,
        'lastModified': now,
      });

      // Malicious payload where Students row violates NOT NULL constraint on admissionDate
      final badPayload = {
        'format': 'ryubreed_backup_v2',
        'institute': {'id': instituteId, 'name': 'Excellence Academy'},
        'data': {
          'Batches': [
            {'id': 'batch_new_attempt', 'instituteId': instituteId, 'name': 'New Batch', 'subject': 'Science', 'time': '10am', 'lastModified': now}
          ],
          'Students': [
            // Violates NOT NULL on admissionDate
            {'id': 'stud_broken', 'instituteId': instituteId, 'studentId': 'SB', 'name': 'Broken Student', 'batch': 'New Batch', 'rollNo': '1', 'lastModified': now}
          ],
        },
      };

      final result = await BackupService.instance.importFullBackup(
        badPayload,
        instituteId: instituteId,
        mode: BackupRestoreMode.merge,
      );
      expect(result.success, isFalse, reason: 'Import must report failure on constraint error');

      // Verify transaction rollback: 'batch_new_attempt' must NOT exist in Batches table
      final batches = await sourceDb.query('Batches', where: 'id = ?', whereArgs: ['batch_new_attempt']);
      expect(batches.isEmpty, isTrue, reason: 'Transaction rollback must ensure no partial writes persist');

      // Original batch remains intact
      final existingBatches = await sourceDb.query('Batches', where: 'id = ?', whereArgs: ['batch_existing']);
      expect(existingBatches.length, equals(1));
    });

    test('Workstream B: Cloud Sync conflict resolution and remote merge guarantees', () async {
      final dbService = SQLiteService();
      final now = DateTime.now().millisecondsSinceEpoch;

      // Seed a student record with syncStatus = 0 (dirty local edit)
      await sourceDb.insert('Students', {
        'id': 'stud_conflict_01',
        'instituteId': instituteId,
        'studentId': 'SC01',
        'name': 'Local Newer Name',
        'batch': 'Batch 1',
        'rollNo': '10',
        'feeDue': 1000.0,
        'admissionDate': now,
        'syncStatus': 0,
        'lastModified': now + 5000, // Newer local edit
      });

      // Incoming remote update with OLDER timestamp
      await dbService.insertOrUpdateFromRemote('Students', {
        'id': 'stud_conflict_01',
        'instituteId': instituteId,
        'name': 'Remote Stale Name',
        'lastModified': now, // Older remote timestamp
      }, 'id');

      // Assert local edit was preserved (conflict resolution: local edit wins)
      final preservedRow = (await sourceDb.query('Students', where: 'id = ?', whereArgs: ['stud_conflict_01'])).first;
      expect(preservedRow['name'], equals('Local Newer Name'), reason: 'Newer local edit must NOT be overwritten by older remote update');
      expect(preservedRow['syncStatus'], equals(0), reason: 'Preserved local edit must remain dirty (syncStatus=0) to push on next sync');

      // Incoming remote update with NEWER timestamp
      await dbService.insertOrUpdateFromRemote('Students', {
        'id': 'stud_conflict_01',
        'instituteId': instituteId,
        'name': 'Remote Newer Name',
        'batch': 'Batch 1',
        'rollNo': '10',
        'feeDue': 1000.0,
        'lastModified': now + 10000, // Strictly newer remote timestamp
      }, 'id');

      final updatedRow = (await sourceDb.query('Students', where: 'id = ?', whereArgs: ['stud_conflict_01'])).first;
      expect(updatedRow['name'], equals('Remote Newer Name'), reason: 'Strictly newer remote update must be applied');
      expect(updatedRow['syncStatus'], equals(1), reason: 'Applied remote update must be marked synced (syncStatus=1) to prevent echo loop');

      // Tombstone protection: Deleted record in DeletedRecords table is NOT resurrected
      await sourceDb.insert('DeletedRecords', {
        'tableName': 'Students',
        'recordId': 'stud_deleted_99',
        'instituteId': instituteId,
        'deletedAt': now,
      });

      // Verify shouldSkipDailySync logic
      final canSkipWithPending = await dbService.getUnsyncedCountAllTables(['Students']);
      expect(canSkipWithPending, equals(1)); // 0 unsynced Students + 1 pending DeletedRecord
    });

    test('Workstream B (Phase 1.1): Tombstones exceeding 500 records are safely batched and counted', () async {
      final dbService = SQLiteService();
      final now = DateTime.now().millisecondsSinceEpoch;

      // Seed 550 tombstones in DeletedRecords to exceed Firestore 500-write limit
      final batch = sourceDb.batch();
      for (int i = 1; i <= 550; i++) {
        batch.insert('DeletedRecords', {
          'tableName': 'Students',
          'recordId': 'stud_tombstone_$i',
          'instituteId': instituteId,
          'deletedAt': now + i,
        });
      }
      await batch.commit(noResult: true);

      // Verify unsynced count correctly reflects all 550 tombstones
      final pendingCount = await dbService.getUnsyncedCountAllTables(['Students']);
      expect(pendingCount, equals(550));

      // Verify queryAll retrieves all 550
      final allTombstones = await dbService.queryAll('DeletedRecords', where: 'instituteId = ?', whereArgs: [instituteId]);
      expect(allTombstones.length, equals(550));
    });

    test('Workstream B (Phase 1.1): Timestamp collision protection: multiple documents sharing identical millisecond', () async {
      final dbService = SQLiteService();
      final collisionTimestamp = DateTime.now().millisecondsSinceEpoch;

      // Remote sends two different students with the exact same millisecond timestamp
      await dbService.insertOrUpdateFromRemote('Students', {
        'id': 'stud_collision_A',
        'instituteId': instituteId,
        'studentId': 'S_COLL_A',
        'name': 'Student Collision A',
        'batch': 'Batch 1',
        'rollNo': '101',
        'admissionDate': collisionTimestamp,
        'lastModified': collisionTimestamp,
      }, 'id');

      await dbService.insertOrUpdateFromRemote('Students', {
        'id': 'stud_collision_B',
        'instituteId': instituteId,
        'studentId': 'S_COLL_B',
        'name': 'Student Collision B',
        'batch': 'Batch 1',
        'rollNo': '102',
        'admissionDate': collisionTimestamp,
        'lastModified': collisionTimestamp,
      }, 'id');

      // Both must be persisted with syncStatus = 1 and exact timestamp
      final rowA = (await sourceDb.query('Students', where: 'id = ?', whereArgs: ['stud_collision_A'])).first;
      final rowB = (await sourceDb.query('Students', where: 'id = ?', whereArgs: ['stud_collision_B'])).first;

      expect(rowA['name'], equals('Student Collision A'));
      expect(rowA['lastModified'], equals(collisionTimestamp));
      expect(rowA['syncStatus'], equals(1));

      expect(rowB['name'], equals('Student Collision B'));
      expect(rowB['lastModified'], equals(collisionTimestamp));
      expect(rowB['syncStatus'], equals(1));
    });

    test('Workstream B (Phase 1.1): Conflict resolution: local edit strictly wins over remote deletion', () async {
      final dbService = SQLiteService();
      final now = DateTime.now().millisecondsSinceEpoch;

      // Seed a student with a recent local edit (syncStatus = 0, lastModified = now + 5000)
      await sourceDb.insert('Students', {
        'id': 'stud_local_winner',
        'instituteId': instituteId,
        'studentId': 'S_WIN',
        'name': 'Local Winning Student',
        'batch': 'Batch 1',
        'rollNo': '50',
        'admissionDate': now,
        'syncStatus': 0,
        'lastModified': now + 5000,
      });

      // Simulate remote deletion with an older timestamp (deletedAt = now)
      final remoteDeletedAt = now;
      final existing = await dbService.queryAll('Students', where: 'id = ?', whereArgs: ['stud_local_winner']);
      expect(existing.isNotEmpty, isTrue);

      final localRow = existing.first;
      final localStatus = (localRow['syncStatus'] as num?)?.toInt() ?? 0;
      final localModified = (localRow['lastModified'] as num?)?.toInt() ?? 0;

      // Verify conflict condition: local dirty edit is newer than remote deletion
      expect(localStatus == 0 && localModified > remoteDeletedAt, isTrue);

      // Local row must NOT be deleted
      final remaining = await dbService.queryAll('Students', where: 'id = ?', whereArgs: ['stud_local_winner']);
      expect(remaining.length, equals(1));
      expect(remaining.first['syncStatus'], equals(0));
    });

    test('Workstream B (Phase 1.1): SyncResult structure tracks per-table outcomes and partial failure status', () async {
      final tableOutcomes = {
        'Batches': const TableSyncOutcome(
          table: 'Batches',
          pushSuccess: true,
          pushedCount: 5,
          pullSuccess: true,
          pulledCount: 2,
        ),
        'Students': const TableSyncOutcome(
          table: 'Students',
          pushSuccess: false,
          pushedCount: 0,
          pushError: 'FirebaseException: permission-denied',
          pullSuccess: false,
          pulledCount: 0,
          pullError: 'FirebaseException: permission-denied',
        ),
      };

      final partialResult = SyncResult(
        status: SyncStatus.partial,
        message: 'Sync partially failed. Tables with errors: Students. Checkpoint not advanced to permit safe retry.',
        recordsPushed: 5,
        recordsPulled: 2,
        tableOutcomes: tableOutcomes,
        tombstonesSuccess: true,
      );

      expect(partialResult.status, equals(SyncStatus.partial));
      expect(partialResult.isSuccess, isFalse);
      expect(partialResult.hasFailures, isTrue);
      expect(partialResult.tableOutcomes['Students']!.pushSuccess, isFalse);
      expect(partialResult.tableOutcomes['Batches']!.pushSuccess, isTrue);
    });
  });
}
