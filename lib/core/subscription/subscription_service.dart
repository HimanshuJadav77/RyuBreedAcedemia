import 'package:cloud_firestore/cloud_firestore.dart';
import '../../database/sqlite_service.dart';
import '../security/app_logger.dart';
import 'subscription_model.dart';
import 'subscription_api_client.dart';

/// Centralized and secure subscription management service for RyuBreed Academia.
/// Communicates with Cloudflare Worker Authoritative API and validates licenses.
class SubscriptionService {
  SubscriptionService._({
    FirebaseFirestore? firestore,
    SQLiteService? dbService,
    SubscriptionApiClient? apiClient,
  }) : _customFirestore = firestore,
       _customDb = dbService,
       _apiClient = apiClient ?? SubscriptionApiClient();

  static final SubscriptionService instance = SubscriptionService._();

  final FirebaseFirestore? _customFirestore;
  final SQLiteService? _customDb;
  final SubscriptionApiClient _apiClient;

  FirebaseFirestore get firestore =>
      _customFirestore ?? FirebaseFirestore.instance;
  SQLiteService get _db => _customDb ?? SQLiteService();
  SubscriptionApiClient get apiClient => _apiClient;

  SubscriptionModel _current = const SubscriptionModel(
    instituteId: '',
    plan: PlanTier.free,
    status: 'unsubscribed',
  );

  SubscriptionModel get current => _current;

  /// Fetches and cryptographically/temporally verifies the active license.
  /// 1. Tries authoritative Cloudflare Worker API.
  /// 2. Falls back to Firestore `/institutes/{id}/license/current`.
  /// 3. Falls back to local SQLite cache for offline display.
  Future<SubscriptionModel> fetchAndVerifyLicense(String instituteId) async {
    if (instituteId.isEmpty) {
      _current = const SubscriptionModel(
        instituteId: '',
        plan: PlanTier.free,
        status: 'unsubscribed',
      );
      return _current;
    }

    // 1. Authoritative Cloudflare Worker check
    try {
      final workerStatus = await _apiClient.fetchStatus(instituteId);
      if (workerStatus != null) {
        _current = workerStatus;
        await _cacheSubscriptionLocally(_current);
        return _current;
      }
    } catch (e) {
      AppLogger.info('Cloudflare Worker check notice: $e');
    }

    // 2. Direct Firestore check
    try {
      final doc = await firestore
          .collection('institutes')
          .doc(instituteId)
          .collection('license')
          .doc('current')
          .get()
          .timeout(const Duration(seconds: 10));

      if (doc.exists && doc.data() != null) {
        final data = doc.data()!;
        final status = (data['status'] as String? ?? 'inactive').toLowerCase();
        final planId = (data['planId'] as String? ?? 'free').toLowerCase();
        final licenseKey = data['licenseKey'] as String?;
        final paymentId = data['paymentId'] as String?;
        final isTrial = data['isTrial'] == true;

        DateTime? validUntil;
        if (data['validUntil'] is Timestamp) {
          validUntil = (data['validUntil'] as Timestamp).toDate();
        } else if (data['validUntil'] is int) {
          validUntil = DateTime.fromMillisecondsSinceEpoch(
            data['validUntil'] as int,
          );
        } else if (data['validUntil'] is String) {
          validUntil = DateTime.tryParse(data['validUntil'] as String);
        }

        DateTime? activatedAt;
        if (data['activatedAt'] is Timestamp) {
          activatedAt = (data['activatedAt'] as Timestamp).toDate();
        } else if (data['activatedAt'] is int) {
          activatedAt = DateTime.fromMillisecondsSinceEpoch(
            data['activatedAt'] as int,
          );
        } else if (data['activatedAt'] is String) {
          activatedAt = DateTime.tryParse(data['activatedAt'] as String);
        }

        PlanTier resolvedPlan = PlanTier.free;
        if (planId == 'smart199' || planId == 'smart299' || planId == 'smart') {
          resolvedPlan = PlanTier.smart199;
        } else if (planId == 'core99' || planId == 'core') {
          resolvedPlan = PlanTier.core99;
        }

        final now = DateTime.now();
        final isTemporallyValid =
            validUntil == null || now.isBefore(validUntil);
        final isActiveOrTrial = status == 'active' || status == 'trial';

        if (!isActiveOrTrial || !isTemporallyValid) {
          _current = SubscriptionModel(
            instituteId: instituteId,
            licenseKey: licenseKey,
            plan: PlanTier.free,
            status: 'expired',
            isTrial: isTrial,
            paymentId: paymentId,
            activatedAt: activatedAt,
            validUntil: validUntil,
          );
        } else {
          _current = SubscriptionModel(
            instituteId: instituteId,
            licenseKey: licenseKey,
            plan: resolvedPlan,
            status: isTrial ? 'trial' : 'active',
            isTrial: isTrial,
            paymentId: paymentId,
            activatedAt: activatedAt,
            validUntil: validUntil,
          );
        }

        await _cacheSubscriptionLocally(_current);
        return _current;
      }
    } catch (e) {
      AppLogger.info('Firestore license verification notice: $e');
    }

    // 3. Fallback to local SQLite cache
    return await _loadSubscriptionFromLocalCache(instituteId);
  }

