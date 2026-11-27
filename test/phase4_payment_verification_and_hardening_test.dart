import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ryubreedacedemia/core/subscription/subscription_api_client.dart';
import 'package:ryubreedacedemia/core/subscription/subscription_model.dart';
import 'package:ryubreedacedemia/core/subscription/subscription_service.dart';
import 'package:ryubreedacedemia/database/sqlite_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  group('Phase 4 — Razorpay Verification, Hardening and Admin Tools Tests', () {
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

    test('Payment Verification: createOrder handles PAYMENT_GATEWAY_NOT_CONFIGURED gracefully', () async {
      final mockClient = MockClient((request) async {
        if (request.url.path.endsWith('/subscription/create-order')) {
          return http.Response(
            jsonEncode({
              'success': false,
              'configured': false,
              'code': 'PAYMENT_GATEWAY_NOT_CONFIGURED',
              'message': 'Razorpay payment gateway credentials are not configured on the backend.',
              'planId': 'smart199',
              'amountINR': 199,
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response('Not Found', 404);
      });

      final apiClient = SubscriptionApiClient(
        baseUrl: 'https://test-worker.internal',
        client: mockClient,
      );

      final res = await apiClient.createOrder('inst_test_abc', 'smart199');
      expect(res['success'], isFalse);
      expect(res['configured'], isFalse);
      expect(res['code'], equals('PAYMENT_GATEWAY_NOT_CONFIGURED'));
      expect(res['message'], contains('not configured'));
    });

    test('Payment Verification: verifyPayment handles rejection when signature or credentials fail', () async {
      final mockClient = MockClient((request) async {
        if (request.url.path.endsWith('/subscription/verify-payment')) {
          return http.Response(
            jsonEncode({
              'success': false,
              'configured': false,
              'code': 'PAYMENT_GATEWAY_NOT_CONFIGURED',
              'message': 'Payment verification is disabled: Razorpay credentials are not configured.',
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response('Not Found', 404);
      });

      final apiClient = SubscriptionApiClient(
        baseUrl: 'https://test-worker.internal',
        client: mockClient,
      );

      final res = await apiClient.verifyPayment(
        instituteId: 'inst_test_abc',
        planId: 'smart199',
        paymentId: 'pay_test_123',
        orderId: 'order_test_123',
        signature: 'invalid_sig',
      );

      expect(res['success'], isFalse);
      expect(res['code'], equals('PAYMENT_GATEWAY_NOT_CONFIGURED'));
    });

    test('Subscription Service: verifyAndActivateSubscription rejects empty paymentId safely', () async {
      final service = SubscriptionService.instance;
      final result = await service.verifyAndActivateSubscription(
        instituteId: 'inst_123',
        planId: 'smart199',
        paymentId: '   ',
        orderId: 'order_123',
        signature: 'sig_123',
      );

      expect(result.isSuccess, isFalse);
      expect(result.errorMessage, contains('Empty paymentId'));
    });

    test('Subscription Service: verifyAndActivateSubscription rejects missing signature safely', () async {
      final service = SubscriptionService.instance;
      final result = await service.verifyAndActivateSubscription(
        instituteId: 'inst_123',
        planId: 'smart199',
        paymentId: 'pay_123',
        orderId: 'order_123',
        signature: null,
      );

      expect(result.isSuccess, isFalse);
      expect(result.errorMessage, contains('Missing order ID or signature'));
    });

    test('Business Rules: Subscription plans match authoritative dynamic pricing', () {
      // Pricing is authoritative from the dynamic plan catalog, not enum constants.
      final dynamicPlan = DynamicPlanInfo.fromJson({
        'id': 'pro_monthly',
        'name': 'Pro Monthly',
        'price': 149,
        'annualPrice': 1490,
        'durationDays': 30,
        'quotas': {
          'maxStudents': 300,
          'maxBatches': 20,
          'maxStaff': 10,
        },
      });
      expect(dynamicPlan.id, equals('pro_monthly'));
      expect(dynamicPlan.price, equals(149));
      expect(dynamicPlan.annualPrice, equals(1490));
      expect(dynamicPlan.durationDays, equals(30));
      expect(dynamicPlan.quotas.maxStudents, equals(300));

      final freeSub = SubscriptionModel.localOnly('inst_free_01');
      expect(freeSub.maxStudents, equals(0));
      expect(freeSub.maxBatches, equals(0));
      expect(freeSub.maxStaff, equals(0));

      final coreSub = SubscriptionModel(
        instituteId: 'inst_core_01',
        plan: PlanTier.core99,
        status: 'active',
        validUntil: DateTime.now().add(const Duration(days: 30)),
      );
      expect(coreSub.maxStudents, equals(150));
      expect(coreSub.maxBatches, equals(10));
      expect(coreSub.maxStaff, equals(5));

      final smartSub = SubscriptionModel(
        instituteId: 'inst_smart_01',
        plan: PlanTier.smart199,
        status: 'active',
        validUntil: DateTime.now().add(const Duration(days: 30)),
      );
      expect(smartSub.maxStudents, equals(999999));
      expect(smartSub.maxBatches, equals(999999));
      expect(smartSub.maxStaff, equals(999999));
    });

    test('Local Only Protection: Unconfigured payment or network failure preserves local-only access', () async {
      final service = SubscriptionService.instance;
      final sub = await service.fetchAndVerifyLicense('inst_offline_fallback');

      expect(sub.instituteId, equals('inst_offline_fallback'));
      expect(sub.plan, equals(PlanTier.free));
      expect(sub.status, equals('unsubscribed'));
      expect(sub.isValid, isFalse);
      expect(sub.maxStudents, equals(0));
    });
  });
}
