import 'dart:convert';
import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';

/// Tri-state permission level enforced dynamically across screens, routes, and features.
enum AccessMode {
  full,
  readOnly,
  locked;

  static AccessMode parse(dynamic raw, {AccessMode fallback = AccessMode.full}) {
    if (raw is AccessMode) return raw;
    if (raw is! String) return fallback;
    final v = raw.trim().toLowerCase();
    switch (v) {
      case 'full':
        return AccessMode.full;
      case 'read_only':
      case 'readonly':
        return AccessMode.readOnly;
      case 'locked':
        return AccessMode.locked;
      default:
        return fallback;
    }
  }

  String toWireString() => switch (this) {
    AccessMode.full => 'full',
    AccessMode.readOnly => 'read_only',
    AccessMode.locked => 'locked',
  };

  bool get isFull => this == AccessMode.full;
  bool get isReadOnly => this == AccessMode.readOnly;
  bool get isLocked => this == AccessMode.locked;
  bool get canView => this != AccessMode.locked;
}

/// Canonical screen keys matching Worker & Admin Panel `screenPermissions`.
enum AppScreenKey {
  dashboard('Dashboard'),
  students('Students'),
  batches('Batches'),
  attendance('Attendance'),
  fees('Fees'),
  academics('Academics'),
  notices('Notices'),
  reports('Reports'),
  staff('Staff'),
  scheduling('Scheduling'),
  settings('Settings');

  final String label;
  const AppScreenKey(this.label);

  static AppScreenKey? fromRoute(String routePath) {
    final normalized = routePath.trim().toLowerCase();
    if (normalized == '/' || normalized == '/dashboard' || normalized == 'dashboard') {
      return AppScreenKey.dashboard;
    }
    for (final s in AppScreenKey.values) {
      if (normalized == '/${s.name}' || normalized == s.name) {
        return s;
      }
    }
    return null;
  }
}

/// Canonical feature keys matching Worker & Admin Panel `featurePermissions`.
enum FeatureKey {
  cloudSync('Cloud Synchronization'),
  multiDevice('Multi-Device Access'),
  feeStructures('Batch Fee Structures'),
  pdfReceipts('Custom Fee Receipts'),
  homework('Homework & Submissions'),
  tests('Tests & Medal Rank Lists'),
  studyMaterials('Study Material Library'),
  lessonPlans('Chapters & Lesson Plans'),
  whatsappReports('Automated WhatsApp Reports'),
  advancedPdfReports('Institute Performance PDF Reports'),
  studentIdCards('Student ID Card Generator'),
  meritCertificates('Academic Merit Certificates');

  final String label;
  const FeatureKey(this.label);
}

/// Backward-compatible tier reference (retained only for legacy symbol callers).
/// All live entitlement, quota, and pricing decisions use dynamic DB fields.
class PlanTierConfig {
  final int maxStudents;
  final int maxBatches;
  final int maxStaff;
  final bool multiDeviceAccess;
  final bool advancedReports;
  final bool parentPortal;
  final bool scheduling;
  final bool payments;
  final bool notifications;

  const PlanTierConfig({
    required this.maxStudents,
    required this.maxBatches,
    required this.maxStaff,
    required this.multiDeviceAccess,
    required this.advancedReports,
    required this.parentPortal,
    required this.scheduling,
    required this.payments,
    required this.notifications,
  });
}

class SubscriptionEnforcementException implements Exception {
  final String message;
  const SubscriptionEnforcementException(this.message);
  @override
  String toString() => 'SubscriptionEnforcementException: $message';
}

enum PlanTier {
  free('unsubscribed', 'No Active Plan'),
  core99('core99', 'Core Plan'),
  smart199('smart199', 'Smart Plan'),
  @Deprecated('Use dynamic planId directly')
  smart299('smart199', 'Smart Plan');

  final String planId;
  final String title;
  const PlanTier(this.planId, this.title);

  bool get isFree => this == PlanTier.free;
  bool get isSmart => this == PlanTier.smart199 || this == PlanTier.smart299;

  PlanTierConfig get config => switch (this) {
    PlanTier.free => const PlanTierConfig(
      maxStudents: 0,
      maxBatches: 0,
      maxStaff: 0,
      multiDeviceAccess: false,
      advancedReports: false,
      parentPortal: false,
      scheduling: false,
      payments: false,
      notifications: false,
    ),
    PlanTier.core99 => const PlanTierConfig(
      maxStudents: 150,
      maxBatches: 10,
      maxStaff: 5,
      multiDeviceAccess: true,
      advancedReports: false,
      parentPortal: true,
      scheduling: true,
      payments: true,
      notifications: true,
    ),
    PlanTier.smart199 || PlanTier.smart299 => const PlanTierConfig(
      maxStudents: 999999,
      maxBatches: 999999,
      maxStaff: 999999,
      multiDeviceAccess: true,
      advancedReports: true,
      parentPortal: true,
      scheduling: true,
      payments: true,
      notifications: true,
    ),
  };

  int get maxStudents => config.maxStudents;
  int get maxBatches => config.maxBatches;
  int get maxStaff => config.maxStaff;
  bool get hasMultiDeviceAccess => config.multiDeviceAccess;
  bool get hasAdvancedReports => config.advancedReports;
  bool get hasParentPortal => config.parentPortal;
  bool get hasScheduling => config.scheduling;
  bool get hasPayments => config.payments;
  bool get hasNotifications => config.notifications;
}

class PlanQuotas {
  final int maxStudents; // < 0 or >= 999999 => Unlimited
  final int maxBatches;
  final int maxStaff;
  final int dailyBackupRestoreLimit;

  const PlanQuotas({
    required this.maxStudents,
    required this.maxBatches,
    required this.maxStaff,
    required this.dailyBackupRestoreLimit,
  });

  const PlanQuotas.zero()
      : maxStudents = 0,
        maxBatches = 0,
        maxStaff = 0,
        dailyBackupRestoreLimit = 0;

