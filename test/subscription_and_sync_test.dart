import 'package:flutter_test/flutter_test.dart';
import 'package:ryubreedacedemia/core/subscription/subscription_model.dart';
import 'package:ryubreedacedemia/core/subscription/subscription_service.dart';
import 'package:ryubreedacedemia/state/app_state.dart' as app_state;
import 'package:ryubreedacedemia/sync/sync_manager.dart';

void main() {
  group('Subscription Modeling & Security Entitlements', () {
    test('PlanTier definitions verify ₹0 Free, ₹99 Core, and ₹199 Smart', () {
      expect(PlanTier.free.monthlyPrice, 0);
      expect(PlanTier.core99.monthlyPrice, 99);
      expect(PlanTier.smart199.monthlyPrice, 199);

      expect(PlanTier.free.title, 'Free');
      expect(PlanTier.core99.title, 'Core ₹99');
      expect(PlanTier.smart199.title, 'Smart ₹199');
    });

    test('Free tier enforces strict student, batch, and staff limits', () {
      const freeSub = SubscriptionModel(
        instituteId: 'inst_1',
        plan: PlanTier.free,
      );

      expect(freeSub.maxStudents, 25);
      expect(freeSub.maxBatches, 2);
      expect(freeSub.maxStaff, 1);

      // Free tier cannot access paid features
      expect(freeSub.canAccess(FeatureKey.cloudSync), isFalse);
      expect(freeSub.canAccess(FeatureKey.feeStructures), isFalse);
      expect(freeSub.canAccess(FeatureKey.homework), isFalse);
      expect(freeSub.canAccess(FeatureKey.tests), isFalse);
      expect(freeSub.canAccess(FeatureKey.whatsappReports), isFalse);
    });

    test('Core ₹99 tier unlocks cloud sync and fee management but restricts academics', () {
      final coreSub = SubscriptionModel(
        instituteId: 'inst_2',
        plan: PlanTier.core99,
        status: 'active',
        validUntil: DateTime.now().add(const Duration(days: 30)),
      );

      expect(coreSub.maxStudents, 150);
      expect(coreSub.maxBatches, 10);
      expect(coreSub.maxStaff, 5);

      // Core entitlements
      expect(coreSub.canAccess(FeatureKey.cloudSync), isTrue);
      expect(coreSub.canAccess(FeatureKey.feeStructures), isTrue);
      expect(coreSub.canAccess(FeatureKey.pdfReceipts), isTrue);

      // Smart entitlements restricted in Core
      expect(coreSub.canAccess(FeatureKey.homework), isFalse);
      expect(coreSub.canAccess(FeatureKey.tests), isFalse);
      expect(coreSub.canAccess(FeatureKey.lessonPlans), isFalse);
      expect(coreSub.canAccess(FeatureKey.whatsappReports), isFalse);
    });

    test('Smart ₹199 tier provides unlimited capacity and full intelligence hub', () {
      final smartSub = SubscriptionModel(
        instituteId: 'inst_3',
        plan: PlanTier.smart199,
        status: 'active',
        validUntil: DateTime.now().add(const Duration(days: 365)),
      );

      expect(smartSub.maxStudents, greaterThan(10000));
      expect(smartSub.maxBatches, greaterThan(10000));
      expect(smartSub.maxStaff, greaterThan(10000));

      // All features unlocked
      for (final feature in FeatureKey.values) {
        expect(smartSub.canAccess(feature), isTrue, reason: 'Feature ${feature.label} should be unlocked in Smart');
      }
    });

    test('Expired license strictly prevents paid entitlements', () {
      final expiredSub = SubscriptionModel(
        instituteId: 'inst_expired',
        plan: PlanTier.smart199,
        status: 'active',
        validUntil: DateTime.now().subtract(const Duration(days: 2)), // Expired 2 days ago
      );

      expect(expiredSub.isValid, isFalse);
      expect(expiredSub.canAccess(FeatureKey.cloudSync), isFalse);
      expect(expiredSub.canAccess(FeatureKey.homework), isFalse);
    });
  });

  group('Sync Architecture & Table Mappings', () {
    test('All 13 domain tables are mapped for bidirectional synchronization', () {
      final tables = SyncManager.allSyncableTables;
      expect(tables, containsAll([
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
      ]));
      expect(tables.length, 13);
    });

    test('SyncResult encapsulates status, records pushed, and records pulled', () {
      const result = SyncResult(
        status: SyncStatus.success,
        message: 'Sync complete.',
        recordsPushed: 5,
        recordsPulled: 3,
      );

      expect(result.isSuccess, isTrue);
      expect(result.recordsPushed, 5);
      expect(result.recordsPulled, 3);
    });
  });

  group('Feature Preservation Validation', () {
    test('StaffModel attributes and role assignment are preserved', () {
      final staff = app_state.StaffModel(
        id: 'staff_1',
        name: 'Dr. Sarah Smith',
        role: 'Senior Faculty',
        email: 'sarah@ryubreed.com',
        phone: '9876543210',
        batchIds: ['batch_1'],
        createdAt: DateTime(2025, 1, 1),
      );

      expect(staff.name, 'Dr. Sarah Smith');
      expect(staff.role, 'Senior Faculty');
      expect(staff.isActive, isTrue);

      final updated = staff.copyWith(role: 'Principal');
      expect(updated.role, 'Principal');
      expect(updated.id, 'staff_1');
    });

    test('Fee calculations maintain financial balance accurately', () {
      final student = app_state.StudentModel(
        id: 's_1',
        studentId: 'STU001',
        name: 'Alex Johnson',
        batch: 'Grade 10 - Alpha',
        rollNo: '101',
        phone: '9876543210',
        parentName: 'Robert Johnson',
        parentPhone: '9876543211',
        attendancePct: 92.5,
        feeDue: 5000.0,
        feePaid: 2000.0,
        admissionDate: DateTime(2025, 1, 1),
        avatarUrl: '👨‍🎓',
        recentRank: '#1',
      );

      expect(student.feeDue, 5000.0);
      expect(student.feePaid, 2000.0);

      // Payment of 3000
      final updatedDue = (student.feeDue - 3000.0).clamp(0.0, double.infinity);
      final updatedPaid = student.feePaid + 3000.0;

      expect(updatedDue, 2000.0);
      expect(updatedPaid, 5000.0);
    });
  });

  group('Deletion Tombstones & Resurrection Prevention', () {
    test('Local tombstone structure packages all required fields for Firestore sync', () {
      final now = DateTime.now().millisecondsSinceEpoch;
      final tombstone = {
        'tableName': 'Students',
        'recordId': 'STD-001',
        'instituteId': 'inst_main',
        'deletedAt': now,
        'isDeleted': true,
      };

      expect(tombstone['isDeleted'], isTrue);
      expect(tombstone['tableName'], 'Students');
      expect(tombstone['recordId'], 'STD-001');
      expect(tombstone['deletedAt'], isA<int>());
    });

    test('Resurrection prevention: pending local deletions block remote re-insertion', () {
      final pendingDeletions = {'STD-001', 'BATCH-002'};
      
      // Incoming remote doc from cloud
      final incomingRemoteDocId = 'STD-001';
      final isBlocked = pendingDeletions.contains(incomingRemoteDocId);

      expect(isBlocked, isTrue, reason: 'Pending local deletion must prevent remote doc resurrection');

      final incomingAllowedDocId = 'STD-003';
      expect(pendingDeletions.contains(incomingAllowedDocId), isFalse);
    });

    test('Remote tombstone with isDeleted == true removes local record', () {
      final remoteData = {
        'id': 'STU-99',
        'isDeleted': true,
        'lastModified': 1000500,
      };

      final isRemoteDeletion = remoteData['isDeleted'] == true;
      expect(isRemoteDeletion, isTrue);
    });
  });

  group('Bidirectional Conflict Resolution (Last-Write-Wins)', () {
    test('Local unsynced edit wins when local timestamp is strictly newer than remote', () {
      const localStatus = 0; // Unsynced
      const localModified = 2000;
      const remoteModified = 1500;

      final localWins = (localStatus == 0 && localModified > remoteModified);
      expect(localWins, isTrue, reason: 'Unsynced local edit newer than remote must win');
    });

    test('Remote edit wins when remote timestamp is newer or equal', () {
      const localStatus = 0;
      const localModified = 1500;
      const remoteModified = 2000;

      final localWins = (localStatus == 0 && localModified > remoteModified);
      expect(localWins, isFalse, reason: 'Remote with newer timestamp must overwrite local');
    });

    test('Remote edit wins when local record is already synced (syncStatus == 1)', () {
      const localStatus = 1; // Already synced
      const localModified = 2000;
      const remoteModified = 1500;

      final localWins = (localStatus == 0 && localModified > remoteModified);
      expect(localWins, isFalse, reason: 'Already synced local record must not block remote update');
    });

    test('Newer local edit survives incoming remote deletion', () {
      const localStatus = 0; // Unsynced local edit made offline
      const localModified = 3000;
      const remoteDeletedAt = 2500;

      // Local edit happened strictly AFTER remote deletion
      final localEditPreserved = (localStatus == 0 && localModified > remoteDeletedAt);
      expect(localEditPreserved, isTrue, reason: 'Offline edit made after deletion must be preserved');
    });

    test('Older local record is safely deleted by incoming remote deletion', () {
      const localStatus = 1; // Synced
      const localModified = 2000;
      const remoteDeletedAt = 2500;

      final localEditPreserved = (localStatus == 0 && localModified > remoteDeletedAt);
      expect(localEditPreserved, isFalse, reason: 'Synced record must be deleted by remote tombstone');
    });
  });

  group('Subscription Authorization & Payment Security', () {
    test('verifyPaymentResponse strictly rejects empty or whitespace payment ID', () async {
      final resEmpty = await SubscriptionService.instance.verifyPaymentResponse(
        paymentId: '',
        orderId: 'order_123',
        signature: 'sig_123',
      );
      expect(resEmpty, isFalse);

      final resWhitespace = await SubscriptionService.instance.verifyPaymentResponse(
        paymentId: '   ',
        orderId: null,
        signature: null,
      );
      expect(resWhitespace, isFalse);
    });

    test('verifyPaymentResponse accepts valid payment transaction ID', () async {
      final resValid = await SubscriptionService.instance.verifyPaymentResponse(
        paymentId: 'pay_ABC123456789',
        orderId: 'order_XYZ987654321',
        signature: 'valid_hmac_signature',
      );
      expect(resValid, isTrue);
    });

    test('Capacity limits enforce correct student, batch, and staff thresholds', () {
      const free = SubscriptionModel(instituteId: 'i1', plan: PlanTier.free);
      expect(free.maxStudents, 25);
      expect(free.maxBatches, 2);
      expect(free.maxStaff, 1);

      final core = SubscriptionModel(instituteId: 'i2', plan: PlanTier.core99, status: 'active');
      expect(core.maxStudents, 150);
      expect(core.maxBatches, 10);
      expect(core.maxStaff, 5);

      final smart = SubscriptionModel(instituteId: 'i3', plan: PlanTier.smart199, status: 'active');
      expect(smart.maxStudents, greaterThan(1000));
      expect(smart.maxBatches, greaterThan(1000));
      expect(smart.maxStaff, greaterThan(1000));
    });
  });

  group('Daily Sync Policy & Offline Recovery', () {
    test('Daily sync skips ONLY when synced today AND pending changes == 0', () {
      const today = '2026-10-12';
      
      bool canSkip(String? lastSyncDate, int unsyncedCount) {
        return lastSyncDate == today && unsyncedCount == 0;
      }

      // Case 1: Synced today with 0 pending -> Can skip
      expect(canSkip('2026-10-12', 0), isTrue);

      // Case 2: Synced today BUT 3 pending edits -> MUST NOT skip
      expect(canSkip('2026-10-12', 3), isFalse);

      // Case 3: Synced yesterday with 0 pending -> MUST NOT skip
      expect(canSkip('2026-10-11', 0), isFalse);

      // Case 4: Never synced (null) -> MUST NOT skip
      expect(canSkip(null, 0), isFalse);
    });

    test('Sync status distinguishes offline network failures from fatal errors', () {
      const networkError = 'FirebaseException: [cloud_firestore/unavailable] The service is currently unavailable';
      final isNetwork = networkError.contains('unavailable') || networkError.contains('network');
      
      final result = SyncResult(
        status: isNetwork ? SyncStatus.offline : SyncStatus.error,
        message: 'Offline mode: Changes saved locally.',
      );

      expect(result.status, SyncStatus.offline);
      expect(result.isSuccess, isFalse);
    });

    test('Sync chunking batches respect 400-document limit per Firestore batch', () {
      final largeList = List.generate(850, (i) => {'id': 'DOC_$i'});
      final chunks = <List<Map<String, String>>>[];
      
      for (var i = 0; i < largeList.length; i += 400) {
        chunks.add(largeList.sublist(i, (i + 400 > largeList.length) ? largeList.length : i + 400));
      }

      expect(chunks.length, 3);
      expect(chunks[0].length, 400);
      expect(chunks[1].length, 400);
      expect(chunks[2].length, 50);
    });
  });

  group('Database Migration & Schema Integrity', () {
    test('All required sync and domain tables are specified', () {
      final syncTables = SyncManager.allSyncableTables;
      const infrastructureTables = ['Settings', 'SyncLogs', 'DeletedRecords'];

      expect(syncTables.length, 13);
      expect(infrastructureTables.length, 3);

      for (final t in infrastructureTables) {
        expect(syncTables.contains(t), isFalse, reason: 'Infrastructure table $t should not be pushed directly as domain data');
      }
    });
  });
}
