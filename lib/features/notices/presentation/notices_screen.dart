import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../providers/app_providers.dart';
import '../../../theme/app_theme.dart';
import '../../../core/ui/empty_view.dart';
import '../../../core/ui/loading_view.dart';
import '../../../core/ui/error_view.dart';
import '../../../core/ui/gradient_button.dart';
import '../../../core/subscription/subscription_feature_guard.dart';
import '../../../core/subscription/subscription_model.dart';
import 'notice_form_sheet.dart';

/// Clean Material 3 Notices & Circulars Screen.
/// Inspired by Google Classroom Stream simplicity: Chronological broadcast feed, audience targeting, urgent flags.
class NoticesScreen extends ConsumerStatefulWidget {
  const NoticesScreen({super.key});

  @override
  ConsumerState<NoticesScreen> createState() => _NoticesScreenState();
}

class _NoticesScreenState extends ConsumerState<NoticesScreen> {
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  String _selectedFilter = 'all'; // 'all', 'urgent', or 'batch:NAME'

  @override
  void initState() {
    super.initState();
    _searchController.addListener(() {
      setState(() => _searchQuery = _searchController.text.trim().toLowerCase());
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _confirmDelete({
    required BuildContext context,
    required String title,
    required VoidCallback onConfirm,
  }) async {
    if (!SubscriptionFeatureGuard.protectScreen(
      context,
      ref,
      AppScreenKey.notices,
      () {},
    )) {
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Notice?'),
        content: Text('Are you sure you want to remove "$title"? This cannot be undone.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: AppColors.error),
            child: const Text('Delete'),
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
    final surfaceColor = isDark ? AppColors.darkSurface : AppColors.lightSurfaceElevated;
    final textPrimary = isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary;
    final textSecondary = isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary;
    final borderColor = isDark ? AppColors.darkBorder : AppColors.lightBorder;

    final noticesAsync = ref.watch(noticesProvider);
    final batchesAsync = ref.watch(batchesProvider);
    final batches = batchesAsync.value ?? [];

    return Scaffold(
      backgroundColor: isDark ? AppColors.darkBg : AppColors.lightBg,
      body: Column(
        children: [
          // Top Search & Filter Bar
          Container(
            color: surfaceColor,
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            child: Column(
              children: [
                // Search Input
                SizedBox(
                  height: 44,
                  child: TextField(
                    controller: _searchController,
                    decoration: InputDecoration(
                      hintText: 'Search announcements & circulars...',
                      hintStyle: TextStyle(fontSize: 13, color: textSecondary),
                      prefixIcon: const Icon(Icons.search, size: 20),
                      contentPadding: const EdgeInsets.symmetric(vertical: 0, horizontal: 12),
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

                // Audience & Urgent Filter Chips
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      FilterChip(
                        label: const Text('All Notices'),
                        selected: _selectedFilter == 'all',
                        onSelected: (_) => setState(() => _selectedFilter = 'all'),
                        selectedColor: AppColors.accent.withValues(alpha: 0.15),
                        labelStyle: TextStyle(
                          fontSize: 12,
                          fontWeight: _selectedFilter == 'all' ? FontWeight.w600 : FontWeight.normal,
                          color: _selectedFilter == 'all' ? AppColors.accent : textSecondary,
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilterChip(
                        label: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.public, size: 14, color: AppColors.accent),
                            SizedBox(width: 4),
                            Text('Common Notices'),
                          ],
                        ),
                        selected: _selectedFilter == 'common',
                        onSelected: (_) => setState(() => _selectedFilter = 'common'),
                        selectedColor: AppColors.accent.withValues(alpha: 0.15),
                        labelStyle: TextStyle(
                          fontSize: 12,
                          fontWeight: _selectedFilter == 'common' ? FontWeight.w600 : FontWeight.normal,
                          color: _selectedFilter == 'common' ? AppColors.accent : textSecondary,
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilterChip(
                        label: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.priority_high, size: 14, color: AppColors.error),
                            SizedBox(width: 4),
                            Text('Urgent Only'),
                          ],
                        ),
                        selected: _selectedFilter == 'urgent',
                        onSelected: (_) => setState(() => _selectedFilter = 'urgent'),
                        selectedColor: AppColors.error.withValues(alpha: 0.15),
                        labelStyle: TextStyle(
                          fontSize: 12,
                          fontWeight: _selectedFilter == 'urgent' ? FontWeight.w600 : FontWeight.normal,
                          color: _selectedFilter == 'urgent' ? AppColors.error : textSecondary,
                        ),
                      ),
                      const SizedBox(width: 8),
                      ...batches.map((batch) {
                        final filterKey = 'batch:${batch.name}';
                        final isSelected = _selectedFilter == filterKey;
                        return Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: FilterChip(
                            label: Text(batch.name),
                            selected: isSelected,
                            onSelected: (_) => setState(() => _selectedFilter = filterKey),
                            selectedColor: AppColors.accent.withValues(alpha: 0.15),
                            labelStyle: TextStyle(
                              fontSize: 12,
                              fontWeight: isSelected ? FontWeight.w600 : FontWeight.normal,
                              color: isSelected ? AppColors.accent : textSecondary,
                            ),
                          ),
                        );
                      }),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Divider(height: 1, thickness: 1, color: borderColor),

          // Notices Feed
          Expanded(
            child: noticesAsync.when(
              loading: () => const LoadingView(message: 'Loading notices stream...'),
              error: (err, _) => ErrorView(
                message: 'Failed to load notices: $err',
                onRetry: () => ref.read(noticesProvider.notifier).refresh(),
              ),
              data: (notices) {
                // Apply Filter & Search
                final filtered = notices.where((n) {
                  // Filter mode
                  if (_selectedFilter == 'urgent' && !n.isUrgent) return false;
                  if (_selectedFilter == 'common' && n.target != 'all') return false;
                  if (_selectedFilter.startsWith('batch:') && n.target != _selectedFilter) {
                    return false;
                  }

                  // Search query
                  if (_searchQuery.isNotEmpty) {
                    final q = _searchQuery;
                    final matches = n.title.toLowerCase().contains(q) ||
                        n.message.toLowerCase().contains(q) ||
                        n.target.toLowerCase().contains(q) ||
                        n.type.toLowerCase().contains(q);
                    if (!matches) return false;
                  }

                  return true;
                }).toList();

                if (filtered.isEmpty) {
                  return EmptyView(
                    title: 'No Notices Found',
                    subtitle: _searchQuery.isNotEmpty || _selectedFilter != 'all'
                        ? 'No announcements match the selected filter.'
                        : 'Broadcast important circulars, schedules, and alerts here.',
                    icon: Icons.campaign_outlined,
                    actionLabel: 'Broadcast Notice',
                    onAction: () => NoticeFormSheet.show(context),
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
                    final notice = filtered[index];
                    final cardColor = isDark ? AppColors.darkSurface : Colors.white;

                    return Card(
                      color: cardColor,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: BorderSide(
                          color: notice.isUrgent
                              ? AppColors.error.withValues(alpha: 0.4)
                              : borderColor,
                          width: notice.isUrgent ? 1.5 : 1.0,
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // Card Header: Icon, Title, and Action Menu
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Container(
                                  padding: const EdgeInsets.all(8),
                                  decoration: BoxDecoration(
                                    color: notice.isUrgent
                                        ? AppColors.error.withValues(alpha: 0.1)
                                        : AppColors.accent.withValues(alpha: 0.1),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Icon(
                                    notice.isUrgent ? Icons.priority_high : Icons.campaign_outlined,
                                    color: notice.isUrgent ? AppColors.error : AppColors.accent,
                                    size: 20,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        notice.title,
                                        style: TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 16,
                                          color: textPrimary,
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      Wrap(
                                        spacing: 8,
                                        runSpacing: 4,
                                        crossAxisAlignment: WrapCrossAlignment.center,
                                        children: [
                                          if (notice.isUrgent)
                                            Container(
                                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                              decoration: BoxDecoration(
                                                color: AppColors.error.withValues(alpha: 0.12),
                                                borderRadius: BorderRadius.circular(4),
                                              ),
                                              child: const Text(
                                                'URGENT',
                                                style: TextStyle(
                                                  fontSize: 10,
                                                  fontWeight: FontWeight.bold,
                                                  color: AppColors.error,
                                                ),
                                              ),
                                            ),
                                          Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                            decoration: BoxDecoration(
                                              color: AppColors.accent.withValues(alpha: 0.08),
                                              borderRadius: BorderRadius.circular(4),
                                            ),
                                            child: Text(
                                              notice.target == 'all'
                                                  ? 'All Institute'
                                                  : notice.target.replaceFirst('batch:', 'Batch: '),
                                              style: const TextStyle(
                                                fontSize: 11,
                                                fontWeight: FontWeight.w500,
                                                color: AppColors.accent,
                                              ),
                                            ),
                                          ),
                                          Text(
                                            '• ${notice.date}',
                                            style: TextStyle(fontSize: 12, color: textSecondary),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                                PopupMenuButton<String>(
                                  icon: Icon(Icons.more_vert, size: 20, color: textSecondary),
                                  onSelected: (val) {
                                    if (val == 'edit') {
                                      NoticeFormSheet.show(context, noticeToEdit: notice);
                                    } else if (val == 'delete') {
                                      _confirmDelete(
                                        context: context,
                                        title: notice.title,
                                        onConfirm: () => ref.read(noticesProvider.notifier).deleteNotice(notice.id),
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
                                          Text('Edit'),
                                        ],
                                      ),
                                    ),
                                    const PopupMenuItem(
                                      value: 'delete',
                                      child: Row(
                                        children: [
                                          Icon(Icons.delete_outline, size: 18, color: AppColors.error),
                                          SizedBox(width: 8),
                                          Text('Delete', style: TextStyle(color: AppColors.error)),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),

                            // Notice Content
                            Text(
                              notice.message,
                              style: TextStyle(
                                fontSize: 14,
                                height: 1.45,
                                color: textPrimary,
                              ),
                            ),
                            const SizedBox(height: 12),

                            // Card Footer: Type tag & Read count
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  notice.type.toUpperCase(),
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: textSecondary,
                                    letterSpacing: 0.5,
                                  ),
                                ),
                                if (notice.readBy.isNotEmpty)
                                  Row(
                                    children: [
                                      Icon(Icons.visibility_outlined, size: 14, color: textSecondary),
                                      const SizedBox(width: 4),
                                      Text(
                                        '${notice.readBy.length} read',
                                        style: TextStyle(fontSize: 11, color: textSecondary),
                                      ),
                                    ],
                                  ),
                              ],
                            ),
                          ],
                        ),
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
        onPressed: () => SubscriptionFeatureGuard.protectScreen(
          context,
          ref,
          AppScreenKey.notices,
          () => NoticeFormSheet.show(context),
        ),
        icon: const Icon(Icons.add),
        label: const Text('Broadcast'),
      ),
    );
  }
}
