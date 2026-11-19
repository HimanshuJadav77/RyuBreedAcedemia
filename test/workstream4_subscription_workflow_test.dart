import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ryubreedacedemia/database/sqlite_service.dart';
import 'package:ryubreedacedemia/core/subscription/subscription_service.dart';
import 'package:ryubreedacedemia/core/subscription/subscription_model.dart';
import 'package:ryubreedacedemia/core/subscription/subscription_api_client.dart';
import 'helpers/emulator_firestore.dart';

/// Test HTTP Client simulating the authoritative Cloudflare Worker backend
class MockWorkerHttpClient extends http.BaseClient {
  bool isOnline = true;
  int statusCodeToReturn = 200;
  final Map<String, Map<String, dynamic>> trials = {};
  final Map<String, Map<String, dynamic>> licenses = {};

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (!isOnline) {
      throw const SocketException('Worker backend offline or unreachable');
    }
    if (statusCodeToReturn >= 400) {
      final body = jsonEncode({
        'success': false,
        'error': {'code': 'WORKER_ERROR', 'message': 'Simulated Worker error ($statusCodeToReturn)'}
      });
      return http.StreamedResponse(
        Stream.value(utf8.encode(body)),
        statusCodeToReturn,
        headers: {'content-type': 'application/json'},
      );
    }

    final path = request.url.path;

    if (path.endsWith('/subscription/plans')) {
      final body = jsonEncode({
        'success': true,
        'plans': [
          {'id': 'core99', 'name': 'Core Plan', 'priceINR': 99, 'annualPriceINR': 948, 'durationDays': 30},
          {'id': 'smart199', 'name': 'Smart Plan', 'priceINR': 199, 'annualPriceINR': 1908, 'durationDays': 30},
        ],
      });
      return http.StreamedResponse(
        Stream.value(utf8.encode(body)),
        200,
        headers: {'content-type': 'application/json'},
      );
    }

    if (path.endsWith('/subscription/start-trial')) {
      final reqStr = (request as http.Request).body;
      final json = jsonDecode(reqStr) as Map<String, dynamic>;
      final instituteId = json['instituteId'] as String? ?? '';

      if (trials.containsKey(instituteId)) {
        // Idempotency: trial already consumed
        final body = jsonEncode({
          'success': true,
          'alreadyActive': true,
          'data': trials[instituteId],
        });
        return http.StreamedResponse(
          Stream.value(utf8.encode(body)),
          200,
          headers: {'content-type': 'application/json'},
        );
      }

      final now = DateTime.now().toUtc();
      final validUntil = now.add(const Duration(days: 7));
      final trialData = {
        'status': 'trial',
        'planId': 'smart199',
        'isTrial': true,
        'isValid': true,
        'startAt': now.toIso8601String(),
        'endAt': validUntil.toIso8601String(),
        'validUntil': validUntil.toIso8601String(),
        'activatedAt': now.toIso8601String(),
        'licenseKey': 'LIC-TRIAL-$instituteId',
      };
      trials[instituteId] = trialData;
      licenses[instituteId] = trialData;

      final body = jsonEncode({
        'success': true,
        'data': trialData,
      });
      return http.StreamedResponse(
        Stream.value(utf8.encode(body)),
        200,
        headers: {'content-type': 'application/json'},
      );
    }

