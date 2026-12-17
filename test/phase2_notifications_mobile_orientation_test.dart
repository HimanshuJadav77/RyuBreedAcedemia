import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ryubreedacedemia/core/config/app_config_model.dart';
import 'package:ryubreedacedemia/core/config/app_config_provider.dart';
import 'package:ryubreedacedemia/core/config/app_config_service.dart';
import 'package:ryubreedacedemia/core/validation/validators.dart';
import 'package:ryubreedacedemia/database/sqlite_service.dart';
import 'package:ryubreedacedemia/features/notifications/presentation/notifications_screen.dart';
import 'package:ryubreedacedemia/features/staff/presentation/staff_form_sheet.dart';
import 'package:ryubreedacedemia/providers/app_state_provider.dart';
import 'package:ryubreedacedemia/providers/notifications_provider.dart';
import 'package:ryubreedacedemia/state/app_state.dart';

class _TestAppConfigNotifier extends AppConfigNotifier {
  _TestAppConfigNotifier(AppRuntimeConfigState initial)
      : super(service: AppConfigService()) {
    state = initial;
  }
}

class _TestAppState extends AppState {
  @override
  String get instituteId => 'inst-p2';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Database db;
  late SQLiteService dbService;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = await openDatabase(
      inMemoryDatabasePath,
      version: 1,
      singleInstance: false,
      onCreate: (d, v) async {
        await d.execute('PRAGMA foreign_keys = ON;');
      },
    );
    dbService = SQLiteService();
    dbService.activeInstituteId = 'inst-p2';
    dbService.setDatabaseForTesting(db);
    await dbService.createAllTablesForTesting(db);
    await dbService.ensureInstituteExists('inst-p2');
  });

  tearDown(() async {
    await db.close();
  });

  group('Phase 2: Notifications persistence, clear & badge sync', () {
    test('Notifications persist locally across container restarts and cleared items never reappear', () async {
      final notif1 = NotificationModel(
        id: 'notif-1',
        title: 'Fee Due',
        message: 'Monthly fee is due.',
        type: 'fee_reminder',
        target: 'all',
        createdAt: DateTime(2026, 12, 15, 10),
      );
      final notif2 = NotificationModel(
        id: 'notif-2',
        title: 'Holiday Notice',
        message: 'Institute closed tomorrow.',
        type: 'custom',
        target: 'all',
        createdAt: DateTime(2026, 12, 15, 11),
      );

      final container1 = ProviderContainer(
        overrides: [appStateProvider.overrideWith((ref) => _TestAppState())],
      );
      await container1.read(notificationsProvider.future);
      await container1.read(notificationsProvider.notifier).addNotification(notif1);
      await container1.read(notificationsProvider.notifier).addNotification(notif2);
      container1.dispose();

      // Simulate app restart with a fresh ProviderContainer
      final container2 = ProviderContainer(
        overrides: [appStateProvider.overrideWith((ref) => _TestAppState())],
      );
      final loaded = await container2.read(notificationsProvider.future);
      expect(loaded.map((e) => e.id).toList(), ['notif-2', 'notif-1']);

      // Mark notif-2 as read and clear notif-1
      await container2.read(notificationsProvider.notifier).markNotificationAsRead('notif-2');
      await container2.read(notificationsProvider.notifier).clearNotification('notif-1', instituteId: 'inst-p2');
      container2.dispose();

      // Verify cleared state persists across another restart and blocks Firestore sync resurrection
      expect(await NotificationsNotifier.isClearedLocally('inst-p2', 'notif-1'), isTrue);
      expect(await NotificationsNotifier.isClearedLocally('inst-p2', 'notif-2'), isFalse);

      // Even if a stale row with notif-1 were in SQLite, build() filters it out
      await SQLiteService().insert('Notifications', {
        'id': 'notif-1',
        'instituteId': 'inst-p2',
        'title': 'Fee Due',
        'message': 'Monthly fee is due.',
        'type': 'fee_reminder',
        'target': 'all',
        'scheduledAt': notif1.createdAt.millisecondsSinceEpoch,
        'isRead': 0,
        'createdAt': notif1.createdAt.millisecondsSinceEpoch,
        'readBy': '{}',
        'syncStatus': 1,
        'lastModified': notif1.createdAt.millisecondsSinceEpoch,
      });

      final container3 = ProviderContainer(
        overrides: [appStateProvider.overrideWith((ref) => _TestAppState())],
      );
      final afterRestart = await container3.read(notificationsProvider.future);
      expect(afterRestart.map((e) => e.id).toList(), ['notif-2']);
      expect(afterRestart.first.isRead, isTrue);
      container3.dispose();
    });

    test('AppConfigNotifier tracks read vs dismissed announcements for unread badge count', () async {
      final ann1 = AppAnnouncement(
        id: 'ann-1',
        title: 'Exam Schedule',
        message: 'Exams start Monday',
        type: 'announcement',
        priority: 'high',
        targetType: 'all',
        status: 'published',
        deliveryChannel: 'in_app',
      );
      final ann2 = AppAnnouncement(
        id: 'ann-2',
        title: 'Maintenance',
        message: 'Scheduled maintenance tonight',
        type: 'maintenance',
        priority: 'normal',
        targetType: 'all',
        status: 'published',
        deliveryChannel: 'in_app',
      );

      final notifier = _TestAppConfigNotifier(
        AppRuntimeConfigState(
          config: AppConfigData.defaults(),
          announcements: [ann1, ann2],
        ),
      );

      expect(notifier.state.unreadAnnouncementCount('inst-p2'), 2);
      await notifier.markAnnouncementAsRead('inst-p2', 'ann-1');
      expect(notifier.state.unreadAnnouncementCount('inst-p2'), 1);
      expect(notifier.state.visibleAnnouncements('inst-p2').length, 2);

      await notifier.clearAllAnnouncements('inst-p2', ['ann-1', 'ann-2']);
      expect(notifier.state.unreadAnnouncementCount('inst-p2'), 0);
      expect(notifier.state.visibleAnnouncements('inst-p2'), isEmpty);
    });

    testWidgets('NotificationsScreen supports mark-as-read and Clear All for both announcements and local notifications', (tester) async {
      final appState = _TestAppState();
      final ann = AppAnnouncement(
        id: 'ann-ui-1',
        title: 'System Update',
        message: 'New version available',
        type: 'announcement',
        priority: 'normal',
        targetType: 'all',
        status: 'published',
        deliveryChannel: 'in_app',
      );
      final localNotif = NotificationModel(
        id: 'local-ui-1',
        title: 'Fee Alert',
        message: 'Student fee recorded',
        type: 'fee_reminder',
        target: 'all',
        createdAt: DateTime(2026, 12, 15, 12),
      );

      await tester.runAsync(() async {
        await SQLiteService().insert('Notifications', {
          'id': localNotif.id,
          'instituteId': 'inst-p2',
          'title': localNotif.title,
          'message': localNotif.message,
          'type': localNotif.type,
          'target': localNotif.target,
          'scheduledAt': localNotif.createdAt.millisecondsSinceEpoch,
          'isRead': 0,
          'createdAt': localNotif.createdAt.millisecondsSinceEpoch,
          'readBy': '{}',
          'syncStatus': 1,
          'lastModified': localNotif.createdAt.millisecondsSinceEpoch,
        });
      });

      late _TestAppConfigNotifier cfgNotifier;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appStateProvider.overrideWith((ref) => appState),
            appConfigProvider.overrideWith((ref) {
              cfgNotifier = _TestAppConfigNotifier(
                AppRuntimeConfigState(
                  config: AppConfigData.defaults(),
                  announcements: [ann],
                ),
              );
              return cfgNotifier;
            }),
          ],
          child: const MaterialApp(
            home: NotificationsScreen(),
          ),
        ),
      );
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();

      expect(find.text('System Update'), findsOneWidget);
      expect(find.text('Fee Alert'), findsOneWidget);
      expect(find.text('Clear All'), findsOneWidget);

      // Tap Fee Alert card to mark it as read
      await tester.tap(find.text('Fee Alert'));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
      expect(cfgNotifier.state.unreadAnnouncementCount('inst-p2'), 1);

      // Tap Clear All
      await tester.tap(find.text('Clear All'));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
      await tester.pumpAndSettle();

      expect(find.text('No Notifications'), findsOneWidget);
      expect(cfgNotifier.state.unreadAnnouncementCount('inst-p2'), 0);
      final cleared = await tester.runAsync(
        () => NotificationsNotifier.isClearedLocally('inst-p2', 'local-ui-1'),
      );
      expect(cleared, isTrue);
      // Dispose widget tree cleanly before tearDown closes SQLite db
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    });

    testWidgets('NotificationsScreen deduplicates announcement delivered via both AppConfig and FCM', (tester) async {
      final appState = _TestAppState();
      final ann = AppAnnouncement(
        id: 'ann-both-1',
        title: 'Dual Channel Notice',
        message: 'Sent via both in-app and FCM',
        type: 'announcement',
        priority: 'high',
        targetType: 'all',
        status: 'published',
        deliveryChannel: 'both',
      );

      await tester.runAsync(() async {
        await SQLiteService().insert('Notifications', {
          'id': 'ann-both-1',
          'instituteId': 'inst-p2',
          'title': 'Dual Channel Notice',
          'message': 'Sent via both in-app and FCM',
          'type': 'announcement',
          'target': 'all',
          'scheduledAt': DateTime(2026, 12, 16, 10).millisecondsSinceEpoch,
          'isRead': 0,
          'createdAt': DateTime(2026, 12, 16, 10).millisecondsSinceEpoch,
          'readBy': '{}',
          'syncStatus': 1,
          'lastModified': DateTime(2026, 12, 16, 10).millisecondsSinceEpoch,
        });
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appStateProvider.overrideWith((ref) => appState),
            appConfigProvider.overrideWith(
              (ref) => _TestAppConfigNotifier(
                AppRuntimeConfigState(
                  config: AppConfigData.defaults(),
                  announcements: [ann],
                ),
              ),
            ),
          ],
          child: const MaterialApp(
            home: NotificationsScreen(),
          ),
        ),
      );
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();

      // Should appear strictly once despite existing in both stores
      expect(find.text('Dual Channel Notice'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    });
  });

  group('Phase 2: Mobile validation & Portrait orientation', () {
    test('Validators.indianMobile strictly requires exact 10 digits', () {
      expect(Validators.indianMobile('9876543210', isRequired: true), isNull);
      expect(Validators.indianMobile('987654321', isRequired: true), contains('10-digit'));
      expect(Validators.indianMobile('98765432101', isRequired: true), contains('10-digit'));
      expect(Validators.indianMobile('98765abc10', isRequired: true), contains('10-digit'));
      expect(Validators.indianMobile('', isRequired: true), contains('required'));
      expect(Validators.indianMobile('', isRequired: false), isNull);
    });

    testWidgets('StaffFormSheet rejects non-10-digit mobile numbers', (tester) async {
      tester.view.physicalSize = const Size(800, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final appState = _TestAppState();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [appStateProvider.overrideWith((ref) => appState)],
          child: const MaterialApp(
            home: Scaffold(body: StaffFormSheet()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Enter valid name, short 9-digit phone, and submit
      final fields = find.byType(TextFormField);
      await tester.enterText(fields.at(0), 'Test Teacher');
      await tester.enterText(fields.at(1), '987654321');
      await tester.ensureVisible(find.text('Enroll Staff'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Enroll Staff'));
      await tester.pumpAndSettle();

      expect(find.textContaining('10-digit'), findsOneWidget);
    });

    test('App is locked to Portrait orientation in main.dart, AndroidManifest.xml, and Info.plist', () {
      final mainContent = File('lib/main.dart').readAsStringSync();
      expect(mainContent, contains('DeviceOrientation.portraitUp'));
      expect(mainContent, isNot(contains('DeviceOrientation.landscapeLeft')));
      expect(mainContent, isNot(contains('DeviceOrientation.landscapeRight')));

      final manifestContent = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
      expect(manifestContent, contains('android:screenOrientation="portrait"'));

      final plistContent = File('ios/Runner/Info.plist').readAsStringSync();
      expect(plistContent, contains('UIInterfaceOrientationPortrait'));
      expect(plistContent, isNot(contains('UIInterfaceOrientationLandscapeLeft')));
      expect(plistContent, isNot(contains('UIInterfaceOrientationLandscapeRight')));
    });
  });
}

