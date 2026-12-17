import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/config/app_config_provider.dart';
import '../../../core/ui/empty_view.dart';
import '../../../providers/app_state_provider.dart';
import '../../../providers/notifications_provider.dart';
import '../../../theme/app_theme.dart';
import '../../../routes/app_routes.dart';

class _NotificationDisplayItem {
  final String id;
  final String title;
  final String message;
  final String priority;
  final String type;
  final DateTime timestamp;
  final bool isRead;
  final bool isAnnouncement;

  const _NotificationDisplayItem({
    required this.id,
    required this.title,
    required this.message,
    required this.priority,
    required this.type,
    required this.timestamp,
    required this.isRead,
    required this.isAnnouncement,
  });
}

/// Clean Material 3 Notifications Screen.
/// Displays both app announcements from AppConfig/Worker and local/Firestore/FCM
/// notifications with read/clear actions persisted locally.
class NotificationsScreen extends ConsumerWidget {
  const NotificationsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textPrimary = isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary;
    final textSecondary = isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary;

    final appState = ref.watch(appStateProvider);
    final instituteId = appState.instituteId.isNotEmpty ? appState.instituteId : null;
    final runtimeCfg = ref.watch(appConfigProvider);
    final localNotificationsAsync = ref.watch(notificationsProvider);
    final localNotifications = localNotificationsAsync.valueOrNull ?? const [];

    final visibleAnnouncements = runtimeCfg.visibleAnnouncements(instituteId);
    final localById = {for (final n in localNotifications) n.id: n};
    final visibleAnnIds = <String>{};
    final items = <_NotificationDisplayItem>[
      ...visibleAnnouncements.map((a) {
        visibleAnnIds.add(a.id);
        final localMatch = localById[a.id];
        return _NotificationDisplayItem(
          id: a.id,
          title: a.title,
          message: a.message,
          priority: a.priority,
          type: _typeToString(a.type),
          timestamp: a.startsAt ?? localMatch?.createdAt ?? a.endsAt ?? DateTime.now(),
          isRead: runtimeCfg.readAnnouncementIds.contains(a.id) || (localMatch?.isRead ?? false),
          isAnnouncement: true,
        );
      }),
      ...localNotifications
          .where((n) => !visibleAnnIds.contains(n.id))
          .map(
            (n) => _NotificationDisplayItem(
              id: n.id,
              title: n.title,
              message: n.message,
              priority: n.type == 'absence_alert' || n.type == 'fee_reminder' ? 'high' : 'normal',
              type: _typeToString(n.type),
              timestamp: n.createdAt,
              isRead: n.isRead,
              isAnnouncement: false,
            ),
          ),
    ]..sort((a, b) => b.timestamp.compareTo(a.timestamp));

    final hasUnread = items.any((item) => !item.isRead);

    Future<void> refreshAction() async {
      await ref.read(appConfigProvider.notifier).refresh(
            instituteId: instituteId,
            forceRefresh: true,
          );
      await ref.read(notificationsProvider.notifier).refresh();
    }

    Future<void> clearAllAction() async {
      if (visibleAnnouncements.isNotEmpty) {
        await ref.read(appConfigProvider.notifier).clearAllAnnouncements(
              instituteId,
              visibleAnnouncements.map((a) => a.id),
            );
      }
      if (localNotifications.isNotEmpty) {
        await ref.read(notificationsProvider.notifier).clearAllNotifications(
              localNotifications.map((n) => n.id),
              instituteId: instituteId,
            );
      }
    }

    Future<void> markAllReadAction() async {
      final unreadAnnIds = visibleAnnouncements
          .where((a) => !runtimeCfg.readAnnouncementIds.contains(a.id))
          .map((a) => a.id)
          .toList();
      if (unreadAnnIds.isNotEmpty) {
        await ref
            .read(appConfigProvider.notifier)
            .markAllAnnouncementsAsRead(instituteId, unreadAnnIds);
      }
      await ref.read(notificationsProvider.notifier).markAllAsRead();
    }