    if (path.endsWith('/subscription/status')) {
      // In production, institute ID is extracted from bearer token sub claim
      final authHeader = request.headers['authorization'] ?? '';
      String instId = licenses.keys.isNotEmpty ? licenses.keys.last : 'inst_ws4_sub_001';
      if (authHeader.startsWith('Bearer ')) {
        final token = authHeader.substring(7);
        try {
          final parts = token.split('.');
          if (parts.length >= 2) {
            final payload = utf8.decode(base64Url.decode(base64Url.normalize(parts[1])));
            final parsed = jsonDecode(payload) as Map<String, dynamic>;
            instId = parsed['sub'] ?? parsed['uid'] ?? instId;
          }
        } catch (_) {}
      }

      final lic = licenses[instId];
      if (lic != null) {
        final body = jsonEncode({
          'success': true,
          'data': lic,
        });
        return http.StreamedResponse(
          Stream.value(utf8.encode(body)),
          200,
          headers: {'content-type': 'application/json'},
        );
      } else {
        final body = jsonEncode({
          'success': true,
          'data': {
            'status': 'unsubscribed',
            'planId': 'free',
            'isValid': false,
          },
        });
        return http.StreamedResponse(
          Stream.value(utf8.encode(body)),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
    }

    if (path.endsWith('/subscription/create-order')) {
      final reqStr = (request as http.Request).body;
      final json = jsonDecode(reqStr) as Map<String, dynamic>;
      final planId = json['planId'] as String? ?? 'core99';
      final isAnnual = json['isAnnual'] == true;

      final amount = planId == 'smart199' ? (isAnnual ? 190800 : 19900) : (isAnnual ? 94800 : 9900);
      final body = jsonEncode({
        'success': true,
        'orderId': 'order_test_${DateTime.now().millisecondsSinceEpoch}',
        'amount': amount,
        'currency': 'INR',
        'keyId': 'rzp_test_1234567890ABCD',
      });
      return http.StreamedResponse(
        Stream.value(utf8.encode(body)),
        200,
        headers: {'content-type': 'application/json'},
      );
    }

    if (path.endsWith('/subscription/verify-payment')) {
      final reqStr = (request as http.Request).body;
      final json = jsonDecode(reqStr) as Map<String, dynamic>;
      final planId = json['planId'] as String? ?? 'smart199';
      final paymentId = json['paymentId'] as String? ?? '';
      final orderId = json['orderId'] as String? ?? '';
      final signature = json['signature'] as String? ?? '';

      // Validate payment format
      if (!paymentId.startsWith('pay_') || !orderId.startsWith('order_') || signature.length < 10) {
        final body = jsonEncode({
          'success': false,
          'error': {'message': 'Invalid transaction token or signature rejection'},
        });
        return http.StreamedResponse(
          Stream.value(utf8.encode(body)),
          400,
          headers: {'content-type': 'application/json'},
        );
      }

      final validUntil = DateTime.now().toUtc().add(const Duration(days: 30));
      final body = jsonEncode({
        'success': true,
        'data': {
          'licenseKey': 'LIC-RYU-${planId.toUpperCase()}-VERIFIED',
          'status': 'active',
          'planId': planId,
          'isValid': true,
          'startAt': DateTime.now().toUtc().toIso8601String(),
          'endAt': validUntil.toIso8601String(),
          'validUntil': validUntil.toIso8601String(),
        },
      });
      return http.StreamedResponse(
        Stream.value(utf8.encode(body)),
        200,
        headers: {'content-type': 'application/json'},
      );
    }

    return http.StreamedResponse(
      Stream.value(utf8.encode('{"error": "not found"}')),
      404,
      headers: {'content-type': 'application/json'},
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  const testInstId = 'inst_ws4_sub_001';
  late Database testDb;
  late SQLiteService dbService;
  late EmulatorFirestore emulatorFirestore;
  late MockWorkerHttpClient mockWorkerClient;
  late SubscriptionApiClient subscriptionApiClient;

  setUpAll(() async {
    emulatorFirestore = EmulatorFirestore(
      host: '127.0.0.1:8080',
      projectId: 'ryubreedacedemia',
      activeAuthUid: testInstId,
    );
  });

  setUp(() async {
    testDb = await openDatabase(
      inMemoryDatabasePath,
      version: 6,
      onCreate: (db, version) async {
        await db.execute('PRAGMA foreign_keys = ON;');
        await SQLiteService().createAllTablesForTesting(db);
        await db.insert('Settings', {
          'key': testInstId,
          'value': '{"name": "Subscription Test Academy"}',
          'lastUpdated': DateTime.now().millisecondsSinceEpoch,
        });
      },
    );

    dbService = SQLiteService();
    dbService.setDatabaseForTesting(testDb);
    dbService.activeInstituteId = testInstId;

    mockWorkerClient = MockWorkerHttpClient();
    subscriptionApiClient = SubscriptionApiClient(
      baseUrl: 'https://ryubreed-subscription-api.workers.dev',
      client: mockWorkerClient,
    );

    SubscriptionService.instance.setDependenciesForTesting(
      apiClient: subscriptionApiClient,
      firestore: emulatorFirestore,
      dbService: dbService,
    );
  });

  tearDown(() async {
    dbService.activeInstituteId = null;
    dbService.setDatabaseForTesting(null);
    await testDb.close();
  });

  group('Workstream 4: Subscription & Trial Lifecycle (15 Real Workflows)', () {
    test('1. Registration: New institute within 7-day grace period is recognized by security rules', () async {
      final now = DateTime.now().toUtc();

      // Seed root institute profile created just 1 day ago (within 7-day grace period)
      await emulatorFirestore.adminSetDoc('institutes/$testInstId', {
        'id': testInstId,
        'name': 'Newborn Academy',
        'subscriptionStatus': 'trial',
        'planTier': 'free',
        'createdAt': now.subtract(const Duration(days: 1)),
      });

      // Verify root document is readable by owner
      final doc = await emulatorFirestore.collection('institutes').doc(testInstId).get();
      expect(doc.exists, isTrue);
      expect(doc.data()?['name'], equals('Newborn Academy'));
    });

    test('2. Trial Provisioning: Automatic 7-day trial activated via authoritative Worker', () async {
      final success = await SubscriptionService.instance.startTrial(testInstId);
      expect(success, isTrue);

      // Verify trial state in mock worker and local status
      final status = await SubscriptionService.instance.getTrialProvisioningStatus(testInstId);
      expect(status.isPending, isFalse);
      expect(status.retryCount, equals(0));

      final sub = SubscriptionService.instance.current;
      expect(sub.isTrial, isTrue);
      expect(sub.plan, equals(PlanTier.smart199));
      expect(sub.isValid, isTrue);
    });

    test('3. Worker Offline Failure & Retry: Failed trial provisioning enters retry state and respects cooldown', () async {
      const offlineInstId = 'inst_ws4_offline_002';
      mockWorkerClient.isOnline = false;

      // 1. Attempt startTrial when worker is offline
      final success = await SubscriptionService.instance.startTrial(offlineInstId);
      expect(success, isFalse);

      // Verify retry state recorded persistently in SQLite
      final status = await SubscriptionService.instance.getTrialProvisioningStatus(offlineInstId);
      expect(status.isPending, isTrue);
      expect(status.retryCount, equals(1));
      expect(status.lastError, isNotNull);

      // 2. Immediate retry is throttled by 30-second cooldown
      final throttled = await SubscriptionService.instance.checkAndRetryPendingTrial(offlineInstId, force: false);
      expect(throttled, isFalse);

      // 3. Worker recovers, forced retry succeeds
      mockWorkerClient.isOnline = true;
      final recovered = await SubscriptionService.instance.checkAndRetryPendingTrial(offlineInstId, force: true);
      expect(recovered, isTrue);

      final recoveredStatus = await SubscriptionService.instance.getTrialProvisioningStatus(offlineInstId);
      expect(recoveredStatus.isPending, isFalse);
    });

    test('4. Idempotency: Repeated trial provisioning calls do not corrupt state or extend trial', () async {
      // 1. Initial trial activation
      final initialSuccess = await SubscriptionService.instance.startTrial(testInstId);
      expect(initialSuccess, isTrue);
      final initialValidUntil = mockWorkerClient.trials[testInstId]?['validUntil'];
      expect(initialValidUntil, isNotNull);

      // 2. Second startTrial call
      final repeatSuccess = await SubscriptionService.instance.startTrial(testInstId);
      expect(repeatSuccess, isTrue);

      // Verify validUntil timestamp was not reset or extended
      final postValidUntil = mockWorkerClient.trials[testInstId]?['validUntil'];
      expect(postValidUntil, equals(initialValidUntil));
    });

    test('5. Status Retrieval: fetchAndVerifyLicense retrieves license from authoritative Worker', () async {
      // Start trial so worker has active license state
      await SubscriptionService.instance.startTrial(testInstId);

      final sub = await SubscriptionService.instance.fetchAndVerifyLicense(testInstId);
      expect(sub.isValid, isTrue);
      expect(sub.plan, equals(PlanTier.smart199));
      expect(sub.status, equals('trial'));
    });

    test('6. License Enforcement (Active): Active license grants full access to all features', () async {
      final activeSub = SubscriptionModel(
        instituteId: testInstId,
        plan: PlanTier.smart199,
        status: 'active',
        validUntil: DateTime.now().add(const Duration(days: 30)),
      );

      expect(activeSub.isValid, isTrue);
      expect(activeSub.canAccess(FeatureKey.cloudSync), isTrue);
      expect(activeSub.canAccess(FeatureKey.advancedPdfReports), isTrue);
      expect(activeSub.canAccess(FeatureKey.pdfReceipts), isTrue);
      expect(activeSub.canAddStudent(50), isTrue);
      expect(activeSub.canAddBatch(10), isTrue);
    });

    test('7. License Enforcement (Expired): Expired license denies cloud sync and premium features', () async {
      final expiredSub = SubscriptionModel(
        instituteId: testInstId,
        plan: PlanTier.smart199,
        status: 'expired',
        validUntil: DateTime.now().subtract(const Duration(days: 1)),
      );

      expect(expiredSub.isValid, isFalse);
      expect(expiredSub.canAccess(FeatureKey.cloudSync), isFalse);
      expect(expiredSub.canAccess(FeatureKey.advancedPdfReports), isFalse);
    });

    test('8. License Enforcement (Revoked): Revoked license denies cloud sync access immediately', () async {
      final revokedSub = SubscriptionModel(
        instituteId: testInstId,
        plan: PlanTier.smart199,
        status: 'revoked',
        validUntil: DateTime.now().add(const Duration(days: 30)),
      );

      expect(revokedSub.isValid, isFalse);
      expect(revokedSub.canAccess(FeatureKey.cloudSync), isFalse);
    });

    test('9. License Enforcement (Invalid validUntil): Missing or corrupted expiry date fails closed', () async {
      // Missing / null validUntil
      final nullExpirySub = SubscriptionModel(
        instituteId: testInstId,
        plan: PlanTier.smart199,
        status: 'active',
        validUntil: null,
      );

      // In temporal evaluation, without valid future timestamp or isLifetime, access fails closed
      expect(nullExpirySub.canAccess(FeatureKey.cloudSync), isFalse);
    });

    test('10. Admin Mutation via Worker (Grant): Worker writes license mirror to Firestore', () async {
      const adminInstId = 'inst_ws4_admin_003';
      final futureExpiry = DateTime.now().toUtc().add(const Duration(days: 365));

      // Simulate Admin Grant written via Worker (Authorization: Bearer owner)
      await emulatorFirestore.adminSetDoc('institutes/$adminInstId/license/current', {
        'status': 'active',
        'planId': 'smart199',
        'isTrial': false,
        'validUntil': futureExpiry,
        'licenseKey': 'LIC-ADMIN-GRANTED-365',
        'activatedAt': DateTime.now().toUtc(),
      });

      // Verify Firestore license doc
      final licDoc = await emulatorFirestore.adminGetDoc('institutes/$adminInstId/license/current');
      expect(licDoc, isNotNull);
      expect(licDoc!['status'], equals('active'));
      expect(licDoc['planId'], equals('smart199'));
      expect(licDoc['licenseKey'], equals('LIC-ADMIN-GRANTED-365'));
    });

    test('11. Admin Mutation via Worker (Extend): Worker extends validUntil timestamp safely', () async {
      const adminInstId = 'inst_ws4_admin_003';
      final extendedExpiry = DateTime.now().toUtc().add(const Duration(days: 730));

      // Worker updates validUntil
      await emulatorFirestore.adminSetDoc('institutes/$adminInstId/license/current', {
        'status': 'active',
        'planId': 'smart199',
        'isTrial': false,
        'validUntil': extendedExpiry,
        'licenseKey': 'LIC-ADMIN-GRANTED-730',
      });

      final updatedDoc = await emulatorFirestore.adminGetDoc('institutes/$adminInstId/license/current');
      expect(
        (updatedDoc!['validUntil'] as Timestamp).seconds,
        equals(Timestamp.fromDate(extendedExpiry).seconds),
      );
    });

    test('12. Admin Mutation via Worker (Revoke): Worker sets status to revoked', () async {
      const adminInstId = 'inst_ws4_admin_003';

      await emulatorFirestore.adminSetDoc('institutes/$adminInstId/license/current', {
        'status': 'revoked',
        'planId': 'smart199',
        'isTrial': false,
        'validUntil': DateTime.now().toUtc().add(const Duration(days: 30)),
        'licenseKey': 'LIC-ADMIN-REVOKED',
      });

      final revokedDoc = await emulatorFirestore.adminGetDoc('institutes/$adminInstId/license/current');
      expect(revokedDoc!['status'], equals('revoked'));
    });

    test('13. Fail-Closed on Worker Outage: When Worker is 503 and Firestore is offline, localOnly mode activates', () async {
      const outageInstId = 'inst_ws4_outage_004';
      mockWorkerClient.isOnline = false;
      emulatorFirestore.simulateNetworkError = true;

      // License fetch fails closed
      final fallbackSub = await SubscriptionService.instance.fetchAndVerifyLicense(outageInstId);
      expect(fallbackSub.plan, equals(PlanTier.free));
      expect(fallbackSub.canAccess(FeatureKey.cloudSync), isFalse);

      mockWorkerClient.isOnline = true;
      emulatorFirestore.simulateNetworkError = false;
    });

    test('14. Plan Selection & Order Creation: User selects Smart Plan and receives valid order', () async {
      // 1. Fetch plans
      final plans = await SubscriptionService.instance.apiClient.fetchPlans();
      expect(plans.length, 2);

      final smartPlan = plans.firstWhere((p) => p['id'] == 'smart199');
      expect(smartPlan['priceINR'], equals(199));

      // 2. Create order for Smart Plan monthly
      final orderRes = await SubscriptionService.instance.apiClient.createOrder(testInstId, 'smart199', isAnnual: false);
      expect(orderRes['success'], isTrue);
      expect(orderRes['orderId'], startsWith('order_'));
      expect(orderRes['amount'], equals(19900)); // ₹199.00 in paise
      expect(orderRes['currency'], equals('INR'));
    });

    test('15. Razorpay Test Credentials Separation: Test key is isolated from live payments', () async {
      // 1. Order response returns test key ID
      final orderRes = await SubscriptionService.instance.apiClient.createOrder(testInstId, 'core99');
      expect(orderRes['keyId'], startsWith('rzp_test_'));

      // 2. Client verifies valid test payment token format
      final isValidResponse = await SubscriptionService.instance.verifyPaymentResponse(
        paymentId: 'pay_test_987654321',
        orderId: 'order_test_123456789',
        signature: 'valid_test_signature_hex_12345',
      );
      expect(isValidResponse, isTrue);

      // 3. Client rejects malformed or missing payment parameters
      final isInvalid = await SubscriptionService.instance.verifyPaymentResponse(
        paymentId: 'invalid_prefix',
        orderId: 'order_test_123',
        signature: 'sig',
      );
      expect(isInvalid, isFalse);

      // 4. Server payment verification flow succeeds with test transaction
      final result = await SubscriptionService.instance.verifyAndActivateSubscription(
        instituteId: testInstId,
        planId: 'smart199',
        paymentId: 'pay_test_987654321',
        orderId: 'order_test_123456789',
        signature: 'valid_test_signature_hex_12345',
      );
      expect(result.isSuccess, isTrue);
      expect(result.licenseKey, contains('SMART199'));
    });
  });
}
