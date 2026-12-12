import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../theme/app_theme.dart';
import 'app_config_model.dart';

class MaintenanceGateScreen extends StatelessWidget {
  final AppConfigData config;
  final VoidCallback? onRetry;
  final VoidCallback? onOpenAccountOrSubscription;

  const MaintenanceGateScreen({
    super.key,
    required this.config,
    this.onRetry,
    this.onOpenAccountOrSubscription,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textSecondary =
        isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary;
    final msg = config.maintenanceMessage.isNotEmpty
        ? config.maintenanceMessage
        : 'RyuBreed Academia is currently undergoing scheduled maintenance. Your local data remains safe.';

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Card(
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(
                color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.build_circle_outlined,
                    size: 48,
                    color: AppColors.accent,
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'Scheduled Maintenance',
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 10),
                  Text(
                    msg,
                    style: TextStyle(fontSize: 14, color: textSecondary, height: 1.45),
                    textAlign: TextAlign.center,
                  ),
                  if (config.supportEmail.isNotEmpty || config.supportPhone.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    Text(
                      [
                        if (config.supportEmail.isNotEmpty) 'Email: ${config.supportEmail}',
                        if (config.supportPhone.isNotEmpty) 'Phone: ${config.supportPhone}',
                      ].join(' • '),
                      style: TextStyle(fontSize: 12, color: textSecondary),
                      textAlign: TextAlign.center,
                    ),
                  ],
                  const SizedBox(height: 20),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    alignment: WrapAlignment.center,
                    children: [
                      if (onRetry != null)
                        ElevatedButton.icon(
                          onPressed: onRetry,
                          icon: const Icon(Icons.refresh, size: 18),
                          label: const Text('Check Status'),
                        ),
                      if (onOpenAccountOrSubscription != null)
                        OutlinedButton(
                          onPressed: onOpenAccountOrSubscription,
                          child: const Text('Subscription & Account'),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class ForceUpdateGateScreen extends StatelessWidget {
  final AppConfigData config;
  final String installedVersion;
  final VoidCallback? onOpenAccountOrSubscription;

  const ForceUpdateGateScreen({
    super.key,
    required this.config,
    required this.installedVersion,
    this.onOpenAccountOrSubscription,
  });

  Future<void> _launchUpdateUrl() async {
    if (!isValidHttpUrl(config.helpUrl)) return;
    final uri = Uri.parse(config.helpUrl);
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textSecondary =
        isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary;
    final hasUpdateUrl = isValidHttpUrl(config.helpUrl);

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Card(
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(
                color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.system_update_outlined,
                    size: 48,
                    color: AppColors.accent,
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'Update Required',
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'Installed version $installedVersion is below the minimum supported version (${config.minimumSupportedAppVersion}). Please update to continue.',
                    style: TextStyle(fontSize: 14, color: textSecondary, height: 1.45),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 20),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    alignment: WrapAlignment.center,
                    children: [
                      if (hasUpdateUrl)
                        ElevatedButton.icon(
                          onPressed: _launchUpdateUrl,
                          icon: const Icon(Icons.open_in_new, size: 18),
                          label: const Text('Update App'),
                        ),
                      if (onOpenAccountOrSubscription != null)
                        OutlinedButton(
                          onPressed: onOpenAccountOrSubscription,
                          child: const Text('Subscription & Account'),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class InAppAnnouncementBanner extends StatelessWidget {
  final AppAnnouncement announcement;
  final VoidCallback onDismiss;

  const InAppAnnouncementBanner({
    super.key,
    required this.announcement,
    required this.onDismiss,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isHigh = announcement.priority == 'high' || announcement.type == 'maintenance';
    final bgColor = isHigh
        ? (isDark ? const Color(0xFF3A1D1D) : const Color(0xFFFEE2E2))
        : (isDark ? const Color(0xFF1E293B) : const Color(0xFFE0F2FE));
    final fgColor = isHigh
        ? (isDark ? const Color(0xFFFCA5A5) : const Color(0xFF991B1B))
        : (isDark ? const Color(0xFF93C5FD) : const Color(0xFF075985));

    return Material(
      color: bgColor,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              isHigh ? Icons.campaign_outlined : Icons.info_outline,
              size: 18,
              color: fgColor,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    announcement.title,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: fgColor,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    announcement.message,
                    style: TextStyle(fontSize: 12, color: fgColor),
                  ),
                ],
              ),
            ),
            IconButton(
              icon: Icon(Icons.close, size: 16, color: fgColor),
              tooltip: 'Dismiss announcement',
              constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
              padding: EdgeInsets.zero,
              onPressed: onDismiss,
            ),
          ],
        ),
      ),
    );
  }
}