    void dismissSingleAction(_NotificationDisplayItem item) {
      if (item.isAnnouncement) {
        ref.read(appConfigProvider.notifier).dismissAnnouncement(instituteId, item.id);
        if (localById.containsKey(item.id)) {
          ref.read(notificationsProvider.notifier).clearNotification(item.id, instituteId: instituteId);
        }
      } else {
        ref
            .read(notificationsProvider.notifier)
            .clearNotification(item.id, instituteId: instituteId);
      }
    }

    void markSingleReadAction(_NotificationDisplayItem item) {
      if (item.isRead) return;
      if (item.isAnnouncement) {
        ref.read(appConfigProvider.notifier).markAnnouncementAsRead(instituteId, item.id);
        if (localById.containsKey(item.id)) {
          ref.read(notificationsProvider.notifier).markNotificationAsRead(item.id);
        }
      } else {
        ref.read(notificationsProvider.notifier).markNotificationAsRead(item.id);
      }
    }

    return Scaffold(
      backgroundColor: isDark ? AppColors.darkBg : AppColors.lightBg,
      appBar: AppBar(
        title: const Text('Notifications'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          tooltip: 'Back',
          onPressed: () => context.canPop() ? context.pop() : context.go(AppRoutes.dashboard),
        ),
        actions: [
          if (hasUnread)
            IconButton(
              onPressed: markAllReadAction,
              icon: const Icon(Icons.done_all_rounded, size: 20),
              tooltip: 'Mark all as read',
            ),
          if (items.isNotEmpty)
            TextButton.icon(
              onPressed: clearAllAction,
              icon: const Icon(Icons.clear_all_rounded, size: 18),
              label: const Text('Clear All'),
            ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: refreshAction,
        child: _buildBody(
          items,
          isDark,
          textPrimary,
          textSecondary,
          refreshAction,
          dismissSingleAction,
          markSingleReadAction,
        ),
      ),
    );
  }

  Widget _buildBody(
    List<_NotificationDisplayItem> items,
    bool isDark,
    Color textPrimary,
    Color textSecondary,
    VoidCallback refreshAction,
    ValueChanged<_NotificationDisplayItem> onDismiss,
    ValueChanged<_NotificationDisplayItem> onTap,
  ) {
    if (items.isEmpty) {
      return EmptyView(
        icon: Icons.notifications_outlined,
        title: 'No Notifications',
        subtitle:
            'You have no new announcements at this time. Check back later for updates.',
        actionLabel: 'Refresh',
        actionIcon: Icons.refresh_rounded,
        onAction: refreshAction,
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: items.length,
      itemBuilder: (context, index) {
        final item = items[index];
        final priorityColor = _priorityColor(item.priority, isDark);
        final badgeBgColor = _badgeBackgroundColor(item.priority, isDark);
        final formattedDate = _formatDate(item.timestamp);

        return _NotificationCard(
          title: item.title,
          message: item.message,
          timestamp: formattedDate,
          priority: item.priority,
          type: item.type,
          priorityColor: priorityColor,
          badgeBgColor: badgeBgColor,
          isUrgent: item.priority == 'high',
          isRead: item.isRead,
          onTap: () => onTap(item),
          onDismiss: () => onDismiss(item),
        );
      },
    );
  }

  static String _typeToString(String type) {
    switch (type) {
      case 'announcement':
        return 'Announcement';
      case 'maintenance':
        return 'Maintenance';
      case 'subscription_reminder':
        return 'Subscription Reminder';
      case 'fee_reminder':
        return 'Fee Reminder';
      case 'absence_alert':
        return 'Absence Alert';
      case 'homework_reminder':
        return 'Homework';
      case 'test_notification':
        return 'Test Alert';
      case 'custom':
        return 'Alert';
      default:
        return type.isEmpty ? 'Notification' : type;
    }
  }

  Color _priorityColor(String priority, bool isDark) {
    final isLight = !isDark;
    switch (priority) {
      case 'high':
        return isLight ? AppColors.error : AppColors.error;
      case 'normal':
        return isLight ? AppColors.accent : AppColors.accent;
      case 'low':
        return isLight ? AppColors.lightTextSecondary : AppColors.darkTextSecondary;
      default:
        return isLight ? AppColors.lightTextSecondary : AppColors.darkTextSecondary;
    }
  }

  Color _badgeBackgroundColor(String priority, bool isDark) {
    final isLight = !isDark;
    switch (priority) {
      case 'high':
        return isLight ? AppColors.error.withValues(alpha: 0.1) : AppColors.error.withValues(alpha: 0.12);
      case 'normal':
        return isLight ? AppColors.accent.withValues(alpha: 0.08) : AppColors.accent.withValues(alpha: 0.1);
      case 'low':
        return isLight ? AppColors.lightTextSecondary.withValues(alpha: 0.1) : AppColors.darkTextSecondary.withValues(alpha: 0.1);
      default:
        return isLight ? AppColors.lightTextSecondary.withValues(alpha: 0.1) : AppColors.darkTextSecondary.withValues(alpha: 0.1);
    }
  }

  String _formatDate(DateTime? date) {
    if (date == null) return '';
    final now = DateTime.now();
    final difference = now.difference(date);
    if (difference.inDays > 7) {
      return '${date.day}/${date.month}/${date.year}';
    } else if (difference.inDays > 0) {
      return '${difference.inDays}d ago';
    } else if (difference.inHours > 0) {
      return '${difference.inHours}h ago';
    } else if (difference.inMinutes > 0) {
      return '${difference.inMinutes}m ago';
    } else {
      return 'just now';
    }
  }
}

/// Card widget for a single notification.
class _NotificationCard extends StatelessWidget {
  final String title;
  final String message;
  final String timestamp;
  final String priority;
  final String type;
  final Color priorityColor;
  final Color badgeBgColor;
  final bool isUrgent;
  final bool isRead;
  final VoidCallback? onTap;
  final VoidCallback? onDismiss;

  const _NotificationCard({
    required this.title,
    required this.message,
    required this.timestamp,
    required this.priority,
    required this.type,
    required this.priorityColor,
    required this.badgeBgColor,
    required this.isUrgent,
    required this.isRead,
    this.onTap,
    this.onDismiss,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textPrimary = isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary;
    final textSecondary = isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary;

    return Card(
      color: isDark ? AppColors.darkSurface : Colors.white,
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: !isRead
              ? AppColors.accent.withValues(alpha: 0.45)
              : (isDark ? AppColors.darkBorder : AppColors.lightBorder),
          width: !isRead ? 1.4 : 1.0,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header with priority badge and type tag
              Row(
                children: [
                  if (!isRead) ...[
                    Container(
                      width: 8,
                      height: 8,
                      margin: const EdgeInsets.only(right: 8),
                      decoration: const BoxDecoration(
                        color: AppColors.accent,
                        shape: BoxShape.circle,
                      ),
                    ),
                  ],
                  // Priority badge
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: badgeBgColor,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      priority.toUpperCase(),
                      style: TextStyle(
                        fontSize: 9,
                        fontWeight: FontWeight.bold,
                        color: priorityColor,
                      ),
                    ),
                  ),
                  const Spacer(),
                  // Type tag
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: isDark ? AppColors.darkSurface : AppColors.lightSurface,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      type,
                      style: const TextStyle(
                        fontSize: 9,
                        fontWeight: FontWeight.w600,
                        color: AppColors.accent,
                      ),
                    ),
                  ),
                  if (onDismiss != null) ...[
                    const SizedBox(width: 4),
                    IconButton(
                      icon: Icon(Icons.close_rounded, size: 16, color: textSecondary),
                      tooltip: 'Clear notification',
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                      onPressed: onDismiss,
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 8),

              // Title
              Text(
                title,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: isRead ? FontWeight.w500 : FontWeight.w700,
                  color: textPrimary,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 4),

              // Message
              Text(
                message,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.4,
                  color: textSecondary,
                ),
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 8),

              // Timestamp
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: Text(
                  timestamp,
                  style: TextStyle(
                    fontSize: 10,
                    color: textSecondary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}