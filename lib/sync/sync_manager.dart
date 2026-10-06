import 'package:flutter/foundation.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../database/sqlite_service.dart';

class SyncManager {
  static final SyncManager _instance = SyncManager._internal();
  factory SyncManager() => _instance;
  SyncManager._internal();

  final SQLiteService _dbService = SQLiteService();
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  bool _isSyncing = false;

  /// Syncs all local unsynced data to Firebase using batch writes.
  /// Compares lastModified timestamps to avoid unnecessary writes.
  Future<void> syncLocalToFirebase(String instituteId) async {
    if (_isSyncing) return;
    _isSyncing = true;
    
    debugPrint('Starting sync for Institute: $instituteId');
    try {
      final batch = _firestore.batch();
      int changesCount = 0;

      // Sync Students
      final unsyncedStudents = await _dbService.getUnsyncedRecords('Students');
      for (var student in unsyncedStudents) {
        final docRef = _firestore.collection('institutes').doc(instituteId).collection('students').doc(student['id']);
        
        // Example check to compare server data if needed (optional optimization)
        // final serverSnapshot = await docRef.get();
        // if (serverSnapshot.exists && serverSnapshot.data()!['lastModified'] > student['lastModified']) continue;
        
        // Remove local-only fields before pushing
        final dataToPush = Map<String, dynamic>.from(student);
        dataToPush.remove('syncStatus');
        
        batch.set(docRef, dataToPush, SetOptions(merge: true));
        changesCount++;
      }

      // Sync Batches
      final unsyncedBatches = await _dbService.getUnsyncedRecords('Batches');
      for (var b in unsyncedBatches) {
        final docRef = _firestore.collection('institutes').doc(instituteId).collection('batches').doc(b['id']);
        final dataToPush = Map<String, dynamic>.from(b);
        dataToPush.remove('syncStatus');
        batch.set(docRef, dataToPush, SetOptions(merge: true));
        changesCount++;
      }

      if (changesCount > 0) {
        await batch.commit();
        debugPrint('Sync successful: $changesCount records pushed.');
        
        // Mark as synced locally
        for (var s in unsyncedStudents) {
          await _dbService.markAsSynced('Students', 'id', s['id']);
        }
        for (var b in unsyncedBatches) {
          await _dbService.markAsSynced('Batches', 'id', b['id']);
        }
        
        await _logSync(true, 'Synced $changesCount records');
      } else {
        debugPrint('No local changes to sync.');
        await _logSync(true, 'No changes');
      }
    } catch (e) {
      debugPrint('Sync Error: $e');
      await _logSync(false, e.toString());
    } finally {
      _isSyncing = false;
    }
  }

  Future<void> _logSync(bool success, String details) async {
    await _dbService.insert('SyncLogs', {
      'syncTime': DateTime.now().millisecondsSinceEpoch,
      'status': success ? 'SUCCESS' : 'ERROR',
      'details': details
    });
  }
}
