import 'dart:convert';

String sanitizePlainText(String? raw) {
  if (raw == null || raw.isEmpty) return '';
  // Strip any HTML tags and angle brackets so untrusted markup is never rendered.
  return raw
      .replaceAll(RegExp(r'<[^>]*>'), '')
      .replaceAll('<', '')
      .replaceAll('>', '')
      .trim();
}

List<int>? parseSemverParts(String? raw) {
  if (raw == null) return null;
  final trimmed = raw.trim().split('+').first.split('-').first;
  final match = RegExp(r'^(\d+)\.(\d+)\.(\d+)$').firstMatch(trimmed);
  if (match == null) return null;
  return [
    int.parse(match.group(1)!),
    int.parse(match.group(2)!),
    int.parse(match.group(3)!),
  ];
}

/// Returns negative if [a] < [b], 0 if equal, positive if [a] > [b].
/// Returns null if either version is invalid semver.
int? compareSemver(String? a, String? b) {
  final pa = parseSemverParts(a);
  final pb = parseSemverParts(b);
  if (pa == null || pb == null) return null;
  for (int i = 0; i < 3; i++) {
    if (pa[i] != pb[i]) return pa[i] - pb[i];
  }
  return 0;
}

bool isValidHttpUrl(String? raw) {
  if (raw == null || raw.trim().isEmpty) return false;
  final uri = Uri.tryParse(raw.trim());
  if (uri == null || !uri.hasAuthority) return false;
  return uri.scheme == 'http' || uri.scheme == 'https';
}

class AppConfigData {
  final String minimumSupportedAppVersion;
  final String latestRecommendedAppVersion;
  final bool forceUpdate;
  final bool maintenanceMode;
  final String maintenanceMessage;
  final String supportEmail;
  final String supportPhone;
  final String supportWhatsapp;
  final String helpUrl;
  final int defaultDailyBackupLimit;
  final int backupRetentionDays;
  final List<String> essentialMaintenanceRoutes;
  final DateTime fetchedAt;
  final bool fromCache;

  const AppConfigData({
    this.minimumSupportedAppVersion = '1.0.0',
    this.latestRecommendedAppVersion = '1.0.0',
    this.forceUpdate = false,
    this.maintenanceMode = false,
    this.maintenanceMessage = '',
    this.supportEmail = '',
    this.supportPhone = '',
    this.supportWhatsapp = '',
    this.helpUrl = '',
    this.defaultDailyBackupLimit = 2,
    this.backupRetentionDays = 90,
    this.essentialMaintenanceRoutes = const ['/profile', '/subscription', '/settings'],
    required this.fetchedAt,
    this.fromCache = false,
  });

  factory AppConfigData.defaults({bool fromCache = false}) {
    return AppConfigData(
      fetchedAt: DateTime.now().toUtc(),
      fromCache: fromCache,
    );
  }

