import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/config/app_config_model.dart';
import '../../../core/config/app_config_provider.dart';
import '../../../core/ui/empty_view.dart';
import '../../../providers/app_state_provider.dart';
import '../../../theme/app_theme.dart';
import '../../../routes/app_routes.dart';

/// Clean Material 3 Notifications Screen.
/// Displays app announcements from AppConfig/Worker with title, message,
/// timestamp, priority/type badge, and a clean empty state.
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
    // Show all active announcements for this institute in the Notification Center
    // (even if dismissed from the home top banner).
    final visibleAnnouncements = runtimeCfg.announcements
        .where((a) => a.isActiveForInstitute(instituteId))
        .toList();

    void refreshAction() => ref.read(appConfigProvider.notifier).refresh(
          instituteId: instituteId,
          forceRefresh: true,
        );

    return Scaffold(
      backgroundColor: isDark ? AppColors.darkBg : AppColors.lightBg,
      appBar: AppBar(
        title: const Text('Notifications'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          tooltip: 'Back',
          onPressed: () => context.canPop() ? context.pop() : context.go(AppRoutes.dashboard),
        ),
        actions: const [],
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          refreshAction();
        },
        child: _buildBody(visibleAnnouncements, isDark, textPrimary, textSecondary, refreshAction),
      ),
    );
  }

  Widget _buildBody(
    List<AppAnnouncement> announcements,
    bool isDark,
    Color textPrimary,
    Color textSecondary,
    VoidCallback refreshAction,
  ) {
    if (announcements.isEmpty) {
      return EmptyView(
        icon: Icons.notifications_outlined,
        title: 'No Notifications',
        subtitle:
            'You have no new announcements at this time. Check back later for updates.',
        actionLabel: 'Refresh',
        onAction: refreshAction,
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: announcements.length,
      itemBuilder: (context, index) {
        final ann = announcements[index];
        final typeDisplay = _typeToString(ann.type);
        final priorityColor = _priorityColor(ann.priority, isDark);
        final badgeBgColor = _badgeBackgroundColor(ann.priority, isDark);

        // Format timestamp
        final formattedDate = _formatDate(ann.startsAt ?? ann.endsAt ?? DateTime.now());

        return _NotificationCard(
          title: ann.title,
          message: ann.message,
          timestamp: formattedDate,
          priority: ann.priority,
          type: typeDisplay,
          priorityColor: priorityColor,
          badgeBgColor: badgeBgColor,
          isUrgent: ann.priority == 'high',
        );
      },
    );
  }

  String _typeToString(String type) {
    switch (type) {
      case 'announcement':
        return 'Announcement';
      case 'maintenance':
        return 'Maintenance';
      case 'subscription_reminder':
        return 'Subscription Reminder';
      default:
        return type;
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

  const _NotificationCard({
    required this.title,
    required this.message,
    required this.timestamp,
    required this.priority,
    required this.type,
    required this.priorityColor,
    required this.badgeBgColor,
    required this.isUrgent,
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
          color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
          width: 1.0,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header with priority badge and type tag
            Row(
              children: [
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
                    style: TextStyle(
                      fontSize: 9,
                      fontWeight: FontWeight.w600,
                      color: isDark ? AppColors.accent : AppColors.accent,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),

            // Title
            Text(
              title,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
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
              maxLines: 2,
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
    );
  }
}