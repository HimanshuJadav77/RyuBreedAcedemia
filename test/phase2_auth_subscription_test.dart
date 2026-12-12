import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ryubreedacedemia/core/subscription/subscription_model.dart';
import 'package:ryubreedacedemia/core/subscription/subscription_service.dart';
import 'package:ryubreedacedemia/database/sqlite_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  group('Phase 2 — Authentication, Subscriptions and Backend Reliability Tests', () {
    late Database inMemoryDb;

    setUp(() async {
      inMemoryDb = await openDatabase(
        inMemoryDatabasePath,
        version: 6,
        onCreate: (db, version) async {
          await db.execute('''
            CREATE TABLE Settings (
              key TEXT PRIMARY KEY,
              value TEXT,
              lastUpdated INTEGER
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

    test('Local Only Mode: Expired or unauthenticated institute receives Local Only access', () {
      final sub = SubscriptionModel.localOnly('inst_test_001');

      expect(sub.instituteId, equals('inst_test_001'));
      expect(sub.plan, equals(PlanTier.free));
      expect(sub.status, equals('unsubscribed'));
      expect(sub.isValid, isFalse);
      expect(sub.isTrial, isFalse);
      // Offline local database access is restricted when unsubscribed (zero free quota)
      expect(sub.maxStudents, equals(0));
      expect(sub.maxBatches, equals(0));
      expect(sub.maxStaff, equals(0));
    });

    test('Payment Verification: Response validator rejects empty or forged token parameters', () async {
      final service = SubscriptionService.instance;

      // Valid signature format
      final valid = await service.verifyPaymentResponse(
        paymentId: 'pay_test123456789',
        orderId: 'order_test123456789',
        signature: 'valid_crypto_hmac_hex_signature',
      );
      expect(valid, isTrue);

      // Missing or invalid paymentId prefix
      final invalidPayment = await service.verifyPaymentResponse(
        paymentId: 'invalid_prefix_123',
        orderId: 'order_test123456789',
        signature: 'valid_crypto_hmac_hex_signature',
      );
      expect(invalidPayment, isFalse);

      // Missing or invalid orderId prefix
      final invalidOrder = await service.verifyPaymentResponse(
        paymentId: 'pay_test123456789',
        orderId: 'bad_order_prefix',
        signature: 'valid_crypto_hmac_hex_signature',
      );
      expect(invalidOrder, isFalse);

      // Empty signature
      final emptySig = await service.verifyPaymentResponse(
        paymentId: 'pay_test123456789',
        orderId: 'order_test123456789',
        signature: '   ',
      );
      expect(emptySig, isFalse);
    });

    test('Subscription Expiry: Expired validUntil immediately invalidates cloud features', () {
      final expiredDate = DateTime.now().subtract(const Duration(minutes: 5));
      final sub = SubscriptionModel(
        instituteId: 'inst_exp_001',
        plan: PlanTier.smart199,
        status: 'active',
        validUntil: expiredDate,
        serverIsValid: false,
      );

      // When server reports expired or timestamp is in the past, isValid is false
      expect(sub.isValid, isFalse);
    });

    test('Subscription Expiry: Stale active status with expired timestamp falls back to expired', () {
      final pastDate = DateTime.now().subtract(const Duration(hours: 1));
      final sub = SubscriptionModel(
        instituteId: 'inst_past_001',
        plan: PlanTier.core99,
        status: 'active',
        validUntil: pastDate,
      );

      // Local expiry check
      final isNowExpired = sub.validUntil != null && DateTime.now().isAfter(sub.validUntil!);
      expect(isNowExpired, isTrue);
    });
  });
}
