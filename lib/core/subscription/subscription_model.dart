import 'package:flutter/material.dart';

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

/// Available subscription tiers in RyuBreed Academia
enum PlanTier {
  free('Local Only', 'Unsubscribed / Offline Only', Color(0xFF6B7280), 0),
  core99('Core ₹99', 'Starter Cloud Operations', Color(0xFF10B981), 99),
  smart199(
    'Smart ₹199',
    'Full Academics & Intelligence Hub',
    Color(0xFF2563EB),
    199,
  ),
  @Deprecated('Use smart199 instead')
  smart299(
    'Smart ₹199',
    'Full Academics & Intelligence Hub',
    Color(0xFF2563EB),
    199,
  );

  final String title;
  final String tag;
  final Color color;
  final int monthlyPrice;
  const PlanTier(this.title, this.tag, this.color, this.monthlyPrice);

  bool get isFree => this == PlanTier.free;
  bool get isCore => this == PlanTier.core99;
  bool get isSmart => this == PlanTier.smart199 || this == PlanTier.smart299;

  PlanTierConfig get config => switch (this) {
    PlanTier.free => const PlanTierConfig(
      maxStudents: 25,
      maxBatches: 2,
      maxStaff: 1,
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
      advancedReports: true,
      parentPortal: true,
      scheduling: true,
      payments: true,
      notifications: true,
    ),
    PlanTier.smart199 || PlanTier.smart299 => const PlanTierConfig(
      maxStudents: 999999, // Unlimited
      maxBatches: 999999, // Unlimited
      maxStaff: 999999, // Unlimited
      multiDeviceAccess: true,
      advancedReports: true,
      parentPortal: true,
      scheduling: true,
      payments: true,
      notifications: true,
    ),
  };

  bool get hasMultiDeviceAccess => config.multiDeviceAccess;
  bool get hasAdvancedReports => config.advancedReports;
  bool get hasParentPortal => config.parentPortal;
  bool get hasScheduling => config.scheduling;
  bool get hasPayments => config.payments;
  bool get hasNotifications => config.notifications;
  int get maxStudents => config.maxStudents;
  int get maxBatches => config.maxBatches;
  int get maxStaff => config.maxStaff;
  int get priceINR => monthlyPrice;
}

/// Centralized feature flags for entitlement gating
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

/// Canonical subscription state model
class SubscriptionModel {
  final String instituteId;
  final String? licenseKey;
  final PlanTier plan;
  final String
  status; // 'trial', 'active', 'expired', 'revoked', 'pending', 'cancelled'
  final bool isTrial;
  final bool trialEligible;
  final bool trialUsed;
  final String? paymentId;
  final DateTime? activatedAt;
  final DateTime? validUntil;
  final bool? serverIsValid;
  final int? serverTimestamp;
  final String? planName;
  final int? planPriceINR;
  final int? annualPriceINR;
  final List<String> features;

  const SubscriptionModel({
    required this.instituteId,
    this.licenseKey,
    this.plan = PlanTier.free,
    this.status = 'unsubscribed',
    this.isTrial = false,
    this.trialEligible = true,
    this.trialUsed = false,
    this.paymentId,
    this.activatedAt,
    this.validUntil,
    this.serverIsValid,
    this.serverTimestamp,
    this.planName,
    this.planPriceINR,
    this.annualPriceINR,
    this.features = const [],
  });

  /// True if the subscription is active or in trial and strictly within valid dates.
  /// Server-authoritative: if the server marked it invalid, client-side time cannot override.
  /// Evaluates strictly in UTC to make device timezone manipulation irrelevant.
  bool get isValid {
    final s = status.toLowerCase();
    if (s != 'active' && s != 'trial') return false;
    if (serverIsValid != null && !serverIsValid!) return false;
    if (validUntil == null) return false;
    final nowUtc = DateTime.now().toUtc();
    return nowUtc.isBefore(validUntil!.toUtc());
  }

