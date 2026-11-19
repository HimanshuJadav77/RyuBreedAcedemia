import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:intl/intl.dart';
import 'package:ryubreedacedemia/database/sqlite_service.dart';
import 'package:ryubreedacedemia/core/subscription/subscription_service.dart';
import 'package:ryubreedacedemia/sync/sync_manager.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  group('REG-IMPL-03: Trial Provisioning Resiliency, Retry & Decoupled Execution', () {
    late Database inMemoryDb;
    const testInstId = 'inst_test_resiliency_001';

    setUp(() async {
      inMemoryDb = await openDatabase(
        inMemoryDatabasePath,
        version: 1,
        onCreate: (db, version) async {
          await db.execute('''
            CREATE TABLE Settings (
              key TEXT PRIMARY KEY,
              value TEXT,
              lastUpdated INTEGER
            );
          ''');
          await db.execute('''
            CREATE TABLE Batches (
              id TEXT PRIMARY KEY,
              instituteId TEXT NOT NULL,
              name TEXT NOT NULL,
              syncStatus INTEGER DEFAULT 0
            );
          ''');
          await db.execute('''
            CREATE TABLE Students (
              id TEXT PRIMARY KEY,
              instituteId TEXT NOT NULL,
              name TEXT NOT NULL,
              syncStatus INTEGER DEFAULT 0
            );
          ''');
        },
      );
      SQLiteService().setDatabaseForTesting(inMemoryDb);
    });

    tearDown(() async {
      SQLiteService().setDatabaseForTesting(null);
      await inMemoryDb.close();
    });

    test('Flag is set to true and retry count increments when startTrial fails against offline backend', () async {
      final db = SQLiteService();
      // Ensure initial state is clean
      final initialVal = await db.getSetting('pending_trial_provisioning_$testInstId');
      expect(initialVal, isNull);

      // Attempt startTrial when worker backend is unreachable
      final success = await SubscriptionService.instance.startTrial(testInstId);
      expect(success, isFalse);

      // Verify that failure was recorded persistently in SQLite
      final status = await SubscriptionService.instance.getTrialProvisioningStatus(testInstId);
      expect(status.isPending, isTrue);
      expect(status.retryCount, equals(1));
      expect(status.lastError, isNotNull);
    });

    test('retryPendingTrialIfNeeded is skipped when no pending flag exists', () async {
      final db = SQLiteService();
      await db.setSetting('pending_trial_provisioning_$testInstId', 'false');

      // Should return false immediately without attempting network calls
      final retried = await SubscriptionService.instance.retryPendingTrialIfNeeded(testInstId);
      expect(retried, isFalse);

      // Flag remains false
      final status = await SubscriptionService.instance.getTrialProvisioningStatus(testInstId);
      expect(status.isPending, isFalse);
    });

    test('retryPendingTrialIfNeeded skips empty instituteId', () async {
      final retried = await SubscriptionService.instance.retryPendingTrialIfNeeded('');
      expect(retried, isFalse);
    });

    test('Trial retry bounds: stops retrying when maxTrialRetries is reached unless forced', () async {
      final db = SQLiteService();
      await db.setSetting('pending_trial_provisioning_$testInstId', 'true');
      await db.setSetting('trial_retry_count_$testInstId', SubscriptionService.maxTrialRetries.toString());
      // Timestamp in past to avoid cooldown block
      await db.setSetting('trial_last_retry_ts_$testInstId', '1000');

      // Attempt without force: should be throttled by max retries
      final retried = await SubscriptionService.instance.checkAndRetryPendingTrial(testInstId, force: false);
      expect(retried, isFalse);

      // Verify count did not increment past max
      final status = await SubscriptionService.instance.getTrialProvisioningStatus(testInstId);
      expect(status.retryCount, equals(SubscriptionService.maxTrialRetries));
    });

    test('Trial retry cooldown: throttles rapid successive retry attempts within 30 seconds', () async {
      final db = SQLiteService();
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      await db.setSetting('pending_trial_provisioning_$testInstId', 'true');
      await db.setSetting('trial_retry_count_$testInstId', '1');
      await db.setSetting('trial_last_retry_ts_$testInstId', nowMs.toString()); // Just retried right now

      // Attempt immediate retry within 30s cooldown: must throttle
      final retried = await SubscriptionService.instance.checkAndRetryPendingTrial(testInstId, force: false);
      expect(retried, isFalse);

      // Verify retry count was NOT incremented because call was throttled
      final status = await SubscriptionService.instance.getTrialProvisioningStatus(testInstId);
      expect(status.retryCount, equals(1));
    });

    test('Trial retry executes even when daily academic sync would otherwise be skipped', () async {
      final db = SQLiteService();
      final today = DateFormat('yyyy-MM-dd').format(DateTime.now());

      // Setup state where daily sync should be skipped (synced today + 0 unsynced records)
      await db.setSetting('last_successful_sync_date_$testInstId', today);
      final canSkip = await SyncManager().shouldSkipDailySync(testInstId);
      expect(canSkip, isTrue, reason: 'Sync skip condition must be satisfied');

      // Set pending trial provisioning flag
      await db.setSetting('pending_trial_provisioning_$testInstId', 'true');
      await db.setSetting('trial_retry_count_$testInstId', '0');
      await db.setSetting('trial_last_retry_ts_$testInstId', '1000'); // past timestamp so cooldown passes

      // Trigger performSync without force
      final syncResult = await SyncManager().performSync(testInstId, force: false);
      expect(syncResult.status, equals(SyncStatus.alreadyUpToDate));

      // Assert that trial retry was executed independently!
      // In test environment, worker is offline so startTrial recorded an attempt and incremented count to 1
      final status = await SubscriptionService.instance.getTrialProvisioningStatus(testInstId);
      expect(status.isPending, isTrue);
      expect(status.retryCount, equals(1), reason: 'Pending trial retry must execute even when daily sync is skipped');
    });
  });
}
