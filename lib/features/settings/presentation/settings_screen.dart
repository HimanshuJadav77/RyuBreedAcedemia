import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../providers/app_providers.dart';
import '../../../providers/app_state_provider.dart';
import '../../../state/app_state.dart';
import '../../../sync/sync_manager.dart';
import '../../../theme/app_theme.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../../../services/backup_service.dart';
import '../../../screens/pricing_tier_modal.dart';

/// Clean Material 3 Settings & Backups Screen.
/// Google Classroom simplicity:
/// - Institute profile & branding
/// - Subscription tier & license status
/// - AMOLED Pure-Black dark theme toggle
/// - Bidirectional cloud sync & offline database backup export
/// - Account sign out
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  bool _isSyncing = false;
  bool _isRestoringCloud = false;

  void _showEditProfileDialog(BuildContext context, AppState state) {
    final nameCtrl = TextEditingController(text: state.instituteName);
    final emailCtrl = TextEditingController(text: state.instituteEmail);
    final formKey = GlobalKey<FormState>();

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Edit Institute Profile'),
        content: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: nameCtrl,
                decoration: const InputDecoration(
                  labelText: 'Institute Name *',
                  prefixIcon: Icon(Icons.school_outlined),
                ),
                validator: (val) => val == null || val.trim().isEmpty ? 'Please enter institute name' : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: emailCtrl,
                decoration: const InputDecoration(
                  labelText: 'Institute Email *',
                  prefixIcon: Icon(Icons.email_outlined),
                ),
                validator: (val) => val == null || val.trim().isEmpty ? 'Please enter email' : null,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (formKey.currentState!.validate()) {
                state.updateInstituteProfile(
                  name: nameCtrl.text.trim(),
                  email: emailCtrl.text.trim(),
                );
                Navigator.pop(ctx);
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Institute profile updated'),
                    backgroundColor: AppColors.success,
                  ),
                );
              }
            },
            style: FilledButton.styleFrom(backgroundColor: AppColors.accent),
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  Future<void> _handleSyncNow(AppState state) async {
    if (_isSyncing) return;
    setState(() => _isSyncing = true);

    final messenger = ScaffoldMessenger.of(context);
    messenger.showSnackBar(
      const SnackBar(
        content: Text('Starting bidirectional cloud sync...'),
        duration: Duration(seconds: 1),
      ),
    );

    try {
      final instituteId = state.instituteId.isNotEmpty
          ? state.instituteId
          : (FirebaseAuth.instance.currentUser?.uid ?? '');
      if (instituteId.isEmpty) {
        messenger.showSnackBar(
          const SnackBar(
            content: Text('No active institute found. Please log in before performing cloud sync.'),
            backgroundColor: AppColors.error,
            behavior: SnackBarBehavior.floating,
          ),
        );
        return;
      }

      final result = await SyncManager().performSync(instituteId, force: true);
      await state.refreshPendingChangesCount();

      if (result.recordsPulled > 0) {
        ref.invalidate(studentsProvider);
        ref.invalidate(batchesProvider);
        ref.invalidate(attendanceRecordsProvider);
        ref.invalidate(feeStructuresProvider);
        ref.invalidate(feePaymentsProvider);
        ref.invalidate(homeworksProvider);
        ref.invalidate(testsProvider);
        ref.invalidate(noticesProvider);
      }

      final color = result.status == SyncStatus.error
          ? AppColors.error
          : (result.status == SyncStatus.offline ? AppColors.warning : AppColors.success);

      messenger.showSnackBar(
        SnackBar(
          content: Text(result.message),
          backgroundColor: color,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(
          content: Text('Sync error: $e'),
          backgroundColor: AppColors.error,
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isSyncing = false);
      }
    }
  }

  Future<void> _handleRestoreCloudData(AppState state) async {
    if (_isRestoringCloud || _isSyncing) return;
    setState(() => _isRestoringCloud = true);

    final messenger = ScaffoldMessenger.of(context);
    messenger.showSnackBar(
      const SnackBar(
        content: Text('Restoring existing records from Firebase...'),
        duration: Duration(seconds: 2),
      ),
    );

    try {
      final instituteId = state.instituteId.isNotEmpty
          ? state.instituteId
          : (FirebaseAuth.instance.currentUser?.uid ?? '');
      if (instituteId.isEmpty) {
        messenger.showSnackBar(
          const SnackBar(
            content: Text('No active institute found. Please log in before restoring cloud data.'),
            backgroundColor: AppColors.error,
            behavior: SnackBarBehavior.floating,
          ),
        );
        return;
      }

      final result = await SyncManager().pullInitialDataFromCloud(instituteId);
      await state.refreshPendingChangesCount();

      // Invalidate all providers so restored data appears immediately across the entire app
      ref.invalidate(studentsProvider);
      ref.invalidate(batchesProvider);
      ref.invalidate(attendanceRecordsProvider);
      ref.invalidate(feeStructuresProvider);
      ref.invalidate(feePaymentsProvider);
      ref.invalidate(homeworksProvider);
      ref.invalidate(testsProvider);
      ref.invalidate(noticesProvider);

      final color = result.status == SyncStatus.error
          ? AppColors.error
          : (result.status == SyncStatus.offline ? AppColors.warning : AppColors.success);

      messenger.showSnackBar(
        SnackBar(
          content: Text(result.message),
          backgroundColor: color,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(
          content: Text('Restore error: $e'),
          backgroundColor: AppColors.error,
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isRestoringCloud = false);
      }
    }
  }

  Future<void> _exportDatabaseBackup(AppState state) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final backup = await BackupService.instance.exportFullBackup(
        instituteId: state.instituteId,
        instituteName: state.instituteName,
        instituteEmail: state.instituteEmail,
        planTier: state.activePlan.title,
      );

      final total = backup['stats']?['totalRecords'] ?? 0;
      final jsonString = const JsonEncoder.withIndent('  ').convert(backup);
      await Clipboard.setData(ClipboardData(text: jsonString));

      messenger.showSnackBar(
        SnackBar(
          content: Text('Complete database snapshot ($total records) copied to clipboard!'),
          backgroundColor: AppColors.success,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(
          content: Text('Export error: $e'),
          backgroundColor: AppColors.error,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _handleImportDatabaseBackup(AppState state) async {
    final textController = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Import Database Backup'),
        content: SizedBox(
          width: 480,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Paste your exported backup JSON below to restore records. Existing records with identical IDs will be safely merged/updated.',
                style: TextStyle(fontSize: 13),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: textController,
                maxLines: 8,
                decoration: const InputDecoration(
                  hintText: 'Paste backup JSON here...',
                  border: OutlineInputBorder(),
                  contentPadding: EdgeInsets.all(12),
                ),
                style: const TextStyle(fontSize: 12, fontFamily: 'monospace'),
              ),
              const SizedBox(height: 8),
              TextButton.icon(
                onPressed: () async {
                  final data = await Clipboard.getData(Clipboard.kTextPlain);
                  if (data?.text != null) {
                    textController.text = data!.text!;
                  }
                },
                icon: const Icon(Icons.paste, size: 16),
                label: const Text('Paste from Clipboard'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Import & Restore'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;
    final jsonStr = textController.text.trim();
    if (jsonStr.isEmpty) return;

    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final decoded = jsonDecode(jsonStr);
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('Expected a valid JSON object.');
      }

      final result = await BackupService.instance.importFullBackup(
        decoded,
        instituteId: state.instituteId,
      );

      if (result.success) {
        ref.invalidate(studentsProvider);
        ref.invalidate(batchesProvider);
        ref.invalidate(attendanceRecordsProvider);
        ref.invalidate(feeStructuresProvider);
        ref.invalidate(feePaymentsProvider);
        ref.invalidate(homeworksProvider);
        ref.invalidate(testsProvider);
        ref.invalidate(noticesProvider);
        ref.invalidate(staffProvider);
        ref.invalidate(timetableProvider);
        ref.invalidate(holidaysProvider);

        await state.loadDataFromLocalSQLite();
        await state.refreshPendingChangesCount();

        messenger.showSnackBar(
          SnackBar(
            content: Text(result.message),
            backgroundColor: AppColors.success,
            behavior: SnackBarBehavior.floating,
          ),
        );
      } else {
        messenger.showSnackBar(
          SnackBar(
            content: Text(result.message),
            backgroundColor: AppColors.error,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(
          content: Text('Invalid backup JSON format: $e'),
          backgroundColor: AppColors.error,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _confirmSignOut(BuildContext context, AppState state) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Sign Out?'),
        content: const Text('Are you sure you want to sign out? Your offline database will remain intact on this device.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: AppColors.error),
            child: const Text('Sign Out'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      state.logout();
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Signed out successfully')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surfaceColor = isDark ? AppColors.darkSurface : AppColors.lightSurfaceElevated;
    final textPrimary = isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary;
    final textSecondary = isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary;
    final borderColor = isDark ? AppColors.darkBorder : AppColors.lightBorder;

    final state = ref.watch(appStateProvider);
    final activePlan = state.activePlan;

    final batches = ref.watch(batchesProvider).valueOrNull ?? [];
    final students = (ref.watch(studentsProvider).valueOrNull ?? []).where((s) => s.isActive).toList();

    return Scaffold(
      backgroundColor: isDark ? AppColors.darkBg : AppColors.lightBg,
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 80),
        children: [
          // Section A: Institute Profile & Branding
          Card(
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(color: borderColor),
            ),
            color: surfaceColor,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  Row(
                    children: [
                      Container(
                        width: 52,
                        height: 52,
                        decoration: BoxDecoration(
                          color: AppColors.accent,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Center(
                          child: Text(
                            state.instituteName.isNotEmpty ? state.instituteName[0].toUpperCase() : 'R',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 24,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              state.instituteName.isNotEmpty ? state.instituteName : 'RyuBreed Academia',
                              style: TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w700,
                                color: textPrimary,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              state.instituteEmail.isNotEmpty ? state.instituteEmail : 'academia@ryubreed.com',
                              style: TextStyle(
                                fontSize: 13,
                                color: textSecondary,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Wrap(
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: AppColors.accent.withValues(alpha: 0.1),
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: Text(
                                    '${batches.length} Batches • ${students.length} Students',
                                    style: const TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      color: AppColors.accent,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.edit_outlined, size: 20),
                        tooltip: 'Edit Profile',
                        onPressed: () => _showEditProfileDialog(context, state),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),

          // Section B: Subscription Status
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 8),
            child: Text(
              'Subscription & License',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: AppColors.accent,
                letterSpacing: 0.5,
              ),
            ),
          ),
          Card(
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(color: borderColor),
            ),
            color: surfaceColor,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final isCompact = constraints.maxWidth < 340;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (isCompact) ...[
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                              decoration: BoxDecoration(
                                color: state.isFreeTier
                                    ? (isDark ? AppColors.darkSurfaceHover : AppColors.lightSurfaceHover)
                                    : AppColors.accent.withValues(alpha: 0.15),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                activePlan.title.toUpperCase(),
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                  color: state.isFreeTier ? textSecondary : AppColors.accent,
                                ),
                              ),
                            ),
                            Text(
                              '₹${activePlan.priceINR}/month',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: textPrimary,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.tonal(
                            onPressed: () {
                              showModalBottomSheet(
                                context: context,
                                isScrollControlled: true,
                                backgroundColor: Colors.transparent,
                                constraints: const BoxConstraints(maxWidth: 640),
                                builder: (ctx) => PricingTierModal(state: state),
                              );
                            },
                            style: FilledButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                            ),
                            child: Text(state.isFreeTier ? 'Upgrade' : 'Manage Plan'),
                          ),
                        ),
                      ] else ...[
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                              decoration: BoxDecoration(
                                color: state.isFreeTier
                                    ? (isDark ? AppColors.darkSurfaceHover : AppColors.lightSurfaceHover)
                                    : AppColors.accent.withValues(alpha: 0.15),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                activePlan.title.toUpperCase(),
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                  color: state.isFreeTier ? textSecondary : AppColors.accent,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              '₹${activePlan.priceINR}/month',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: textPrimary,
                              ),
                            ),
                            const Spacer(),
                            FilledButton.tonal(
                              onPressed: () {
                                showModalBottomSheet(
                                  context: context,
                                  isScrollControlled: true,
                                  backgroundColor: Colors.transparent,
                                  constraints: const BoxConstraints(maxWidth: 640),
                                  builder: (ctx) => PricingTierModal(state: state),
                                );
                              },
                              style: FilledButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                              ),
                              child: Text(state.isFreeTier ? 'Upgrade' : 'Manage Plan'),
                            ),
                          ],
                        ),
                      ],
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        children: [
                          Text(
                            'Students: ${students.length}/${state.maxStudents}',
                            style: TextStyle(fontSize: 13, color: textSecondary),
                          ),
                          Text(
                            '•',
                            style: TextStyle(fontSize: 13, color: textSecondary),
                          ),
                          Text(
                            'Batches: ${batches.length}/${state.maxBatches}',
                            style: TextStyle(fontSize: 13, color: textSecondary),
                          ),
                        ],
                      ),
                      if (state.licenseKey != null && state.licenseKey!.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Text(
                          'License: ${state.licenseKey}',
                          style: TextStyle(
                            fontSize: 11,
                            fontFamily: 'monospace',
                            color: textSecondary,
                          ),
                        ),
                      ],
                    ],
                  );
                },
              ),
            ),
          ),
          const SizedBox(height: 20),

          // Section C: Cloud & Backup
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 8),
            child: Text(
              'Data & Backup',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: AppColors.accent,
                letterSpacing: 0.5,
              ),
            ),
          ),
          Card(
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(color: borderColor),
            ),
            color: surfaceColor,
            child: Column(
              children: [
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                  leading: const Icon(Icons.cloud_sync_outlined, color: AppColors.accent),
                  title: const Text('Cloud Synchronization'),
                  subtitle: Text(
                    state.lastSyncedAt != null
                        ? 'Synced ${DateFormat('MMM d, h:mm a').format(state.lastSyncedAt!)}'
                        : 'Offline SQLite active',
                  ),
                  trailing: _isSyncing
                      ? const SizedBox(
                          width: 24,
                          height: 24,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : FilledButton(
                          onPressed: () => _handleSyncNow(state),
                          style: FilledButton.styleFrom(
                            backgroundColor: AppColors.accent,
                            visualDensity: VisualDensity.compact,
                          ),
                          child: const Text('Sync Now'),
                        ),
                ),
                Divider(height: 1, thickness: 1, color: borderColor),
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                  leading: const Icon(Icons.cloud_download_outlined, color: AppColors.accent),
                  title: const Text('Restore Cloud Data'),
                  subtitle: const Text('Download records from cloud'),
                  trailing: _isRestoringCloud
                      ? const SizedBox(
                          width: 24,
                          height: 24,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : OutlinedButton(
                          onPressed: () => _handleRestoreCloudData(state),
                          style: OutlinedButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            side: BorderSide(color: borderColor),
                          ),
                          child: const Text('Restore'),
                        ),
                ),
                Divider(height: 1, thickness: 1, color: borderColor),
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                  leading: const Icon(Icons.file_download_outlined, color: AppColors.accent),
                  title: const Text('Export Database Backup'),
                  subtitle: const Text('Copy JSON database snapshot'),
                  trailing: OutlinedButton(
                    onPressed: () => _exportDatabaseBackup(state),
                    style: OutlinedButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      side: BorderSide(color: borderColor),
                    ),
                    child: const Text('Export JSON'),
                  ),
                ),
                Divider(height: 1, thickness: 1, color: borderColor),
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                  leading: const Icon(Icons.file_upload_outlined, color: AppColors.accent),
                  title: const Text('Import Database Backup'),
                  subtitle: const Text('Restore SQLite snapshot from JSON'),
                  trailing: OutlinedButton(
                    onPressed: () => _handleImportDatabaseBackup(state),
                    style: OutlinedButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      side: BorderSide(color: borderColor),
                    ),
                    child: const Text('Import JSON'),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),

          // Section D: Account
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 8),
            child: Text(
              'Account',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: AppColors.accent,
                letterSpacing: 0.5,
              ),
            ),
          ),
          Card(
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(color: borderColor),
            ),
            color: surfaceColor,
            child: ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              leading: const Icon(Icons.logout, color: AppColors.error),
              title: const Text('Sign Out', style: TextStyle(color: AppColors.error, fontWeight: FontWeight.w600)),
              subtitle: const Text('Keep local data safe'),
              onTap: () => _confirmSignOut(context, state),
            ),
          ),
          const SizedBox(height: 32),

          // Section E: App Version Footer
          Center(
            child: Column(
              children: [
                Text(
                  'RyuBreed Academia v1.0.0',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: textSecondary,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Institute Management Platform',
                  style: TextStyle(
                    fontSize: 11,
                    color: textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
