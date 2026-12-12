import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../providers/app_providers.dart';
import '../../../providers/app_state_provider.dart';
import '../../../state/app_state.dart';
import '../../../theme/app_theme.dart';
import '../../../core/ui/empty_view.dart';
import '../../../core/ui/loading_view.dart';
import '../../../core/ui/error_view.dart';
import '../../../core/ui/gradient_button.dart';
import 'staff_form_sheet.dart';
import '../../../core/subscription/subscription_provider.dart';
import '../../../core/subscription/subscription_feature_guard.dart';
import '../../../core/subscription/subscription_guard_modal.dart';
import '../../../core/subscription/subscription_model.dart';

/// Clean Material 3 Staff Management Screen.
/// Google Classroom simplicity: Faculty & staff directory, role badges, assigned batches, and plan quota indicator.
class StaffScreen extends ConsumerStatefulWidget {
  const StaffScreen({super.key});

  @override
  ConsumerState<StaffScreen> createState() => _StaffScreenState();
}

class _StaffScreenState extends ConsumerState<StaffScreen> {
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  String _selectedRoleFilter = 'all'; // 'all', 'teacher', 'admin', 'accountant'

  void _openAddStaff(BuildContext context) {
    SubscriptionFeatureGuard.protectScreen(context, ref, AppScreenKey.staff, () {
      final sub = ref.read(subscriptionProvider);
      final staffCount = ref.read(staffProvider).valueOrNull?.length ?? 0;
      if (!sub.canAddStaff(staffCount)) {
        SubscriptionGuardModal.showForQuota(
          context,
          'staff',
          customMessage: sub.isValid
              ? 'Your current plan (${sub.resolveDisplayTitle()}) allows up to ${sub.maxStaff} staff members. Upgrade to add more staff.'
              : 'Your subscription or trial has expired. Subscribe to add new staff members.',
        );
        return;
      }
      StaffFormSheet.show(context);
    });
  }

