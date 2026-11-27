import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../providers/app_providers.dart';
import '../../../providers/app_state_provider.dart';
import '../../../state/app_state.dart';
import '../../../theme/app_theme.dart';
import '../../../core/ui/empty_view.dart';
import '../../../core/ui/loading_view.dart';
import '../../../core/ui/error_view.dart';
import '../../../core/ui/swipe_conflict_blocker.dart';
import '../../../core/ui/app_dialogs.dart';
import '../../../core/ui/gradient_button.dart';
import 'batch_form_sheet.dart';
import 'batch_details_screen.dart';
import '../../../core/subscription/subscription_model.dart';
import '../../../core/subscription/subscription_provider.dart';
import '../../../core/subscription/subscription_feature_guard.dart';
import '../../../core/subscription/subscription_guard_modal.dart';

/// Clean Material 3 Batches Management Screen.
/// Displays active classroom batches, teacher schedules, room allocations,
/// capacity utilization, and allows adding/editing/deleting batches.
class BatchesScreen extends ConsumerStatefulWidget {
  const BatchesScreen({super.key});

  @override
  ConsumerState<BatchesScreen> createState() => _BatchesScreenState();
}

class _BatchesScreenState extends ConsumerState<BatchesScreen> {
  final TextEditingController _searchController = TextEditingController();
  String _selectedSubjectFilter = 'All';