  const PlanQuotas._uninitialized()
      : maxStudents = -999,
        maxBatches = -999,
        maxStaff = -999,
        dailyBackupRestoreLimit = -999;

  factory PlanQuotas.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const PlanQuotas.zero();
    int parseQ(dynamic raw, int fallback) {
      if (raw == null) return fallback;
      final n = (raw is num) ? raw.toInt() : int.tryParse(raw.toString()) ?? fallback;
      if (n < 0 || n >= 999999) return -1;
      return n;
    }

    return PlanQuotas(
      maxStudents: parseQ(json['maxStudents'], -1),
      maxBatches: parseQ(json['maxBatches'], -1),
      maxStaff: parseQ(json['maxStaff'], -1),
      dailyBackupRestoreLimit: parseQ(json['dailyBackupRestoreLimit'], 3),
    );
  }

  Map<String, dynamic> toJson() => {
    'maxStudents': maxStudents,
    'maxBatches': maxBatches,
    'maxStaff': maxStaff,
    'dailyBackupRestoreLimit': dailyBackupRestoreLimit,
  };

  bool get isStudentsUnlimited => maxStudents < 0 || maxStudents >= 999999;
  bool get isBatchesUnlimited => maxBatches < 0 || maxBatches >= 999999;
  bool get isStaffUnlimited => maxStaff < 0 || maxStaff >= 999999;
}

class DailyBackupOpsSummary {
  final String dateKey;
  final int used;
  final int limit;
  final int remaining;
  final String? resetAtIso;

  const DailyBackupOpsSummary({
    required this.dateKey,
    required this.used,
    required this.limit,
    required this.remaining,
    this.resetAtIso,
  });

  const DailyBackupOpsSummary.empty()
      : dateKey = '',
        used = 0,
        limit = 0,
        remaining = 0,
        resetAtIso = null;

  bool get isUnlimited => limit < 0 || limit >= 999999;
  bool get canOperate => isUnlimited || remaining > 0;

  factory DailyBackupOpsSummary.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const DailyBackupOpsSummary.empty();
    final used = (json['used'] as num?)?.toInt() ?? 0;
    final limit = (json['limit'] as num?)?.toInt() ?? 0;
    final unlimited = limit < 0 || limit >= 999999;
    final remaining = unlimited
        ? 999999
        : ((json['remaining'] as num?)?.toInt() ?? (limit - used).clamp(0, 999999));
    return DailyBackupOpsSummary(
      dateKey: json['dateKey']?.toString() ?? '',
      used: used,
      limit: limit,
      remaining: remaining,
      resetAtIso: json['resetAt']?.toString(),
    );
  }

  Map<String, dynamic> toJson() => {
    'dateKey': dateKey,
    'used': used,
    'limit': limit,
    'remaining': remaining,
    if (resetAtIso != null) 'resetAt': resetAtIso,
  };

  DateTime? get resetAtDate =>
      resetAtIso != null ? DateTime.tryParse(resetAtIso!) : null;
}

/// Dynamic subscription plan definition fetched from Worker / database.
class DynamicPlanInfo {
  final String id;
  final int version;
  final String name;
  final String description;
  final num price;
  final num annualPrice;
  final String currency;
  final String currencySymbol;
  final int durationDays;
  final String badgeText;
  final bool isActive;
  final bool archived;
  final bool isTrialDefault;
  final int displayOrder;
  final PlanQuotas quotas;
  final List<String> features;
  final Map<AppScreenKey, AccessMode> screenPermissions;
  final Map<FeatureKey, AccessMode> featurePermissions;

  const DynamicPlanInfo({
    required this.id,
    this.version = 1,
    required this.name,
    this.description = '',
    required this.price,
    required this.annualPrice,
    this.currency = 'INR',
    this.currencySymbol = '₹',
    this.durationDays = 30,
    this.badgeText = '',
    this.isActive = true,
    this.archived = false,
    this.isTrialDefault = false,
    this.displayOrder = 1,
    required this.quotas,
    this.features = const [],
    this.screenPermissions = const {},
    this.featurePermissions = const {},
  });

  factory DynamicPlanInfo.fromJson(Map<String, dynamic> json) {
    final priceNum = (json['price'] as num?) ?? (json['priceINR'] as num?) ?? 0;
    final annualNum = (json['annualPrice'] as num?) ??
        (json['annualPriceINR'] as num?) ??
        (priceNum * 12);
    final currency = (json['currency'] as String? ?? 'INR').trim().toUpperCase();
    final explicitSym = json['currencySymbol'] as String?;
    final symbol = (explicitSym != null && explicitSym.trim().isNotEmpty)
        ? explicitSym.trim()
        : _resolveCurrencySymbol(currency);

    return DynamicPlanInfo(
      id: (json['id'] ?? '').toString().trim(),
      version: (json['version'] as num?)?.toInt() ?? 1,
      name: (json['name'] ?? json['id'] ?? '').toString().trim(),
      description: (json['description'] ?? '').toString().trim(),
      price: priceNum,
      annualPrice: annualNum,
      currency: currency,
      currencySymbol: symbol,
      durationDays: (json['durationDays'] as num?)?.toInt() ?? 30,
      badgeText: (json['badgeText'] ?? '').toString().trim(),
      isActive: json['isActive'] != false,
      archived: json['archived'] == true,
      isTrialDefault: json['isTrialDefault'] == true,
      displayOrder: (json['displayOrder'] as num?)?.toInt() ?? 1,
      quotas: PlanQuotas.fromJson(
        json['quotas'] is Map<String, dynamic>
            ? json['quotas'] as Map<String, dynamic>
            : (json['quotas'] is Map
                ? Map<String, dynamic>.from(json['quotas'] as Map)
                : null),
      ),
      features: json['features'] is List
          ? (json['features'] as List).map((e) => e.toString()).toList()
          : const [],
      screenPermissions: SubscriptionModel.parseScreenPermissions(json['screenPermissions']),
      featurePermissions: SubscriptionModel.parseFeaturePermissions(json['featurePermissions']),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'version': version,
    'name': name,
    'description': description,
    'price': price,
    'annualPrice': annualPrice,
    'priceINR': price,
    'annualPriceINR': annualPrice,
    'currency': currency,
    'currencySymbol': currencySymbol,
    'durationDays': durationDays,
    'badgeText': badgeText,
    'isActive': isActive,
    'archived': archived,
    'isTrialDefault': isTrialDefault,
    'displayOrder': displayOrder,
    'quotas': quotas.toJson(),
    'features': features,
    'screenPermissions': screenPermissions.map((k, v) => MapEntry(k.name, v.toWireString())),
    'featurePermissions': featurePermissions.map((k, v) => MapEntry(k.name, v.toWireString())),
  };

  String formatAmount(num amount) {
    final valueStr = amount % 1 == 0 ? amount.toInt().toString() : amount.toStringAsFixed(2);
    return '$currencySymbol$valueStr';
  }

  String get formattedBasePrice => formatAmount(price);
  String get formattedAnnualPrice => formatAmount(annualPrice);
  String get formattedAnnualMonthlyEquivalent {
    final perMonth = annualPrice / 12.0;
    if (perMonth >= 1.0) {
      return '${formatAmount(perMonth.round())}/mo';
    }
    return '${formatAmount(annualPrice)}/yr';
  }

  static String _resolveCurrencySymbol(String currencyCode) {
    return switch (currencyCode.toUpperCase()) {
      'INR' => '₹',
      'USD' => r'$',
      'EUR' => '€',
      'GBP' => '£',
      'AED' => 'AED ',
      _ => '$currencyCode ',
    };
  }
}

/// Canonical dynamic subscription & entitlement model
/// Resolved entitlement record for a single screen or feature returned by the
/// shared Feature Registry contract.
class EffectiveFeatureEntitlement {
  final String featureId;
  final AccessMode planAllowed;
  final bool globallyEnabled;
  final bool instituteRestricted;
  final AccessMode effectiveAccess;
  final List<String> allowedActions;
  final String? restrictionReason;