  /// Remaining days until expiry calculated strictly in UTC
  int get remainingDays {
    if (validUntil == null) return 0;
    final diff = validUntil!.toUtc().difference(DateTime.now().toUtc()).inDays;
    return diff > 0 ? diff : 0;
  }

  /// Max student enrollment limit
  int get maxStudents =>
      isTrial ? PlanTier.smart199.maxStudents : plan.maxStudents;

  /// Max batch creation limit
  int get maxBatches =>
      isTrial ? PlanTier.smart199.maxBatches : plan.maxBatches;

  /// Max staff creation limit
  int get maxStaff => isTrial ? PlanTier.smart199.maxStaff : plan.maxStaff;

  /// Check if a student can be added given current count
  bool canAddStudent(int currentCount) {
    if (isValid) {
      return currentCount < maxStudents;
    }
    // Local-only offline fallback allows up to local quota (25)
    return currentCount < PlanTier.free.maxStudents;
  }

  /// Check if a batch can be added given current count
  bool canAddBatch(int currentCount) {
    if (isValid) {
      return currentCount < maxBatches;
    }
    // Local-only offline fallback allows up to local quota (2)
    return currentCount < PlanTier.free.maxBatches;
  }

  /// Check if a staff member can be added given current count
  bool canAddStaff(int currentCount) {
    if (isValid) {
      return currentCount < maxStaff;
    }
    // Local-only offline fallback allows up to local quota (1)
    return currentCount < PlanTier.free.maxStaff;
  }

  /// Centralized entitlement check
  bool canAccess(FeatureKey feature) {
    if (!isValid) return false;
    // Active trials grant full Smart features to experience the entire app
    if (isTrial) return true;

    switch (feature) {
      // Core ₹99 features (included in Core and Smart)
      case FeatureKey.cloudSync:
      case FeatureKey.multiDevice:
      case FeatureKey.feeStructures:
      case FeatureKey.pdfReceipts:
        return plan == PlanTier.core99 || plan == PlanTier.smart199;

      // Smart ₹199 exclusive features
      case FeatureKey.homework:
      case FeatureKey.tests:
      case FeatureKey.studyMaterials:
      case FeatureKey.lessonPlans:
      case FeatureKey.whatsappReports:
      case FeatureKey.advancedPdfReports:
      case FeatureKey.studentIdCards:
      case FeatureKey.meritCertificates:
        return plan == PlanTier.smart199;
    }
  }

  /// Factory for institutes retaining local SQLite data with no active cloud subscription
  factory SubscriptionModel.localOnly(
    String instituteId, {
    bool trialEligible = true,
    bool trialUsed = false,
  }) {
    return SubscriptionModel(
      instituteId: instituteId,
      plan: PlanTier.free,
      status: 'unsubscribed',
      trialEligible: trialEligible,
      trialUsed: trialUsed,
    );
  }

  /// Backward-compatible alias for local-only state
  factory SubscriptionModel.free(String instituteId) =>
      SubscriptionModel.localOnly(instituteId);

  /// Factory for an expired or revoked subscription state.
  factory SubscriptionModel.expired(
    String instituteId, {
    String status = 'expired',
    DateTime? validUntil,
    DateTime? activatedAt,
    String? licenseKey,
    bool isTrial = false,
  }) {
    return SubscriptionModel(
      instituteId: instituteId,
      licenseKey: licenseKey,
      plan: PlanTier.free,
      status: status,
      isTrial: isTrial,
      trialEligible: false,
      trialUsed: true,
      activatedAt: activatedAt,
      validUntil: validUntil,
    );
  }

  /// Whether this institute previously held a plan/trial that is now expired or revoked.
  bool get isExpired =>
      status.toLowerCase() == 'expired' ||
      status.toLowerCase() == 'revoked' ||
      (validUntil != null &&
          !isValid &&
          (trialUsed || (licenseKey != null && licenseKey!.isNotEmpty)));

