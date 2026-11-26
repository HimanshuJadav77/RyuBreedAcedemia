import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../providers/app_providers.dart';
import '../../../theme/app_theme.dart';
import '../../../core/ui/empty_view.dart';
import '../../../core/ui/loading_view.dart';
import '../../../core/ui/error_view.dart';
import '../../../core/ui/gradient_button.dart';
import 'homework_form_sheet.dart';
import 'test_form_sheet.dart';
import 'study_material_form_sheet.dart';
import '../../../core/subscription/subscription_feature_guard.dart';
import '../../../core/subscription/subscription_model.dart';

/// Clean Material 3 Academics Screen.
/// Inspired by Google Classroom simplicity: Classwork-oriented tabs for Homework, Tests, and Study Materials.
class AcademicsScreen extends ConsumerStatefulWidget {
  const AcademicsScreen({super.key});

  @override
  ConsumerState<AcademicsScreen> createState() => _AcademicsScreenState();
}

class _AcademicsScreenState extends ConsumerState<AcademicsScreen> with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  String? _selectedBatchFilter;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    _searchController.addListener(() {
      setState(() => _searchQuery = _searchController.text.trim().toLowerCase());
    });
  }

  @override
  void dispose() {
    _tabController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  void _showCreateOptions(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surfaceColor = isDark ? AppColors.darkSurface : Colors.white;
    final textPrimary = isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary;
    final textSecondary = isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary;

    showModalBottomSheet(
      context: context,
      backgroundColor: surfaceColor,
      constraints: const BoxConstraints(maxWidth: 640),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
                  child: Text(
                    'Create Academic Item',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: textPrimary,
                    ),
                  ),
                ),
                ListTile(
                  leading: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: AppColors.accent.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(Icons.assignment_outlined, color: AppColors.accent),
                  ),
                  title: Text('Homework Assignment', style: TextStyle(color: textPrimary, fontWeight: FontWeight.w600)),
                  subtitle: Text('Post practice questions, homework, and deadlines', style: TextStyle(color: textSecondary, fontSize: 12)),
                  onTap: () {
                    Navigator.pop(ctx);
                    SubscriptionFeatureGuard.protect(context, ref, FeatureKey.homework, () {
                      HomeworkFormSheet.show(context);
                    });
                  },
                ),
                ListTile(
                  leading: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: AppColors.accent.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(Icons.quiz_outlined, color: AppColors.accent),
                  ),
                  title: Text('Test / Quiz', style: TextStyle(color: textPrimary, fontWeight: FontWeight.w600)),
                  subtitle: Text('Schedule tests, record marks, and monitor performance', style: TextStyle(color: textSecondary, fontSize: 12)),
                  onTap: () {
                    Navigator.pop(ctx);
                    SubscriptionFeatureGuard.protect(context, ref, FeatureKey.tests, () {
                      TestFormSheet.show(context);
                    });
                  },
                ),
                ListTile(
                  leading: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: AppColors.accent.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(Icons.menu_book_outlined, color: AppColors.accent),
                  ),
                  title: Text('Study Material', style: TextStyle(color: textPrimary, fontWeight: FontWeight.w600)),
                  subtitle: Text('Upload notes, chapter summaries, and references', style: TextStyle(color: textSecondary, fontSize: 12)),
                  onTap: () {
                    Navigator.pop(ctx);
                    SubscriptionFeatureGuard.protect(context, ref, FeatureKey.studyMaterials, () {
                      StudyMaterialFormSheet.show(context);
                    });
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _confirmDelete({
    required BuildContext context,
    required String title,
    required VoidCallback onConfirm,
  }) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Academic Item?'),
        content: Text('Are you sure you want to delete "$title"? This action cannot be undone.'),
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

    final batchesAsync = ref.watch(batchesProvider);
    final batches = batchesAsync.value ?? [];

    return Scaffold(
      backgroundColor: isDark ? AppColors.darkBg : AppColors.lightBg,
      body: Column(
        children: [
          // Top Controls (Batch Selector & Search)
          Container(
            color: surfaceColor,
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Column(
              children: [
                LayoutBuilder(
                  builder: (context, constraints) {
                    final isNarrow = constraints.maxWidth < 420;
                    final dropdownWidget = Container(
                      height: 44,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(
                        border: Border.all(color: borderColor),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<String?>(
                          value: _selectedBatchFilter,
                          isExpanded: true,
                          hint: Row(
                            children: [
                              const Icon(Icons.school_outlined, size: 18, color: AppColors.accent),
                              const SizedBox(width: 8),
                              Text(
                                'All Batches',
                                style: TextStyle(fontSize: 13, color: textPrimary, fontWeight: FontWeight.w500),
                              ),
                            ],
                          ),
                          items: [
                            DropdownMenuItem<String?>(
                              value: null,
                              child: Text('All Batches', style: TextStyle(fontSize: 13, color: textPrimary)),
                            ),
                            ...batches.map((b) => DropdownMenuItem<String?>(
                                  value: b.name,
                                  child: Text(
                                    b.name,
                                    style: TextStyle(fontSize: 13, color: textPrimary),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                )),
                          ],
                          onChanged: (val) {
                            setState(() => _selectedBatchFilter = val);
                          },
                        ),
                      ),
                    );

                    final searchWidget = SizedBox(
                      height: 44,
                      child: TextField(
                        controller: _searchController,
                        decoration: InputDecoration(
                          hintText: 'Search academics...',
                          hintStyle: TextStyle(fontSize: 13, color: textSecondary),
                          prefixIcon: const Icon(Icons.search, size: 18),
                          contentPadding: const EdgeInsets.symmetric(vertical: 0, horizontal: 10),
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
                    );

                    if (isNarrow) {
                      return Column(
                        children: [
                          dropdownWidget,
                          const SizedBox(height: 8),
                          searchWidget,
                        ],
                      );
                    }

                    return Row(
                      children: [
                        Expanded(flex: 4, child: dropdownWidget),
                        const SizedBox(width: 10),
                        Expanded(flex: 5, child: searchWidget),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 10),

                // Material 3 TabBar
                TabBar(
                  controller: _tabController,
                  indicatorColor: AppColors.accent,
                  labelColor: AppColors.accent,
                  unselectedLabelColor: textSecondary,
                  labelStyle: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                  unselectedLabelStyle: const TextStyle(fontWeight: FontWeight.normal, fontSize: 13),
                  tabs: const [
                    Tab(icon: Icon(Icons.assignment_outlined, size: 20), text: 'Homework'),
                    Tab(icon: Icon(Icons.quiz_outlined, size: 20), text: 'Tests'),
                    Tab(icon: Icon(Icons.menu_book_outlined, size: 20), text: 'Materials'),
                  ],
                ),
              ],
            ),
          ),
          Divider(height: 1, thickness: 1, color: borderColor),

          // Tab Content
          Expanded(
            child: TabBarView(
              controller: _tabController,
              children: [
                _buildHomeworkTab(isDark, borderColor, textPrimary, textSecondary),
                _buildTestsTab(isDark, borderColor, textPrimary, textSecondary),
                _buildMaterialsTab(isDark, borderColor, textPrimary, textSecondary),
              ],
            ),
          ),
        ],
      ),
      floatingActionButton: AppGradientFab(
        heroTag: null,
        onPressed: () => _showCreateOptions(context),
        icon: const Icon(Icons.add),
        label: const Text('Create'),
      ),
    );
  }

  // --- HOMEWORK TAB ---
  Widget _buildHomeworkTab(bool isDark, Color borderColor, Color textPrimary, Color textSecondary) {
    final homeworksAsync = ref.watch(homeworksProvider);

    return homeworksAsync.when(
      loading: () => const LoadingView(message: 'Loading homework assignments...'),
      error: (err, _) => ErrorView(
        message: 'Failed to load assignments: $err',
        onRetry: () => ref.read(homeworksProvider.notifier).refresh(),
      ),
      data: (homeworkList) {
        final filtered = homeworkList.where((hw) {
          final matchesBatch = _selectedBatchFilter == null || hw.batch == _selectedBatchFilter;
          final matchesSearch = _searchQuery.isEmpty ||
              hw.title.toLowerCase().contains(_searchQuery) ||
              hw.subject.toLowerCase().contains(_searchQuery) ||
              hw.batch.toLowerCase().contains(_searchQuery);
          return matchesBatch && matchesSearch;
        }).toList();

        if (filtered.isEmpty) {
          return EmptyView(
            title: 'No Homework Assignments',
            subtitle: _searchQuery.isNotEmpty
                ? 'No assignments match "$_searchQuery"'
                : 'Assignments shared with students will appear here.',
            icon: Icons.assignment_outlined,
            actionLabel: 'Create Assignment',
            onAction: () => HomeworkFormSheet.show(context),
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
          separatorBuilder: (_, _) => const SizedBox(height: 8),
          itemBuilder: (context, index) {
            final hw = filtered[index];
            final cardColor = isDark ? AppColors.darkSurface : Colors.white;

            return Card(
              color: cardColor,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: BorderSide(color: borderColor),
              ),
              child: ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                leading: CircleAvatar(
                  backgroundColor: hw.isCompleted
                      ? Colors.grey.withValues(alpha: 0.15)
                      : AppColors.accent.withValues(alpha: 0.12),
                  child: Icon(
                    hw.isCompleted ? Icons.check_circle_outline : Icons.assignment_outlined,
                    color: hw.isCompleted ? Colors.grey : AppColors.accent,
                    size: 20,
                  ),
                ),
                title: Text(
                  hw.title,
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 15,
                    color: hw.isCompleted ? textSecondary : textPrimary,
                    decoration: hw.isCompleted ? TextDecoration.lineThrough : null,
                  ),
                ),
                subtitle: Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: AppColors.accent.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          hw.batch,
                          style: const TextStyle(fontSize: 11, color: AppColors.accent, fontWeight: FontWeight.w500),
                        ),
                      ),
                      Text(
                        hw.subject,
                        style: TextStyle(fontSize: 12, color: textSecondary),
                      ),
                      Text(
                        '• Due: ${hw.deadline}',
                        style: TextStyle(fontSize: 12, color: textSecondary),
                      ),
                      Text(
                        '• ${hw.submitted}/${hw.total} submitted',
                        style: TextStyle(fontSize: 12, color: textSecondary),
                      ),
                    ],
                  ),
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Status Toggle Button
                    IconButton(
                      icon: Icon(
                        hw.isCompleted ? Icons.check_box : Icons.check_box_outline_blank,
                        color: hw.isCompleted ? AppColors.accent : textSecondary,
                      ),
                      tooltip: hw.isCompleted ? 'Mark Active' : 'Mark Completed',
                      onPressed: () {
                        ref.read(homeworksProvider.notifier).toggleHomeworkStatus(hw.id);
                      },
                    ),
                    // Overflow menu
                    PopupMenuButton<String>(
                      icon: Icon(Icons.more_vert, size: 20, color: textSecondary),
                      onSelected: (val) {
                        if (val == 'edit') {
                          HomeworkFormSheet.show(context, homeworkToEdit: hw);
                        } else if (val == 'delete') {
                          _confirmDelete(
                            context: context,
                            title: hw.title,
                            onConfirm: () => ref.read(homeworksProvider.notifier).deleteHomework(hw.id),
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
              ),
            );
          },
        );
      },
    );
  }

  // --- TESTS TAB ---
  Widget _buildTestsTab(bool isDark, Color borderColor, Color textPrimary, Color textSecondary) {
    final testsAsync = ref.watch(testsProvider);

    return testsAsync.when(
      loading: () => const LoadingView(message: 'Loading test records...'),
      error: (err, _) => ErrorView(
        message: 'Failed to load tests: $err',
        onRetry: () => ref.read(testsProvider.notifier).refresh(),
      ),
      data: (testList) {
        final filtered = testList.where((test) {
          final matchesBatch = _selectedBatchFilter == null || test.batch == _selectedBatchFilter;
          final matchesSearch = _searchQuery.isEmpty ||
              test.title.toLowerCase().contains(_searchQuery) ||
              test.subject.toLowerCase().contains(_searchQuery) ||
              test.batch.toLowerCase().contains(_searchQuery);
          return matchesBatch && matchesSearch;
        }).toList();

        if (filtered.isEmpty) {
          return EmptyView(
            title: 'No Tests Scheduled',
            subtitle: _searchQuery.isNotEmpty
                ? 'No tests match "$_searchQuery"'
                : 'Tests, exams, and grading records will appear here.',
            icon: Icons.quiz_outlined,
            actionLabel: 'Schedule Test',
            onAction: () => TestFormSheet.show(context),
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
          separatorBuilder: (_, _) => const SizedBox(height: 8),
          itemBuilder: (context, index) {
            final test = filtered[index];
            final cardColor = isDark ? AppColors.darkSurface : Colors.white;
            final isCompleted = test.status.toLowerCase() == 'completed';

            return Card(
              color: cardColor,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: BorderSide(color: borderColor),
              ),
              child: ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                leading: CircleAvatar(
                  backgroundColor: AppColors.accent.withValues(alpha: 0.12),
                  child: const Icon(
                    Icons.quiz_outlined,
                    color: AppColors.accent,
                    size: 20,
                  ),
                ),
                title: Text(
                  test.title,
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 15,
                    color: textPrimary,
                  ),
                ),
                subtitle: Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: AppColors.accent.withValues(alpha: 0.08),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              test.batch,
                              style: const TextStyle(fontSize: 11, color: AppColors.accent, fontWeight: FontWeight.w500),
                            ),
                          ),
                          Text(test.subject, style: TextStyle(fontSize: 12, color: textSecondary)),
                          Text('• Date: ${test.date}', style: TextStyle(fontSize: 12, color: textSecondary)),
                          Text('• Total: ${test.totalMarks} Marks', style: TextStyle(fontSize: 12, color: textSecondary)),
                        ],
                      ),
                      if (test.avgScore > 0 || test.topPerformer.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            if (test.avgScore > 0)
                              Text(
                                'Avg: ${test.avgScore.toStringAsFixed(1)}/${test.totalMarks}',
                                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: AppColors.accent),
                              ),
                            if (test.avgScore > 0 && test.topPerformer.isNotEmpty)
                              Text('  •  ', style: TextStyle(color: textSecondary, fontSize: 11)),
                            if (test.topPerformer.isNotEmpty)
                              Text(
                                'Top: ${test.topPerformer}',
                                style: TextStyle(fontSize: 11, color: textSecondary),
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: isCompleted
                            ? Colors.green.withValues(alpha: 0.1)
                            : AppColors.accent.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        test.status,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: isCompleted ? Colors.green : AppColors.accent,
                        ),
                      ),
                    ),
                    PopupMenuButton<String>(
                      icon: Icon(Icons.more_vert, size: 20, color: textSecondary),
                      onSelected: (val) {
                        if (val == 'edit') {
                          TestFormSheet.show(context, testToEdit: test);
                        } else if (val == 'delete') {
                          _confirmDelete(
                            context: context,
                            title: test.title,
                            onConfirm: () => ref.read(testsProvider.notifier).deleteTest(test.id),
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
              ),
            );
          },
        );
      },
    );
  }

  // --- STUDY MATERIALS TAB ---
  Widget _buildMaterialsTab(bool isDark, Color borderColor, Color textPrimary, Color textSecondary) {
    final materialsAsync = ref.watch(studyMaterialsProvider);

    return materialsAsync.when(
      loading: () => const LoadingView(message: 'Loading study materials...'),
      error: (err, _) => ErrorView(
        message: 'Failed to load study materials: $err',
        onRetry: () => ref.read(studyMaterialsProvider.notifier).refresh(),
      ),
      data: (materialsList) {
        final filtered = materialsList.where((m) {
          final matchesBatch = _selectedBatchFilter == null || m.batch == _selectedBatchFilter;
          final matchesSearch = _searchQuery.isEmpty ||
              m.title.toLowerCase().contains(_searchQuery) ||
              m.subject.toLowerCase().contains(_searchQuery) ||
              m.chapter.toLowerCase().contains(_searchQuery) ||
              m.batch.toLowerCase().contains(_searchQuery);
          return matchesBatch && matchesSearch;
        }).toList();

        if (filtered.isEmpty) {
          return EmptyView(
            title: 'No Study Materials',
            subtitle: _searchQuery.isNotEmpty
                ? 'No materials match "$_searchQuery"'
                : 'Notes, chapter summaries, and references will appear here.',
            icon: Icons.menu_book_outlined,
            actionLabel: 'Add Material',
            onAction: () => StudyMaterialFormSheet.show(context),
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
          separatorBuilder: (_, _) => const SizedBox(height: 8),
          itemBuilder: (context, index) {
            final mat = filtered[index];
            final cardColor = isDark ? AppColors.darkSurface : Colors.white;

            return Card(
              color: cardColor,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: BorderSide(color: borderColor),
              ),
              child: ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                leading: CircleAvatar(
                  backgroundColor: AppColors.accent.withValues(alpha: 0.12),
                  child: const Icon(
                    Icons.menu_book_outlined,
                    color: AppColors.accent,
                    size: 20,
                  ),
                ),
                title: Text(
                  mat.title,
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 15,
                    color: textPrimary,
                  ),
                ),
                subtitle: Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: AppColors.accent.withValues(alpha: 0.08),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              mat.batch,
                              style: const TextStyle(fontSize: 11, color: AppColors.accent, fontWeight: FontWeight.w500),
                            ),
                          ),
                          Text(mat.subject, style: TextStyle(fontSize: 12, color: textSecondary)),
                          if (mat.chapter.isNotEmpty)
                            Text('• ${mat.chapter}', style: TextStyle(fontSize: 12, color: textSecondary)),
                        ],
                      ),
                      if (mat.description.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          mat.description,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12, color: textSecondary),
                        ),
                      ],
                    ],
                  ),
                ),
                trailing: PopupMenuButton<String>(
                  icon: Icon(Icons.more_vert, size: 20, color: textSecondary),
                  onSelected: (val) {
                    if (val == 'edit') {
                      StudyMaterialFormSheet.show(context, materialToEdit: mat);
                    } else if (val == 'delete') {
                      _confirmDelete(
                        context: context,
                        title: mat.title,
                        onConfirm: () => ref.read(studyMaterialsProvider.notifier).deleteMaterial(mat.id),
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
              ),
            );
          },
        );
      },
    );
  }
}