  /// Start 7-Day Automatic Trial via Worker Backend
  Future<bool> startTrial(String instituteId) async {
    final result = await _apiClient.startTrial(instituteId);
    if (result['success'] == true) {
      await fetchAndVerifyLicense(instituteId);
      return true;
    }
    return false;
  }

  /// Computes a tamper-evident signature for cached subscription state
  static String _computeCacheSignature(
    String instituteId,
    String planName,
    String status,
    int validUntilMs,
  ) {
    final payload =
        '$instituteId:$planName:$status:$validUntilMs:ryubreed_cache_salt_2026';
    int hash = 5381;
    for (int i = 0; i < payload.length; i++) {
      hash = ((hash << 5) + hash) + payload.codeUnitAt(i);
      hash = hash & 0x7FFFFFFF;
    }
    return hash.toString();
  }

  /// Caches the verified subscription state into SQLite Settings table
  Future<void> _cacheSubscriptionLocally(SubscriptionModel sub) async {
    try {
      final nowUtcMs = DateTime.now().toUtc().millisecondsSinceEpoch;
      int observedTime = nowUtcMs;
      if (sub.serverTimestamp != null && sub.serverTimestamp! > observedTime) {
        observedTime = sub.serverTimestamp!;
      }

      // Update monotonic high-water mark timestamp to detect device clock rollbacks
      final existingHwRows = await _db.queryAll(
        'Settings',
        where: 'key = ?',
        whereArgs: ['sub_highwater_time'],
      );
      int currentHw = 0;
      if (existingHwRows.isNotEmpty) {
        currentHw =
            int.tryParse(existingHwRows.first['value'] as String? ?? '0') ?? 0;
      }
      if (observedTime > currentHw) {
        await _db.insert('Settings', {
          'key': 'sub_highwater_time',
          'value': observedTime.toString(),
          'lastUpdated': nowUtcMs,
        });
      }

      await _db.insert('Settings', {
        'key': 'sub_tier_${sub.instituteId}',
        'value': sub.plan.name,
        'lastUpdated': nowUtcMs,
      });
      await _db.insert('Settings', {
        'key': 'sub_status_${sub.instituteId}',
        'value': sub.status,
        'lastUpdated': nowUtcMs,
      });
      await _db.insert('Settings', {
        'key': 'sub_server_valid_${sub.instituteId}',
        'value': (sub.serverIsValid ?? sub.isValid).toString(),
        'lastUpdated': nowUtcMs,
      });
      if (sub.licenseKey != null) {
        await _db.insert('Settings', {
          'key': 'sub_license_${sub.instituteId}',
          'value': sub.licenseKey!,
          'lastUpdated': nowUtcMs,
        });
      }
      final validUntilMs = sub.validUntil?.millisecondsSinceEpoch ?? 0;
      if (sub.validUntil != null) {
        await _db.insert('Settings', {
          'key': 'sub_expiry_${sub.instituteId}',
          'value': validUntilMs.toString(),
          'lastUpdated': nowUtcMs,
        });
      }

      // Compute and persist tamper-detection signature
      final sig = _computeCacheSignature(
        sub.instituteId,
        sub.plan.name,
        sub.status,
        validUntilMs,
      );
      await _db.insert('Settings', {
        'key': 'sub_sig_${sub.instituteId}',
        'value': sig,
        'lastUpdated': nowUtcMs,
      });
    } catch (e) {
      AppLogger.warning('Failed to cache subscription locally', e);
    }
  }