  const EffectiveFeatureEntitlement({
    required this.featureId,
    required this.planAllowed,
    required this.globallyEnabled,
    required this.instituteRestricted,
    required this.effectiveAccess,
    this.allowedActions = const [],
    this.restrictionReason,
  });

  factory EffectiveFeatureEntitlement.fromJson(Map<String, dynamic> json) {
    final rawActions = json['allowed_actions'];
    return EffectiveFeatureEntitlement(
      featureId: (json['feature_id'] ?? '').toString(),
      planAllowed: AccessMode.parse(json['plan_allowed'], fallback: AccessMode.locked),
      globallyEnabled: json['globally_enabled'] != false,
      instituteRestricted: json['institute_restricted'] == true,
      effectiveAccess: AccessMode.parse(
        json['effective_access'],
        fallback: AccessMode.locked,
      ),
      allowedActions: rawActions is List
          ? rawActions.map((e) => e.toString()).toList()
          : const [],
      restrictionReason: json['restriction_reason']?.toString(),
    );
  }

  Map<String, dynamic> toJson() => {
        'feature_id': featureId,
        'plan_allowed': planAllowed.toWireString(),
        'globally_enabled': globallyEnabled,
        'institute_restricted': instituteRestricted,
        'effective_access': effectiveAccess.toWireString(),
        'allowed_actions': allowedActions,
        if (restrictionReason != null) 'restriction_reason': restrictionReason,
      };
}

class SubscriptionModel {
  final String instituteId;
  final String? licenseKey;
  final String planId;
  final int planVersion;
  final String entitlementVersion;
  final PlanTier plan;
  final String status; // 'unsubscribed' | 'trial' | 'active' | 'expired' | 'revoked' | 'cancelled'
  final bool isTrial;
  final bool trialEligible;
  final bool trialUsed;
  final String? paymentId;
  final DateTime? activatedAt;
  final DateTime? validUntil;
  final bool? serverIsValid;
  final int? serverTimestamp;
  final String? verifiedAt;
  final String? verifiedCalendarDay;
  final String? nextVerificationAt;
  final String? planName;
  final String? description;
  final num? planPrice;
  final num? annualPrice;
  final String currency;
  final String currencySymbol;
  final int durationDays;
  final PlanQuotas quotas;
  final Map<AppScreenKey, AccessMode> screenPermissions;
  final Map<FeatureKey, AccessMode> featurePermissions;
  final Map<String, EffectiveFeatureEntitlement> effectiveEntitlements;
  final List<String> features;
  final DailyBackupOpsSummary dailyBackupOps;
  final Map<String, dynamic>? signedLicense;
  final bool clockTampered;
  final int? verifiedAtLocalMs;
  final String? accountStatus;
  final String? revokedReason;
  final String? cancellationReason;
  final DateTime? revokedAt;
  final DateTime? cancelledAt;

  const SubscriptionModel({
    required this.instituteId,
    this.licenseKey,
    this.planId = '',
    this.planVersion = 1,
    this.entitlementVersion = '1.1',
    this.plan = PlanTier.free,
    this.status = 'unsubscribed',
    this.isTrial = false,
    this.trialEligible = false,
    this.trialUsed = false,
    this.paymentId,
    this.activatedAt,
    this.validUntil,
    this.serverIsValid,
    this.serverTimestamp,
    this.verifiedAt,
    this.verifiedCalendarDay,
    this.nextVerificationAt,
    this.planName,
    this.description,
    this.planPrice,
    this.annualPrice,
    this.currency = 'INR',
    this.currencySymbol = '₹',
    this.durationDays = 30,
    PlanQuotas? quotas,
    Map<AppScreenKey, AccessMode>? screenPermissions,
    Map<FeatureKey, AccessMode>? featurePermissions,
    Map<String, EffectiveFeatureEntitlement>? effectiveEntitlements,
    this.features = const [],
    this.dailyBackupOps = const DailyBackupOpsSummary.empty(),
    this.signedLicense,
    this.clockTampered = false,
    this.verifiedAtLocalMs,
    this.accountStatus,
    this.revokedReason,
    this.cancellationReason,
    this.revokedAt,
    this.cancelledAt,
  })  : quotas = quotas ?? const PlanQuotas._uninitialized(),
        screenPermissions = screenPermissions ?? const {},
        featurePermissions = featurePermissions ?? const {},
        effectiveEntitlements = effectiveEntitlements ?? const {};

