import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ryubreedacedemia/database/sqlite_service.dart';
import 'package:ryubreedacedemia/sync/sync_manager.dart';
import 'package:ryubreedacedemia/core/subscription/subscription_service.dart';
import 'package:ryubreedacedemia/core/subscription/subscription_model.dart';
import 'helpers/emulator_firestore.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  const testInstId = 'inst_ws2_sync_001';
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

    // Seed root institute and active license in Firestore Emulator via Admin API
    await emulatorFirestore.adminSetDoc('institutes/$testInstId', {
      'id': testInstId,
      'name': 'RyuBreed Sync Academy',
      'subscriptionStatus': 'active',
      'planTier': 'smart199',
      'createdAt': DateTime.utc(2026, 1, 1),
    });

    await emulatorFirestore.adminSetDoc('institutes/$testInstId/license/current', {
      'status': 'active',
      'planId': 'smart199',
      'isTrial': false,
      'validUntil': DateTime.utc(2029, 1, 1),
      'licenseKey': 'LIC-WS2-SMART199',
    });
  });

  setUp(() async {
    // Configure Device A SQLite
    dbA = await openDatabase(
      inMemoryDatabasePath,
      version: 6,
      onCreate: (db, version) async {
        await db.execute('PRAGMA foreign_keys = ON;');
        await SQLiteService().createAllTablesForTesting(db);
        await db.insert('Settings', {
          'key': testInstId,
          'value': '{"name": "RyuBreed Sync Academy"}',
          'lastUpdated': DateTime.now().millisecondsSinceEpoch,
        });
      },
    );
    serviceA = SQLiteService();
    serviceA.setDatabaseForTesting(dbA);
    serviceA.activeInstituteId = testInstId;

    // Configure Device B SQLite
    dbB = await openDatabase(
      inMemoryDatabasePath,
      version: 6,
      onCreate: (db, version) async {
        await db.execute('PRAGMA foreign_keys = ON;');
        await SQLiteService().createAllTablesForTesting(db);
        await db.insert('Settings', {
          'key': testInstId,
          'value': '{"name": "RyuBreed Sync Academy"}',
          'lastUpdated': DateTime.now().millisecondsSinceEpoch,
        });
      },
    );
    serviceB = SQLiteService();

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
    serviceB.setDatabaseForTesting(null);
    await dbA.close();
    await dbB.close();
  });

  group('Workstream 2: Real Flutter Firebase Synchronization (10 Scenarios)', () {
    test('Scenario 1: Empty SQLite -> create academic records -> upload -> verify in Firestore Emulator', () async {
      final now = DateTime.now().millisecondsSinceEpoch;

      // 1. Create records across core tables in Device A
      await dbA.insert('Batches', {
        'id': 'batch_ws2_101',
        'instituteId': testInstId,
        'name': 'Grade 11 Physics',
        'subject': 'Physics',
        'time': '09:00 AM',
        'room': 'Lab 1',
        'capacity': 30,
        'enrolled': 1,
        'syncStatus': 0,
        'lastModified': now,
      });

      await dbA.insert('Students', {
        'id': 'std_ws2_201',
        'instituteId': testInstId,
        'studentId': 'STU_201',
        'name': 'Sarah Connor',
        'batch': 'Grade 11 Physics',
        'rollNo': '101',
        'feeDue': 4500.0,
        'feePaid': 1500.0,
        'status': 'active',
        'admissionDate': now,
        'syncStatus': 0,
        'lastModified': now,
      });

      await dbA.insert('FeeStructures', {
        'id': 'fs_ws2_301',
        'instituteId': testInstId,
        'batchId': 'batch_ws2_101',
        'batchName': 'Grade 11 Physics',
        'amount': 6000.0,
        'frequency': 'monthly',
        'dueDay': 5,
        'syncStatus': 0,
        'lastModified': now,
      });

      // Verify records are unsynced in SQLite A
      final unsynced = await serviceA.getUnsyncedRecords('Batches');
      expect(unsynced.length, 1);

      // Execute Sync on Device A
      syncManager.setDependenciesForTesting(
        firestore: emulatorFirestore,
        dbService: serviceA,
        bypassAuthForTesting: true,
      );

      final syncResult = await syncManager.performSync(testInstId);
      expect(syncResult.status, equals(SyncStatus.success));
      expect(syncResult.recordsPushed, greaterThanOrEqualTo(3));

      // Verify SQLite A marked records as synced (syncStatus = 1)
      final unsyncedAfter = await serviceA.getUnsyncedRecords('Batches');
      expect(unsyncedAfter, isEmpty);

      // Verify records physically exist in Firestore Emulator
      final remoteBatch = await emulatorFirestore.adminGetDoc('institutes/$testInstId/batches/batch_ws2_101');
      expect(remoteBatch, isNotNull);
      expect(remoteBatch!['name'], equals('Grade 11 Physics'));
      expect(remoteBatch['instituteId'], equals(testInstId));

      final remoteStudent = await emulatorFirestore.adminGetDoc('institutes/$testInstId/students/std_ws2_201');
      expect(remoteStudent, isNotNull);
      expect(remoteStudent!['name'], equals('Sarah Connor'));
    });

    test('Scenario 2: Firestore -> download -> verify in empty SQLite B', () async {
      // Device B starts with empty tables
      final batchesB = await dbB.query('Batches');
      expect(batchesB, isEmpty);

      // Execute pullInitialDataFromCloud on Device B
      syncManager.setDependenciesForTesting(
        firestore: emulatorFirestore,
        dbService: serviceB,
        bypassAuthForTesting: true,
      );

      final restoreResult = await syncManager.pullInitialDataFromCloud(testInstId);
      expect(restoreResult.status, equals(SyncStatus.success));
      expect(restoreResult.recordsPulled, greaterThanOrEqualTo(3));

      // Verify records exist in SQLite B with syncStatus = 1
      final batchesAfter = await dbB.query('Batches');
      expect(batchesAfter.length, 1);
      expect(batchesAfter.first['name'], equals('Grade 11 Physics'));
      expect(batchesAfter.first['syncStatus'], equals(1));

      final studentsAfter = await dbB.query('Students');
      expect(studentsAfter.length, 1);
      expect(studentsAfter.first['name'], equals('Sarah Connor'));
      expect(studentsAfter.first['syncStatus'], equals(1));
    });

    test('Scenario 3: Device A creates a record -> Device B receives it', () async {
      final now = DateTime.now().millisecondsSinceEpoch;

      // Seed baseline batch in SQLite B to maintain FK integrity
      await dbB.insert('Batches', {
        'id': 'batch_ws2_101',
        'instituteId': testInstId,
        'name': 'Grade 11 Physics',
        'subject': 'Physics',
        'time': '09:00 AM',
        'room': 'Lab 1',
        'capacity': 30,
        'enrolled': 1,
        'syncStatus': 1,
        'lastModified': now,
      });

      // Device A creates Homework
      await dbA.insert('Homework', {
        'id': 'hw_ws2_601',
        'instituteId': testInstId,
        'title': 'Quantum Wavefunctions Set 1',
        'batch': 'Grade 11 Physics',
        'subject': 'Physics',
        'deadline': '2026-03-01',
        'submitted': 0,
        'total': 30,
        'isCompleted': 0,
        'syncStatus': 0,
        'lastModified': now,
      });

      // Device A pushes to Firestore
      syncManager.setDependenciesForTesting(
        firestore: emulatorFirestore,
        dbService: serviceA,
        bypassAuthForTesting: true,
      );
      final pushResult = await syncManager.performSync(testInstId);
      expect(pushResult.status, equals(SyncStatus.success));

      // Device B pulls from Firestore
      syncManager.setDependenciesForTesting(
        firestore: emulatorFirestore,
        dbService: serviceB,
        bypassAuthForTesting: true,
      );
      final pullResult = await syncManager.performSync(testInstId, force: true);
      expect(pullResult.status, equals(SyncStatus.success));

      // Verify Device B received the Homework
      final hwB = await dbB.query('Homework', where: 'id = ?', whereArgs: ['hw_ws2_601']);
      expect(hwB.length, 1);
      expect(hwB.first['title'], equals('Quantum Wavefunctions Set 1'));
      expect(hwB.first['syncStatus'], equals(1));
    });

    test('Scenario 4: Device A updates a record -> Device B receives the update', () async {
      final baseTime = DateTime.now().millisecondsSinceEpoch;
      final updateTime = baseTime + 10000;

      // Seed baseline record in Device A
      await dbA.insert('Homework', {
        'id': 'hw_ws2_scene4_601',
        'instituteId': testInstId,
        'title': 'Quantum Wavefunctions Set 1',
        'batch': 'Grade 11 Physics',
        'subject': 'Physics',
        'deadline': '2026-03-01',
        'submitted': 0,
        'total': 30,
        'isCompleted': 0,
        'syncStatus': 0,
        'lastModified': baseTime,
      });

      // Device A pushes initial record to Firestore
      syncManager.setDependenciesForTesting(
        firestore: emulatorFirestore,
        dbService: serviceA,
        bypassAuthForTesting: true,
      );
      await syncManager.performSync(testInstId);

      // Seed baseline batch in Device B
      await dbB.insert('Batches', {
        'id': 'batch_ws2_101',
        'instituteId': testInstId,
        'name': 'Grade 11 Physics',
        'subject': 'Physics',
        'time': '09:00 AM',
        'room': 'Lab 1',
        'capacity': 30,
        'enrolled': 1,
        'syncStatus': 1,
        'lastModified': baseTime,
      }, conflictAlgorithm: ConflictAlgorithm.ignore);

      // Device B pulls initial record
      syncManager.setDependenciesForTesting(
        firestore: emulatorFirestore,
        dbService: serviceB,
        bypassAuthForTesting: true,
      );
      await syncManager.performSync(testInstId, force: true);

      // Device A updates Homework
      await dbA.update(
        'Homework',
        {
          'title': 'Quantum Wavefunctions Set 1 (Extended)',
          'deadline': '2026-03-05',
          'syncStatus': 0,
          'lastModified': updateTime,
        },
        where: 'id = ?',
        whereArgs: ['hw_ws2_scene4_601'],
      );

      // Device A pushes update
      syncManager.setDependenciesForTesting(
        firestore: emulatorFirestore,
        dbService: serviceA,
        bypassAuthForTesting: true,
      );
      await syncManager.performSync(testInstId);

      // Device B pulls update
      syncManager.setDependenciesForTesting(
        firestore: emulatorFirestore,
        dbService: serviceB,
        bypassAuthForTesting: true,
      );
      await syncManager.performSync(testInstId, force: true);

      // Verify Device B reflects update
      final updatedB = await dbB.query('Homework', where: 'id = ?', whereArgs: ['hw_ws2_scene4_601']);
      expect(updatedB.first['title'], equals('Quantum Wavefunctions Set 1 (Extended)'));
      expect(updatedB.first['deadline'], equals('2026-03-05'));
    });

    test('Scenario 5: Device A deletes a record -> Device B processes tombstone deletion', () async {
      final baseTime = DateTime.now().millisecondsSinceEpoch;
      final delTime = baseTime + 20000;

      // Seed baseline batch and homework in Device B
      await dbB.insert('Batches', {
        'id': 'batch_ws2_101',
        'instituteId': testInstId,
        'name': 'Grade 11 Physics',
        'subject': 'Physics',
        'time': '09:00 AM',
        'room': 'Lab 1',
        'capacity': 30,
        'enrolled': 1,
        'syncStatus': 1,
        'lastModified': baseTime,
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
      await dbB.insert('Homework', {
        'id': 'hw_ws2_scene5_601',
        'instituteId': testInstId,
        'title': 'Quantum Wavefunctions Set 1',
        'batch': 'Grade 11 Physics',
        'subject': 'Physics',
        'deadline': '2026-03-01',
        'submitted': 0,
        'total': 30,
        'isCompleted': 0,
        'syncStatus': 1,
        'lastModified': baseTime,
      });

      // Device A deletes Homework and writes tombstone
      await dbA.delete('Homework', where: 'id = ?', whereArgs: ['hw_ws2_scene5_601']);
      await dbA.insert('DeletedRecords', {
        'tableName': 'Homework',
        'recordId': 'hw_ws2_scene5_601',
        'instituteId': testInstId,
        'deletedAt': delTime,
      });

      // Device A pushes tombstone
      syncManager.setDependenciesForTesting(
        firestore: emulatorFirestore,
        dbService: serviceA,
        bypassAuthForTesting: true,
      );
      final delSync = await syncManager.performSync(testInstId);
      expect(delSync.status, equals(SyncStatus.success));

      // Verify remote document has isDeleted = true in Firestore Emulator
      final remoteHw = await emulatorFirestore.adminGetDoc('institutes/$testInstId/homeworks/hw_ws2_scene5_601');
      expect(remoteHw, isNotNull);
      expect(remoteHw!['isDeleted'], isTrue);

      // Device B pulls remote deletion
      syncManager.setDependenciesForTesting(
        firestore: emulatorFirestore,
        dbService: serviceB,
        bypassAuthForTesting: true,
      );
      await syncManager.performSync(testInstId, force: true);

      // Verify Homework is deleted in Device B
      final bCheck = await dbB.query('Homework', where: 'id = ?', whereArgs: ['hw_ws2_scene5_601']);
      expect(bCheck, isEmpty);
    });

    test('Scenario 6: Offline local changes -> reconnect -> sync', () async {
      final now = DateTime.now().millisecondsSinceEpoch;

      // Seed prerequisite batch in dbB for FK integrity
      await dbB.insert('Batches', {
        'id': 'batch_ws2_101',
        'instituteId': testInstId,
        'name': 'Grade 11 Physics',
        'subject': 'Physics',
        'time': '09:00 AM',
        'room': 'Lab 1',
        'capacity': 30,
        'enrolled': 1,
        'syncStatus': 1,
        'lastModified': now,
      });

      // 1. Device A creates record while subscription is inactive / offline
      SubscriptionService.instance.setCurrentForTesting(
        const SubscriptionModel(
          instituteId: testInstId,
          plan: PlanTier.free,
          status: 'unsubscribed',
        ),
      );

      await dbA.insert('StudyMaterials', {
        'id': 'mat_ws2_701',
        'instituteId': testInstId,
        'title': 'Offline Study Guide',
        'batch': 'Grade 11 Physics',
        'subject': 'Physics',
        'chapter': 'Optics',
        'topic': 'Reflection',
        'createdAt': now,
        'createdBy': 'Prof. X',
        'isPublished': 1,
        'syncStatus': 0,
        'lastModified': now,
      });

      // Attempt sync while offline / unsubscribed
      syncManager.setDependenciesForTesting(
        firestore: emulatorFirestore,
        dbService: serviceA,
        bypassAuthForTesting: true,
      );
      final offlineResult = await syncManager.performSync(testInstId);
      expect(offlineResult.status, equals(SyncStatus.offline));

      // Verify record is preserved in SQLite with syncStatus = 0
      final offlineRow = await dbA.query('StudyMaterials', where: 'id = ?', whereArgs: ['mat_ws2_701']);
      expect(offlineRow.length, 1);
      expect(offlineRow.first['syncStatus'], equals(0));

      // 2. Reconnect: restore active subscription
      SubscriptionService.instance.setCurrentForTesting(
        SubscriptionModel(
          instituteId: testInstId,
          plan: PlanTier.smart199,
          status: 'active',
          validUntil: DateTime(2029, 1, 1),
        ),
      );

      // Sync upon reconnect
      final onlineResult = await syncManager.performSync(testInstId);
      expect(onlineResult.status, equals(SyncStatus.success));

      // Verify pushed to Firestore Emulator and marked synced in Device A
      final onlineRow = await dbA.query('StudyMaterials', where: 'id = ?', whereArgs: ['mat_ws2_701']);
      expect(onlineRow.first['syncStatus'], equals(1));

      // Device B pulls and receives it
      syncManager.setDependenciesForTesting(
        firestore: emulatorFirestore,
        dbService: serviceB,
        bypassAuthForTesting: true,
      );
      await syncManager.performSync(testInstId, force: true);

      final rowB = await dbB.query('StudyMaterials', where: 'id = ?', whereArgs: ['mat_ws2_701']);
      expect(rowB.length, 1);
      expect(rowB.first['title'], equals('Offline Study Guide'));
    });

    test('Scenario 7: Permission denial (expired license) -> partial sync -> retry after permission restored', () async {
      final now = DateTime.now().millisecondsSinceEpoch;

      // 1. Set license to expired in Firestore Emulator
      await emulatorFirestore.adminSetDoc('institutes/$testInstId/license/current', {
        'status': 'expired',
        'planId': 'smart199',
        'validUntil': DateTime.utc(2020, 1, 1),
      });

      // Device A adds a chapter
      await dbA.insert('Chapters', {
        'id': 'chap_ws2_801',
        'instituteId': testInstId,
        'batch': 'Grade 11 Physics',
        'subject': 'Physics',
        'name': 'Wave Optics',
        'description': 'Huygens principle and interference',
        'orderIndex': 5,
        'isCompleted': 0,
        'syncStatus': 0,
        'lastModified': now,
      });

      // Attempt sync with expired license
      syncManager.setDependenciesForTesting(
        firestore: emulatorFirestore,
        dbService: serviceA,
        bypassAuthForTesting: true,
      );

      final failedSync = await syncManager.performSync(testInstId);
      // Because Firestore rules reject client write with permission-denied, partial/error outcome is tracked
      expect(failedSync.hasFailures, isTrue);
      expect(failedSync.tableOutcomes['Chapters']?.pushSuccess, isFalse);

      // Verify checkpoint NOT advanced and row remains syncStatus = 0
      final pendingChap = await dbA.query('Chapters', where: 'id = ?', whereArgs: ['chap_ws2_801']);
      expect(pendingChap.first['syncStatus'], equals(0));

      // 2. Restore active license in Firestore Emulator
      await emulatorFirestore.adminSetDoc('institutes/$testInstId/license/current', {
        'status': 'active',
        'planId': 'smart199',
        'validUntil': DateTime.utc(2029, 1, 1),
      });

      // Retry sync: succeeds without data loss
      final retrySync = await syncManager.performSync(testInstId);
      expect(retrySync.status, equals(SyncStatus.success));
      expect(retrySync.tableOutcomes['Chapters']?.pushSuccess, isTrue);

      final syncedChap = await dbA.query('Chapters', where: 'id = ?', whereArgs: ['chap_ws2_801']);
      expect(syncedChap.first['syncStatus'], equals(1));
    });

    test('Scenario 8: Network interruption -> recovery without data loss', () async {
      final now = DateTime.now().millisecondsSinceEpoch;

      // Seed prerequisite batch in dbB for FK integrity
      await dbB.insert('Batches', {
        'id': 'batch_ws2_101',
        'instituteId': testInstId,
        'name': 'Grade 11 Physics',
        'subject': 'Physics',
        'time': '09:00 AM',
        'room': 'Lab 1',
        'capacity': 30,
        'enrolled': 1,
        'syncStatus': 1,
        'lastModified': now,
      });

      // Create new lesson plan in Device A
      await dbA.insert('LessonPlans', {
        'id': 'plan_ws2_901',
        'instituteId': testInstId,
        'batch': 'Grade 11 Physics',
        'subject': 'Physics',
        'chapter': 'Wave Optics',
        'topic': 'Double Slit Experiment',
        'title': 'Young Double Slit Interference',
        'plannedDate': now,
        'durationMinutes': 60,
        'status': 'planned',
        'createdBy': 'Prof. X',
        'createdAt': now,
        'syncStatus': 0,
        'lastModified': now,
      });

      // 1. Simulate network drop
      emulatorFirestore.simulateNetworkError = true;

      syncManager.setDependenciesForTesting(
        firestore: emulatorFirestore,
        dbService: serviceA,
        bypassAuthForTesting: true,
      );
      final netErrResult = await syncManager.performSync(testInstId);
      expect(netErrResult.status, equals(SyncStatus.offline));

      // Record remains safely intact in SQLite A with syncStatus = 0
      final intactPlan = await dbA.query('LessonPlans', where: 'id = ?', whereArgs: ['plan_ws2_901']);
      expect(intactPlan.length, 1);
      expect(intactPlan.first['syncStatus'], equals(0));

      // 2. Network recovers
      emulatorFirestore.simulateNetworkError = false;

      final recoveredResult = await syncManager.performSync(testInstId);
      expect(recoveredResult.status, equals(SyncStatus.success));

      final syncedPlan = await dbA.query('LessonPlans', where: 'id = ?', whereArgs: ['plan_ws2_901']);
      expect(syncedPlan.first['syncStatus'], equals(1));

      // Device B pulls and receives the plan
      syncManager.setDependenciesForTesting(
        firestore: emulatorFirestore,
        dbService: serviceB,
        bypassAuthForTesting: true,
      );
      await syncManager.performSync(testInstId, force: true);

      final bPlan = await dbB.query('LessonPlans', where: 'id = ?', whereArgs: ['plan_ws2_901']);
      expect(bPlan.length, 1);
      expect(bPlan.first['title'], equals('Young Double Slit Interference'));
    });

    test('Scenario 9: Repeat synchronization -> 0 duplicates', () async {
      // Bring Device A up to date with initial sync
      syncManager.setDependenciesForTesting(
        firestore: emulatorFirestore,
        dbService: serviceA,
        bypassAuthForTesting: true,
      );
      await syncManager.performSync(testInstId, force: true);

      // Record counts after initial sync
      final batchesACount = (await dbA.query('Batches')).length;
      final studentsACount = (await dbA.query('Students')).length;
      final chaptersACount = (await dbA.query('Chapters')).length;

      // Repeat sync on Device A
      final repeatSyncA = await syncManager.performSync(testInstId, force: true);
      expect(repeatSyncA.status, equals(SyncStatus.success));
      expect(repeatSyncA.recordsPushed, equals(0));

      // Assert counts in SQLite A did not change (0 duplicates)
      expect((await dbA.query('Batches')).length, batchesACount);
      expect((await dbA.query('Students')).length, studentsACount);
      expect((await dbA.query('Chapters')).length, chaptersACount);

      // Repeat sync on Device B
      syncManager.setDependenciesForTesting(
        firestore: emulatorFirestore,
        dbService: serviceB,
        bypassAuthForTesting: true,
      );
      await syncManager.performSync(testInstId, force: true);
      final batchesBCount = (await dbB.query('Batches')).length;

      final repeatSyncB = await syncManager.performSync(testInstId, force: true);
      expect(repeatSyncB.status, equals(SyncStatus.success));
      expect(repeatSyncB.recordsPushed, equals(0));
      expect((await dbB.query('Batches')).length, batchesBCount);
    });

    test('Scenario 10: Timestamp collision & conflict resolution (local edit wins over remote deletion)', () async {
      final baseTime = DateTime.now().millisecondsSinceEpoch;

      // Seed prerequisite batch in dbB for FK integrity
      await dbB.insert('Batches', {
        'id': 'batch_ws2_101',
        'instituteId': testInstId,
        'name': 'Grade 11 Physics',
        'subject': 'Physics',
        'time': '09:00 AM',
        'room': 'Lab 1',
        'capacity': 30,
        'enrolled': 1,
        'syncStatus': 1,
        'lastModified': baseTime,
      });

      // 1. Device B edits student locally with newer timestamp (syncStatus = 0)
      final localEditTime = baseTime + 50000;
      await dbB.insert('Students', {
        'id': 'std_ws2_hero',
        'instituteId': testInstId,
        'studentId': 'STU_HERO',
        'name': 'Local Winning Hero',
        'batch': 'Grade 11 Physics',
        'rollNo': '99',
        'feeDue': 1000.0,
        'feePaid': 0.0,
        'status': 'active',
        'admissionDate': baseTime,
        'syncStatus': 0,
        'lastModified': localEditTime,
      });

      // 2. In Firestore Emulator, remote has a tombstone deletion with an OLDER timestamp
      final remoteOlderDelTime = baseTime + 10000; // strictly older than localEditTime
      await emulatorFirestore.adminSetDoc('institutes/$testInstId/students/std_ws2_hero', {
        'id': 'std_ws2_hero',
        'instituteId': testInstId,
        'isDeleted': true,
        'deletedAt': remoteOlderDelTime,
        'lastModified': remoteOlderDelTime,
      });

      // 3. Device B executes sync
      syncManager.setDependenciesForTesting(
        firestore: emulatorFirestore,
        dbService: serviceB,
        bypassAuthForTesting: true,
      );
      await syncManager.performSync(testInstId, force: true);

      // Conflict resolution: local edit was strictly newer, so record must NOT be deleted locally
      final preservedStudent = await dbB.query('Students', where: 'id = ?', whereArgs: ['std_ws2_hero']);
      expect(preservedStudent.length, 1, reason: 'Newer local edit must not be deleted by older remote tombstone');
      expect(preservedStudent.first['name'], equals('Local Winning Hero'));
    });
  });
}
