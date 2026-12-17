import 'dart:convert';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import '../core/security/app_logger.dart';
import '../database/sqlite_service.dart';
import '../firebase_options.dart';
import '../providers/notifications_provider.dart';
import '../sync/sync_manager.dart';

/// Entry point for FCM messages delivered while the app is in the background
/// or terminated. Notification payloads are displayed by the OS automatically;
/// data-only admin alerts are rendered locally so they still arrive as native
/// Android notifications.
@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  try {
    if (Firebase.apps.isEmpty) {
      await Firebase.initializeApp(
        options: DefaultFirebaseOptions.currentPlatform,
      );
    }
    AppLogger.info(
      'Background FCM message received: ${message.messageId ?? 'unknown'}',
    );
    if (message.notification != null) {
      await AppNotificationService.instance.persistRemoteMessage(message);
      return;
    }
    await AppNotificationService.instance.initialize(requestPermissions: false);
    await AppNotificationService.instance.persistRemoteMessage(message);
    await AppNotificationService.instance.showRemoteMessage(message);
  } catch (e) {
    AppLogger.warning('Background FCM notification notice', e);
  }
}

/// Displays admin FCM alerts as native notifications in the foreground and
/// for data-only background messages.
class AppNotificationService {
  AppNotificationService._();
  static final AppNotificationService instance = AppNotificationService._();

  static const String channelId = 'ryubreed_admin_alerts';
  static const String channelName = 'Admin Alerts';
  static const String channelDescription =
      'Important alerts from the RyuBreed administration team';

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  bool _initialized = false;

  Future<void> initialize({bool requestPermissions = true}) async {
    if (kIsWeb || _initialized) return;
    try {
      const darwinSettings = DarwinInitializationSettings(
        requestAlertPermission: false,
        requestBadgePermission: false,
        requestSoundPermission: false,
      );
      const settings = InitializationSettings(
        android: AndroidInitializationSettings('ic_notification'),
        iOS: darwinSettings,
        macOS: darwinSettings,
      );

      await _plugin.initialize(
        settings: settings,
        onDidReceiveNotificationResponse: (response) {
          AppLogger.info(
            'Notification tapped: ${response.payload ?? 'no payload'}',
          );
        },
      );

      final android = _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      await android?.createNotificationChannel(
        const AndroidNotificationChannel(
          channelId,
          channelName,
          description: channelDescription,
          importance: Importance.max,
          playSound: true,
        ),
      );
      await android?.createNotificationChannel(
        const AndroidNotificationChannel(
          'subscription_alerts',
          'Subscription & Admin Alerts',
          description: channelDescription,
          importance: Importance.max,
          playSound: true,
        ),
      );

      if (requestPermissions) {
        await android?.requestNotificationsPermission();
        await _plugin
            .resolvePlatformSpecificImplementation<
              IOSFlutterLocalNotificationsPlugin
            >()
            ?.requestPermissions(alert: true, badge: true, sound: true);
      }

      _initialized = true;
    } catch (e) {
      AppLogger.info('Local notification initialization notice: $e');
    }
  }

  Future<void> persistRemoteMessage(
    RemoteMessage message, {
    String? instituteId,
  }) async {
    if (kIsWeb) return;
    try {
      SQLiteService.ensureFactoryInitialized();
      final instId = (instituteId != null && instituteId.isNotEmpty)
          ? instituteId
          : (message.data['instituteId']?.toString().trim() ?? '');
      final resolvedInstId = instId.isNotEmpty ? instId : 'global';
      final title =
          message.notification?.title ??
          message.data['title']?.toString() ??
          message.data['subject']?.toString() ??
          'RyuBreed Admin Alert';
      final body =
          message.notification?.body ??
          message.data['body']?.toString() ??
          message.data['message']?.toString() ??
          message.data['text']?.toString() ??
          'You have a new notification from RyuBreed Academia.';
      final rawId = (message.data['announcementId'] ??
              message.data['id'] ??
              message.messageId ??
              '')
          .toString()
          .trim();
      final createdMs =
          message.sentTime?.millisecondsSinceEpoch ??
          DateTime.now().millisecondsSinceEpoch;
      final notifId = rawId.isNotEmpty
          ? rawId
          : 'fcm_${createdMs}_${title.hashCode}_${body.hashCode}';

      if (await NotificationsNotifier.isClearedLocally(
        resolvedInstId == 'global' ? null : resolvedInstId,
        notifId,
      )) {
        return;
      }

      final db = SQLiteService();
      final existing = await db.queryAll(
        'Notifications',
        where: 'id = ?',
        whereArgs: [notifId],
      );
      if (existing.isNotEmpty) return;

      await db.insert('Notifications', {
        'id': notifId,
        'instituteId': resolvedInstId,
        'title': title,
        'message': body,
        'type': (message.data['announcementType'] ??
                message.data['type'] ??
                'custom')
            .toString(),
        'target': message.data['target']?.toString() ?? 'all',
        'scheduledAt': createdMs,
        'isRead': 0,
        'createdAt': createdMs,
        'readBy': '{}',
        'syncStatus': 1,
        'lastModified': createdMs,
      });
      SyncManager().notifyTableChanged('Notifications');
    } catch (e) {
      AppLogger.info('Unable to persist FCM notification locally: $e');
    }
  }

  Future<void> showRemoteMessage(RemoteMessage message) async {
    if (kIsWeb) return;
    final title =
        message.notification?.title ??
        message.data['title']?.toString() ??
        message.data['subject']?.toString() ??
        'RyuBreed Admin Alert';
    final body =
        message.notification?.body ??
        message.data['body']?.toString() ??
        message.data['message']?.toString() ??
        message.data['text']?.toString() ??
        'You have a new notification from RyuBreed Academia.';
    final stableKey =
        (message.data['announcementId'] ?? message.data['id'])?.toString().trim();
    final notificationId = (stableKey != null && stableKey.isNotEmpty)
        ? (stableKey.hashCode & 0x7fffffff)
        : DateTime.now().millisecondsSinceEpoch.remainder(1 << 31);

    await initialize(requestPermissions: false);
    try {
      await _plugin.show(
        id: notificationId,
        title: title,
        body: body,
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails(
            channelId,
            channelName,
            channelDescription: channelDescription,
            importance: Importance.max,
            priority: Priority.high,
            icon: 'ic_notification',
            playSound: true,
            enableVibration: true,
            autoCancel: true,
            category: AndroidNotificationCategory.message,
          ),
          iOS: DarwinNotificationDetails(
            presentAlert: true,
            presentBadge: true,
            presentSound: true,
          ),
          macOS: DarwinNotificationDetails(
            presentAlert: true,
            presentBadge: true,
            presentSound: true,
          ),
        ),
        payload: jsonEncode(message.data),
      );
    } catch (e) {
      AppLogger.warning('Unable to display FCM notification', e);
    }
  }
}