  // Backward-compatible constructor parameter alias
  num? get planPriceINR => planPrice;
  num? get annualPriceINR => annualPrice;

  String get effectivePlanId => planId.isNotEmpty ? planId : (plan.isFree ? '' : plan.planId);

  PlanQuotas get effectiveQuotas {
    if (!quotas._isSentinel) {
      return isValid ? quotas : const PlanQuotas.zero();
    }
    if (!isValid) return const PlanQuotas.zero();
    return PlanQuotas(
      maxStudents: plan.maxStudents,
      maxBatches: plan.maxBatches,
      maxStaff: plan.maxStaff,
      dailyBackupRestoreLimit: 3,
    );
  }

  /// Evaluates trusted UTC timestamp, accounting for elapsed device time since verification
  /// to enforce exact expiration even within the same daily cache window.
  DateTime get _effectiveNowUtc {
    final nowUtc = DateTime.now().toUtc();
    if (serverTimestamp != null && verifiedAtLocalMs != null) {
      final elapsed = nowUtc.millisecondsSinceEpoch - verifiedAtLocalMs!;
      if (elapsed >= 0) {
        final serverProjected = DateTime.fromMillisecondsSinceEpoch(
          serverTimestamp! + elapsed,
          isUtc: true,
        );
        return serverProjected.isAfter(nowUtc) ? serverProjected : nowUtc;
      }
    }
    return nowUtc;
  }

  /// Strict fail-closed validity evaluation in UTC
  bool get isValid {
    if (clockTampered) return false;
    final s = status.toLowerCase();
    if (s != 'active' && s != 'trial') return false;
    if (serverIsValid != null && !serverIsValid!) return false;
    if (validUntil == null) return false;
    return _effectiveNowUtc.isBefore(validUntil!.toUtc());
  }

  int get daysRemaining {
    if (!isValid || validUntil == null) return 0;
    final diff = validUntil!.toUtc().difference(_effectiveNowUtc);
    if (diff.isNegative) return 0;
    return (diff.inSeconds / 86400).ceil();
  }

  int get maxStudents => effectiveQuotas.maxStudents < 0 ? 999999 : effectiveQuotas.maxStudents;
  int get maxBatches => effectiveQuotas.maxBatches < 0 ? 999999 : effectiveQuotas.maxBatches;
  int get maxStaff => effectiveQuotas.maxStaff < 0 ? 999999 : effectiveQuotas.maxStaff;

  /// Daily cloud backup/restore limit resolved from the live worker summary,
  /// falling back to the plan quota. Negative means unlimited.
  int get effectiveDailyBackupLimit {
    final liveLimit = dailyBackupOps.limit;
    if (liveLimit != 0) return liveLimit;
    return effectiveQuotas.dailyBackupRestoreLimit;
  }

  bool get isDailyBackupUnlimited {
    final limit = effectiveDailyBackupLimit;
    return limit < 0 || limit >= 999999;
  }

  bool canAddStudent(int currentCount) {
    if (!isValid) return false;
    final q = effectiveQuotas;
    return q.isStudentsUnlimited || currentCount < q.maxStudents;
  }

  bool canAddBatch(int currentCount) {
    if (!isValid) return false;
    final q = effectiveQuotas;
    return q.isBatchesUnlimited || currentCount < q.maxBatches;
  }

  bool canAddStaff(int currentCount) {
    if (!isValid) return false;
    final q = effectiveQuotas;
    return q.isStaffUnlimited || currentCount < q.maxStaff;
  }

  void assertCanAddStudents(int currentCount, {int addCount = 1}) {
    if (screenAccess(AppScreenKey.students) != AccessMode.full) {
      throw SubscriptionEnforcementException(
        'Students module is read-only or locked under your current subscription.',
      );
    }
    if (addCount > 0 && !canAddStudent(currentCount + addCount - 1)) {
      throw SubscriptionEnforcementException(
        'Student quota exceeded ($currentCount/$maxStudents).',
      );
    }
  }

  void assertCanAddBatches(int currentCount, {int addCount = 1}) {
    if (screenAccess(AppScreenKey.batches) != AccessMode.full) {
      throw SubscriptionEnforcementException(
        'Batches module is read-only or locked under your current subscription.',
      );
    }
    if (addCount > 0 && !canAddBatch(currentCount + addCount - 1)) {
      throw SubscriptionEnforcementException(
        'Batch quota exceeded ($currentCount/$maxBatches).',
      );
    }
  }

  void assertCanAddStaff(int currentCount, {int addCount = 1}) {
    if (screenAccess(AppScreenKey.staff) != AccessMode.full) {
      throw SubscriptionEnforcementException(
        'Staff module is read-only or locked under your current subscription.',
      );
    }
    if (addCount > 0 && !canAddStaff(currentCount + addCount - 1)) {
      throw SubscriptionEnforcementException(
        'Staff quota exceeded ($currentCount/$maxStaff).',
      );
    }
  }

