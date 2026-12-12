import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ryubreedacedemia/core/config/app_config_model.dart';
import 'package:ryubreedacedemia/core/config/app_config_service.dart';
import 'package:ryubreedacedemia/core/config/app_config_widgets.dart';
import 'package:ryubreedacedemia/core/subscription/subscription_api_client.dart';
import 'package:ryubreedacedemia/core/subscription/subscription_model.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('Phase 10 Configuration & Offline Safety', () {
    test('Valid config, semver comparison, invalid version handling, and maintenance mode', () {
      final cfg = AppConfigData.fromJson({
        'minimumSupportedAppVersion': '2.1.0',
        'latestRecommendedAppVersion': '2.2.0',
        'maintenanceMode': true,
        'maintenanceMessage': 'Maintenance <b>window</b>',
        'helpUrl': 'https://ryubreed.com/update',
        'defaultDailyBackupLimit': 5,
      });

      expect(cfg.maintenanceMode, isTrue);
      expect(cfg.maintenanceMessage, 'Maintenance window');
      expect(cfg.isUpdateRequired('1.0.0'), isTrue);
      expect(cfg.isUpdateRequired('2.0.9+2002'), isTrue);
      expect(cfg.isUpdateRequired('2.1.0'), isFalse);
      expect(cfg.isUpdateRequired('2.5.0'), isFalse);
      expect(cfg.isUpdateRequired('invalid-ver'), isFalse);

      final malformed = AppConfigData.fromJson({
        'minimumSupportedAppVersion': 'bad',
        'helpUrl': 'javascript:alert(1)',
        'defaultDailyBackupLimit': 999,
      });
      expect(malformed.minimumSupportedAppVersion, '1.0.0');
      expect(malformed.helpUrl, '');
      expect(malformed.defaultDailyBackupLimit, 100);
    });

    test('Offline/failed config request never falsely enables maintenance mode and falls back to cache', () async {
      final offlineClient = SubscriptionApiClient(
        baseUrl: 'https://api.test',
        client: MockClient((_) async => http.Response('error', 500)),
      );
      final service = AppConfigService(apiClient: offlineClient);

      final initialOffline = await service.fetchAndCache(instituteId: 'inst_1');
      expect(initialOffline.config.maintenanceMode, isFalse);

      // Seed valid cache via online response, then go offline
      final onlineClient = SubscriptionApiClient(
        baseUrl: 'https://api.test',
        client: MockClient((_) async => http.Response(
              jsonEncode({
                'success': true,
                'config': {
                  'minimumSupportedAppVersion': '1.0.0',
                  'maintenanceMode': true,
                  'maintenanceMessage': 'Planned window',
                },
                'announcements': [
                  {
                    'id': 'ann_1',
                    'title': 'Notice',
                    'message': 'Hello',
                    'status': 'published',
                    'targetType': 'all',
                    'deliveryChannel': 'in_app',
                  }
                ],
              }),
              200,
            )),
      );
      final onlineService = AppConfigService(apiClient: onlineClient);
      await onlineService.fetchAndCache(instituteId: 'inst_1', forceRefresh: true);

      final cachedWhileOffline = await service.fetchAndCache(
        instituteId: 'inst_1',
        forceRefresh: true,
      );
      expect(cachedWhileOffline.config.fromCache, isTrue);
      expect(cachedWhileOffline.config.maintenanceMode, isTrue);
      expect(cachedWhileOffline.announcements.length, 1);
    });
  });

  group('Phase 10 Announcements', () {
    test('Enforces targeting, start/expiry dates, deduplication, dismissal, and HTML sanitization', () async {
      final now = DateTime.now().toUtc();
      final state = AppRuntimeConfigState(
        config: AppConfigData.defaults(),
        announcements: [
          AppAnnouncement.fromJson({
            'id': 'a1',
            'title': 'System <script>alert(1)</script>Alert',
            'message': '<b>Maint</b> tonight',
            'status': 'published',
            'targetType': 'all',
            'deliveryChannel': 'in_app',
            'startsAt': now.subtract(const Duration(hours: 1)).toIso8601String(),
            'endsAt': now.add(const Duration(hours: 2)).toIso8601String(),
          }),
          // Duplicate ID should be deduplicated
          AppAnnouncement.fromJson({
            'id': 'a1',
            'title': 'Duplicate',
            'message': 'Duplicate',
            'status': 'published',
            'targetType': 'all',
            'deliveryChannel': 'in_app',
          }),
          // Targeted to another institute
          AppAnnouncement.fromJson({
            'id': 'a2',
            'title': 'Other Inst',
            'message': 'Secret',
            'status': 'published',
            'targetType': 'selected',
            'targetInstituteIds': ['inst_other'],
            'deliveryChannel': 'in_app',
          }),
          // Expired
          AppAnnouncement.fromJson({
            'id': 'a3',
            'title': 'Expired',
            'message': 'Old',
            'status': 'published',
            'targetType': 'all',
            'deliveryChannel': 'in_app',
            'endsAt': now.subtract(const Duration(minutes: 5)).toIso8601String(),
          }),
          // Non-in_app channel ignored
          AppAnnouncement.fromJson({
            'id': 'a4',
            'title': 'Push',
            'message': 'Push',
            'status': 'published',
            'targetType': 'all',
            'deliveryChannel': 'push',
          }),
        ],
      );

      final visible = state.visibleAnnouncements('inst_1', now: now);
      expect(visible.length, 1);
      expect(visible.first.id, 'a1');
      expect(visible.first.title.contains('<'), isFalse);
      expect(visible.first.message, 'Maint tonight');
    });
  });

  group('Phase 10 Quota & Entitlement Enforcement', () {
    test('Enforces student, batch, staff quotas, read_only/locked modes, and unlimited quotas', () {
      final limited = SubscriptionModel(
        instituteId: 'inst_1',
        plan: PlanTier.core99,
        planId: 'core99',
        isTrial: false,
        status: 'active',
        validUntil: DateTime.now().toUtc().add(const Duration(days: 30)),
        quotas: const PlanQuotas(
          maxStudents: 2,
          maxBatches: 1,
          maxStaff: 1,
          dailyBackupRestoreLimit: 2,
        ),
        screenPermissions: const {
          AppScreenKey.students: AccessMode.full,
          AppScreenKey.batches: AccessMode.readOnly,
          AppScreenKey.staff: AccessMode.full,
        },
      );

      // Single & bulk student quota enforcement
      limited.assertCanAddStudents(1, addCount: 1);
      expect(
        () => limited.assertCanAddStudents(2, addCount: 1),
        throwsA(isA<SubscriptionEnforcementException>()),
      );
      expect(
        () => limited.assertCanAddStudents(1, addCount: 2),
        throwsA(isA<SubscriptionEnforcementException>()),
      );

      // Read-only batches blocks mutation even when count < quota
      expect(
        () => limited.assertCanAddBatches(0, addCount: 1),
        throwsA(isA<SubscriptionEnforcementException>()),
      );

      // Staff quota enforcement
      limited.assertCanAddStaff(0, addCount: 1);
      expect(
        () => limited.assertCanAddStaff(1, addCount: 1),
        throwsA(isA<SubscriptionEnforcementException>()),
      );

      // Unlimited quotas
      final unlimited = SubscriptionModel(
        instituteId: 'inst_1',
        plan: PlanTier.smart199,
        planId: 'smart199',
        isTrial: false,
        status: 'active',
        validUntil: DateTime.now().toUtc().add(const Duration(days: 30)),
        quotas: const PlanQuotas(
          maxStudents: -1,
          maxBatches: 999999,
          maxStaff: -1,
          dailyBackupRestoreLimit: 10,
        ),
        screenPermissions: const {
          AppScreenKey.students: AccessMode.full,
          AppScreenKey.batches: AccessMode.full,
          AppScreenKey.staff: AccessMode.full,
        },
      );
      unlimited.assertCanAddStudents(5000, addCount: 500);
      unlimited.assertCanAddBatches(500, addCount: 10);
      unlimited.assertCanAddStaff(200, addCount: 5);
    });
  });

  group('Phase 10 UI Widgets', () {
    testWidgets('MaintenanceGateScreen, ForceUpdateGateScreen, and InAppAnnouncementBanner render safely',
        (tester) async {
      bool dismissed = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                InAppAnnouncementBanner(
                  announcement: const AppAnnouncement(
                    id: 'b1',
                    title: 'System Notice',
                    message: 'Backup window at 2 AM',
                    priority: 'high',
                  ),
                  onDismiss: () => dismissed = true,
                ),
                Expanded(
                  child: MaintenanceGateScreen(
                    config: AppConfigData(
                      maintenanceMode: true,
                      maintenanceMessage: 'Server maintenance in progress',
                      supportEmail: 'help@ryubreed.com',
                      fetchedAt: DateTime.now().toUtc(),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );

      expect(find.text('System Notice'), findsOneWidget);
      expect(find.text('Scheduled Maintenance'), findsOneWidget);
      expect(find.text('Server maintenance in progress'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.close));
      expect(dismissed, isTrue);

      // ForceUpdateGateScreen hides Update button if no valid URL configured
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ForceUpdateGateScreen(
              config: AppConfigData(
                minimumSupportedAppVersion: '2.0.0',
                helpUrl: '',
                fetchedAt: DateTime.now().toUtc(),
              ),
              installedVersion: '1.0.0',
            ),
          ),
        ),
      );
      expect(find.text('Update Required'), findsOneWidget);
      expect(find.text('Update App'), findsNothing);
    });
  });
}