  /// Normalizes a plan display title into clean Title Case while preserving currency tokens.
  static String formatPlanTitleCase(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return 'Local Only';
    final words = trimmed.split(RegExp(r'\s+'));
    return words.map((word) {
      if (word.isEmpty) return '';
      if (word.startsWith('₹') || word.startsWith(r'$')) return word;
      if (word.length == 1) return word.toUpperCase();
      return '${word[0].toUpperCase()}${word.substring(1).toLowerCase()}';
    }).join(' ');
  }

  /// Resolves the active plan title in clean Title Case.
  String resolveDisplayTitle({List<Map<String, dynamic>> dynamicPlans = const []}) {
    if (isValid && planName != null && planName!.trim().isNotEmpty) {
      return formatPlanTitleCase(planName!);
    }
    if (plan != PlanTier.free) {
      for (final p in dynamicPlans) {
        if (p['id'] == plan.name && (p['name'] as String?)?.trim().isNotEmpty == true) {
          return formatPlanTitleCase(p['name'] as String);
        }
      }
    }
    return formatPlanTitleCase(plan.title);
  }

  factory SubscriptionModel.fromBackendJson(
    String instituteId,
    Map<String, dynamic> json,
  ) {
    final rawPlan = (json['planId'] ?? 'core99').toString().toLowerCase();
    final plan =
        rawPlan.contains('smart') ||
            rawPlan == 'smart199' ||
            rawPlan == 'smart299'
        ? PlanTier.smart199
        : (rawPlan.contains('core') || rawPlan == 'core99'
              ? PlanTier.core99
              : PlanTier.free);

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
    final int? serverTimestamp = json['serverTimestamp'] is int ? json['serverTimestamp'] as int : null;
    final rawFeatures = json['features'];
    final parsedFeatures = rawFeatures is List
        ? rawFeatures.map((e) => e.toString()).toList()
        : const <String>[];

    return SubscriptionModel(
      instituteId: instituteId,
      licenseKey: json['licenseKey'] as String?,
      plan: plan,
      status: (json['status'] as String?) ?? 'expired',
      isTrial: json['isTrial'] == true,
      trialEligible: json['trialEligible'] == true,
      trialUsed: json['trialUsed'] == true,
      activatedAt: activated,
      validUntil: validUntil,
      serverIsValid: serverValid,
      serverTimestamp: serverTimestamp,
      planName: json['planName'] as String?,
      planPriceINR: (json['planPriceINR'] as num?)?.toInt(),
      annualPriceINR: (json['annualPriceINR'] as num?)?.toInt(),
      features: parsedFeatures,
    );
  }

  factory SubscriptionModel.fromFirestore(
    String instituteId,
    Map<String, dynamic>? data,
  ) {
    if (data == null || data.isEmpty) {
      return SubscriptionModel.free(instituteId);
    }

    final rawPlan = (data['planId'] ?? 'free').toString().toLowerCase();
    final plan =
        rawPlan.contains('smart') ||
            rawPlan == 'smart199' ||
            rawPlan == 'smart299'
        ? PlanTier.smart199
        : (rawPlan.contains('core') || rawPlan == 'core99'
              ? PlanTier.core99
              : PlanTier.free);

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

    final isTrial = data['isTrial'] == true;

    return SubscriptionModel(
      instituteId: instituteId,
      licenseKey: data['licenseKey'] as String?,
      plan: plan,
      status: (data['status'] as String?) ?? 'active',
      isTrial: isTrial,
      paymentId: data['paymentId'] as String?,
      activatedAt: activated,
      validUntil: validUntil,
    );
  }
}

/// Historical or expired subscription / trial / payment entry displayed on the Subscription Page.
class SubscriptionHistoryEntry {
  final String id;
  final String planId;
  final String planName;
  final String status;
  final bool isTrial;
  final DateTime? startedAt;
  final DateTime? endedAt;
  final int? amountINR;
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