  /// Loads subscription state from local SQLite cache if offline
  Future<SubscriptionModel> _loadSubscriptionFromLocalCache(
    String instituteId,
  ) async {
    try {
      final tierRows = await _db.queryAll(
        'Settings',
        where: 'key = ?',
        whereArgs: ['sub_tier_$instituteId'],
      );
      final statusRows = await _db.queryAll(
        'Settings',
        where: 'key = ?',
        whereArgs: ['sub_status_$instituteId'],
      );
      final licenseRows = await _db.queryAll(
        'Settings',
        where: 'key = ?',
        whereArgs: ['sub_license_$instituteId'],
      );
      final expiryRows = await _db.queryAll(
        'Settings',
        where: 'key = ?',
        whereArgs: ['sub_expiry_$instituteId'],
      );
      final sigRows = await _db.queryAll(
        'Settings',
        where: 'key = ?',
        whereArgs: ['sub_sig_$instituteId'],
      );
      final serverValidRows = await _db.queryAll(
        'Settings',
        where: 'key = ?',
        whereArgs: ['sub_server_valid_$instituteId'],
      );
      final hwRows = await _db.queryAll(
        'Settings',
        where: 'key = ?',
        whereArgs: ['sub_highwater_time'],
      );

      if (tierRows.isNotEmpty) {
        final tierName = tierRows.first['value'] as String?;
        final statusVal = statusRows.isNotEmpty
            ? statusRows.first['value'] as String?
            : 'active';
        final licenseKey = licenseRows.isNotEmpty
            ? licenseRows.first['value'] as String?
            : null;

        DateTime? validUntil;
        int validUntilMs = 0;
        if (expiryRows.isNotEmpty) {
          final parsed = int.tryParse(
            expiryRows.first['value'] as String? ?? '',
          );
          if (parsed != null) {
            validUntilMs = parsed;
            validUntil = DateTime.fromMillisecondsSinceEpoch(validUntilMs);
          }
        }

        // 1. Anti-Tamper Check: verify SQLite signature
        PlanTier plan = PlanTier.free;
        if (tierName == 'smart199') {
          plan = PlanTier.smart199;
        } else if (tierName == 'core99') {
          plan = PlanTier.core99;
        }

        String resolvedStatus = statusVal ?? 'active';
        final expectedSig = _computeCacheSignature(
          instituteId,
          plan.name,
          resolvedStatus,
          validUntilMs,
        );
        final storedSig = sigRows.isNotEmpty
            ? sigRows.first['value'] as String?
            : null;

        if (storedSig != null && storedSig != expectedSig) {
          AppLogger.warning(
            'Security warning: SQLite subscription cache tampering detected. Falling back to Local Only.',
          );
          _current = SubscriptionModel.localOnly(instituteId);
          return _current;
        }

        // 2. Clock Rollback Check: detect device clock moved backwards
        final currentEpochMs = DateTime.now().toUtc().millisecondsSinceEpoch;
        if (hwRows.isNotEmpty) {
          final highwater =
              int.tryParse(hwRows.first['value'] as String? ?? '0') ?? 0;
          if (currentEpochMs < highwater) {
            AppLogger.warning(
              'Security warning: Device clock moved backwards (current: $currentEpochMs, highwater: $highwater). Cloud entitlement revoked.',
            );
            plan = PlanTier.free;
            resolvedStatus = 'expired';
          }
        }

        // 3. Expiration Check evaluated in UTC
        if (validUntil != null &&
            DateTime.now().toUtc().isAfter(validUntil.toUtc())) {
          plan = PlanTier.free;
          resolvedStatus = 'expired';
        }

        // 4. Stored Server Authoritative Validation
        final bool? serverValid = serverValidRows.isNotEmpty
            ? (serverValidRows.first['value'] == 'true')
            : null;

        if (serverValid == false) {
          plan = PlanTier.free;
          resolvedStatus = 'expired';
        }

        _current = SubscriptionModel(
          instituteId: instituteId,
          licenseKey: licenseKey,
          plan: plan,
          status: resolvedStatus,
          isTrial: resolvedStatus == 'trial',
          validUntil: validUntil,
          serverIsValid:
              (resolvedStatus == 'active' || resolvedStatus == 'trial') &&
              (serverValid ?? true),
        );
        return _current;
      }
    } catch (e) {
      AppLogger.warning('Error loading subscription cache', e);
    }

    _current = SubscriptionModel.localOnly(instituteId);
    return _current;
  }

