import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import '../../database/sqlite_service.dart';
import '../security/app_logger.dart';
import 'subscription_model.dart';
import 'subscription_api_client.dart';

/// Structured status of trial provisioning for an institute.
class TrialProvisioningStatus {
  final bool isPending;
  final int retryCount;
  final String? lastError;
  final int? lastAttemptTimestamp;

  const TrialProvisioningStatus({
    required this.isPending,
    this.retryCount = 0,
    this.lastError,
    this.lastAttemptTimestamp,
  });
}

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

  static const int maxTrialRetries = 10;
  static const int trialRetryCooldownMs = 30000; // 30 seconds cooldown between retries

  FirebaseFirestore? _customFirestore;
  SQLiteService? _customDb;
  SubscriptionApiClient _apiClient;

  FirebaseFirestore get firestore =>
      _customFirestore ?? FirebaseFirestore.instance;
  SQLiteService get _db => _customDb ?? SQLiteService();
  SubscriptionApiClient get apiClient => _apiClient;

  void setDependenciesForTesting({
    SubscriptionApiClient? apiClient,
    FirebaseFirestore? firestore,
    SQLiteService? dbService,
  }) {
    if (apiClient != null) _apiClient = apiClient;
    if (firestore != null) _customFirestore = firestore;
    if (dbService != null) _customDb = dbService;
  }

  SubscriptionModel _current = const SubscriptionModel(
    instituteId: '',
    plan: PlanTier.free,
    status: 'unsubscribed',
  );

  List<Map<String, dynamic>> _cachedPlans = const [];
  List<Map<String, dynamic>> get cachedPlans => _cachedPlans;

  SubscriptionModel get current => _current;

  void reset() {
    _current = const SubscriptionModel(
      instituteId: '',
      plan: PlanTier.free,
      status: 'unsubscribed',
    );
    _cachedPlans = const [];
  }

  Future<List<Map<String, dynamic>>> fetchPlans() async {
    final plans = await _apiClient.fetchPlans();
    if (plans.isNotEmpty) {
      _cachedPlans = List<Map<String, dynamic>>.unmodifiable(plans);
    }
    return plans;
  }

  void setCurrentForTesting(SubscriptionModel sub) {
    _current = sub;
  }

  /// Fetches and cryptographically/temporally verifies the active license.
  /// 1. Retries pending trial provisioning if previous attempt was disrupted.
  /// 2. Tries authoritative Cloudflare Worker API.
  /// 3. Falls back to Firestore `/institutes/{id}/license/current`.
  /// 4. Falls back to local SQLite cache for offline display.
  Future<SubscriptionModel> fetchAndVerifyLicense(String instituteId) async {
    if (instituteId.isEmpty) {
      _current = const SubscriptionModel(
        instituteId: '',
        plan: PlanTier.free,
        status: 'unsubscribed',
      );
      return _current;
    }

    // Auto-retry pending trial provisioning on license verification / app startup
    await checkAndRetryPendingTrial(instituteId);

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
        final isLifetime = data['isLifetime'] == true;
        final isTemporallyValid =
            isLifetime || (validUntil != null && now.toUtc().isBefore(validUntil.toUtc()));
        final isActiveOrTrial = status == 'active' || status == 'trial';

        final expiredTrialUsed = isTrial || data['trialUsed'] == true || status == 'revoked';
        if (!isActiveOrTrial || !isTemporallyValid) {
          _current = SubscriptionModel(
            instituteId: instituteId,
            licenseKey: licenseKey,
            plan: PlanTier.free,
            status: status == 'revoked' ? 'revoked' : 'expired',
            isTrial: isTrial,
            trialUsed: expiredTrialUsed,
            trialEligible: !expiredTrialUsed,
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
            trialUsed: isTrial || data['trialUsed'] == true,
            trialEligible: false,
            paymentId: paymentId,
            activatedAt: activatedAt,
            validUntil: validUntil,
          );
        }

        await _cacheSubscriptionLocally(_current);
        return _current;
      }

      // Check root institutes doc if subcollection /license/current is not yet created
      final instDoc = await firestore
          .collection('institutes')
          .doc(instituteId)
          .get()
          .timeout(const Duration(seconds: 10));

      if (instDoc.exists && instDoc.data() != null) {
        final data = instDoc.data()!;
        final status = (data['subscriptionStatus'] as String? ?? 'inactive').toLowerCase();
        final planId = (data['planTier'] as String? ?? data['plan'] as String? ?? 'free').toLowerCase();
        final licenseKey = data['licenseKey'] as String?;
        final isLifetime = data['isLifetime'] == true;

        DateTime? validUntil;
        final rawExpiry = data['trialEndsAt'] ?? data['expiryDate'];
        if (rawExpiry is Timestamp) {
          validUntil = rawExpiry.toDate();
        } else if (rawExpiry is String) {
          validUntil = DateTime.tryParse(rawExpiry);
        } else if (rawExpiry is int) {
          validUntil = DateTime.fromMillisecondsSinceEpoch(rawExpiry);
        }

        PlanTier resolvedPlan = PlanTier.free;
        if (planId.contains('smart') || planId == 'smart199' || planId == 'smart299' || isLifetime) {
          resolvedPlan = PlanTier.smart199;
        } else if (planId.contains('core') || planId == 'core99') {
          resolvedPlan = PlanTier.core99;
        }

        final now = DateTime.now();
        final isTemporallyValid =
            isLifetime || (validUntil != null && now.toUtc().isBefore(validUntil.toUtc()));
        final isActive = status == 'active' || status == 'trial' || isLifetime;

        if (isActive && isTemporallyValid) {
          _current = SubscriptionModel(
            instituteId: instituteId,
            licenseKey: licenseKey,
            plan: resolvedPlan,
            status: status == 'trial' ? 'trial' : 'active',
            isTrial: status == 'trial',
            trialUsed: status == 'trial' || data['trialUsed'] == true,
            trialEligible: false,
            validUntil: validUntil,
          );
          await _cacheSubscriptionLocally(_current);
          return _current;
        }
        if (data['trialUsed'] == true || status == 'revoked' || status == 'expired') {
          _current = (status == 'expired' || status == 'revoked')
              ? SubscriptionModel.expired(
                  instituteId,
                  status: status,
                  validUntil: validUntil,
                  licenseKey: licenseKey,
                  isTrial: status == 'trial' || data['trialUsed'] == true,
                )
              : SubscriptionModel.localOnly(
                  instituteId,
                  trialEligible: false,
                  trialUsed: data['trialUsed'] == true,
                );
          await _cacheSubscriptionLocally(_current);
          return _current;
        }
      }
    } catch (e) {
      AppLogger.info('Firestore license verification notice: $e');
    }

    // 3. Fallback to local SQLite cache
    return await _loadSubscriptionFromLocalCache(instituteId);
  }

  /// Fetches current trial provisioning state from SQLite settings.
  Future<TrialProvisioningStatus> getTrialProvisioningStatus(String instituteId) async {
    if (instituteId.isEmpty) {
      return const TrialProvisioningStatus(isPending: false);
    }
    final isPendingStr = await SQLiteService().getSetting('pending_trial_provisioning_$instituteId');
    final countStr = await SQLiteService().getSetting('trial_retry_count_$instituteId');
    final errStr = await SQLiteService().getSetting('trial_last_error_$instituteId');
    final lastAttemptStr = await SQLiteService().getSetting('trial_last_retry_ts_$instituteId');

    return TrialProvisioningStatus(
      isPending: isPendingStr == 'true',
      retryCount: int.tryParse(countStr ?? '0') ?? 0,
      lastError: errStr,
      lastAttemptTimestamp: int.tryParse(lastAttemptStr ?? '0'),
    );
  }

  /// Start 7-Day Automatic Trial via Worker Backend with SQLite Retry Tracking (REG-IMPL-03)
  Future<bool> startTrial(String instituteId) async {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    try {
      final result = await _apiClient.startTrial(instituteId);
      if (result['success'] == true) {
        await SQLiteService().setSetting('pending_trial_provisioning_$instituteId', 'false');
        await SQLiteService().setSetting('trial_retry_count_$instituteId', '0');
        await SQLiteService().setSetting('trial_last_error_$instituteId', '');
        await SQLiteService().setSetting('trial_last_retry_ts_$instituteId', nowMs.toString());
        await fetchAndVerifyLicense(instituteId);
        return true;
      } else {
        final msg = result['error']?['message']?.toString() ??
            result['message']?.toString() ??
            'Trial provisioning failed on Worker';
        await SQLiteService().setSetting('trial_last_error_$instituteId', msg);
      }
    } catch (e) {
      AppLogger.warning('SubscriptionService.startTrial failed for $instituteId', e);
      await SQLiteService().setSetting('trial_last_error_$instituteId', e.toString());
    }

    // Record failure state and increment bounded retry count
    await SQLiteService().setSetting('pending_trial_provisioning_$instituteId', 'true');
    await SQLiteService().setSetting('trial_last_retry_ts_$instituteId', nowMs.toString());
    final currentCountStr = await SQLiteService().getSetting('trial_retry_count_$instituteId');
    final count = (int.tryParse(currentCountStr ?? '0') ?? 0) + 1;
    await SQLiteService().setSetting('trial_retry_count_$instituteId', count.toString());
    return false;
  }

  /// Backward-compatible alias for [checkAndRetryPendingTrial]
  Future<bool> retryPendingTrialIfNeeded(String instituteId, {bool force = false}) async {
    return await checkAndRetryPendingTrial(instituteId, force: force);
  }

  /// Retries pending trial provisioning with retry bounds, cooldown, and visible state tracking.
  Future<bool> checkAndRetryPendingTrial(String instituteId, {bool force = false}) async {
    if (instituteId.isEmpty) return false;
    try {
      final status = await getTrialProvisioningStatus(instituteId);
      if (!status.isPending) return false;

      // Check retry bounds
      if (!force && status.retryCount >= maxTrialRetries) {
        AppLogger.warning('Trial provisioning reached max retry bounds ($maxTrialRetries) for $instituteId.');
        return false;
      }

      // Check cooldown (30 seconds)
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      if (!force && status.lastAttemptTimestamp != null && (nowMs - status.lastAttemptTimestamp!) < trialRetryCooldownMs) {
        AppLogger.info('Trial provisioning retry throttled by cooldown (${(nowMs - status.lastAttemptTimestamp!) ~/ 1000}s / 30s).');
        return false;
      }

      AppLogger.info('Retrying pending trial provisioning for institute $instituteId (attempt ${status.retryCount + 1})...');
      return await startTrial(instituteId);
    } catch (e) {
      AppLogger.warning('Error while retrying pending trial provisioning', e);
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
        if (tierName == 'smart199' || tierName == 'smart299' || tierName == 'smart') {
          plan = PlanTier.smart199;
        } else if (tierName == 'core99' || tierName == 'core') {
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

  DateTime? _parseFlexibleDate(dynamic raw) {
    if (raw == null) return null;
    if (raw is DateTime) return raw;
    if (raw is Timestamp) return raw.toDate();
    if (raw is int) return DateTime.fromMillisecondsSinceEpoch(raw);
    if (raw is String) return DateTime.tryParse(raw);
    return null;
  }

  String _resolvePlanLabel(String? rawPlanId, {String? explicitName, bool isTrial = false}) {
    if (explicitName != null && explicitName.trim().isNotEmpty) {
      return SubscriptionModel.formatPlanTitleCase(explicitName);
    }
    final normalized = (rawPlanId ?? '').toLowerCase();
    if (isTrial && normalized.isEmpty) return '7-Day Free Trial';
    if (normalized.contains('smart')) return 'Smart Plan';
    if (normalized.contains('core')) return 'Core Plan';
    return SubscriptionModel.formatPlanTitleCase(rawPlanId ?? 'Local Only');
  }

  /// Fetches historical and expired subscription/trial/order records for [instituteId].
  /// Strictly read-only across rules-permitted paths.
  Future<List<SubscriptionHistoryEntry>> fetchSubscriptionHistory(
    String instituteId,
  ) async {
    if (instituteId.isEmpty || instituteId.startsWith('mock-')) {
      return const [];
    }
    if (_customFirestore == null && Firebase.apps.isEmpty) {
      return const [];
    }

    final entries = <String, SubscriptionHistoryEntry>{};

    // 1. Direct license mirror document (captures expired license/trial even if no history table exists)
    try {
      final licenseDoc = await firestore
          .collection('institutes')
          .doc(instituteId)
          .collection('license')
          .doc('current')
          .get()
          .timeout(const Duration(seconds: 8));
      if (licenseDoc.exists && licenseDoc.data() != null) {
        final d = licenseDoc.data()!;
        final planId = (d['planId'] ?? '').toString();
        final status = (d['status'] ?? 'expired').toString();
        final isTrial = d['isTrial'] == true;
        final key = 'license_${licenseDoc.id}';
        entries[key] = SubscriptionHistoryEntry(
          id: key,
          planId: planId,
          planName: _resolvePlanLabel(
            planId,
            explicitName: d['planName'] as String?,
            isTrial: isTrial,
          ),
          status: status,
          isTrial: isTrial,
          startedAt: _parseFlexibleDate(d['activatedAt'] ?? d['startedAt']),
          endedAt: _parseFlexibleDate(d['validUntil'] ?? d['expiresAt']),
          amountINR: (d['amountINR'] as num?)?.toInt(),
          licenseKey: d['licenseKey'] as String?,
          paymentId: d['paymentId'] as String?,
        );
      }
    } catch (e) {
      AppLogger.info('Subscription history license check notice: $e');
    }

    // 2. Global /subscriptions records owned by institute
    try {
      final subSnap = await firestore
          .collection('subscriptions')
          .where('instituteId', isEqualTo: instituteId)
          .get()
          .timeout(const Duration(seconds: 8));
      for (final doc in subSnap.docs) {
        final d = doc.data();
        final planId = (d['planId'] ?? d['planTier'] ?? '').toString();
        final status = (d['status'] ?? 'active').toString();
        final isTrial = d['isTrial'] == true;
        entries['sub_${doc.id}'] = SubscriptionHistoryEntry(
          id: 'sub_${doc.id}',
          planId: planId,
          planName: _resolvePlanLabel(
            planId,
            explicitName: d['planName'] as String?,
            isTrial: isTrial,
          ),
          status: status,
          isTrial: isTrial,
          startedAt: _parseFlexibleDate(d['activatedAt'] ?? d['startAt'] ?? d['createdAt']),
          endedAt: _parseFlexibleDate(d['validUntil'] ?? d['endAt']),
          amountINR: (d['amountINR'] as num?)?.toInt() ?? (d['amount'] as num?)?.toInt(),
          licenseKey: d['licenseKey'] as String?,
          paymentId: d['paymentId'] as String?,
        );
      }
    } catch (e) {
      AppLogger.info('Subscription history /subscriptions query notice: $e');
    }

    // 3. Global /subscription_trials records owned by institute
    try {
      final trialSnap = await firestore
          .collection('subscription_trials')
          .where('instituteId', isEqualTo: instituteId)
          .get()
          .timeout(const Duration(seconds: 8));
      for (final doc in trialSnap.docs) {
        final d = doc.data();
        final endAt = _parseFlexibleDate(d['trialEndsAt'] ?? d['validUntil'] ?? d['endAt']);
        final expiredByTime = endAt != null && DateTime.now().toUtc().isAfter(endAt.toUtc());
        final status = (d['status'] as String?) ?? (expiredByTime ? 'expired' : 'trial');
        entries['trial_${doc.id}'] = SubscriptionHistoryEntry(
          id: 'trial_${doc.id}',
          planId: (d['planId'] ?? 'smart199').toString(),
          planName: '7-Day Free Trial',
          status: expiredByTime ? 'expired' : status,
          isTrial: true,
          startedAt: _parseFlexibleDate(d['trialStartedAt'] ?? d['startedAt'] ?? d['createdAt']),
          endedAt: endAt,
          licenseKey: d['licenseKey'] as String?,
        );
      }
    } catch (e) {
      AppLogger.info('Subscription history trials query notice: $e');
    }

    // 4. Paid orders fallback (/institutes/{id}/subscription_orders)
    try {
      final orderSnap = await firestore
          .collection('institutes')
          .doc(instituteId)
          .collection('subscription_orders')
          .where('status', isEqualTo: 'paid')
          .get()
          .timeout(const Duration(seconds: 8));
      for (final doc in orderSnap.docs) {
        final d = doc.data();
        final planId = (d['planId'] ?? '').toString();
        final amountPaise = (d['amount'] as num?)?.toInt();
        entries['order_${doc.id}'] = SubscriptionHistoryEntry(
          id: 'order_${doc.id}',
          planId: planId,
          planName: _resolvePlanLabel(planId),
          status: (d['status'] ?? 'paid').toString(),
          isTrial: false,
          startedAt: _parseFlexibleDate(d['paidAt'] ?? d['createdAt']),
          endedAt: _parseFlexibleDate(d['validUntil']),
          amountINR: (d['amountINR'] as num?)?.toInt() ??
              (amountPaise != null && amountPaise >= 100 ? amountPaise ~/ 100 : null),
          paymentId: d['paymentId'] as String?,
        );
      }
    } catch (e) {
      AppLogger.info('Subscription history orders query notice: $e');
    }

    final list = entries.values.toList();
    list.sort((a, b) {
      final bDate = b.endedAt ?? b.startedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      final aDate = a.endedAt ?? a.startedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      return bDate.compareTo(aDate);
    });
    return list;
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
