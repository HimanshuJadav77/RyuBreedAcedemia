import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'app_config_model.dart';
import 'app_config_service.dart';

class AppConfigNotifier extends StateNotifier<AppRuntimeConfigState> {
  final AppConfigService _service;

  AppConfigNotifier({AppConfigService? service})
      : _service = service ?? AppConfigService(),
        super(AppRuntimeConfigState.initial());

  Future<void> loadCached({String? instituteId}) async {
    final cached = await _service.loadCached(instituteId: instituteId);
    state = cached;
  }

  Future<void> refresh({String? instituteId, bool forceRefresh = false}) async {
    final next = await _service.fetchAndCache(
      instituteId: instituteId,
      forceRefresh: forceRefresh,
    );
    state = next;
  }

  Future<void> dismissAnnouncement(String? instituteId, String announcementId) async {
    await _service.dismissAnnouncement(instituteId, announcementId);
    final nextDismissed = Set<String>.from(state.dismissedAnnouncementIds)..add(announcementId);
    state = AppRuntimeConfigState(
      config: state.config,
      announcements: state.announcements,
      dismissedAnnouncementIds: nextDismissed,
      readAnnouncementIds: state.readAnnouncementIds,
      isLoading: false,
    );
  }

  Future<void> clearAllAnnouncements(String? instituteId, Iterable<String> announcementIds) async {
    final ids = announcementIds.where((id) => id.isNotEmpty).toList();
    if (ids.isEmpty) return;
    await _service.dismissAllAnnouncements(instituteId, ids);
    final nextDismissed = Set<String>.from(state.dismissedAnnouncementIds)..addAll(ids);
    state = AppRuntimeConfigState(
      config: state.config,
      announcements: state.announcements,
      dismissedAnnouncementIds: nextDismissed,
      readAnnouncementIds: state.readAnnouncementIds,
      isLoading: false,
    );
  }

  Future<void> markAnnouncementAsRead(String? instituteId, String announcementId) async {
    if (announcementId.isEmpty || state.readAnnouncementIds.contains(announcementId)) return;
    await _service.markAnnouncementAsRead(instituteId, announcementId);
    final nextRead = Set<String>.from(state.readAnnouncementIds)..add(announcementId);
    state = AppRuntimeConfigState(
      config: state.config,
      announcements: state.announcements,
      dismissedAnnouncementIds: state.dismissedAnnouncementIds,
      readAnnouncementIds: nextRead,
      isLoading: false,
    );
  }

  Future<void> markAllAnnouncementsAsRead(String? instituteId, Iterable<String> announcementIds) async {
    final ids = announcementIds.where((id) => id.isNotEmpty).toList();
    if (ids.isEmpty) return;
    await _service.markAllAnnouncementsAsRead(instituteId, ids);
    final nextRead = Set<String>.from(state.readAnnouncementIds)..addAll(ids);
    state = AppRuntimeConfigState(
      config: state.config,
      announcements: state.announcements,
      dismissedAnnouncementIds: state.dismissedAnnouncementIds,
      readAnnouncementIds: nextRead,
      isLoading: false,
    );
  }
}

final appConfigProvider =
    StateNotifierProvider<AppConfigNotifier, AppRuntimeConfigState>((ref) {
  return AppConfigNotifier();
});