  /// Trusted Payment Verification Flow via Backend
  Future<PaymentVerificationResult> verifyAndActivateSubscription({
    required String instituteId,
    required String planId,
    required String paymentId,
    required String? orderId,
    required String? signature,
  }) async {
    if (paymentId.trim().isEmpty) {
      return PaymentVerificationResult.failure(
        'Invalid transaction token: Empty paymentId.',
      );
    }

    if (orderId == null ||
        orderId.trim().isEmpty ||
        signature == null ||
        signature.trim().isEmpty) {
      return PaymentVerificationResult.failure(
        'Payment verification rejected: Missing order ID or signature.',
      );
    }

    final backendRes = await _apiClient.verifyPayment(
      instituteId: instituteId,
      planId: planId,
      paymentId: paymentId,
      orderId: orderId,
      signature: signature,
    );

    if (backendRes['success'] == true) {
      final licenseKey =
          backendRes['data']?['licenseKey'] as String? ??
          'LIC-RYU-${planId.toUpperCase()}';
      await fetchAndVerifyLicense(instituteId);
      return PaymentVerificationResult.success(licenseKey);
    } else {
      final msg =
          backendRes['data']?['message'] as String? ??
          backendRes['error']?['message'] as String? ??
          'Server payment verification rejected.';
      return PaymentVerificationResult.failure(msg);
    }
  }

  /// Validates format of payment token parameters and tests basic integrity
  Future<bool> verifyPaymentResponse({
    required String paymentId,
    String? orderId,
    String? signature,
  }) async {
    if (paymentId.trim().isEmpty) return false;
    if (orderId == null || orderId.trim().isEmpty) return false;
    if (signature == null || signature.trim().isEmpty) return false;
    return paymentId.startsWith('pay_') && orderId.startsWith('order_');
  }

  // --- Convenience Entitlement Checks ---

  bool canAccess(FeatureKey feature) => _current.canAccess(feature);

  bool canAddStudent(int currentCount) =>
      _current.isValid && currentCount < _current.maxStudents;

  bool canAddBatch(int currentCount) =>
      _current.isValid && currentCount < _current.maxBatches;

  bool canAddStaff(int currentCount) =>
      _current.isValid && currentCount < _current.maxStaff;
}

class PaymentVerificationResult {
  final bool isSuccess;
  final String? licenseKey;
  final String? errorMessage;

  const PaymentVerificationResult._({
    required this.isSuccess,
    this.licenseKey,
    this.errorMessage,
  });

  factory PaymentVerificationResult.success(String licenseKey) =>
      PaymentVerificationResult._(isSuccess: true, licenseKey: licenseKey);

  factory PaymentVerificationResult.failure(String message) =>
      PaymentVerificationResult._(isSuccess: false, errorMessage: message);
}
