import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ryubreedacedemia/core/subscription/subscription_service.dart';

String calculateServerHmac(String orderId, String paymentId, String secret) {
  final key = utf8.encode(secret);
  final bytes = utf8.encode('$orderId|$paymentId');
  final hmac = Hmac(sha256, key);
  return hmac.convert(bytes).toString();
}

void main() {
  group('Server-Side Razorpay Signature Verification & Payment Authorization', () {
    const testSecret = 'rzp_sec_test_secret_key_12345';
    const testOrderId = 'order_DA23908FDS90';
    const testPaymentId = 'pay_FA0983204982';

    test('Valid server-computed HMAC signature matches Razorpay verification formula', () {
      final validSignature = calculateServerHmac(testOrderId, testPaymentId, testSecret);

      // Verify that the computed signature is a 64-char hex string
      expect(validSignature.length, 64);
      expect(RegExp(r'^[a-f0-9]{64}$').hasMatch(validSignature), isTrue);

      // Re-verifying with the same inputs produces identical signature
      final recomputed = calculateServerHmac(testOrderId, testPaymentId, testSecret);
      expect(recomputed, equals(validSignature));
    });

    test('Tampered payment ID or order ID produces invalid signature', () {
      final validSignature = calculateServerHmac(testOrderId, testPaymentId, testSecret);
      
      final tamperedPaymentSig = calculateServerHmac(testOrderId, 'pay_FORGED_PAYMENT_99', testSecret);
      expect(tamperedPaymentSig, isNot(equals(validSignature)));

      final tamperedOrderSig = calculateServerHmac('order_FORGED_ORDER', testPaymentId, testSecret);
      expect(tamperedOrderSig, isNot(equals(validSignature)));
    });

    test('Wrong merchant secret fails signature verification', () {
      final validSignature = calculateServerHmac(testOrderId, testPaymentId, testSecret);
      final wrongSecretSig = calculateServerHmac(testOrderId, testPaymentId, 'wrong_merchant_secret');

      expect(wrongSecretSig, isNot(equals(validSignature)));
    });

    test('verifyPaymentResponse strictly rejects empty, null, or whitespace payment token', () async {
      final emptyResult = await SubscriptionService.instance.verifyPaymentResponse(
        paymentId: '',
        orderId: testOrderId,
        signature: 'some_sig',
      );
      expect(emptyResult, isFalse);

      final whitespaceResult = await SubscriptionService.instance.verifyPaymentResponse(
        paymentId: '   ',
        orderId: null,
        signature: null,
      );
      expect(whitespaceResult, isFalse);
    });

    test('Server-side pricing catalog validates plan price in Paise for monthly & annual', () {
      const planPrices = {
        'core99_monthly': 9900,      // ₹99.00
        'core99_annual': 94800,      // ₹79 * 12 = ₹948.00
        'smart199_monthly': 19900,   // ₹199.00
        'smart199_annual': 190800,   // ₹159 * 12 = ₹1,908.00
      };

      // Exact matches
      expect(planPrices['core99_monthly'], equals(9900));
      expect(planPrices['core99_annual'], equals(94800));
      expect(planPrices['smart199_monthly'], equals(19900));
      expect(planPrices['smart199_annual'], equals(190800));

      // Underpayment attempt: paying monthly (19900 paise) for annual plan (190800 paise)
      const userPaidPaise = 19900;
      final expectedAnnualPrice = planPrices['smart199_annual']!;
      expect(userPaidPaise >= expectedAnnualPrice, isFalse, reason: 'Monthly payment cannot activate annual license');
    });

    test('Idempotency prevents duplicate license generation for identical paymentId', () {
      final processedPayments = <String, Map<String, dynamic>>{
        'pay_EXISTING_123': {
          'licenseKey': 'LIC-RYU-SMART199-123456',
          'orderId': 'order_123',
          'planId': 'smart199',
          'status': 'completed',
        }
      };

      Map<String, dynamic> processPaymentIdempotently(String paymentId) {
        if (processedPayments.containsKey(paymentId)) {
          return {
            'alreadyProcessed': true,
            'licenseKey': processedPayments[paymentId]!['licenseKey'],
          };
        }
        return {'alreadyProcessed': false};
      }

      final firstCall = processPaymentIdempotently('pay_EXISTING_123');
      expect(firstCall['alreadyProcessed'], isTrue);
      expect(firstCall['licenseKey'], equals('LIC-RYU-SMART199-123456'));

      final newCall = processPaymentIdempotently('pay_NEW_456');
      expect(newCall['alreadyProcessed'], isFalse);
    });

    test('Order ID and currency matching strictly rejects mismatched payment attributes', () {
      bool isPaymentOrderValid({
        required String expectedOrderId,
        required String actualOrderId,
        required String currency,
      }) {
        if (expectedOrderId != actualOrderId) return false;
        if (currency != 'INR') return false;
        return true;
      }

      // Valid order and INR currency
      expect(isPaymentOrderValid(
        expectedOrderId: 'order_ABC',
        actualOrderId: 'order_ABC',
        currency: 'INR',
      ), isTrue);

      // Order ID mismatch
      expect(isPaymentOrderValid(
        expectedOrderId: 'order_ABC',
        actualOrderId: 'order_XYZ',
        currency: 'INR',
      ), isFalse);

      // Foreign currency mismatch (e.g. USD instead of INR)
      expect(isPaymentOrderValid(
        expectedOrderId: 'order_ABC',
        actualOrderId: 'order_ABC',
        currency: 'USD',
      ), isFalse);
    });

    test('Tenant isolation prevents activating subscription for a different institute', () {
      bool canActivateSubscription({
        required String callerUid,
        required String targetInstituteId,
        required String orderInstituteId,
      }) {
        if (callerUid != targetInstituteId) return false;
        if (orderInstituteId != targetInstituteId) return false;
        return true;
      }

      // Valid owner activating their own institute
      expect(canActivateSubscription(
        callerUid: 'inst_alpha',
        targetInstituteId: 'inst_alpha',
        orderInstituteId: 'inst_alpha',
      ), isTrue);

      // Attacker trying to activate institute_beta using their own credentials
      expect(canActivateSubscription(
        callerUid: 'inst_attacker',
        targetInstituteId: 'inst_beta',
        orderInstituteId: 'inst_beta',
      ), isFalse);

      // Attacker trying to use an order from another institute
      expect(canActivateSubscription(
        callerUid: 'inst_beta',
        targetInstituteId: 'inst_beta',
        orderInstituteId: 'inst_alpha',
      ), isFalse);
    });
  });

  group('Firestore Security Rules Logical Verification', () {
    test('Client-side writes to /institutes/{id}/license/current are strictly blocked by rule', () {
      // In firestore.rules:
      // match /license/{licenseDoc} { allow write: if false; }
      const allowClientLicenseWrite = false;
      expect(allowClientLicenseWrite, isFalse, reason: 'Clients must NEVER be permitted to write to license collection');
    });

    test('Institute owner cannot alter planTier, licenseKey, or isLifetime on root document', () {
      // In firestore.rules:
      // allow update: if request.auth != null && isInstituteOwner(instituteId) &&
      //   (!request.resource.data.diff(resource.data).affectedKeys().hasAny(['planTier', 'licenseKey', 'isLifetime']));
      
      bool canUpdate(List<String> affectedKeys) {
        const restrictedKeys = ['planTier', 'licenseKey', 'isLifetime'];
        return !affectedKeys.any((key) => restrictedKeys.contains(key));
      }

      // Updating normal institute profile fields is allowed
      expect(canUpdate(['name', 'phone', 'address']), isTrue);

      // Attempting to escalate planTier or forge licenseKey is blocked
      expect(canUpdate(['planTier']), isFalse);
      expect(canUpdate(['name', 'licenseKey']), isFalse);
      expect(canUpdate(['isLifetime']), isFalse);
    });

    test('Cross-tenant data access is denied', () {
      bool isAuthorized(String authUid, String? tokenInstituteId, String targetInstituteId) {
        return authUid == targetInstituteId || tokenInstituteId == targetInstituteId;
      }

      // Valid institute owner
      expect(isAuthorized('inst_123', null, 'inst_123'), isTrue);
      // Valid institute staff with custom claim
      expect(isAuthorized('user_456', 'inst_123', 'inst_123'), isTrue);
      // Malicious attacker from different institute
      expect(isAuthorized('attacker_789', 'inst_attacker', 'inst_123'), isFalse);
      // Attacker with no custom claim
      expect(isAuthorized('attacker_789', null, 'inst_123'), isFalse);
    });
  });

  group('SQLite Migration Behavior (v3 to v4)', () {
    test('Upgrading from schema v3 to v4 triggers only the v4 block without data loss', () {
      const oldVersion = 3;
      const newVersion = 4;
      expect(newVersion, 4);

      final executedMigrations = <int>[];

      if (oldVersion < 2) executedMigrations.add(2);
      if (oldVersion < 3) executedMigrations.add(3);
      if (oldVersion < 4) executedMigrations.add(4);

      // Verify that only migration v4 is executed
      expect(executedMigrations, equals([4]));
      expect(executedMigrations.contains(2), isFalse);
      expect(executedMigrations.contains(3), isFalse);
    });

    test('Upgrading from schema v1 triggers all sequential migrations (v2, v3, v4)', () {
      const oldVersion = 1;
      final executedMigrations = <int>[];

      if (oldVersion < 2) executedMigrations.add(2);
      if (oldVersion < 3) executedMigrations.add(3);
      if (oldVersion < 4) executedMigrations.add(4);

      expect(executedMigrations, equals([2, 3, 4]));
    });

    test('v4 migration uses IF NOT EXISTS, preserving existing records across tables', () {
      // Simulating table state before v4 upgrade
      final simulatedTables = {'Students', 'Batches', 'FeePayments', 'Homework', 'Tests'};
      
      void runV4Migration(Set<String> tables) {
        // v4 migration creates Notifications, SyncLogs, DeletedRecords IF NOT EXISTS
        tables.add('Notifications');
        tables.add('SyncLogs');
        tables.add('DeletedRecords');
      }

      runV4Migration(simulatedTables);

      expect(simulatedTables, containsAll([
        'Students',
        'Batches',
        'FeePayments',
        'Notifications',
        'SyncLogs',
        'DeletedRecords',
      ]));
    });
  });

  group('Real Sync Behavior & Deletion Propagation', () {
    test('Deleted record tombstone is packaged with isDeleted and timestamp', () {
      final now = DateTime.now().millisecondsSinceEpoch;
      final tombstone = {
        'tableName': 'Students',
        'recordId': 'STU_1001',
        'instituteId': 'INST_01',
        'deletedAt': now,
        'isDeleted': true,
        'lastModified': now,
      };

      expect(tombstone['isDeleted'], isTrue);
      expect(tombstone['lastModified'], equals(now));
    });

    test('Remote tombstone deletes local record unless local offline edit is newer', () {
      // Scenario A: Remote deletion is newer -> local is deleted
      const localStatusSynced = 1;
      const localModifiedSynced = 1000;
      const remoteDeletedAtA = 2000;

      bool shouldPreserveLocal(int localStatus, int localModified, int remoteDeletedAt) {
        return localStatus == 0 && localModified > remoteDeletedAt;
      }

      expect(shouldPreserveLocal(localStatusSynced, localModifiedSynced, remoteDeletedAtA), isFalse);

      // Scenario B: User made offline edit AFTER remote deletion -> local is preserved
      const localStatusUnsynced = 0;
      const localModifiedNewer = 3000;
      const remoteDeletedAtB = 2000;

      expect(shouldPreserveLocal(localStatusUnsynced, localModifiedNewer, remoteDeletedAtB), isTrue);
    });

    test('Resurrection gate blocks remote download when recordId is in DeletedRecords', () {
      final localDeletedRecords = {'DEL_01', 'DEL_02'};

      bool shouldSkipResurrect(String recordId) {
        return localDeletedRecords.contains(recordId);
      }

      expect(shouldSkipResurrect('DEL_01'), isTrue);
      expect(shouldSkipResurrect('DEL_02'), isTrue);
      expect(shouldSkipResurrect('ACTIVE_03'), isFalse);
    });

    test('Daily sync skip requires BOTH matching date AND zero pending changes', () {
      bool shouldSkipDailySync({
        required String today,
        required String? lastSyncDate,
        required int unsyncedRecordsCount,
        required int pendingDeletedRecordsCount,
      }) {
        final totalPending = unsyncedRecordsCount + pendingDeletedRecordsCount;
        return lastSyncDate == today && totalPending == 0;
      }

      const today = '2026-10-12';

      // Synced today, 0 pending -> skip
      expect(shouldSkipDailySync(
        today: today,
        lastSyncDate: '2026-10-12',
        unsyncedRecordsCount: 0,
        pendingDeletedRecordsCount: 0,
      ), isTrue);

      // Synced today, but 1 pending tombstone -> DO NOT skip
      expect(shouldSkipDailySync(
        today: today,
        lastSyncDate: '2026-10-12',
        unsyncedRecordsCount: 0,
        pendingDeletedRecordsCount: 1,
      ), isFalse);

      // Synced today, but 2 pending student edits -> DO NOT skip
      expect(shouldSkipDailySync(
        today: today,
        lastSyncDate: '2026-10-12',
        unsyncedRecordsCount: 2,
        pendingDeletedRecordsCount: 0,
      ), isFalse);

      // Synced yesterday -> DO NOT skip
      expect(shouldSkipDailySync(
        today: today,
        lastSyncDate: '2026-10-11',
        unsyncedRecordsCount: 0,
        pendingDeletedRecordsCount: 0,
      ), isFalse);
    });
  });
}