  factory AppConfigData.fromJson(
    Map<String, dynamic> json, {
    bool fromCache = false,
    DateTime? fetchedAtOverride,
  }) {
    final routesRaw = json['essentialMaintenanceRoutes'];
    final routes = (routesRaw is List)
        ? routesRaw.map((e) => e.toString()).where((e) => e.startsWith('/')).toList()
        : const ['/profile', '/subscription', '/settings'];

    final minVer = json['minimumSupportedAppVersion']?.toString().trim() ?? '1.0.0';
    final latestVer = json['latestRecommendedAppVersion']?.toString().trim() ?? '1.0.0';

    final helpRaw = (json['helpUrl'] ?? json['updateUrl'])?.toString();

    return AppConfigData(
      minimumSupportedAppVersion: parseSemverParts(minVer) != null ? minVer : '1.0.0',
      latestRecommendedAppVersion: parseSemverParts(latestVer) != null ? latestVer : '1.0.0',
      forceUpdate: json['forceUpdate'] == true,
      maintenanceMode: json['maintenanceMode'] == true,
      maintenanceMessage: sanitizePlainText(json['maintenanceMessage']?.toString()),
      supportEmail: sanitizePlainText(json['supportEmail']?.toString()),
      supportPhone: sanitizePlainText(json['supportPhone']?.toString()),
      supportWhatsapp: sanitizePlainText(json['supportWhatsapp']?.toString()),
      helpUrl: isValidHttpUrl(helpRaw) ? helpRaw!.trim() : '',
      defaultDailyBackupLimit: (json['defaultDailyBackupLimit'] is num)
          ? (json['defaultDailyBackupLimit'] as num).toInt().clamp(0, 100)
          : 2,
      backupRetentionDays: (json['backupRetentionDays'] is num)
          ? (json['backupRetentionDays'] as num).toInt().clamp(7, 3650)
          : 90,
      essentialMaintenanceRoutes:
          routes.isNotEmpty ? routes : const ['/profile', '/subscription', '/settings'],
      fetchedAt: fetchedAtOverride ??
          DateTime.tryParse(json['fetchedAt']?.toString() ?? '')?.toUtc() ??
          DateTime.now().toUtc(),
      fromCache: fromCache,
    );
  }

  Map<String, dynamic> toJson() => {
        'minimumSupportedAppVersion': minimumSupportedAppVersion,
        'latestRecommendedAppVersion': latestRecommendedAppVersion,
        'forceUpdate': forceUpdate,
        'maintenanceMode': maintenanceMode,
        'maintenanceMessage': maintenanceMessage,
        'supportEmail': supportEmail,
        'supportPhone': supportPhone,
        'supportWhatsapp': supportWhatsapp,
        'helpUrl': helpUrl,
        'defaultDailyBackupLimit': defaultDailyBackupLimit,
        'backupRetentionDays': backupRetentionDays,
        'essentialMaintenanceRoutes': essentialMaintenanceRoutes,
        'fetchedAt': fetchedAt.toIso8601String(),
      };

  /// Returns true ONLY when both installedVersion and minimumSupportedAppVersion
  /// are valid semver and installedVersion < minimumSupportedAppVersion.
  bool isUpdateRequired(String installedVersion) {
    final cmp = compareSemver(installedVersion, minimumSupportedAppVersion);
    if (cmp == null) return false;
    return cmp < 0;
  }

  AppConfigData copyWith({
    bool? maintenanceMode,
    bool? fromCache,
  }) {
    return AppConfigData(
      minimumSupportedAppVersion: minimumSupportedAppVersion,
      latestRecommendedAppVersion: latestRecommendedAppVersion,
      forceUpdate: forceUpdate,
      maintenanceMode: maintenanceMode ?? this.maintenanceMode,
      maintenanceMessage: maintenanceMessage,
      supportEmail: supportEmail,
      supportPhone: supportPhone,
      supportWhatsapp: supportWhatsapp,
      helpUrl: helpUrl,
      defaultDailyBackupLimit: defaultDailyBackupLimit,
      backupRetentionDays: backupRetentionDays,
      essentialMaintenanceRoutes: essentialMaintenanceRoutes,
      fetchedAt: fetchedAt,
      fromCache: fromCache ?? this.fromCache,
    );
  }
}

class AppAnnouncement {
  final String id;
  final String title;
  final String message;
  final String type; // announcement | maintenance | subscription_reminder
  final String priority; // low | normal | high
  final String targetType; // all | selected | plan | trial | active | expired | expiring_soon
  final List<String> targetInstituteIds;
  final List<String> targetPlanIds;
  final String status;
  final DateTime? startsAt;
  final DateTime? endsAt;
  final String deliveryChannel;

  const AppAnnouncement({
    required this.id,
    required this.title,
    required this.message,
    this.type = 'announcement',
    this.priority = 'normal',
    this.targetType = 'all',
    this.targetInstituteIds = const [],
    this.targetPlanIds = const [],
    this.status = 'published',
    this.startsAt,
    this.endsAt,
    this.deliveryChannel = 'in_app',
  });

