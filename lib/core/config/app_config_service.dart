import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../security/app_logger.dart';
import '../subscription/subscription_api_client.dart';
import 'app_config_model.dart';

class AppConfigService {
  static const String installedAppVersion = '1.0.0';
  static const Duration minRefreshInterval = Duration(minutes: 5);
  static const Duration maxCacheAgeForMaintenance = Duration(hours: 24);

  final SubscriptionApiClient _apiClient;
  DateTime? _lastFetchAttempt;

  AppConfigService({SubscriptionApiClient? apiClient})
      : _apiClient = apiClient ?? SubscriptionApiClient();

  String _cacheKey(String? instituteId) =>
      'app_config_cache_v1_${(instituteId != null && instituteId.isNotEmpty) ? instituteId : 'global'}';

  String _dismissedKey(String? instituteId) =>
      'dismissed_announcements_v1_${(instituteId != null && instituteId.isNotEmpty) ? instituteId : 'global'}';

  String _readKey(String? instituteId) =>
      'read_announcements_v1_${(instituteId != null && instituteId.isNotEmpty) ? instituteId : 'global'}';

  Future<Set<String>> loadReadIds(String? instituteId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final list = prefs.getStringList(_readKey(instituteId)) ?? const [];
      return list.toSet();
    } catch (_) {
      return const {};
    }
  }

  Future<void> markAnnouncementAsRead(String? instituteId, String announcementId) async {
    if (announcementId.isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final current = (prefs.getStringList(_readKey(instituteId)) ?? const []).toSet();
      current.add(announcementId);
      await prefs.setStringList(_readKey(instituteId), current.toList());
    } catch (e) {
      AppLogger.info('AppConfigService.markAnnouncementAsRead notice: $e');
    }
  }

  Future<void> markAllAnnouncementsAsRead(String? instituteId, Iterable<String> announcementIds) async {
    final ids = announcementIds.where((id) => id.isNotEmpty).toList();
    if (ids.isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final current = (prefs.getStringList(_readKey(instituteId)) ?? const []).toSet();
      current.addAll(ids);
      await prefs.setStringList(_readKey(instituteId), current.toList());
    } catch (e) {
      AppLogger.info('AppConfigService.markAllAnnouncementsAsRead notice: $e');
    }
  }

  Future<Set<String>> loadDismissedIds(String? instituteId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final list = prefs.getStringList(_dismissedKey(instituteId)) ?? const [];
      return list.toSet();
    } catch (_) {
      return const {};
    }
  }

  Future<void> dismissAnnouncement(String? instituteId, String announcementId) async {
    if (announcementId.isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final current = (prefs.getStringList(_dismissedKey(instituteId)) ?? const []).toSet();
      current.add(announcementId);
      await prefs.setStringList(_dismissedKey(instituteId), current.toList());
    } catch (e) {
      AppLogger.info('AppConfigService.dismissAnnouncement notice: $e');
    }
  }

  Future<void> dismissAllAnnouncements(String? instituteId, Iterable<String> announcementIds) async {
    final ids = announcementIds.where((id) => id.isNotEmpty).toList();
    if (ids.isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final current = (prefs.getStringList(_dismissedKey(instituteId)) ?? const []).toSet();
      current.addAll(ids);
      await prefs.setStringList(_dismissedKey(instituteId), current.toList());
    } catch (e) {
      AppLogger.info('AppConfigService.dismissAllAnnouncements notice: $e');
    }
  }

  Future<AppRuntimeConfigState> loadCached({String? instituteId}) async {
    final dismissed = await loadDismissedIds(instituteId);
    final readIds = await loadReadIds(instituteId);
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_cacheKey(instituteId));
      if (raw == null || raw.isEmpty) {
        return AppRuntimeConfigState(
          config: AppConfigData.defaults(fromCache: true),
          dismissedAnnouncementIds: dismissed,
          readAnnouncementIds: readIds,
        );
      }
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic> || decoded['config'] is! Map) {
        return AppRuntimeConfigState(
          config: AppConfigData.defaults(fromCache: true),
          dismissedAnnouncementIds: dismissed,
          readAnnouncementIds: readIds,
        );
      }

      var cfg = AppConfigData.fromJson(
        Map<String, dynamic>.from(decoded['config'] as Map),
        fromCache: true,
      );

      // Safe offline behavior: never keep maintenance lock indefinitely from stale cache
      if (cfg.maintenanceMode &&
          DateTime.now().toUtc().difference(cfg.fetchedAt) > maxCacheAgeForMaintenance) {
        cfg = cfg.copyWith(maintenanceMode: false);
      }

      final rawAnns = decoded['announcements'];
      final anns = _parseAndDeduplicateAnnouncements(rawAnns);

      return AppRuntimeConfigState(
        config: cfg,
        announcements: anns,
        dismissedAnnouncementIds: dismissed,
        readAnnouncementIds: readIds,
      );
    } catch (e) {
      AppLogger.info('AppConfigService.loadCached notice: $e');
      return AppRuntimeConfigState(
        config: AppConfigData.defaults(fromCache: true),
        dismissedAnnouncementIds: dismissed,
        readAnnouncementIds: readIds,
      );
    }
  }

  List<AppAnnouncement> _parseAndDeduplicateAnnouncements(dynamic rawList) {
    if (rawList is! List) return const [];
    final seen = <String>{};
    final out = <AppAnnouncement>[];
    for (final item in rawList) {
      if (item is! Map) continue;
      final ann = AppAnnouncement.fromJson(Map<String, dynamic>.from(item));
      if (ann.id.isEmpty || seen.contains(ann.id)) continue;
      seen.add(ann.id);
      out.add(ann);
    }
    return out;
  }

  Future<AppRuntimeConfigState> fetchAndCache({
    String? instituteId,
    bool forceRefresh = false,
  }) async {
    final now = DateTime.now().toUtc();
    if (!forceRefresh &&
        _lastFetchAttempt != null &&
        now.difference(_lastFetchAttempt!) < minRefreshInterval) {
      return loadCached(instituteId: instituteId);
    }
    _lastFetchAttempt = now;

    final dismissed = await loadDismissedIds(instituteId);
    final readIds = await loadReadIds(instituteId);
    final resp = await _apiClient.fetchPublicAppConfig(instituteId: instituteId);

    // Offline / unavailable / malformed response: never treat failure as maintenanceMode = true.
    if (resp == null || resp['success'] != true || resp['config'] is! Map) {
      final cached = await loadCached(instituteId: instituteId);
      return AppRuntimeConfigState(
        config: cached.config.copyWith(
          maintenanceMode: cached.config.fromCache ? cached.config.maintenanceMode : false,
        ),
        announcements: cached.announcements,
        dismissedAnnouncementIds: dismissed,
        readAnnouncementIds: readIds,
      );
    }

    final cfg = AppConfigData.fromJson(
      Map<String, dynamic>.from(resp['config'] as Map),
      fromCache: false,
      fetchedAtOverride: now,
    );
    final anns = _parseAndDeduplicateAnnouncements(resp['announcements']);

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _cacheKey(instituteId),
        AppRuntimeConfigState.encodeCachePayload(cfg, anns),
      );
    } catch (e) {
      AppLogger.info('AppConfigService cache write notice: $e');
    }

    return AppRuntimeConfigState(
      config: cfg,
      announcements: anns,
      dismissedAnnouncementIds: dismissed,
      readAnnouncementIds: readIds,
    );
  }
}

