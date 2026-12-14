import 'dart:io';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ryubreedacedemia/database/sqlite_service.dart';
import 'package:ryubreedacedemia/providers/batches_provider.dart';
import 'package:ryubreedacedemia/providers/students_provider.dart';
import 'package:ryubreedacedemia/sync/sync_manager.dart';
import 'helpers/emulator_firestore.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  const instId = 'inst_phase5_rt_001';
  const otherInstId = 'inst_phase5_rt_other';
  late Database db;
  late SQLiteService dbService;
  late EmulatorFirestore emulatorFirestore;
  late SyncManager syncManager;

  setUpAll(() async {
    emulatorFirestore = EmulatorFirestore(
      host: '127.0.0.1:8080',
      projectId: 'ryubreedacedemia',
      activeAuthUid: instId,
    );
    await emulatorFirestore.adminSetDoc('institutes/$instId', {
      'id': instId,
      'name': 'Phase 5 Realtime Academy',
      'subscriptionStatus': 'active',
      'planTier': 'smart199',
    });
    await emulatorFirestore.adminSetDoc('institutes/$instId/license/current', {
      'status': 'active',
      'planId': 'smart199',
      'isTrial': false,
      'validUntil': DateTime.utc(2029, 1, 1),
    });
  });

  setUp(() async {
    db = await openDatabase(
      inMemoryDatabasePath,
      version: 1,
      singleInstance: false,
      onCreate: (d, v) async => d.execute('PRAGMA foreign_keys = ON;'),
    );
    dbService = SQLiteService();
    dbService.activeInstituteId = instId;
    dbService.setDatabaseForTesting(db);
    await dbService.createAllTablesForTesting(db);
    await dbService.ensureInstituteExists(instId);

    syncManager = SyncManager();
    syncManager.setDependenciesForTesting(
      firestore: emulatorFirestore,
      dbService: dbService,
      bypassAuthForTesting: true,
    );
  });

  tearDown(() async {
    await syncManager.stopRealtimeListeners();
    dbService.setDatabaseForTesting(null);
    await db.close();
  });

  test(
    '1. Remote create/update/delete propagate to SQLite & Riverpod without sync loop',
    () async {
      int localChangeEvents = 0;
      final localSub = dbService.onLocalDataChanged.listen(
        (_) => localChangeEvents++,
      );
      addTearDown(localSub.cancel);

      final container = ProviderContainer();
      addTearDown(container.dispose);

      // Prime providers
      expect(await container.read(batchesProvider.future), isEmpty);
      expect(await container.read(studentsProvider.future), isEmpty);

      await syncManager.startRealtimeListeners(instId);
      expect(syncManager.isRealtimeListening, isTrue);

      final remoteEvents = <Set<String>>[];
      final remoteSub = syncManager.onRemoteDataChanged.listen(
        remoteEvents.add,
      );
      addTearDown(remoteSub.cancel);

      final batchEvent = syncManager.onRemoteDataChanged
          .firstWhere((t) => t.contains('Batches'))
          .timeout(const Duration(seconds: 5));
      final studentEvent = syncManager.onRemoteDataChanged
          .firstWhere((t) => t.contains('Students'))
          .timeout(const Duration(seconds: 5));

      // Remote create batch with Phase 4 startTime & endTime
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      await emulatorFirestore.adminSetDoc('institutes/$instId/batches/b_rt_1', {
        'id': 'b_rt_1',
        'name': 'RT Morning',
        'subject': 'Physics',
        'startTime': '08:30',
        'endTime': '10:00',
        'time': '08:30 - 10:00',
        'capacity': 30,
        'enrolled': 0,
        'lastModified': nowMs,
      });

      // Remote create student with Phase 1-2 fields
      await emulatorFirestore
          .adminSetDoc('institutes/$instId/students/s_rt_1', {
            'id': 's_rt_1',
            'studentId': 'STD-RT-1',
            'name': 'Aarav Realtime',
            'batch': 'RT Morning',
            'batchId': 'b_rt_1',
            'rollNo': '501',
            'phone': '9876543210',
            'admissionDate': DateTime.utc(2026, 2, 15).millisecondsSinceEpoch,
            'status': 'active',
            'lastModified': nowMs,
          });

      await Future.wait([batchEvent, studentEvent]);
      await Future.delayed(const Duration(milliseconds: 50));

      final batches = await container.read(batchesProvider.future);
      expect(
        batches.any(
          (b) =>
              b.id == 'b_rt_1' &&
              b.startTime == '08:30' &&
              b.endTime == '10:00',
        ),
        isTrue,
      );

      final students = await container.read(studentsProvider.future);
      expect(
        students.any(
          (s) => s.id == 's_rt_1' && s.batchId == 'b_rt_1' && s.rollNo == '501',
        ),
        isTrue,
      );
      expect(localChangeEvents, 0);

      // Remote update student
      final updateEvent = syncManager.onRemoteDataChanged
          .firstWhere((t) => t.contains('Students'))
          .timeout(const Duration(seconds: 5));
      await emulatorFirestore
          .adminSetDoc('institutes/$instId/students/s_rt_1', {
            'id': 's_rt_1',
            'studentId': 'STD-RT-1',
            'name': 'Aarav Updated',
            'batch': 'RT Morning',
            'batchId': 'b_rt_1',
            'rollNo': '501',
            'phone': '9876543210',
            'admissionDate': DateTime.utc(2026, 2, 15).millisecondsSinceEpoch,
            'status': 'active',
            'lastModified': nowMs + 5000,
          });
      await updateEvent;
      await Future.delayed(const Duration(milliseconds: 50));

      final updatedStudents = await container.read(studentsProvider.future);
      expect(
        updatedStudents.firstWhere((s) => s.id == 's_rt_1').name,
        'Aarav Updated',
      );

      // Remote delete student -> removed from SQLite without creating DeletedRecords tombstone
      final deleteEvent = syncManager.onRemoteDataChanged
          .firstWhere((t) => t.contains('Students'))
          .timeout(const Duration(seconds: 5));
      await emulatorFirestore.adminDeleteDoc(
        'institutes/$instId/students/s_rt_1',
      );
      await deleteEvent;
      await Future.delayed(const Duration(milliseconds: 50));

      final afterDelete = await container.read(studentsProvider.future);
      expect(afterDelete.any((s) => s.id == 's_rt_1'), isFalse);
      final tombstones = await dbService.queryAll('DeletedRecords');
      expect(tombstones, isEmpty);
      expect(localChangeEvents, 0);
    },
  );

  test(
    '2. Pending local edit (syncStatus=0) is NOT overwritten by stale remote snapshot or delete',
    () async {
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      await db.insert('Students', {
        'id': 's_pending',
        'instituteId': instId,
        'studentId': 'STD-P1',
        'name': 'Local Pending Name',
        'batch': 'Batch A',
        'rollNo': '601',
        'admissionDate': DateTime.utc(2026, 1, 1).millisecondsSinceEpoch,
        'status': 'active',
        'syncStatus': 0,
        'lastModified': nowMs + 10000,
      });

      await syncManager.startRealtimeListeners(instId);

      // Stale remote snapshot arrives with older timestamp
      await emulatorFirestore
          .adminSetDoc('institutes/$instId/students/s_pending', {
            'id': 's_pending',
            'studentId': 'STD-P1',
            'name': 'Stale Remote Name',
            'batch': 'Batch A',
            'rollNo': '601',
            'admissionDate': DateTime.utc(2026, 1, 1).millisecondsSinceEpoch,
            'status': 'active',
            'lastModified': nowMs,
          });
      await Future.delayed(const Duration(milliseconds: 400));

      final row = (await db.query(
        'Students',
        where: 'id = ?',
        whereArgs: ['s_pending'],
      )).first;
      expect(row['name'], 'Local Pending Name');
      expect(row['syncStatus'], 0);

      // deleteFromRemote also preserves newer pending local edit
      final deleted = await dbService.deleteFromRemote(
        'Students',
        'id',
        's_pending',
        remoteDeletedAtMs: nowMs,
      );
      expect(deleted, isFalse);
    },
  );

  test(
    '3. Institute isolation & listener cleanup on stopRealtimeListeners',
    () async {
      await syncManager.startRealtimeListeners(instId);

      // Write to another institute
      await emulatorFirestore
          .adminSetDoc('institutes/$otherInstId/batches/b_other', {
            'id': 'b_other',
            'name': 'Other Institute Batch',
            'subject': 'Art',
            'time': '12:00 - 13:00',
            'lastModified': DateTime.now().millisecondsSinceEpoch,
          });
      await Future.delayed(const Duration(milliseconds: 350));

      final localBatches = await db.query('Batches');
      expect(localBatches.any((b) => b['id'] == 'b_other'), isFalse);

      // Stop listeners -> subsequent remote write to instId does not mutate SQLite
      await syncManager.stopRealtimeListeners();
      expect(syncManager.isRealtimeListening, isFalse);

      await emulatorFirestore
          .adminSetDoc('institutes/$instId/batches/b_after_stop', {
            'id': 'b_after_stop',
            'name': 'After Stop',
            'subject': 'Math',
            'time': '14:00 - 15:00',
            'lastModified': DateTime.now().millisecondsSinceEpoch,
          });
      await Future.delayed(const Duration(milliseconds: 350));

      final batchesAfterStop = await db.query('Batches');
      expect(batchesAfterStop.any((b) => b['id'] == 'b_after_stop'), isFalse);
    },
  );
}