  factory AppAnnouncement.fromJson(Map<String, dynamic> json) {
    final targets = (json['targetInstituteIds'] is List)
        ? (json['targetInstituteIds'] as List).map((e) => e.toString().trim()).toList()
        : const <String>[];
    final planTargets = (json['targetPlanIds'] is List)
        ? (json['targetPlanIds'] as List).map((e) => e.toString().trim()).toList()
        : const <String>[];
    final rawTargetType = (json['targetType'] ?? 'all').toString().trim();

    return AppAnnouncement(
      id: (json['id'] ?? '').toString().trim(),
      title: sanitizePlainText(json['title']?.toString()),
      message: sanitizePlainText(json['message']?.toString()),
      type: (json['type'] ?? 'announcement').toString().trim(),
      priority: (json['priority'] ?? 'normal').toString().trim(),
      targetType: rawTargetType.isNotEmpty ? rawTargetType : 'all',
      targetInstituteIds: targets,
      targetPlanIds: planTargets,
      status: (json['status'] ?? 'draft').toString().trim(),
      startsAt: json['startsAt'] != null
          ? DateTime.tryParse(json['startsAt'].toString())?.toUtc()
          : null,
      endsAt: json['endsAt'] != null
          ? DateTime.tryParse(json['endsAt'].toString())?.toUtc()
          : null,
      deliveryChannel: (json['deliveryChannel'] ?? 'in_app').toString().trim(),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'message': message,
        'type': type,
        'priority': priority,
        'targetType': targetType,
        'targetInstituteIds': targetInstituteIds,
        'targetPlanIds': targetPlanIds,
        'status': status,
        'startsAt': startsAt?.toIso8601String(),
        'endsAt': endsAt?.toIso8601String(),
        'deliveryChannel': deliveryChannel,
      };

  bool isActiveForInstitute(String? instituteId, {DateTime? now}) {
    if (id.isEmpty || title.isEmpty || message.isEmpty) return false;
    if (deliveryChannel != 'in_app' && deliveryChannel != 'both') return false;
    if (status != 'published') return false;

    final current = (now ?? DateTime.now()).toUtc();
    if (startsAt != null && current.isBefore(startsAt!)) return false;
    if (endsAt != null && !current.isBefore(endsAt!)) return false;

    if (targetType == 'selected') {
      if (instituteId == null || instituteId.isEmpty) return false;
      return targetInstituteIds.contains(instituteId);
    }
    return true;
  }
}

class AppRuntimeConfigState {
  final AppConfigData config;
  final List<AppAnnouncement> announcements;
  final Set<String> dismissedAnnouncementIds;
  final Set<String> readAnnouncementIds;
  final bool isLoading;

  const AppRuntimeConfigState({
    required this.config,
    this.announcements = const [],
    this.dismissedAnnouncementIds = const {},
    this.readAnnouncementIds = const {},
    this.isLoading = false,
  });

  factory AppRuntimeConfigState.initial() => AppRuntimeConfigState(
        config: AppConfigData.defaults(),
      );

  List<AppAnnouncement> visibleAnnouncements(String? instituteId, {DateTime? now}) {
    final seen = <String>{};
    final result = <AppAnnouncement>[];
    for (final item in announcements) {
      if (seen.contains(item.id)) continue;
      if (dismissedAnnouncementIds.contains(item.id)) continue;
      if (!item.isActiveForInstitute(instituteId, now: now)) continue;
      seen.add(item.id);
      result.add(item);
    }
    return result;
  }

  int unreadAnnouncementCount(String? instituteId, {DateTime? now}) {
    return visibleAnnouncements(instituteId, now: now)
        .where((item) => !readAnnouncementIds.contains(item.id))
        .length;
  }

  static String encodeCachePayload(AppConfigData config, List<AppAnnouncement> announcements) {
    return jsonEncode({
      'config': config.toJson(),
      'announcements': announcements.map((a) => a.toJson()).toList(),
    });
  }
}

