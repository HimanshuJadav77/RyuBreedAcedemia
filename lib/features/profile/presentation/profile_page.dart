import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart' show Firebase;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/subscription/subscription_provider.dart';
import '../../../core/subscription/subscription_service.dart';
import '../../../database/sqlite_service.dart';
import '../../../providers/app_providers.dart';
import '../../../providers/app_state_provider.dart';
import '../../../routes/app_routes.dart';
import '../../../services/firebase_service.dart';
import '../../../theme/app_theme.dart';
import '../../subscription/presentation/subscription_page.dart';
import 'edit_institute_dialog.dart';

/// Dedicated Institute Profile screen displaying full institute details,
/// SQLite batch/student statistics, verification status, and AppBar Edit action.
class ProfilePage extends ConsumerStatefulWidget {
  final bool showAppBar;

  const ProfilePage({super.key, this.showAppBar = true});

  @override
  ConsumerState<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends ConsumerState<ProfilePage> {
  int? _sqliteBatchCount;
  int? _sqliteStudentCount;
  String? _phone;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadProfileAndCounts();
    });
  }

  Future<void> _loadProfileAndCounts() async {
    final state = ref.read(appStateProvider);
    try {
      final counts = await SQLiteService().getInstituteCounts(
        instituteId: state.instituteId,
      );
      if (mounted) {
        setState(() {
          _sqliteBatchCount = counts.batches;
          _sqliteStudentCount = counts.students;
        });
      }
    } catch (_) {}

    if (state.instituteId.isNotEmpty &&
        !state.instituteId.startsWith('mock-') &&
        Firebase.apps.isNotEmpty) {
      try {
        final profile = await FirebaseService.instance
            .getInstituteProfile(state.instituteId);
        final phone = profile?['phone']?.toString().trim();
        if (mounted && phone != null && phone.isNotEmpty) {
          setState(() => _phone = phone);
        }
      } catch (_) {}
    }
  }

  User? get _currentUser {
    try {
      if (Firebase.apps.isEmpty) return null;
      return FirebaseAuth.instance.currentUser;
    } catch (_) {
      return null;
    }
  }

  void _openSubscriptionPage(BuildContext context) {
    final router = GoRouter.maybeOf(context);
    if (router != null) {
      router.push(AppRoutes.subscription);
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const SubscriptionPage()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textPrimary =
        isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary;
    final textSecondary =
        isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary;
    final surfaceColor =
        isDark ? AppColors.darkSurface : AppColors.lightSurfaceElevated;
    final borderColor = isDark ? AppColors.darkBorder : AppColors.lightBorder;

    final state = ref.watch(appStateProvider);
    final sub = ref.watch(subscriptionProvider);
    final dynamicPlans = ref.watch(subscriptionPlansProvider).valueOrNull ??
        SubscriptionService.instance.cachedPlans;

    final batches = ref.watch(batchesProvider).valueOrNull ?? [];
    final activeStudents = (ref.watch(studentsProvider).valueOrNull ?? [])
        .where((s) => s.isActive)
        .length;

    final batchCount = _sqliteBatchCount ?? batches.length;
    final studentCount = _sqliteStudentCount ?? activeStudents;

    final instituteName = state.instituteName.isNotEmpty
        ? state.instituteName
        : 'RyuBreed Academia';
    final initialLetter = instituteName.trim().isNotEmpty
        ? instituteName.trim()[0].toUpperCase()
        : 'R';

    final user = _currentUser;
    final isMockUser = state.instituteId.startsWith('mock-');
    final isEmailVerified = user == null || user.emailVerified || isMockUser;
    final displayEmail = state.instituteEmail.isNotEmpty
        ? state.instituteEmail
        : (user?.email ?? 'academia@ryubreed.com');

    final planTitle = sub.resolveDisplayTitle(dynamicPlans: dynamicPlans);

    final body = RefreshIndicator(
      onRefresh: _loadProfileAndCounts,
      color: AppColors.accent,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
        children: [
          // Blue-purple gradient institute header card
          Container(
            decoration: AppTheme.primaryGradientDecoration(
              borderRadius: 20,
              boxShadow: [
                BoxShadow(
                  color: AppColors.gradientBlue.withValues(alpha: 0.22),
                  blurRadius: 16,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            padding: const EdgeInsets.all(20),
            child: Row(
              children: [
                Semantics(
                  label: '$instituteName avatar',
                  child: Container(
                    width: 60,
                    height: 60,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.2),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.4),
                        width: 1.5,
                      ),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      initialLetter,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 26,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        instituteName,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Icon(
                            isEmailVerified
                                ? Icons.verified_rounded
                                : Icons.mark_email_unread_outlined,
                            size: 15,
                            color: Colors.white.withValues(alpha: 0.92),
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              displayEmail,
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.92),
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),

          // Direct SQLite Institute Statistics
          Row(
            children: [
              Expanded(
                child: _StatCard(
                  label: 'Total Batches',
                  value: '$batchCount',
                  icon: Icons.menu_book_outlined,
                  surfaceColor: surfaceColor,
                  borderColor: borderColor,
                  textPrimary: textPrimary,
                  textSecondary: textSecondary,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _StatCard(
                  label: 'Active Students',
                  value: '$studentCount',
                  icon: Icons.people_outline_rounded,
                  surfaceColor: surfaceColor,
                  borderColor: borderColor,
                  textPrimary: textPrimary,
                  textSecondary: textSecondary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),

          Text(
            'Institute Details',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: textSecondary,
            ),
          ),
          const SizedBox(height: 8),

          Card(
            color: surfaceColor,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(color: borderColor),
            ),
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.school_outlined, color: AppColors.accent),
                  title: const Text('Institute Name'),
                  subtitle: Text(instituteName),
                ),
                Divider(height: 1, color: borderColor),
                ListTile(
                  leading: Icon(
                    isEmailVerified
                        ? Icons.verified_user_outlined
                        : Icons.email_outlined,
                    color: isEmailVerified ? AppColors.success : AppColors.warning,
                  ),
                  title: const Text('Email Address'),
                  subtitle: Text(
                    isEmailVerified
                        ? '$displayEmail • Verified'
                        : '$displayEmail • Unverified',
                  ),
                  trailing: (!isEmailVerified && !isMockUser)
                      ? FilledButton.tonal(
                          onPressed: () =>
                              GoRouter.maybeOf(context)?.push(AppRoutes.verifyEmail),
                          child: const Text('Verify'),
                        )
                      : null,
                ),
                if (_phone != null && _phone!.isNotEmpty) ...[
                  Divider(height: 1, color: borderColor),
                  ListTile(
                    leading:
                        const Icon(Icons.phone_outlined, color: AppColors.accent),
                    title: const Text('Contact Phone'),
                    subtitle: Text(_phone!),
                  ),
                ],
                if (state.instituteId.isNotEmpty) ...[
                  Divider(height: 1, color: borderColor),
                  ListTile(
                    leading:
                        const Icon(Icons.badge_outlined, color: AppColors.accent),
                    title: const Text('Institute ID'),
                    subtitle: Text(
                      state.instituteId,
                      style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                    ),
                  ),
                ],
                Divider(height: 1, color: borderColor),
                ListTile(
                  leading: const Icon(
                    Icons.workspace_premium_outlined,
                    color: AppColors.accent,
                  ),
                  title: const Text('Subscription Plan'),
                  subtitle: Text(planTitle),
                  trailing: TextButton(
                    onPressed: () => _openSubscriptionPage(context),
                    child: const Text('Manage'),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );

    if (!widget.showAppBar) {
      return body;
    }

    return Scaffold(
      backgroundColor: isDark ? AppColors.darkBg : AppColors.lightBg,
      appBar: AppBar(
        title: const Text('Institute Profile'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: TextButton.icon(
              onPressed: () => showEditInstituteProfileDialog(
                context,
                state,
                onSaved: _loadProfileAndCounts,
              ),
              icon: const Icon(Icons.edit_outlined, size: 18),
              label: const Text('Edit'),
            ),
          ),
        ],
      ),
      body: body,
    );
  }
}

class _StatCard extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;
  final Color surfaceColor;
  final Color borderColor;
  final Color textPrimary;
  final Color textSecondary;

  const _StatCard({
    required this.label,
    required this.value,
    required this.icon,
    required this.surfaceColor,
    required this.borderColor,
    required this.textPrimary,
    required this.textSecondary,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      color: surfaceColor,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: borderColor),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: AppColors.accent.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, color: AppColors.accent, size: 20),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    value,
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      color: textPrimary,
                    ),
                  ),
                  Text(
                    label,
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
      ),
    );
  }
}