  @override
  void initState() {
    super.initState();
    _searchController.addListener(() {
      setState(
        () => _searchQuery = _searchController.text.trim().toLowerCase(),
      );
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _confirmRemove({
    required BuildContext context,
    required String name,
    required VoidCallback onConfirm,
  }) async {
    if (!SubscriptionFeatureGuard.protectScreen(
      context,
      ref,
      AppScreenKey.staff,
      () {},
    )) {
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Remove Staff Member?'),
        content: Text(
          'Are you sure you want to remove "$name" from the staff directory?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: AppColors.error),
            child: const Text('Remove'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      onConfirm();
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surfaceColor = isDark
        ? AppColors.darkSurface
        : AppColors.lightSurfaceElevated;
    final textPrimary = isDark
        ? AppColors.darkTextPrimary
        : AppColors.lightTextPrimary;
    final textSecondary = isDark
        ? AppColors.darkTextSecondary
        : AppColors.lightTextSecondary;
    final borderColor = isDark ? AppColors.darkBorder : AppColors.lightBorder;

    final appState = ref.watch(appStateProvider);
    final staffAsync = ref.watch(staffProvider);
    final batchesAsync = ref.watch(batchesProvider);
    final batchNameMap = {
      for (final b in (batchesAsync.value ?? <BatchModel>[])) b.id: b.name,
    };

    final sub = ref.watch(subscriptionProvider);
    final maxStaffAllowed = sub.maxStaff;
    final planTitle = sub.resolveDisplayTitle();

    final staffCount = staffAsync.value?.length ?? 0;
    final isLimitReached =
        !sub.effectiveQuotas.isStaffUnlimited && staffCount >= maxStaffAllowed;

    return Scaffold(
      backgroundColor: isDark ? AppColors.darkBg : AppColors.lightBg,
      body: Column(
        children: [
          // Top Search & Role Filter Header
          Container(
            color: surfaceColor,
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            child: Column(
              children: [
                // Quota Indicator Banner
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        const Icon(
                          Icons.badge_outlined,
                          size: 16,
                          color: AppColors.accent,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          'Staff Quota: $staffCount/$maxStaffAllowed ($planTitle)',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: textSecondary,
                          ),
                        ),
                      ],
                    ),
                    if (isLimitReached)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.error.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(
                            color: AppColors.error.withValues(alpha: 0.3),
                          ),
                        ),
                        child: const Text(
                          'Limit Reached',
                          style: TextStyle(
                            fontSize: 11,
                            color: AppColors.error,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      )
                    else if (!sub.isValid)
                      Text(
                        'Subscribe to unlock staff management',
                        style: TextStyle(
                          fontSize: 11,
                          color: AppColors.accent,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 10),

                // Search Bar
                SizedBox(
                  height: 44,
                  child: TextField(
                    controller: _searchController,
                    decoration: InputDecoration(
                      hintText: 'Search staff by name, email, phone...',
                      hintStyle: TextStyle(fontSize: 13, color: textSecondary),
                      prefixIcon: const Icon(Icons.search, size: 20),
                      contentPadding: const EdgeInsets.symmetric(
                        vertical: 0,
                        horizontal: 12,
                      ),
                      suffixIcon: _searchQuery.isNotEmpty
                          ? IconButton(
                              icon: const Icon(Icons.clear, size: 16),
                              onPressed: () => _searchController.clear(),
                            )
                          : null,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide(color: borderColor),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 10),

                // Role Filter Chips
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      FilterChip(
                        label: const Text('All Staff'),
                        selected: _selectedRoleFilter == 'all',
                        onSelected: (_) =>
                            setState(() => _selectedRoleFilter = 'all'),
                        selectedColor: AppColors.accent.withValues(alpha: 0.15),
                        labelStyle: TextStyle(
                          fontSize: 12,
                          fontWeight: _selectedRoleFilter == 'all'
                              ? FontWeight.w600
                              : FontWeight.normal,
                          color: _selectedRoleFilter == 'all'
                              ? AppColors.accent
                              : textSecondary,
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilterChip(
                        label: const Text('Teachers'),
                        selected: _selectedRoleFilter == 'teacher',
                        onSelected: (_) =>
                            setState(() => _selectedRoleFilter = 'teacher'),
                        selectedColor: AppColors.accent.withValues(alpha: 0.15),
                        labelStyle: TextStyle(
                          fontSize: 12,
                          fontWeight: _selectedRoleFilter == 'teacher'
                              ? FontWeight.w600
                              : FontWeight.normal,
                          color: _selectedRoleFilter == 'teacher'
                              ? AppColors.accent
                              : textSecondary,
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilterChip(
                        label: const Text('Admins'),
                        selected: _selectedRoleFilter == 'admin',
                        onSelected: (_) =>
                            setState(() => _selectedRoleFilter = 'admin'),
                        selectedColor: AppColors.accent.withValues(alpha: 0.15),
                        labelStyle: TextStyle(
                          fontSize: 12,
                          fontWeight: _selectedRoleFilter == 'admin'
                              ? FontWeight.w600
                              : FontWeight.normal,
                          color: _selectedRoleFilter == 'admin'
                              ? AppColors.accent
                              : textSecondary,
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilterChip(
                        label: const Text('Accountants'),
                        selected: _selectedRoleFilter == 'accountant',
                        onSelected: (_) =>
                            setState(() => _selectedRoleFilter = 'accountant'),
                        selectedColor: AppColors.accent.withValues(alpha: 0.15),
                        labelStyle: TextStyle(
                          fontSize: 12,
                          fontWeight: _selectedRoleFilter == 'accountant'
                              ? FontWeight.w600
                              : FontWeight.normal,
                          color: _selectedRoleFilter == 'accountant'
                              ? AppColors.accent
                              : textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Divider(height: 1, thickness: 1, color: borderColor),

          // Staff List
          Expanded(
            child: staffAsync.when(
              loading: () =>
                  const LoadingView(message: 'Loading staff directory...'),
              error: (err, _) => ErrorView(
                message: 'Failed to load staff: $err',
                onRetry: () => ref.read(staffProvider.notifier).refresh(),
              ),
              data: (staffList) {
                final filtered = staffList.where((s) {
                  // Role Filter
                  if (_selectedRoleFilter != 'all' &&
                      s.role.toLowerCase() != _selectedRoleFilter) {
                    return false;
                  }

                  // Search Filter
                  if (_searchQuery.isNotEmpty) {
                    final q = _searchQuery;
                    final matches =
                        s.name.toLowerCase().contains(q) ||
                        s.email.toLowerCase().contains(q) ||
                        s.phone.toLowerCase().contains(q) ||
                        s.role.toLowerCase().contains(q) ||
                        s.batchIds.any((b) => b.toLowerCase().contains(q));
                    if (!matches) return false;
                  }

                  return true;
                }).toList();

                if (filtered.isEmpty) {
                  final isFilteredOrSearched =
                      _searchQuery.isNotEmpty || _selectedRoleFilter != 'all';
                  return EmptyView(
                    title: isFilteredOrSearched
                        ? 'No Staff Members Found'
                        : 'No Staff Members',
                    subtitle: isFilteredOrSearched
                        ? 'No staff match the search query.'
                        : 'Faculty teachers and staff members will appear here.',
                    icon: Icons.badge_outlined,
                  );
                }

                return LayoutBuilder(
                  builder: (context, constraints) {
                    final isWide = constraints.maxWidth >= 720;
                    if (isWide) {
                      return GridView.builder(
                        padding: EdgeInsets.fromLTRB(
                          16,
                          12,
                          16,
                          80 + MediaQuery.paddingOf(context).bottom,
                        ),
                        gridDelegate:
                            const SliverGridDelegateWithMaxCrossAxisExtent(
                              maxCrossAxisExtent: 520,
                              mainAxisExtent: 175,
                              crossAxisSpacing: 12,
                              mainAxisSpacing: 12,
                            ),
                        itemCount: filtered.length,
                        itemBuilder: (context, index) {
                          return _buildStaffItem(
                            context,
                            filtered[index],
                            batchNameMap,
                            appState,
                            borderColor,
                            textPrimary,
                            textSecondary,
                            isDark,
                          );
                        },
                      );
                    }

                    return ListView.separated(
                      padding: EdgeInsets.fromLTRB(
                        16,
                        12,
                        16,
                        80 + MediaQuery.paddingOf(context).bottom,
                      ),
                      itemCount: filtered.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 10),
                      itemBuilder: (context, index) {
                        return _buildStaffItem(
                          context,
                          filtered[index],
                          batchNameMap,
                          appState,
                          borderColor,
                          textPrimary,
                          textSecondary,
                          isDark,
                        );
                      },
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
      floatingActionButton: AppGradientFab(
        heroTag: null,
        onPressed: () => _openAddStaff(context),
        icon: const Icon(Icons.add),
        label: const Text('Add Staff'),
      ),
    );
  }

  Widget _buildStaffItem(
    BuildContext context,
    StaffModel member,
    Map<String, String> batchNameMap,
    AppState appState,
    Color borderColor,
    Color textPrimary,
    Color textSecondary,
    bool isDark,
  ) {
    final cardColor = isDark ? AppColors.darkSurface : Colors.white;

    // Extract Initials
    final initials = member.name.trim().isNotEmpty
        ? member.name
              .trim()
              .split(' ')
              .map((p) => p.isNotEmpty ? p[0] : '')
              .take(2)
              .join()
              .toUpperCase()
        : 'ST';

    return Card(
      color: cardColor,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: borderColor),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                // Initials Avatar
                CircleAvatar(
                  backgroundColor: AppColors.accent.withValues(alpha: 0.12),
                  foregroundColor: AppColors.accent,
                  child: Text(
                    initials,
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 13,
                    ),
                  ),
                ),
                const SizedBox(width: 12),

                // Name & Role
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        member.name,
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                          color: textPrimary,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: _getRoleBadgeColor(
                                member.role,
                              ).withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              member.role.toUpperCase(),
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                                color: _getRoleBadgeColor(member.role),
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            member.isActive ? 'Active' : 'Inactive',
                            style: TextStyle(
                              fontSize: 11,
                              color: member.isActive
                                  ? Colors.green
                                  : Colors.grey,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),

                // Overflow Menu
                PopupMenuButton<String>(
                  icon: Icon(Icons.more_vert, size: 20, color: textSecondary),
                  onSelected: (val) {
                    if (val == 'edit') {
                      StaffFormSheet.show(context, staffToEdit: member);
                    } else if (val == 'toggle') {
                      ref
                          .read(staffProvider.notifier)
                          .toggleStaffStatus(member.id);
                    } else if (val == 'delete') {
                      _confirmRemove(
                        context: context,
                        name: member.name,
                        onConfirm: () {
                          ref
                              .read(staffProvider.notifier)
                              .removeStaff(member.id);
                          appState.removeStaff(member.id);
                        },
                      );
                    }
                  },
                  itemBuilder: (ctx) => [
                    const PopupMenuItem(
                      value: 'edit',
                      child: Row(
                        children: [
                          Icon(Icons.edit_outlined, size: 18),
                          SizedBox(width: 8),
                          Text('Edit Details'),
                        ],
                      ),
                    ),
                    PopupMenuItem(
                      value: 'toggle',
                      child: Row(
                        children: [
                          Icon(
                            member.isActive
                                ? Icons.block_outlined
                                : Icons.check_circle_outline,
                            size: 18,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            member.isActive ? 'Mark Inactive' : 'Mark Active',
                          ),
                        ],
                      ),
                    ),
                    const PopupMenuItem(
                      value: 'delete',
                      child: Row(
                        children: [
                          Icon(
                            Icons.delete_outline,
                            size: 18,
                            color: AppColors.error,
                          ),
                          SizedBox(width: 8),
                          Text(
                            'Remove',
                            style: TextStyle(color: AppColors.error),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 10),

            // Phone & Email
            Row(
              children: [
                Icon(Icons.phone_outlined, size: 14, color: textSecondary),
                const SizedBox(width: 6),
                Text(
                  member.phone,
                  style: TextStyle(fontSize: 12, color: textSecondary),
                ),
                const SizedBox(width: 16),
                Icon(Icons.email_outlined, size: 14, color: textSecondary),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    member.email,
                    style: TextStyle(fontSize: 12, color: textSecondary),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),

            // Assigned Batches Chips
            if (member.batchIds.isNotEmpty) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: member.batchIds.map((bId) {
                  final displayName = batchNameMap[bId] ?? bId;
                  return Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.accent.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      displayName,
                      style: const TextStyle(
                        fontSize: 11,
                        color: AppColors.accent,
                      ),
                    ),
                  );
                }).toList(),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Color _getRoleBadgeColor(String role) {
    switch (role.toLowerCase()) {
      case 'admin':
        return Colors.deepPurple;
      case 'accountant':
        return Colors.green;
      case 'receptionist':
        return Colors.amber.shade800;
      case 'teacher':
      default:
        return AppColors.accent;
    }
  }
}