  void _openCreateBatch(BuildContext context) {
    SubscriptionFeatureGuard.protectScreen(
      context,
      ref,
      AppScreenKey.batches,
      () {
        final sub = ref.read(subscriptionProvider);
        final batchCount = ref.read(batchesProvider).valueOrNull?.length ?? 0;
        if (!sub.canAddBatch(batchCount)) {
          SubscriptionGuardModal.showForQuota(
            context,
            'batches',
            customMessage: sub.isValid
                ? 'Your current plan (${sub.resolveDisplayTitle()}) allows up to ${sub.maxBatches} batches. Upgrade to create more batches.'
                : 'An active subscription or trial is required to create new batches.',
          );
          return;
        }
        BatchFormSheet.show(context);
      },
    );
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _confirmDelete(BuildContext context, BatchModel batch) async {
    final confirmed = await AppDialogs.showConfirm(
      context,
      title: 'Delete Batch',
      message:
          'Are you sure you want to delete ${batch.name}? Any student assignments to this batch will need to be reallocated.',
      confirmLabel: 'Delete',
      isDestructive: true,
    );

    if (confirmed) {
      final appState = ref.read(appStateProvider);
      await ref
          .read(batchesProvider.notifier)
          .deleteBatch(batch.id, instituteId: appState.instituteId);
      if (context.mounted) {
        await AppDialogs.showSuccess(
          context,
          'Deleted ${batch.name}.',
          title: 'Batch Deleted',
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surfaceColor = isDark
        ? AppColors.darkSurface
        : AppColors.lightSurfaceElevated;
    final borderColor = isDark ? AppColors.darkBorder : AppColors.lightBorder;
    final textPrimary = isDark
        ? AppColors.darkTextPrimary
        : AppColors.lightTextPrimary;
    final textSecondary = isDark
        ? AppColors.darkTextSecondary
        : AppColors.lightTextSecondary;

    final batchesAsync = ref.watch(batchesProvider);

    return Scaffold(
      backgroundColor: isDark ? AppColors.darkBg : AppColors.lightBg,
      body: Column(
        children: [
          // Top Search Bar
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
            child: TextField(
              controller: _searchController,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                hintText: 'Search batch name, subject, teacher, room...',
                hintStyle: TextStyle(fontSize: 13, color: textSecondary),
                prefixIcon: const Icon(
                  Icons.search,
                  size: 20,
                  color: AppColors.accent,
                ),
                suffixIcon: _searchController.text.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear, size: 18),
                        onPressed: () {
                          _searchController.clear();
                          setState(() {});
                        },
                      )
                    : null,
                filled: true,
                fillColor: isDark
                    ? AppColors.darkSurface
                    : AppColors.lightSurface,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: borderColor),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: borderColor),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(
                    color: AppColors.accent,
                    width: 1.5,
                  ),
                ),
              ),
            ),
          ),

          // Subject Filter Chips
          batchesAsync.maybeWhen(
            data: (batches) {
              if (batches.isEmpty) return const SizedBox.shrink();
              final subjects = [
                'All',
                ...batches
                    .map((b) => b.subject)
                    .where((s) => s.isNotEmpty)
                    .toSet(),
              ];
              if (subjects.length <= 1) return const SizedBox.shrink();

              return HorizontalScrollShield(
                child: SizedBox(
                  height: 42,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    itemCount: subjects.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 8),
                    itemBuilder: (context, idx) {
                      final subj = subjects[idx];
                      final isSelected = _selectedSubjectFilter == subj;
                      return FilterChip(
                        selected: isSelected,
                        label: Text(subj),
                        labelStyle: TextStyle(
                          fontSize: 12,
                          fontWeight: isSelected
                              ? FontWeight.w700
                              : FontWeight.w500,
                          color: isSelected ? AppColors.accent : textSecondary,
                        ),
                        backgroundColor: isDark
                            ? AppColors.darkSurface
                            : AppColors.lightSurface,
                        selectedColor: AppColors.accent.withValues(alpha: 0.15),
                        checkmarkColor: AppColors.accent,
                        side: BorderSide(
                          color: isSelected ? AppColors.accent : borderColor,
                        ),
                        onSelected: (_) {
                          setState(() {
                            _selectedSubjectFilter = subj;
                          });
                        },
                      );
                    },
                  ),
                ),
              );
            },
            orElse: () => const SizedBox.shrink(),
          ),

          const SizedBox(height: 4),

          // Main Batches List Content
          Expanded(
            child: batchesAsync.when(
              loading: () =>
                  const LoadingView(message: 'Loading classroom batches...'),
              error: (err, _) => ErrorView(
                message: 'Failed to load batches: $err',
                onRetry: () => ref.refresh(batchesProvider),
              ),
              data: (batches) {
                final query = _searchController.text.trim().toLowerCase();
                final filtered = batches.where((b) {
                  final matchesSubject =
                      _selectedSubjectFilter == 'All' ||
                      b.subject.toLowerCase() ==
                          _selectedSubjectFilter.toLowerCase();
                  if (!matchesSubject) return false;

                  if (query.isEmpty) return true;
                  return b.name.toLowerCase().contains(query) ||
                      b.subject.toLowerCase().contains(query) ||
                      b.teacher.toLowerCase().contains(query) ||
                      b.room.toLowerCase().contains(query);
                }).toList();

                if (filtered.isEmpty) {
                  return EmptyView(
                    icon: Icons.menu_book_outlined,
                    title: batches.isEmpty
                        ? 'No Batches Created'
                        : 'No Matching Batches',
                    subtitle: batches.isEmpty
                        ? 'Set up batches to schedule classes and assign students.'
                        : 'No batch found matching the current search criteria.',
                    actionLabel: batches.isEmpty ? 'Create Batch' : null,
                    onAction: batches.isEmpty
                        ? () => _openCreateBatch(context)
                        : null,
                  );
                }

                return LayoutBuilder(
                  builder: (context, constraints) {
                    final isWide = constraints.maxWidth >= 720;
                    if (isWide) {
                      return RefreshIndicator(
                        onRefresh: () async => ref.refresh(batchesProvider),
                        color: AppColors.accent,
                        child: GridView.builder(
                          padding: EdgeInsets.fromLTRB(
                            16,
                            8,
                            16,
                            80 + MediaQuery.paddingOf(context).bottom,
                          ),
                          gridDelegate:
                              const SliverGridDelegateWithMaxCrossAxisExtent(
                                maxCrossAxisExtent: 520,
                                mainAxisExtent: 200,
                                crossAxisSpacing: 12,
                                mainAxisSpacing: 12,
                              ),
                          itemCount: filtered.length,
                          itemBuilder: (context, index) {
                            return _buildBatchCard(
                              context,
                              filtered[index],
                              surfaceColor,
                              borderColor,
                              textPrimary,
                              textSecondary,
                              isDark,
                            );
                          },
                        ),
                      );
                    }

                    return RefreshIndicator(
                      onRefresh: () async => ref.refresh(batchesProvider),
                      color: AppColors.accent,
                      child: ListView.builder(
                        padding: EdgeInsets.fromLTRB(
                          16,
                          8,
                          16,
                          80 + MediaQuery.paddingOf(context).bottom,
                        ),
                        itemCount: filtered.length,
                        itemBuilder: (context, index) {
                          return _buildBatchCard(
                            context,
                            filtered[index],
                            surfaceColor,
                            borderColor,
                            textPrimary,
                            textSecondary,
                            isDark,
                          );
                        },
                      ),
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
        onPressed: () => _openCreateBatch(context),
        icon: const Icon(Icons.add),
        label: const Text('Create Batch'),
      ),
    );
  }

  Widget _buildBatchCard(
    BuildContext context,
    BatchModel b,
    Color surfaceColor,
    Color borderColor,
    Color textPrimary,
    Color textSecondary,
    bool isDark,
  ) {
    final pct = b.capacity > 0 ? (b.enrolled / b.capacity) : 0.0;
    final pctInt = (pct * 100).toInt();

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      color: surfaceColor,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: borderColor),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => BatchDetailsScreen.push(context, b),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Top Row: Title, Subject & Overflow Menu
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: isDark
                          ? const Color(0xFF1E293B)
                          : const Color(0xFFEFF6FF),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(
                      Icons.class_outlined,
                      color: AppColors.accent,
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          b.name,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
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
                                color: AppColors.accent.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                b.subject,
                                style: const TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.accent,
                                ),
                              ),
                            ),
                            if (b.teacher.isNotEmpty) ...[
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  '• ${b.teacher}',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: textSecondary,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                  PopupMenuButton<String>(
                    icon: Icon(Icons.more_vert, size: 20, color: textSecondary),
                    onSelected: (action) {
                      if (action == 'view') {
                        BatchDetailsScreen.push(context, b);
                      } else if (action == 'edit') {
                        if (!SubscriptionFeatureGuard.protectScreen(
                          context,
                          ref,
                          AppScreenKey.batches,
                          () => BatchFormSheet.show(context, batchToEdit: b),
                        )) {
                          return;
                        }
                      } else if (action == 'delete') {
                        if (!SubscriptionFeatureGuard.protectScreen(
                          context,
                          ref,
                          AppScreenKey.batches,
                          () => _confirmDelete(context, b),
                        )) {
                          return;
                        }
                      }
                    },
                    itemBuilder: (ctx) => [
                      const PopupMenuItem(
                        value: 'view',
                        child: Row(
                          children: [
                            Icon(Icons.visibility_outlined, size: 18),
                            SizedBox(width: 10),
                            Text('View Details'),
                          ],
                        ),
                      ),
                      const PopupMenuItem(
                        value: 'edit',
                        child: Row(
                          children: [
                            Icon(Icons.edit_outlined, size: 18),
                            SizedBox(width: 10),
                            Text('Edit Batch'),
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
                            SizedBox(width: 10),
                            Text(
                              'Delete Batch',
                              style: TextStyle(color: AppColors.error),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ),

              const SizedBox(height: 12),

              // Info Row: Timing & Room
              Wrap(
                spacing: 16,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.access_time_outlined,
                        size: 15,
                        color: textSecondary,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        b.time.isNotEmpty ? b.time : 'Timing unset',
                        style: TextStyle(fontSize: 12, color: textSecondary),
                      ),
                    ],
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.meeting_room_outlined,
                        size: 15,
                        color: textSecondary,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        b.room.isNotEmpty ? b.room : 'Room unset',
                        style: TextStyle(fontSize: 12, color: textSecondary),
                      ),
                    ],
                  ),
                ],
              ),

              const SizedBox(height: 14),

              // Capacity Progress Bar
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      'Enrolled: ${b.enrolled} / ${b.capacity} Students',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: textSecondary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '$pctInt% Full',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: pctInt >= 90
                          ? AppColors.warning
                          : AppColors.accent,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: pct.clamp(0.0, 1.0),
                  minHeight: 6,
                  backgroundColor: isDark
                      ? const Color(0xFF1E293B)
                      : const Color(0xFFE2E8F0),
                  valueColor: AlwaysStoppedAnimation<Color>(
                    pctInt >= 90 ? AppColors.warning : AppColors.accent,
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