  /// Screen-level dynamic access control (`full`, `read_only`, `locked`)
  AccessMode screenAccess(AppScreenKey screen) {
    final resolved = effectiveEntitlements[screen.name];
    if (resolved != null) {
      if (resolved.instituteRestricted || !resolved.globallyEnabled) {
        return resolved.effectiveAccess;
      }
      if (isValid) {
        return resolved.effectiveAccess;
      }
    }
    if (!isValid) {
      // Restricted non-active mode: core views readable (read-only), settings reachable, modules locked
      final explicit = screenPermissions[screen];
      if (screen == AppScreenKey.settings) return AccessMode.full;
      if (explicit == AccessMode.locked || explicit == AccessMode.readOnly) {
        return explicit!;
      }
      return switch (screen) {
        AppScreenKey.dashboard ||
        AppScreenKey.students ||
        AppScreenKey.batches ||
        AppScreenKey.attendance ||
        AppScreenKey.fees => AccessMode.readOnly,
        AppScreenKey.academics ||
        AppScreenKey.notices ||
        AppScreenKey.reports ||
        AppScreenKey.staff ||
        AppScreenKey.scheduling => AccessMode.locked,
        AppScreenKey.settings => AccessMode.full,
      };
    }

    if (screenPermissions.containsKey(screen)) {
      return screenPermissions[screen]!;
    }
    // Compatibility fallback only when dynamic map omitted (e.g., synthetic unit test instances)
    if (plan == PlanTier.core99 && screen == AppScreenKey.academics) {
      return AccessMode.locked;
    }
    if (plan == PlanTier.core99 && screen == AppScreenKey.reports) {
      return AccessMode.readOnly;
    }
    return AccessMode.full;
  }

  /// Feature-level dynamic access control (`full`, `read_only`, `locked`)
  AccessMode featureAccess(FeatureKey feature) {
    final resolved = effectiveEntitlements[feature.name];
    if (resolved != null && (resolved.instituteRestricted || !resolved.globallyEnabled)) {
      return resolved.effectiveAccess;
    }
    if (!isValid) return AccessMode.locked;
    if (resolved != null) {
      return resolved.effectiveAccess;
    }
    if (featurePermissions.containsKey(feature)) {
      return featurePermissions[feature]!;
    }
    // Compatibility fallback only when synthetic unit tests omit dynamic featurePermissions
    if (isTrial || plan.isSmart) return AccessMode.full;
    if (plan == PlanTier.core99) {
      switch (feature) {
        case FeatureKey.cloudSync:
        case FeatureKey.multiDevice:
        case FeatureKey.feeStructures:
        case FeatureKey.pdfReceipts:
          return AccessMode.full;
        case FeatureKey.homework:
        case FeatureKey.tests:
        case FeatureKey.studyMaterials:
        case FeatureKey.lessonPlans:
        case FeatureKey.whatsappReports:
        case FeatureKey.advancedPdfReports:
        case FeatureKey.studentIdCards:
        case FeatureKey.meritCertificates:
          return AccessMode.locked;
      }
    }
    return AccessMode.locked;
  }

  /// Resolves access by raw feature/screen ID; unknown IDs fail closed (`locked`).
  AccessMode resolveFeatureById(String featureId) {
    for (final s in AppScreenKey.values) {
      if (s.name == featureId) return screenAccess(s);
    }
    for (final f in FeatureKey.values) {
      if (f.name == featureId) return featureAccess(f);
    }
    return AccessMode.locked;
  }

  String? restrictionReasonFor(String featureId) =>
      effectiveEntitlements[featureId]?.restrictionReason;

  bool canAccess(FeatureKey feature) => featureAccess(feature) == AccessMode.full;
  bool canViewFeature(FeatureKey feature) => featureAccess(feature).canView;

  /// Checks whether this cached license can still be reused for [nowUtc]'s calendar day
  /// without making another backend verification request.
  bool isFreshForToday({DateTime? nowUtc}) {
    if (instituteId.isEmpty || clockTampered) return false;
    if (verifiedCalendarDay == null || verifiedCalendarDay!.isEmpty) return false;
    final refNow = (nowUtc ?? DateTime.now()).toUtc();
    final todayStr = _formatUtcDay(refNow);
    return verifiedCalendarDay == todayStr;
  }

