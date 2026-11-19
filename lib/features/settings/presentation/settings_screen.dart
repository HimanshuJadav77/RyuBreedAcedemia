import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import '../../../providers/app_providers.dart';
import '../../../providers/app_state_provider.dart';
import '../../../routes/app_routes.dart';
import '../../../state/app_state.dart';
import '../../../sync/sync_manager.dart';
import '../../../theme/app_theme.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../../../services/backup_service.dart';
import '../../../screens/pricing_tier_modal.dart';
import '../../../core/subscription/subscription_provider.dart';
import '../../../core/subscription/subscription_service.dart';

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
  bool _isCheckingEmail = false;
  bool _isResendingEmail = false;
  int _emailCooldownSeconds = 0;
  Timer? _emailCooldownTimer;

  User? get _currentUser {
    try {
      return FirebaseAuth.instance.currentUser;
    } catch (_) {
      return null;
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _refreshSubscription();
      _checkEmailSilently();
    });
  }

  @override
  void dispose() {
    _emailCooldownTimer?.cancel();
    super.dispose();
  }

  Future<void> _checkEmailSilently() async {
    final user = _currentUser;
    if (user != null && !user.emailVerified) {
      try {
        await user.reload();
        if (mounted) setState(() {});
      } catch (_) {}
    }
  }

  Future<void> _checkEmailVerificationStatus() async {
    final user = _currentUser;
    if (user == null) return;

    setState(() => _isCheckingEmail = true);
    try {
      await user.reload();
      final refreshed = _currentUser;
      if (!mounted) return;
      setState(() => _isCheckingEmail = false);

      if (refreshed != null && refreshed.emailVerified) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            backgroundColor: AppColors.success,
            content: Row(
              children: [
                Icon(Icons.check_circle_rounded, color: Colors.white, size: 20),
                SizedBox(width: 10),
                Expanded(
                  child: Text('Email verified successfully! All cloud services are active.'),
                ),
              ],
            ),
            behavior: SnackBarBehavior.floating,
          ),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: AppColors.warning,
            content: Row(
              children: [
                const Icon(Icons.info_outline_rounded, color: Colors.white, size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Email not verified yet. Please click the link sent to ${user.email ?? "your inbox"}.',
                  ),
                ),
              ],
            ),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isCheckingEmail = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: AppColors.error,
            content: Text('Could not refresh verification status: $e'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  Future<void> _resendVerificationEmail() async {
    if (_emailCooldownSeconds > 0 || _isResendingEmail) return;
    final user = _currentUser;
    if (user == null) return;

    setState(() => _isResendingEmail = true);
    try {
      await user.sendEmailVerification();
      if (!mounted) return;
      setState(() {
        _isResendingEmail = false;
        _emailCooldownSeconds = 60;
      });

      _emailCooldownTimer?.cancel();
      _emailCooldownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
        if (!mounted) {
          timer.cancel();
          return;
        }
        setState(() {
          if (_emailCooldownSeconds > 0) {
            _emailCooldownSeconds--;
          } else {
            timer.cancel();
          }
        });
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: AppColors.accent,
          content: Row(
            children: [
              const Icon(Icons.mark_email_read_outlined, color: Colors.white, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Text('Verification link sent to ${user.email}. Check inbox & spam folder.'),
              ),
            ],
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      if (mounted) {
        setState(() => _isResendingEmail = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: AppColors.error,
            content: Text('Failed to send verification email: $e'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  Future<void> _refreshSubscription() async {
    final state = ref.read(appStateProvider);
    final instituteId = state.instituteId.isNotEmpty
        ? state.instituteId
        : (_currentUser?.uid ?? '');
    if (instituteId.isNotEmpty) {
      try {
        final sub = await SubscriptionService.instance.fetchAndVerifyLicense(instituteId);
        state.setPlan(sub.plan);
        if (sub.licenseKey != null && sub.licenseKey!.isNotEmpty) {
          state.activateSmartLicense(sub.plan.name, sub.licenseKey!);
        }
        ref.read(subscriptionProvider.notifier).refresh();
      } catch (_) {}
    }
  }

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
          : (_currentUser?.uid ?? '');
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
      await state.loadDataFromLocalSQLite();
      invalidateAllAcademicProviders(ref);
      await _refreshSubscription();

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
          : (_currentUser?.uid ?? '');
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
      await state.loadDataFromLocalSQLite();

      // Invalidate all providers so restored data appears immediately across the entire app
      invalidateAllAcademicProviders(ref);
      await _refreshSubscription();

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
    final sub = ref.watch(subscriptionProvider);

    final batches = ref.watch(batchesProvider).valueOrNull ?? [];
    final students = (ref.watch(studentsProvider).valueOrNull ?? []).where((s) => s.isActive).toList();

    final user = _currentUser;
    final isMockUser = state.instituteId.startsWith('mock-');
    final isEmailVerified = user == null || user.emailVerified || isMockUser;
    final displayEmail = state.instituteEmail.isNotEmpty ? state.instituteEmail : (user?.email ?? 'academia@ryubreed.com');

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
                            Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    displayEmail,
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: textSecondary,
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                if (user != null && !isMockUser) ...[
                                  const SizedBox(width: 8),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: (isEmailVerified ? AppColors.success : AppColors.warning).withValues(alpha: 0.12),
                                      borderRadius: BorderRadius.circular(6),
                                      border: Border.all(
                                        color: (isEmailVerified ? AppColors.success : AppColors.warning).withValues(alpha: 0.3),
                                      ),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          isEmailVerified ? Icons.verified_rounded : Icons.warning_amber_rounded,
                                          size: 11,
                                          color: isEmailVerified ? AppColors.success : AppColors.warning,
                                        ),
                                        const SizedBox(width: 3),
                                        Text(
                                          isEmailVerified ? 'Verified' : 'Unverified',
                                          style: TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w700,
                                            color: isEmailVerified ? AppColors.success : AppColors.warning,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ],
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
          if (!isEmailVerified && !isMockUser) ...[
            const SizedBox(height: 12),
            _buildEmailVerificationCard(context, user, state, isDark, surfaceColor, borderColor, textPrimary, textSecondary),
          ],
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
                            state.isSmartTier
                                ? 'Students: ${students.length} (Unlimited)'
                                : 'Students: ${students.length}/${state.maxStudents}',
                            style: TextStyle(fontSize: 13, color: textSecondary),
                          ),
                          Text(
                            '•',
                            style: TextStyle(fontSize: 13, color: textSecondary),
                          ),
                          Text(
                            state.isSmartTier
                                ? 'Batches: ${batches.length} (Unlimited)'
                                : 'Batches: ${batches.length}/${state.maxBatches}',
                            style: TextStyle(fontSize: 13, color: textSecondary),
                          ),
                        ],
                      ),
                      if (sub.validUntil != null) ...[
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            const Icon(Icons.event_available_rounded, size: 15, color: Color(0xFF16A34A)),
                            const SizedBox(width: 6),
                            Text(
                              'Valid until: ${DateFormat('dd MMM yyyy').format(sub.validUntil!)}',
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: Color(0xFF16A34A),
                              ),
                            ),
                          ],
                        ),
                      ],
                      if ((state.licenseKey != null && state.licenseKey!.isNotEmpty) || (sub.licenseKey != null && sub.licenseKey!.isNotEmpty)) ...[
                        const SizedBox(height: 6),
                        Text(
                          'License: ${state.licenseKey ?? sub.licenseKey}',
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
            child: Column(
              children: [
                if (user != null && !isMockUser) ...[
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
                    leading: Icon(
                      isEmailVerified ? Icons.mark_email_read_rounded : Icons.mark_email_unread_rounded,
                      color: isEmailVerified ? AppColors.success : AppColors.warning,
                    ),
                    title: const Text('Email Verification', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
                    subtitle: Text(
                      isEmailVerified
                          ? '${user.email ?? displayEmail} • Verified'
                          : '${user.email ?? displayEmail} • Unverified (Action Required)',
                      style: TextStyle(fontSize: 12, color: textSecondary),
                    ),
                    trailing: isEmailVerified
                        ? const Icon(Icons.check_circle_rounded, color: AppColors.success, size: 20)
                        : FilledButton.tonal(
                            onPressed: (_isResendingEmail || _emailCooldownSeconds > 0)
                                ? null
                                : _resendVerificationEmail,
                            style: FilledButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                            ),
                            child: Text(
                              _emailCooldownSeconds > 0 ? '${_emailCooldownSeconds}s' : 'Verify',
                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                            ),
                          ),
                    onTap: isEmailVerified ? null : () => context.push(AppRoutes.verifyEmail),
                  ),
                  Divider(height: 1, indent: 16, endIndent: 16, color: borderColor),
                ],
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                  leading: const Icon(Icons.logout, color: AppColors.error),
                  title: const Text('Sign Out', style: TextStyle(color: AppColors.error, fontWeight: FontWeight.w600)),
                  subtitle: const Text('Keep local data safe'),
                  onTap: () => _confirmSignOut(context, state),
                ),
              ],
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

  Widget _buildEmailVerificationCard(
    BuildContext context,
    User user,
    AppState state,
    bool isDark,
    Color surfaceColor,
    Color borderColor,
    Color textPrimary,
    Color textSecondary,
  ) {
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: AppColors.warning.withValues(alpha: 0.4)),
      ),
      color: AppColors.warning.withValues(alpha: isDark ? 0.08 : 0.05),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppColors.warning.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(
                    Icons.mark_email_unread_rounded,
                    color: AppColors.warning,
                    size: 22,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Email Not Verified',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: textPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        user.email ?? state.instituteEmail,
                        style: TextStyle(
                          fontSize: 12,
                          color: textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              'Your account email is unverified. Under Firebase security policies, cloud sync, automated backups, and multi-device access require verified email ownership.',
              style: TextStyle(
                fontSize: 12.5,
                color: textSecondary,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  onPressed: (_isResendingEmail || _emailCooldownSeconds > 0)
                      ? null
                      : _resendVerificationEmail,
                  icon: _isResendingEmail
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : const Icon(Icons.send_rounded, size: 14),
                  label: Text(
                    _emailCooldownSeconds > 0
                        ? 'Resend (${_emailCooldownSeconds}s)'
                        : 'Send Verification Link',
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.warning,
                    foregroundColor: Colors.black87,
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: _isCheckingEmail ? null : _checkEmailVerificationStatus,
                  icon: _isCheckingEmail
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.refresh_rounded, size: 14),
                  label: Text(
                    _isCheckingEmail ? 'Checking...' : "I've Verified",
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: textPrimary,
                    side: BorderSide(color: borderColor),
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  ),
                ),
                TextButton.icon(
                  onPressed: () => context.push(AppRoutes.verifyEmail),
                  icon: const Icon(Icons.open_in_new_rounded, size: 13),
                  label: const Text(
                    'Full Verification Page',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
