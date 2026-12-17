import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import '../../database/sqlite_service.dart';
import '../security/app_logger.dart';
import '../security/data_cipher.dart';
import '../security/secure_key_storage.dart';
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

/// Authoritative subscription, daily license caching, and backup-quota service.
/// - Online verification hits the Cloudflare Worker API at most once per UTC calendar day
///   (unless forced by checkout, trial activation, or explicit manual refresh).
/// - Offline operation uses an AES-256-CTR + HMAC-SHA256 encrypted license cache
///   protected by platform [SecureKeyStorage], paired with monotonic clock-rollback
///   detection and exact timestamp expiry enforcement.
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
  static const int trialRetryCooldownMs = 30000;
  static const int _clockJitterToleranceMs = 60000; // 60s NTP drift tolerance
  static const String _cacheKeyPrefix = 'enc_license_v2_';
  static const String _hwKey = 'enc_hw_time_v2';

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

  SubscriptionModel _current = SubscriptionModel.unsubscribed('');
  List<Map<String, dynamic>> _cachedPlans = const [];
  int _lastVerifiedDayAttemptMs = 0;

  List<Map<String, dynamic>> get cachedPlans => _cachedPlans;
  List<DynamicPlanInfo> get cachedDynamicPlans =>
      _cachedPlans.map(DynamicPlanInfo.fromJson).toList();
  SubscriptionModel get current => _current;

  void reset() {
    _current = SubscriptionModel.unsubscribed('');
    _cachedPlans = const [];
    _lastVerifiedDayAttemptMs = 0;
  }

  Future<List<Map<String, dynamic>>> fetchPlans() async {
    final plans = await _apiClient.fetchPlans();
    if (plans.isNotEmpty) {
      _cachedPlans = List<Map<String, dynamic>>.unmodifiable(plans);
      await _cachePlansEncrypted(plans);
    } else if (_cachedPlans.isEmpty) {
      final restored = await _loadCachedPlansEncrypted();
      if (restored.isNotEmpty) {
        _cachedPlans = List<Map<String, dynamic>>.unmodifiable(restored);
      }
    }
    return _cachedPlans.isNotEmpty ? _cachedPlans : plans;
  }

  Future<List<DynamicPlanInfo>> fetchDynamicPlans() async {
    final raw = await fetchPlans();
    return raw.map(DynamicPlanInfo.fromJson).toList();
  }

  void setCurrentForTesting(SubscriptionModel sub) {
    _current = sub;
  }

  /// Loads only the local encrypted subscription cache without any network call.
  Future<SubscriptionModel> loadCachedSubscription(String instituteId) async {
    if (instituteId.isEmpty) {
      _current = SubscriptionModel.unsubscribed('');
      return _current;
    }
    final cached = await _loadEncryptedLicenseCache(instituteId);
    if (cached != null) {
      _current = _enforceExactExpiry(cached);
      return _current;
    }
    _current = SubscriptionModel.unsubscribed(instituteId);
    return _current;
  }

  /// Verifies and refreshes the subscription license.
  /// - Enforces at most ONE online Worker verification per UTC calendar day unless [forceRefresh] is true.
  /// - Enforces exact `validUntil` timestamp locally even within the same verification day.
  /// - Uses encrypted local cache when offline without destroying a legitimate cached license.
  Future<SubscriptionModel> fetchAndVerifyLicense(
    String instituteId, {
    bool forceRefresh = false,
  }) async {
    if (instituteId.isEmpty) {
      _current = SubscriptionModel.unsubscribed('');
      return _current;
    }

    // Load encrypted cache for this specific institute (enforces institute isolation)
    final cached = await _loadEncryptedLicenseCache(instituteId);

    // Reuse today's verified cache only when it is still active/valid (never lock expired/unsubscribed state for 24h)
    if (!forceRefresh && cached != null && !cached.clockTampered && cached.isValid) {
      if (cached.isFreshForToday()) {
        // Exact timestamp expiry check inside the same verification day!
        _current = _enforceExactExpiry(cached);
        return _current;
      }
    }

    // Throttle rapid consecutive failed network attempts within same session (60s)
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    if (!forceRefresh &&
        _lastVerifiedDayAttemptMs > 0 &&
        (nowMs - _lastVerifiedDayAttemptMs) < 60000 &&
        cached != null) {
      _current = _enforceExactExpiry(cached);
      return _current;
    }

    // Auto-retry pending trial provisioning only when online verification runs
    await checkAndRetryPendingTrial(instituteId);

    // Authoritative Cloudflare Worker verification (single entry point; zero direct Firestore loops)
    _lastVerifiedDayAttemptMs = nowMs;
    try {
      final workerStatus = await _apiClient.fetchStatus(instituteId);
      if (workerStatus != null) {
        if (!await workerStatus.verifySignedLicenseCryptographically()) {
          AppLogger.warning(
            'Security alert: Online signed license cryptographic verification failed for $instituteId',
          );
          _current = SubscriptionModel.expired(instituteId);
          return _current;
        }
        await _recordTrustedServerTime(
          workerStatus.serverTimestamp ?? nowMs,
          instituteId: instituteId,
        );
        final verified = _enforceExactExpiry(workerStatus);
        _current = verified;
        await _saveEncryptedLicenseCache(verified);
        return _current;
      }
    } catch (e) {
      AppLogger.info('Cloudflare Worker daily verification notice: $e');
    }

    // Direct Firestore fallback when Worker is unreachable/slow (reads authoritative
    // institutes/{id}/license/current + institutes/{id} + system_config/plans).
    if (_customFirestore != null || Firebase.apps.isNotEmpty) {
      try {
        final fsModel = await _fetchFirestoreLicenseFallback(instituteId);
        if (fsModel != null) {
          final verified = _enforceExactExpiry(fsModel);
          _current = verified;
          await _saveEncryptedLicenseCache(verified);
          return _current;
        }
      } catch (e) {
        AppLogger.info('Firestore license fallback notice: $e');
      }
    }

    // Offline / temporary failure fallback: preserve valid encrypted cached license
    if (cached != null) {
      _current = _enforceExactExpiry(cached);
      return _current;
    }

    _current = SubscriptionModel.unsubscribed(instituteId);
    return _current;
  }

  Future<SubscriptionModel?> _fetchFirestoreLicenseFallback(
    String instituteId,
  ) async {
    final fs = firestore;
    final results = await Future.wait([
      fs.doc('institutes/$instituteId/license/current').get(),
      fs.doc('institutes/$instituteId').get(),
    ]);

    final licSnap = results[0];
    final instSnap = results[1];
    final instData = instSnap.data();
    final licData = licSnap.data();

    if (!licSnap.exists || licData == null || licData.isEmpty) {
      if (instData == null) {
        return SubscriptionModel.unsubscribed(
          instituteId,
          trialEligible: true,
        );
      }
      final trialUsed = instData['trialUsed'] == true;
      final status = (instData['subscriptionStatus'] ?? (trialUsed ? 'expired' : 'unsubscribed'))
          .toString()
          .toLowerCase();
      if (status == 'revoked') {
        return SubscriptionModel(
          instituteId: instituteId,
          status: 'revoked',
          trialEligible: false,
          trialUsed: true,
        );
      }
      return SubscriptionModel.unsubscribed(
        instituteId,
        trialEligible: !trialUsed,
      );
    }

    final base = SubscriptionModel.fromFirestore(instituteId, licData);
    final instStatus = instData?['subscriptionStatus']?.toString().toLowerCase();
    final effectiveStatus =
        instStatus == 'revoked' ? 'revoked' : base.status.toLowerCase();
    final trialUsed = instData?['trialUsed'] == true || base.isTrial;
    final trialEligible = !trialUsed && effectiveStatus != 'active';

    DynamicPlanInfo? matchedPlan;
    if (base.planId.isNotEmpty) {
      try {
        final plans = await fetchDynamicPlans();
        for (final p in plans) {
          if (p.id.toLowerCase() == base.planId.toLowerCase()) {
            matchedPlan = p;
            break;
          }
        }
      } catch (_) {}
    }

    final isActiveStatus =
        effectiveStatus == 'active' || effectiveStatus == 'trial';
    final nowUtc = DateTime.now().toUtc();
    final serverValid = isActiveStatus &&
        base.validUntil != null &&
        nowUtc.isBefore(base.validUntil!.toUtc());

    // Apply global (system_config/features) and per-institute (restrictedFeatures)
    // overrides even when falling back directly to Firestore.
    Map<String, dynamic> globalFeatures = const {};
    try {
      final featSnap = await fs.doc('system_config/features').get();
      final rawFeats = featSnap.data()?['features'];
      if (rawFeats is Map) {
        globalFeatures = Map<String, dynamic>.from(rawFeats);
      }
    } catch (_) {}

    final rawInstRest = instData?['restrictedFeatures'];
    final instRestrictions = rawInstRest is Map
        ? Map<String, dynamic>.from(rawInstRest)
        : const <String, dynamic>{};

    final resolvedScreens = <AppScreenKey, AccessMode>{
      ...(serverValid && matchedPlan != null
          ? matchedPlan.screenPermissions
          : const <AppScreenKey, AccessMode>{}),
    };
    final resolvedEntitlements = <String, EffectiveFeatureEntitlement>{};

    for (final screen in AppScreenKey.values) {
      final gEntry = globalFeatures[screen.name];
      final globallyEnabled =
          !(gEntry is Map && gEntry['enabled'] == false);
      final rEntry = instRestrictions[screen.name];
      final instituteRestricted = rEntry == false ||
          (rEntry is Map &&
              (rEntry['allowed'] == false || rEntry['restricted'] == true));

      final planAccess = resolvedScreens[screen] ?? AccessMode.full;
      final effective = (!globallyEnabled || instituteRestricted)
          ? AccessMode.locked
          : planAccess;

      if (!globallyEnabled || instituteRestricted) {
        resolvedScreens[screen] = AccessMode.locked;
      }

      resolvedEntitlements[screen.name] = EffectiveFeatureEntitlement(
        featureId: screen.name,
        planAllowed: planAccess,
        globallyEnabled: globallyEnabled,
        instituteRestricted: instituteRestricted,
        effectiveAccess: effective,
        allowedActions: effective == AccessMode.full
            ? const ['view', 'create', 'edit', 'delete']
            : (effective == AccessMode.readOnly ? const ['view'] : const []),
        restrictionReason: !globallyEnabled
            ? 'globally_disabled'
            : (instituteRestricted ? 'restricted_by_admin' : null),
      );
    }

    return SubscriptionModel(
      instituteId: instituteId,
      licenseKey: base.licenseKey,
      planId: base.planId,
      planVersion: matchedPlan?.version ?? base.planVersion,
      plan: base.plan,
      status: effectiveStatus,
      isTrial: base.isTrial || effectiveStatus == 'trial',
      trialEligible: trialEligible,
      trialUsed: trialUsed,
      paymentId: base.paymentId,
      activatedAt: base.activatedAt,
      validUntil: base.validUntil,
      serverIsValid: serverValid,
      serverTimestamp: nowUtc.millisecondsSinceEpoch,
      verifiedAt: nowUtc.toIso8601String(),
      verifiedCalendarDay:
          '${nowUtc.year.toString().padLeft(4, '0')}-${nowUtc.month.toString().padLeft(2, '0')}-${nowUtc.day.toString().padLeft(2, '0')}',
      planName: matchedPlan?.name,
      description: matchedPlan?.description,
      planPrice: matchedPlan?.price,
      annualPrice: matchedPlan?.annualPrice,
      currency: matchedPlan?.currency ?? 'INR',
      currencySymbol: matchedPlan?.currencySymbol ?? '₹',
      durationDays: matchedPlan?.durationDays ?? 30,
      quotas: serverValid && matchedPlan != null
          ? matchedPlan.quotas
          : (serverValid ? null : const PlanQuotas.zero()),
      screenPermissions: resolvedScreens,
      featurePermissions: serverValid && matchedPlan != null
          ? matchedPlan.featurePermissions
          : const {},
      effectiveEntitlements: resolvedEntitlements,
      features: matchedPlan?.features ?? const [],
    );
  }

  SubscriptionModel _enforceExactExpiry(SubscriptionModel model) {
    if (model.clockTampered) {
      return SubscriptionModel.expired(
        model.instituteId,
        status: 'expired',
        validUntil: model.validUntil,
        activatedAt: model.activatedAt,
        licenseKey: model.licenseKey,
        isTrial: model.isTrial,
        clockTampered: true,
      );
    }
    // Enforce exact expiry: only mark expired if validUntil timestamp has actually
    // passed relative to the device's current UTC time. Using !model.isValid is too
    // broad: serverIsValid=false can make isValid false even when the subscription
    // is active (e.g., transient server validation issue), incorrectly triggering expiry.
    if (model.validUntil != null &&
        DateTime.now().toUtc().isAfter(model.validUntil!.toUtc()) &&
        (model.status == 'active' || model.status == 'trial')) {
      return SubscriptionModel(
        instituteId: model.instituteId,
        licenseKey: model.licenseKey,
        planId: model.planId,
        planVersion: model.planVersion,
        entitlementVersion: model.entitlementVersion,
        plan: PlanTier.free,
        status: 'expired',
        isTrial: model.isTrial,
        trialEligible: false,
        trialUsed: true,
        paymentId: model.paymentId,
        activatedAt: model.activatedAt,
        validUntil: model.validUntil,
        serverIsValid: false,
        serverTimestamp: model.serverTimestamp,
        verifiedAt: model.verifiedAt,
        verifiedCalendarDay: model.verifiedCalendarDay,
        nextVerificationAt: model.nextVerificationAt,
        planName: model.planName,
        description: model.description,
        planPrice: model.planPrice,
        annualPrice: model.annualPrice,
        currency: model.currency,
        currencySymbol: model.currencySymbol,
        durationDays: model.durationDays,
        quotas: const PlanQuotas.zero(),
        screenPermissions: const {},
        featurePermissions: const {},
        features: const [],
        dailyBackupOps: model.dailyBackupOps,
        signedLicense: model.signedLicense,
        verifiedAtLocalMs: model.verifiedAtLocalMs,
      );
    }
    return model;
  }

  Future<void> _recordTrustedServerTime(
    int serverMs, {
    required String instituteId,
  }) async {
    try {
      final masterKey = await SecureKeyStorage.instance.getOrCreateVaultMasterKey();
      final existingHw = await _readHighWaterMs(masterKey);
      final localUtc = DateTime.now().toUtc().millisecondsSinceEpoch;
      // Only trust serverMs as the authoritative high-water mark when online response is valid
      final candidateHw = serverMs > existingHw ? serverMs : existingHw;
      if (candidateHw >= existingHw) {
        final payload = jsonEncode({
          'hwMs': candidateHw,
          'localUtcMs': localUtc,
          'instituteId': instituteId,
        });
        final enc = await DataCipher.encryptFastAsync(payload, password: masterKey);
        if (enc != null) {
          await _db.insert('Settings', {
            'key': _hwKey,
            'value': enc,
            'lastUpdated': localUtc,
          });
          await SecureKeyStorage.instance.writeSecret(_hwKey, enc);
        }
      }
    } catch (e) {
      AppLogger.warning('Trusted time update notice', e);
    }
  }

  Future<int> _readHighWaterMs(String masterKey) async {
    int maxHw = 0;
    try {
      final secureEnc = await SecureKeyStorage.instance.readSecret(_hwKey);
      if (secureEnc != null) {
        final dec = await DataCipher.decryptAsync(secureEnc, password: masterKey);
        if (dec != null) {
          final parsed = jsonDecode(dec) as Map<String, dynamic>;
          final hw = (parsed['hwMs'] as num?)?.toInt() ?? 0;
          if (hw > maxHw) maxHw = hw;
        }
      }
    } catch (_) {}
    try {
      final rows = await _db.queryAll('Settings', where: 'key = ?', whereArgs: [_hwKey]);
      if (rows.isNotEmpty) {
        final enc = rows.first['value'] as String?;
        final dec = await DataCipher.decryptAsync(enc, password: masterKey);
        if (dec != null) {
          final parsed = jsonDecode(dec) as Map<String, dynamic>;
          final hw = (parsed['hwMs'] as num?)?.toInt() ?? 0;
          if (hw > maxHw) maxHw = hw;
        }
      }
    } catch (_) {}
    return maxHw;
  }

  Future<void> _saveEncryptedLicenseCache(SubscriptionModel model) async {
    try {
      final masterKey = await SecureKeyStorage.instance.getOrCreateVaultMasterKey();
      final scopedSecret = '$masterKey:${model.instituteId}';
      final cacheJson = jsonEncode(model.toCacheJson());
      final encrypted = await DataCipher.encryptFastAsync(cacheJson, password: scopedSecret);
      if (encrypted == null) return;

      final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
      await _db.insert('Settings', {
        'key': '$_cacheKeyPrefix${model.instituteId}',
        'value': encrypted,
        'lastUpdated': nowMs,
      });

      // Remove legacy plaintext cache keys if present
      for (final legacyKey in [
        'sub_tier_${model.instituteId}',
        'sub_status_${model.instituteId}',
        'sub_license_${model.instituteId}',
        'sub_expiry_${model.instituteId}',
        'sub_sig_${model.instituteId}',
        'sub_server_valid_${model.instituteId}',
      ]) {
        await _db.delete('Settings', 'key', legacyKey).catchError((_) => 0);
      }
    } catch (e) {
      AppLogger.warning('Failed to save encrypted license cache', e);
    }
  }

  Future<SubscriptionModel?> _loadEncryptedLicenseCache(String instituteId) async {
    try {
      final rows = await _db.queryAll(
        'Settings',
        where: 'key = ?',
        whereArgs: ['$_cacheKeyPrefix$instituteId'],
      );
      if (rows.isEmpty) return null;

      final encrypted = rows.first['value'] as String?;
      if (encrypted == null || encrypted.isEmpty) return null;

      final masterKey = await SecureKeyStorage.instance.getOrCreateVaultMasterKey();
      final scopedSecret = '$masterKey:$instituteId';
      final decrypted = await DataCipher.decryptAsync(encrypted, password: scopedSecret);
      if (decrypted == null) {
        AppLogger.warning('Security alert: Encrypted license cache integrity/MAC failure for $instituteId');
        return SubscriptionModel.expired(instituteId, clockTampered: false);
      }

      final parsed = jsonDecode(decrypted) as Map<String, dynamic>;
      if ((parsed['instituteId']?.toString() ?? '') != instituteId) {
        AppLogger.warning('Security alert: License cache institute mismatch');
        return null;
      }

      final model = SubscriptionModel.fromBackendJson(instituteId, parsed);
      if (!await model.verifySignedLicenseCryptographically()) {
        AppLogger.warning('Security alert: Signed license cryptographic verification failed');
        return SubscriptionModel.expired(instituteId);
      }

      // Clock rollback detection against monotonic high-water timestamp
      final hwMs = await _readHighWaterMs(masterKey);
      final currentUtcMs = DateTime.now().toUtc().millisecondsSinceEpoch;
      if (hwMs > 0 && currentUtcMs < (hwMs - _clockJitterToleranceMs)) {
        AppLogger.warning(
          'Security warning: Device clock rollback detected (now: $currentUtcMs < highwater: $hwMs)',
        );
        return SubscriptionModel.expired(
          instituteId,
          validUntil: model.validUntil,
          activatedAt: model.activatedAt,
          licenseKey: model.licenseKey,
          isTrial: model.isTrial,
          clockTampered: true,
        );
      }

      // Advance high-water monotonically forward
      if (currentUtcMs > hwMs) {
        await _recordTrustedServerTime(currentUtcMs, instituteId: instituteId);
      }

      return _enforceExactExpiry(model);
    } catch (e) {
      AppLogger.warning('Error reading encrypted license cache', e);
      return null;
    }
  }

  Future<void> _cachePlansEncrypted(List<Map<String, dynamic>> plans) async {
    try {
      final masterKey = await SecureKeyStorage.instance.getOrCreateVaultMasterKey();
      final enc = await DataCipher.encryptFastAsync(jsonEncode(plans), password: masterKey);
      if (enc != null) {
        await _db.insert('Settings', {
          'key': 'enc_plans_catalog_v2',
          'value': enc,
          'lastUpdated': DateTime.now().toUtc().millisecondsSinceEpoch,
        });
      }
    } catch (_) {}
  }

  Future<List<Map<String, dynamic>>> _loadCachedPlansEncrypted() async {
    try {
      final rows = await _db.queryAll(
        'Settings',
        where: 'key = ?',
        whereArgs: ['enc_plans_catalog_v2'],
      );
      if (rows.isEmpty) return const [];
      final masterKey = await SecureKeyStorage.instance.getOrCreateVaultMasterKey();
      final dec = await DataCipher.decryptAsync(rows.first['value'] as String?, password: masterKey);
      if (dec == null) return const [];
      final list = jsonDecode(dec) as List;
      return list.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
    } catch (_) {
      return const [];
    }
  }

  /// Refreshes backup quota status (read-only; consumes ZERO slots) and updates cached summary.
  Future<DailyBackupOpsSummary> refreshBackupQuota(String instituteId) async {
    if (instituteId.isEmpty) return const DailyBackupOpsSummary.empty();
    final res = await _apiClient.fetchBackupQuota(instituteId);
    if (res != null && res['success'] == true && res['data'] is Map) {
      final summary = DailyBackupOpsSummary.fromJson(
        Map<String, dynamic>.from(res['data'] as Map),
      );
      _updateBackupSummary(summary);
      return summary;
    }
    return _current.dailyBackupOps;
  }

  final Map<String, Future<BackupAuthorizationResponse>> _inFlightBackupAuth = {};

  /// Authorizes and atomically consumes 1 combined cloud backup/restore operation via Worker.
  Future<BackupAuthorizationResponse> authorizeBackupOrRestore({
    required String instituteId,
    required String operation,
    required String requestId,
  }) async {
    final opKey = '$instituteId:$operation:$requestId';
    if (_inFlightBackupAuth.containsKey(opKey)) {
      return _inFlightBackupAuth[opKey]!;
    }
    final future = _authorizeBackupOrRestoreInternal(
      instituteId: instituteId,
      operation: operation,
      requestId: requestId,
    );
    _inFlightBackupAuth[opKey] = future;
    try {
      return await future;
    } finally {
      _inFlightBackupAuth.remove(opKey);
    }
  }

  Future<BackupAuthorizationResponse> _authorizeBackupOrRestoreInternal({
    required String instituteId,
    required String operation,
    required String requestId,
  }) async {
    if (!_current.isValid || _current.featureAccess(FeatureKey.cloudSync) != AccessMode.full) {
      return BackupAuthorizationResponse(
        authorized: false,
        summary: _current.dailyBackupOps,
        message: _current.isRevoked
            ? (_current.revokedReason ?? 'Subscription revoked. Cloud backup/restore is disabled.')
            : 'Cloud backup and restore require an active subscription with Cloud Sync enabled.',
      );
    }
    final res = await _apiClient.authorizeBackupOperation(
      instituteId: instituteId,
      operation: operation,
      requestId: requestId,
    );
    if (res['success'] == true && res['data'] is Map) {
      final data = Map<String, dynamic>.from(res['data'] as Map);
      final summary = DailyBackupOpsSummary.fromJson(data);
      _updateBackupSummary(summary);
      return BackupAuthorizationResponse(
        authorized: true,
        summary: summary,
        message: 'Authorized',
      );
    }

    final status = res['httpStatus'] as int?;
    final errObj = res['error'] is Map ? Map<String, dynamic>.from(res['error'] as Map) : const {};
    final code = errObj['code']?.toString() ?? res['code']?.toString() ?? '';
    final msg = errObj['message']?.toString() ??
        res['message']?.toString() ??
        'Backup/restore authorization rejected.';

    if (status == 429 || code == 'BACKUP_DAILY_LIMIT_REACHED') {
      final currentLimit = _current.dailyBackupOps.limit > 0
          ? _current.dailyBackupOps.limit
          : _current.effectiveQuotas.dailyBackupRestoreLimit;
      _updateBackupSummary(
        DailyBackupOpsSummary(
          dateKey: _current.dailyBackupOps.dateKey,
          used: currentLimit,
          limit: currentLimit,
          remaining: 0,
          resetAtIso: _current.dailyBackupOps.resetAtIso,
        ),
      );
    }

    return BackupAuthorizationResponse(
      authorized: false,
      summary: _current.dailyBackupOps,
      message: msg,
      isLimitReached: status == 429 || code == 'BACKUP_DAILY_LIMIT_REACHED',
      isNetworkError: res['isNetworkError'] == true,
    );
  }

  void _updateBackupSummary(DailyBackupOpsSummary summary) {
    _current = SubscriptionModel(
      instituteId: _current.instituteId,
      licenseKey: _current.licenseKey,
      planId: _current.planId,
      planVersion: _current.planVersion,
      entitlementVersion: _current.entitlementVersion,
      plan: _current.plan,
      status: _current.status,
      isTrial: _current.isTrial,
      trialEligible: _current.trialEligible,
      trialUsed: _current.trialUsed,
      paymentId: _current.paymentId,
      activatedAt: _current.activatedAt,
      validUntil: _current.validUntil,
      serverIsValid: _current.serverIsValid,
      serverTimestamp: _current.serverTimestamp,
      verifiedAt: _current.verifiedAt,
      verifiedCalendarDay: _current.verifiedCalendarDay,
      nextVerificationAt: _current.nextVerificationAt,
      planName: _current.planName,
      description: _current.description,
      planPrice: _current.planPrice,
      annualPrice: _current.annualPrice,
      currency: _current.currency,
      currencySymbol: _current.currencySymbol,
      durationDays: _current.durationDays,
      quotas: _current.quotas,
      screenPermissions: _current.screenPermissions,
      featurePermissions: _current.featurePermissions,
      effectiveEntitlements: _current.effectiveEntitlements,
      features: _current.features,
      dailyBackupOps: summary,
      signedLicense: _current.signedLicense,
      clockTampered: _current.clockTampered,
      verifiedAtLocalMs: _current.verifiedAtLocalMs,
      accountStatus: _current.accountStatus,
      revokedReason: _current.revokedReason,
      cancellationReason: _current.cancellationReason,
      revokedAt: _current.revokedAt,
      cancelledAt: _current.cancelledAt,
    );
  }

  Future<TrialProvisioningStatus> getTrialProvisioningStatus(String instituteId) async {
    if (instituteId.isEmpty) {
      return const TrialProvisioningStatus(isPending: false);
    }
    final isPendingStr = await _db.getSetting('pending_trial_provisioning_$instituteId');
    final countStr = await _db.getSetting('trial_retry_count_$instituteId');
    final errStr = await _db.getSetting('trial_last_error_$instituteId');
    final lastAttemptStr = await _db.getSetting('trial_last_retry_ts_$instituteId');

    return TrialProvisioningStatus(
      isPending: isPendingStr == 'true',
      retryCount: int.tryParse(countStr ?? '0') ?? 0,
      lastError: errStr,
      lastAttemptTimestamp: int.tryParse(lastAttemptStr ?? '0'),
    );
  }

  /// Start 7-Day One-Time Automatic Trial via Worker Backend with SQLite Retry Tracking (REG-IMPL-03)
  Future<bool> startTrial(String instituteId) async {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    try {
      final result = await _apiClient.startTrial(instituteId);
      if (result['success'] == true) {
        await _db.setSetting('pending_trial_provisioning_$instituteId', 'false');
        await _db.setSetting('trial_retry_count_$instituteId', '0');
        await _db.setSetting('trial_last_error_$instituteId', '');
        await _db.setSetting('trial_last_retry_ts_$instituteId', nowMs.toString());
        try {
          await fetchAndVerifyLicense(instituteId, forceRefresh: true);
        } catch (refreshErr) {
          AppLogger.warning(
            'Post-trial license refresh notice for $instituteId',
            refreshErr,
          );
        }
        return true;
      } else {
        final msg = result['error']?['message']?.toString() ??
            result['message']?.toString() ??
            'Trial provisioning failed on Worker';
        await _db.setSetting('trial_last_error_$instituteId', msg);
      }
    } catch (e) {
      AppLogger.warning('SubscriptionService.startTrial failed for $instituteId', e);
      await _db.setSetting('trial_last_error_$instituteId', e.toString());
    }

    await _db.setSetting('pending_trial_provisioning_$instituteId', 'true');
    await _db.setSetting('trial_last_retry_ts_$instituteId', nowMs.toString());
    final currentCountStr = await _db.getSetting('trial_retry_count_$instituteId');
    final count = (int.tryParse(currentCountStr ?? '0') ?? 0) + 1;
    await _db.setSetting('trial_retry_count_$instituteId', count.toString());
    return false;
  }

  Future<bool> retryPendingTrialIfNeeded(String instituteId, {bool force = false}) async {
    return await checkAndRetryPendingTrial(instituteId, force: force);
  }

  Future<bool> checkAndRetryPendingTrial(String instituteId, {bool force = false}) async {
    if (instituteId.isEmpty) return false;
    try {
      final status = await getTrialProvisioningStatus(instituteId);
      if (!status.isPending) return false;

      if (!force && status.retryCount >= maxTrialRetries) {
        AppLogger.warning('Trial provisioning reached max retry bounds ($maxTrialRetries) for $instituteId.');
        return false;
      }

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

  /// Trusted Payment Verification Flow via Backend (forces immediate license refresh)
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
      await fetchAndVerifyLicense(instituteId, forceRefresh: true);
      return PaymentVerificationResult.success(licenseKey);
    } else {
      final msg =
          backendRes['data']?['message'] as String? ??
          backendRes['error']?['message'] as String? ??
          backendRes['message'] as String? ??
          'Server payment verification rejected.';
      final normalized = msg.toLowerCase();
      final alreadyProcessed =
          normalized.contains('already been processed') ||
          normalized.contains('already activated');
      if (alreadyProcessed) {
        // Razorpay retries can re-submit a payment that the worker already
        // activated. Treat this as success when the active license is valid.
        final current = await fetchAndVerifyLicense(
          instituteId,
          forceRefresh: true,
        );
        if (current.isValid && !current.clockTampered) {
          return PaymentVerificationResult.success(
            current.licenseKey ?? 'LIC-RYU-${planId.toUpperCase()}',
          );
        }
      }
      return PaymentVerificationResult.failure(msg);
    }
  }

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
    if (isTrial && (rawPlanId == null || rawPlanId.isEmpty)) return '7-Day Free Trial';
    for (final p in _cachedPlans) {
      if (p['id']?.toString().toLowerCase() == rawPlanId?.toLowerCase() &&
          (p['name'] as String?)?.isNotEmpty == true) {
        return SubscriptionModel.formatPlanTitleCase(p['name'] as String);
      }
    }
    return SubscriptionModel.formatPlanTitleCase(rawPlanId ?? 'Subscription');
  }

  /// Fetches historical and expired subscription/trial/order records for [instituteId].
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

    await Future.wait([
      () async {
        try {
          final licenseDoc = await firestore
              .collection('institutes')
              .doc(instituteId)
              .collection('license')
              .doc('current')
              .get();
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
              amountINR: (d['amountINR'] as num?)?.toInt() ?? (d['amount'] as num?)?.toInt(),
              currencySymbol: (d['currencySymbol'] as String?) ?? '₹',
              licenseKey: d['licenseKey'] as String?,
              paymentId: d['paymentId'] as String?,
            );
          }
        } catch (e) {
          AppLogger.info('Subscription history license check notice: $e');
        }
      }(),
      () async {
        try {
          final subSnap = await firestore
              .collection('subscriptions')
              .where('instituteId', isEqualTo: instituteId)
              .get();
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
              currencySymbol: (d['currencySymbol'] as String?) ?? '₹',
              licenseKey: d['licenseKey'] as String?,
              paymentId: d['paymentId'] as String?,
            );
          }
        } catch (e) {
          AppLogger.info('Subscription history /subscriptions query notice: $e');
        }
      }(),
      () async {
        try {
          final trialSnap = await firestore
              .collection('subscription_trials')
              .where('instituteId', isEqualTo: instituteId)
              .get();
          for (final doc in trialSnap.docs) {
            final d = doc.data();
            final endAt = _parseFlexibleDate(d['trialEndsAt'] ?? d['validUntil'] ?? d['endAt']);
            final expiredByTime = endAt != null && DateTime.now().toUtc().isAfter(endAt.toUtc());
            final status = (d['status'] as String?) ?? (expiredByTime ? 'expired' : 'trial');
            entries['trial_${doc.id}'] = SubscriptionHistoryEntry(
              id: 'trial_${doc.id}',
              planId: (d['planId'] ?? '').toString(),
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
      }(),
      () async {
        try {
          final orderSnap = await firestore
              .collection('institutes')
              .doc(instituteId)
              .collection('subscription_orders')
              .where('status', isEqualTo: 'paid')
              .get();
          for (final doc in orderSnap.docs) {
            final d = doc.data();
            final planId = (d['planId'] ?? '').toString();
            final amountRaw = (d['amount'] as num?)?.toInt();
            entries['order_${doc.id}'] = SubscriptionHistoryEntry(
              id: 'order_${doc.id}',
              planId: planId,
              planName: _resolvePlanLabel(planId),
              status: (d['status'] ?? 'paid').toString(),
              isTrial: false,
              startedAt: _parseFlexibleDate(d['paidAt'] ?? d['createdAt']),
              endedAt: _parseFlexibleDate(d['validUntil']),
              amountINR: (d['amountINR'] as num?)?.toInt() ?? amountRaw,
              currencySymbol: (d['currencySymbol'] as String?) ?? '₹',
              paymentId: d['paymentId'] as String?,
            );
          }
        } catch (e) {
          AppLogger.info('Subscription history orders query notice: $e');
        }
      }(),
    ]);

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
  AccessMode featureAccess(FeatureKey feature) => _current.featureAccess(feature);
  AccessMode screenAccess(AppScreenKey screen) => _current.screenAccess(screen);

  bool canAddStudent(int currentCount) => _current.canAddStudent(currentCount);
  bool canAddBatch(int currentCount) => _current.canAddBatch(currentCount);
  bool canAddStaff(int currentCount) => _current.canAddStaff(currentCount);
}

class BackupAuthorizationResponse {
  final bool authorized;
  final DailyBackupOpsSummary summary;
  final String message;
  final bool isLimitReached;
  final bool isNetworkError;

  const BackupAuthorizationResponse({
    required this.authorized,
    required this.summary,
    required this.message,
    this.isLimitReached = false,
    this.isNetworkError = false,
  });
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