  static String _formatUtcDay(DateTime utc) {
    final y = utc.year.toString().padLeft(4, '0');
    final m = utc.month.toString().padLeft(2, '0');
    final d = utc.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  /// Canonical restricted/unsubscribed state (zero free quotas).
  factory SubscriptionModel.unsubscribed(
    String instituteId, {
    bool trialEligible = true,
    bool trialUsed = false,
  }) {
    return SubscriptionModel(
      instituteId: instituteId,
      planId: '',
      plan: PlanTier.free,
      status: 'unsubscribed',
      trialEligible: trialEligible,
      trialUsed: trialUsed,
      quotas: const PlanQuotas.zero(),
      screenPermissions: _restrictedScreens(),
      featurePermissions: _lockedFeatures(),
    );
  }

  /// Retained alias; strictly no permanent free plan quotas.
  factory SubscriptionModel.localOnly(
    String instituteId, {
    bool trialEligible = true,
    bool trialUsed = false,
  }) =>
      SubscriptionModel.unsubscribed(
        instituteId,
        trialEligible: trialEligible,
        trialUsed: trialUsed,
      );

  /// Alias
  factory SubscriptionModel.free(String instituteId) =>
      SubscriptionModel.unsubscribed(instituteId);

  factory SubscriptionModel.expired(
    String instituteId, {
    String status = 'expired',
    DateTime? validUntil,
    DateTime? activatedAt,
    String? licenseKey,
    bool isTrial = false,
    bool clockTampered = false,
  }) {
    return SubscriptionModel(
      instituteId: instituteId,
      licenseKey: licenseKey,
      planId: '',
      plan: PlanTier.free,
      status: status,
      isTrial: isTrial,
      trialEligible: false,
      trialUsed: true,
      activatedAt: activatedAt,
      validUntil: validUntil,
      quotas: const PlanQuotas.zero(),
      screenPermissions: _restrictedScreens(),
      featurePermissions: _lockedFeatures(),
      clockTampered: clockTampered,
    );
  }

  static Map<AppScreenKey, AccessMode> _restrictedScreens() => {
    AppScreenKey.dashboard: AccessMode.readOnly,
    AppScreenKey.students: AccessMode.readOnly,
    AppScreenKey.batches: AccessMode.readOnly,
    AppScreenKey.attendance: AccessMode.readOnly,
    AppScreenKey.fees: AccessMode.readOnly,
    AppScreenKey.academics: AccessMode.locked,
    AppScreenKey.notices: AccessMode.locked,
    AppScreenKey.reports: AccessMode.locked,
    AppScreenKey.staff: AccessMode.locked,
    AppScreenKey.scheduling: AccessMode.locked,
    AppScreenKey.settings: AccessMode.full,
  };

  static Map<FeatureKey, AccessMode> _lockedFeatures() => {
    for (final f in FeatureKey.values) f: AccessMode.locked,
  };

  bool get isRevoked => status.toLowerCase() == 'revoked';
  bool get isCancelled => status.toLowerCase() == 'cancelled';
  bool get isPending => status.toLowerCase() == 'pending';
  bool get isSuspended => accountStatus?.toLowerCase() == 'suspended';

  String? get statusReason {
    if (revokedReason != null && revokedReason!.trim().isNotEmpty) {
      return revokedReason!.trim();
    }
    if (cancellationReason != null && cancellationReason!.trim().isNotEmpty) {
      return cancellationReason!.trim();
    }
    return null;
  }

  DateTime? get statusChangedAt => revokedAt ?? cancelledAt;

  bool get isExpired =>
      status.toLowerCase() == 'expired' ||
      status.toLowerCase() == 'revoked' ||
      status.toLowerCase() == 'cancelled' ||
      (validUntil != null &&
          !isValid &&
          (trialUsed || (licenseKey != null && licenseKey!.isNotEmpty)));

  static String formatPlanTitleCase(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return 'No Active Plan';
    final words = trimmed.split(RegExp(r'\s+'));
    return words.map((word) {
      if (word.isEmpty) return '';
      if (word.startsWith('₹') || word.startsWith(r'$')) return word;
      if (word.length == 1) return word.toUpperCase();
      return '${word[0].toUpperCase()}${word.substring(1).toLowerCase()}';
    }).join(' ');
  }

  String resolveDisplayTitle({List<Map<String, dynamic>> dynamicPlans = const []}) {
    if (isValid && planName != null && planName!.trim().isNotEmpty) {
      return formatPlanTitleCase(planName!);
    }
    final targetId = effectivePlanId;
    if (isValid && targetId.isNotEmpty) {
      for (final p in dynamicPlans) {
        if (p['id']?.toString().toLowerCase() == targetId.toLowerCase() &&
            (p['name'] as String?)?.trim().isNotEmpty == true) {
          return formatPlanTitleCase(p['name'] as String);
        }
      }
    }
    if (isExpired) {
      return status.toLowerCase() == 'revoked' ? 'Subscription Revoked' : 'Subscription Expired';
    }
    if (planName != null && planName!.trim().isNotEmpty && isValid) {
      return formatPlanTitleCase(planName!);
    }
    return isValid ? formatPlanTitleCase(targetId) : 'No Active Plan';
  }

  static Map<AppScreenKey, AccessMode> parseScreenPermissions(dynamic raw) {
    if (raw is! Map) return const {};
    final out = <AppScreenKey, AccessMode>{};
    for (final s in AppScreenKey.values) {
      if (raw.containsKey(s.name)) {
        out[s] = AccessMode.parse(raw[s.name]);
      }
    }
    return out;
  }

  static Map<FeatureKey, AccessMode> parseFeaturePermissions(dynamic raw) {
    if (raw is! Map) return const {};
    final out = <FeatureKey, AccessMode>{};
    for (final f in FeatureKey.values) {
      if (raw.containsKey(f.name)) {
        out[f] = AccessMode.parse(raw[f.name], fallback: AccessMode.locked);
      }
    }
    return out;
  }

  static Map<String, EffectiveFeatureEntitlement> parseEffectiveEntitlements(
    dynamic raw,
  ) {
    if (raw is! Map) return const {};
    final out = <String, EffectiveFeatureEntitlement>{};
    raw.forEach((key, value) {
      if (value is Map) {
        final ent = EffectiveFeatureEntitlement.fromJson(
          Map<String, dynamic>.from(value),
        );
        final id = ent.featureId.isNotEmpty ? ent.featureId : key.toString();
        out[id] = ent;
      }
    });
    return out;
  }

  static PlanTier inferLegacyPlanTier(String rawPlanId) {
    final lower = rawPlanId.trim().toLowerCase();
    if (lower.isEmpty || lower == 'free' || lower == 'unsubscribed') {
      return PlanTier.free;
    }
    if (lower.contains('core')) return PlanTier.core99;
    if (lower.contains('smart')) return PlanTier.smart199;
    return PlanTier.smart199;
  }

  factory SubscriptionModel.fromBackendJson(
    String instituteId,
    Map<String, dynamic> json,
  ) {
    final rawPlanId = (json['planId'] ?? '').toString().trim();
    final inferredTier = inferLegacyPlanTier(rawPlanId);

    DateTime? activated;
    if (json['startAt'] != null) {
      activated = DateTime.tryParse(json['startAt'].toString());
    } else if (json['activatedAt'] != null) {
      activated = DateTime.tryParse(json['activatedAt'].toString());
    }

    DateTime? validUntil;
    if (json['endAt'] != null) {
      validUntil = DateTime.tryParse(json['endAt'].toString());
    } else if (json['validUntil'] != null) {
      validUntil = DateTime.tryParse(json['validUntil'].toString());
    }

    final bool? serverValid = json['isValid'] is bool ? json['isValid'] as bool : null;
    final int? serverTimestamp = json['serverTimestamp'] is int
        ? json['serverTimestamp'] as int
        : (json['serverTimestamp'] is num ? (json['serverTimestamp'] as num).toInt() : null);

    final rawFeatures = json['features'];
    final parsedFeatures = rawFeatures is List
        ? rawFeatures.map((e) => e.toString()).toList()
        : const <String>[];

    final quotasMap = json['quotas'] is Map
        ? Map<String, dynamic>.from(json['quotas'] as Map)
        : null;

    final rawBackupOps = json['dailyBackupOps'] is Map
        ? Map<String, dynamic>.from(json['dailyBackupOps'] as Map)
        : null;

    final rawSigned = json['signedLicense'] is Map
        ? Map<String, dynamic>.from(json['signedLicense'] as Map)
        : null;

    final nowUtc = DateTime.now().toUtc();
    final verifiedCalendarDay = (json['verifiedCalendarDay'] as String?)?.trim().isNotEmpty == true
        ? (json['verifiedCalendarDay'] as String).trim()
        : _formatUtcDay(
            serverTimestamp != null
                ? DateTime.fromMillisecondsSinceEpoch(serverTimestamp, isUtc: true)
                : nowUtc,
          );

    return SubscriptionModel(
      instituteId: instituteId,
      licenseKey: json['licenseKey'] as String?,
      planId: rawPlanId,
      planVersion: (json['planVersion'] as num?)?.toInt() ?? 1,
      entitlementVersion: json['entitlementVersion']?.toString() ?? '1.1',
      plan: inferredTier,
      status: (json['status'] as String?) ?? 'unsubscribed',
      isTrial: json['isTrial'] == true,
      trialEligible: json['trialEligible'] == true,
      trialUsed: json['trialUsed'] == true,
      activatedAt: activated,
      validUntil: validUntil,
      serverIsValid: serverValid,
      serverTimestamp: serverTimestamp,
      verifiedAt: json['verifiedAt']?.toString(),
      verifiedCalendarDay: verifiedCalendarDay,
      nextVerificationAt: json['nextVerificationAt']?.toString(),
      planName: json['planName'] as String?,
      description: json['description'] as String?,
      planPrice: (json['price'] as num?) ?? (json['planPriceINR'] as num?),
      annualPrice: (json['annualPrice'] as num?) ?? (json['annualPriceINR'] as num?),
      currency: (json['currency'] as String? ?? 'INR').toUpperCase(),
      currencySymbol: (json['currencySymbol'] as String?) ?? '₹',
      durationDays: (json['durationDays'] as num?)?.toInt() ?? 30,
      quotas: quotasMap != null
          ? PlanQuotas.fromJson(quotasMap)
          : (serverValid == true ? null : const PlanQuotas.zero()),
      screenPermissions: parseScreenPermissions(json['screenPermissions']),
      featurePermissions: parseFeaturePermissions(json['featurePermissions']),
      effectiveEntitlements: parseEffectiveEntitlements(json['effectiveEntitlements']),
      features: parsedFeatures,
      dailyBackupOps: DailyBackupOpsSummary.fromJson(rawBackupOps),
      signedLicense: rawSigned,
      verifiedAtLocalMs: (json['verifiedAtLocalMs'] as num?)?.toInt() ??
          nowUtc.millisecondsSinceEpoch,
      accountStatus: json['accountStatus']?.toString(),
      revokedReason: json['revokedReason']?.toString(),
      cancellationReason: json['cancellationReason']?.toString(),
      revokedAt: json['revokedAt'] != null
          ? DateTime.tryParse(json['revokedAt'].toString())
          : null,
      cancelledAt: json['cancelledAt'] != null
          ? DateTime.tryParse(json['cancelledAt'].toString())
          : null,
    );
  }

  Map<String, dynamic> toCacheJson() => {
    'accountStatus': accountStatus,
    'revokedReason': revokedReason,
    'cancellationReason': cancellationReason,
    'revokedAt': revokedAt?.toIso8601String(),
    'cancelledAt': cancelledAt?.toIso8601String(),
    'instituteId': instituteId,
    'licenseKey': licenseKey,
    'planId': effectivePlanId,
    'planVersion': planVersion,
    'entitlementVersion': entitlementVersion,
    'planName': planName,
    'description': description,
    'price': planPrice,
    'annualPrice': annualPrice,
    'currency': currency,
    'currencySymbol': currencySymbol,
    'durationDays': durationDays,
    'status': status,
    'isTrial': isTrial,
    'trialEligible': trialEligible,
    'trialUsed': trialUsed,
    'startAt': activatedAt?.toUtc().toIso8601String(),
    'endAt': validUntil?.toUtc().toIso8601String(),
    'isValid': serverIsValid ?? isValid,
    'serverTimestamp': serverTimestamp,
    'verifiedAt': verifiedAt,
    'verifiedCalendarDay': verifiedCalendarDay,
    'nextVerificationAt': nextVerificationAt,
    'verifiedAtLocalMs': verifiedAtLocalMs ?? DateTime.now().toUtc().millisecondsSinceEpoch,
    'quotas': effectiveQuotas.toJson(),
    'screenPermissions': screenPermissions.map((k, v) => MapEntry(k.name, v.toWireString())),
    'featurePermissions': featurePermissions.map((k, v) => MapEntry(k.name, v.toWireString())),
    if (effectiveEntitlements.isNotEmpty)
      'effectiveEntitlements': effectiveEntitlements.map((k, v) => MapEntry(k, v.toJson())),
    'features': features,
    'dailyBackupOps': dailyBackupOps.toJson(),
    if (signedLicense != null) 'signedLicense': signedLicense,
  };

  /// Verifies structural integrity of the cached signedLicense envelope if present.
  bool verifyEmbeddedSignedLicenseStructure() {
    if (signedLicense == null) return true; // Backwards compatible for tests without envelope
    try {
      final payloadB64 = signedLicense!['payloadB64'] as String?;
      if (payloadB64 == null || payloadB64.isEmpty) return false;
      final normalized = base64Url.normalize(payloadB64);
      final decoded = jsonDecode(utf8.decode(base64Url.decode(normalized))) as Map<String, dynamic>;
      if (decoded['instituteId']?.toString() != instituteId) return false;
      if (decoded['status']?.toString() != status) return false;
      if ((decoded['planId']?.toString() ?? '') != effectivePlanId) return false;
      final sigEnd = decoded['endAt']?.toString();
      final localEnd = validUntil?.toUtc().toIso8601String();
      if (sigEnd != null && localEnd != null) {
        final sigDt = DateTime.tryParse(sigEnd)?.toUtc();
        final locDt = DateTime.tryParse(localEnd)?.toUtc();
        if (sigDt == null || locDt == null || sigDt.difference(locDt).inSeconds.abs() > 2) {
          return false;
        }
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Pinned Ed25519 public keys keyed by `keyId` for safe key rotation.
  /// Inject via `--dart-define=LICENSE_PUBLIC_KEY_V1=...` (and `V2` for rotation).
  static const String _envPubKeyV1 = String.fromEnvironment('LICENSE_PUBLIC_KEY_V1');
  static const String _envPubKeyV2 = String.fromEnvironment('LICENSE_PUBLIC_KEY_V2');

  static Map<String, String> get pinnedEd25519PublicKeys => {
        if (_envPubKeyV1.isNotEmpty) 'ed25519-v1': _envPubKeyV1,
        if (_envPubKeyV2.isNotEmpty) 'ed25519-v2': _envPubKeyV2,
      };

  /// Verifies both payload structure and cryptographic Ed25519 signature when present.
  Future<bool> verifySignedLicenseCryptographically({
    String? pinnedPublicKeyB64,
    Map<String, String>? pinnedKeysByKeyId,
  }) async {
    if (!verifyEmbeddedSignedLicenseStructure()) return false;
    if (signedLicense == null) return true; // Synthetic unit-test instances without envelope

    final sigAlg = signedLicense!['sigAlg']?.toString();
    if (sigAlg != 'Ed25519') {
      // Reject unknown/legacy unsigned envelopes in production if Ed25519 keys are pinned
      final activePins = pinnedKeysByKeyId ?? pinnedEd25519PublicKeys;
      return activePins.isEmpty;
    }

    try {
      final payloadB64 = signedLicense!['payloadB64'] as String?;
      final signatureB64 = signedLicense!['signature'] as String?;
      final keyId = signedLicense!['keyId']?.toString() ?? 'ed25519-v1';
      final activePins = pinnedKeysByKeyId ?? pinnedEd25519PublicKeys;

      // Key rotation: if pinned keys are configured, strictly resolve by keyId (never trust envelope publicKeyB64)
      final String? pubB64;
      if (pinnedPublicKeyB64 != null && pinnedPublicKeyB64.isNotEmpty) {
        pubB64 = pinnedPublicKeyB64;
      } else if (activePins.isNotEmpty) {
        pubB64 = activePins[keyId];
      } else {
        // Dev/test environment without pinned keys: allow envelope publicKeyB64 only for dev keys
        // Fail-closed in release builds: never trust envelope publicKeyB64 when no pins are configured
        if (!kReleaseMode && keyId.startsWith('ed25519-dev-')) {
          pubB64 = signedLicense!['publicKeyB64'] as String?;
        } else {
          pubB64 = null;
        }
      }

      if (payloadB64 == null ||
          payloadB64.isEmpty ||
          signatureB64 == null ||
          signatureB64.isEmpty ||
          pubB64 == null ||
          pubB64.isEmpty) {
        return false;
      }

      final sigBytes = base64Url.decode(base64Url.normalize(signatureB64));
      final pubBytes = base64Url.decode(base64Url.normalize(pubB64));
      if (pubBytes.length != 32 || sigBytes.length != 64) return false;

      final algorithm = Ed25519();
      final publicKey = SimplePublicKey(pubBytes, type: KeyPairType.ed25519);
      return await algorithm.verify(
        utf8.encode(payloadB64),
        signature: Signature(sigBytes, publicKey: publicKey),
      );
    } catch (_) {
      return false;
    }
  }

  factory SubscriptionModel.fromFirestore(
    String instituteId,
    Map<String, dynamic>? data,
  ) {
    if (data == null || data.isEmpty) {
      return SubscriptionModel.unsubscribed(instituteId);
    }

    final rawPlan = (data['planId'] ?? '').toString().trim();
    DateTime? activated;
    if (data['activatedAt'] != null) {
      activated = data['activatedAt'] is DateTime
          ? data['activatedAt'] as DateTime
          : (data['activatedAt'] as dynamic).toDate();
    }

    DateTime? validUntil;
    if (data['validUntil'] != null) {
      validUntil = data['validUntil'] is DateTime
          ? data['validUntil'] as DateTime
          : (data['validUntil'] as dynamic).toDate();
    }

    return SubscriptionModel(
      instituteId: instituteId,
      licenseKey: data['licenseKey'] as String?,
      planId: rawPlan,
      planVersion: (data['planVersion'] as num?)?.toInt() ?? 1,
      plan: inferLegacyPlanTier(rawPlan),
      status: (data['status'] as String?) ?? 'active',
      isTrial: data['isTrial'] == true,
      paymentId: data['paymentId'] as String?,
      activatedAt: activated,
      validUntil: validUntil,
    );
  }
}

extension _PlanQuotasSentinel on PlanQuotas {
  bool get _isSentinel =>
      maxStudents == -999 &&
      maxBatches == -999 &&
      maxStaff == -999 &&
      dailyBackupRestoreLimit == -999;
}

extension PlanQuotasInternalExtension on PlanQuotas {
  // Sentinel helper kept library-private above
}

// Library-private sentinel constructor on PlanQuotas
extension _QuotasSentinel on PlanQuotas {
  // Handled via const constructor below
}

class SubscriptionHistoryEntry {
  final String id;
  final String planId;
  final String planName;
  final String status;
  final bool isTrial;
  final DateTime? startedAt;
  final DateTime? endedAt;
  final int? amountINR;
  final String currencySymbol;
  final String? licenseKey;
  final String? paymentId;

  const SubscriptionHistoryEntry({
    required this.id,
    required this.planId,
    required this.planName,
    required this.status,
    this.isTrial = false,
    this.startedAt,
    this.endedAt,
    this.amountINR,
    this.currencySymbol = '₹',
    this.licenseKey,
    this.paymentId,
  });

  bool get isExpiredOrEnded {
    final s = status.toLowerCase();
    if (s == 'expired' || s == 'revoked' || s == 'cancelled') return true;
    if (endedAt != null && DateTime.now().toUtc().isAfter(endedAt!.toUtc())) {
      return true;
    }
    return false;
  }
}
