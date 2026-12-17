import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../core/config/app_config_model.dart';
import '../../../core/config/app_config_provider.dart';
import '../../../core/config/app_config_service.dart';
import '../../../providers/app_state_provider.dart';
import '../../../theme/app_theme.dart';

/// Clean, compact About & Updates page driven strictly by Admin App Configuration.
class AboutAppScreen extends ConsumerStatefulWidget {
  const AboutAppScreen({super.key});

  @override
  ConsumerState<AboutAppScreen> createState() => _AboutAppScreenState();
}

class _AboutAppScreenState extends ConsumerState<AboutAppScreen> {
  bool _checking = false;
  String? _statusMessage;
  bool? _hasUpdateAfterCheck;

  Future<void> _checkForUpdates() async {
    if (_checking) return;
    setState(() {
      _checking = true;
      _statusMessage = null;
    });

    final instId = ref.read(appStateProvider).instituteId;
    await ref.read(appConfigProvider.notifier).refresh(
          instituteId: instId.isNotEmpty ? instId : null,
          forceRefresh: true,
        );

    if (!mounted) return;
    final cfg = ref.read(appConfigProvider).config;
    const installed = AppConfigService.installedAppVersion;
    final cmp = compareSemver(installed, cfg.latestRecommendedAppVersion);
    final updateAvailable = cmp != null && cmp < 0;

    setState(() {
      _checking = false;
      _hasUpdateAfterCheck = updateAvailable;
      _statusMessage = updateAvailable
          ? 'Update available: v${cfg.latestRecommendedAppVersion}'
          : 'Up to date (v$installed)';
    });
  }

  Future<void> _launchDownloadUrl(String rawUrl) async {
    final uri = Uri.tryParse(rawUrl);
    if (uri == null) return;
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } else if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Unable to open download link.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final cfg = ref.watch(appConfigProvider).config;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surfaceColor = isDark ? AppColors.darkSurface : AppColors.lightSurface;
    final borderColor = isDark ? AppColors.darkBorder : AppColors.lightBorder;
    final textPrimary = isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary;
    final textSecondary = isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary;

    const installed = AppConfigService.installedAppVersion;
    final cmpLatest = compareSemver(installed, cfg.latestRecommendedAppVersion);
    final updateAvailable = _hasUpdateAfterCheck ?? (cmpLatest != null && cmpLatest < 0);
    final hasValidUrl = cfg.helpUrl.isNotEmpty && isValidHttpUrl(cfg.helpUrl);
    final hasSupport = cfg.supportEmail.isNotEmpty ||
        cfg.supportPhone.isNotEmpty ||
        cfg.supportWhatsapp.isNotEmpty;

    return Scaffold(
      backgroundColor: isDark ? AppColors.darkBg : AppColors.lightBg,
      appBar: AppBar(title: const Text('About App')),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          16,
          16,
          16,
          24 + MediaQuery.paddingOf(context).bottom,
        ),
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: surfaceColor,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: borderColor),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(10),
                        color: Colors.transparent,
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: Image.asset(
                          'assets/images/app_logo.png',
                          width: 44,
                          height: 44,
                          fit: BoxFit.contain,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'RyuBreed Academia',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              color: textPrimary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            updateAvailable ? 'Update Available' : 'Up to Date',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: updateAvailable ? AppColors.warning : AppColors.success,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const Divider(height: 22),
                _InfoRow(label: 'Installed Version', value: installed, textPrimary: textPrimary, textSecondary: textSecondary),
                _InfoRow(label: 'Latest Version', value: cfg.latestRecommendedAppVersion, textPrimary: textPrimary, textSecondary: textSecondary),
                _InfoRow(label: 'Minimum Supported', value: cfg.minimumSupportedAppVersion, textPrimary: textPrimary, textSecondary: textSecondary),
                if (_statusMessage != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    _statusMessage!,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: updateAvailable ? AppColors.warning : AppColors.success,
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    FilledButton(
                      onPressed: _checking ? null : _checkForUpdates,
                      child: Text(_checking ? 'Checking...' : 'Check for Updates'),
                    ),
                    if (hasValidUrl)
                      OutlinedButton(
                        onPressed: () => _launchDownloadUrl(cfg.helpUrl),
                        child: Text(updateAvailable ? 'Download Update' : 'Download App'),
                      ),
                  ],
                ),
              ],
            ),
          ),
          if (hasSupport) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: surfaceColor,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: borderColor),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Support',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: textPrimary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (cfg.supportEmail.isNotEmpty)
                    _InfoRow(label: 'Email', value: cfg.supportEmail, textPrimary: textPrimary, textSecondary: textSecondary),
                  if (cfg.supportPhone.isNotEmpty)
                    _InfoRow(label: 'Phone', value: cfg.supportPhone, textPrimary: textPrimary, textSecondary: textSecondary),
                  if (cfg.supportWhatsapp.isNotEmpty)
                    _InfoRow(label: 'WhatsApp', value: cfg.supportWhatsapp, textPrimary: textPrimary, textSecondary: textSecondary),
                ],
              ),
            ),
          ],
          if (cfg.maintenanceMode && cfg.maintenanceMessage.isNotEmpty) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: surfaceColor,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: borderColor),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Notice',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: AppColors.warning,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    cfg.maintenanceMessage,
                    style: TextStyle(fontSize: 13, color: textPrimary),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  final String label;
  final String value;
  final Color textPrimary;
  final Color textSecondary;

  const _InfoRow({
    required this.label,
    required this.value,
    required this.textPrimary,
    required this.textSecondary,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 135,
            child: Text(
              label,
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: textSecondary),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: textPrimary),
            ),
          ),
        ],
      ),
    );
  }
}
