import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../providers/app_providers.dart';
import '../../../state/app_state.dart';
import '../../../theme/app_theme.dart';
import '../../../core/ui/app_dialogs.dart';
import '../../../core/ui/app_pickers.dart';
import '../../../core/ui/gradient_button.dart';
import '../../../core/subscription/subscription_provider.dart';
import '../../../core/subscription/subscription_guard_modal.dart';

/// Clean Material 3 Bottom Sheet for creating and editing Homework assignments.
/// Google Classroom simplicity: Clear fields, batch dropdown, date picker, double-tap prevention.
class HomeworkFormSheet extends ConsumerStatefulWidget {
  final HomeworkModel? homeworkToEdit;

  const HomeworkFormSheet({
    super.key,
    this.homeworkToEdit,
  });

  static Future<void> show(
    BuildContext context, {
    HomeworkModel? homeworkToEdit,
  }) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      constraints: const BoxConstraints(maxWidth: 640),
      builder: (ctx) => HomeworkFormSheet(homeworkToEdit: homeworkToEdit),
    );
  }

  @override
  ConsumerState<HomeworkFormSheet> createState() => _HomeworkFormSheetState();
}

class _HomeworkFormSheetState extends ConsumerState<HomeworkFormSheet> {
  final _formKey = GlobalKey<FormState>();

  late final TextEditingController _titleController;
  late final TextEditingController _subjectController;
  late final TextEditingController _descriptionController;
  String? _selectedBatch;
  DateTime _selectedDeadline = DateTime.now().add(const Duration(days: 2));
  bool _isSaving = false;

  bool get isEditing => widget.homeworkToEdit != null;

  @override
  void initState() {
    super.initState();
    final hw = widget.homeworkToEdit;
    _titleController = TextEditingController(text: hw?.title ?? '');
    _subjectController = TextEditingController(text: hw?.subject ?? '');
    _descriptionController = TextEditingController(text: hw?.description ?? '');
    _selectedBatch = hw?.batch.isNotEmpty == true ? hw!.batch : null;

    if (hw != null && hw.deadline.isNotEmpty) {
      try {
        _selectedDeadline = DateTime.parse(hw.deadline);
      } catch (_) {
        _selectedDeadline = DateTime.now().add(const Duration(days: 2));
      }
    }
  }

  @override
  void dispose() {
    _titleController.dispose();
    _subjectController.dispose();
    _descriptionController.dispose();
    super.dispose();
  }

  Future<void> _pickDeadline(BuildContext context) async {
    final picked = await AppPickers.showAppDatePicker(
      context: context,
      initialDate: _selectedDeadline,
      firstDate: DateTime.now().subtract(const Duration(days: 30)),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (picked != null) {
      setState(() => _selectedDeadline = picked);
    }
  }

  Future<void> _handleSave() async {
    if (_isSaving) return;
    if (!_formKey.currentState!.validate()) return;

    if (_selectedBatch == null || _selectedBatch!.trim().isEmpty) {
      await AppDialogs.showWarning(
        context,
        'Please select a batch for this assignment.',
      );
      return;
    }

    final sub = ref.read(subscriptionProvider);
    if (!sub.canAccess(FeatureKey.homework)) {
      SubscriptionGuardModal.show(context, FeatureKey.homework);
      return;
    }

    setState(() => _isSaving = true);

    try {
      final formattedDeadline = DateFormat('yyyy-MM-dd').format(_selectedDeadline);
      final title = _titleController.text.trim();
      final subject = _subjectController.text.trim();
      final batch = _selectedBatch!.trim();

      // Determine total students in batch
      final allStudents = ref.read(studentsProvider).valueOrNull ?? [];
      final batchStudentCount = allStudents.where((s) => s.isActive && s.batch == batch).length;

      if (isEditing) {
        final existing = widget.homeworkToEdit!;
        final updated = HomeworkModel(
          id: existing.id,
          title: title,
          batch: batch,
          subject: subject,
          deadline: formattedDeadline,
          submitted: existing.submitted,
          total: batchStudentCount > 0 ? batchStudentCount : existing.total,
          attachments: existing.attachments,
          isCompleted: existing.isCompleted,
          description: _descriptionController.text.trim(),
        );
        await ref.read(homeworksProvider.notifier).updateHomework(updated);
      } else {
        final newHw = HomeworkModel(
          id: 'hw_${DateTime.now().millisecondsSinceEpoch}',
          title: title,
          batch: batch,
          subject: subject,
          deadline: formattedDeadline,
          submitted: 0,
          total: batchStudentCount,
          attachments: [],
          isCompleted: false,
          description: _descriptionController.text.trim(),
        );
        await ref.read(homeworksProvider.notifier).addHomework(newHw);
      }

      if (mounted) {
        final hostContext = Navigator.of(context).context;
        Navigator.pop(context);
        if (hostContext.mounted) {
          await AppDialogs.showSuccess(
            hostContext,
            isEditing
                ? 'Assignment updated successfully.'
                : 'Assignment published successfully.',
          );
        }
      }
    } catch (e) {
      if (mounted) {
        await AppDialogs.showError(context, 'Failed to save assignment: $e');
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surfaceColor = isDark ? AppColors.darkSurface : Colors.white;
    final textPrimary = isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary;
    final textSecondary = isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary;
    final borderColor = isDark ? AppColors.darkBorder : AppColors.lightBorder;

    final batchesAsync = ref.watch(batchesProvider);
    final batchesList = batchesAsync.value ?? [];

    return Container(
      decoration: BoxDecoration(
        color: surfaceColor,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 20,
        bottom: MediaQuery.of(context).viewInsets.bottom + 20,
      ),
      child: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Header
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: AppColors.accent.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(Icons.assignment_outlined, color: AppColors.accent, size: 22),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      isEditing ? 'Edit Assignment' : 'Create Assignment',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: textPrimary,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
              const SizedBox(height: 18),

              // Title Field
              TextFormField(
                controller: _titleController,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Assignment Title *',
                  hintText: 'e.g., Chapter 3 Practice Problems',
                  prefixIcon: Icon(Icons.title, size: 20),
                ),
                validator: (val) {
                  if (val == null || val.trim().isEmpty) {
                    return 'Title is required';
                  }
                  if (val.trim().length < 3) {
                    return 'Must be at least 3 characters';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 14),

              // Batch Selection Dropdown
              DropdownButtonFormField<String>(
                initialValue: _selectedBatch != null && batchesList.any((b) => b.name == _selectedBatch)
                    ? _selectedBatch
                    : null,
                decoration: const InputDecoration(
                  labelText: 'Target Batch *',
                  prefixIcon: Icon(Icons.group_outlined, size: 20),
                ),
                items: batchesList.map((batch) {
                  return DropdownMenuItem<String>(
                    value: batch.name,
                    child: Text(
                      batch.name,
                      style: TextStyle(color: textPrimary),
                    ),
                  );
                }).toList(),
                onChanged: (newBatch) {
                  setState(() {
                    _selectedBatch = newBatch;
                    // Auto-fill subject from batch if subject is empty
                    if (newBatch != null && _subjectController.text.trim().isEmpty) {
                      final matching = batchesList.where((b) => b.name == newBatch).firstOrNull;
                      if (matching != null && matching.subject.isNotEmpty) {
                        _subjectController.text = matching.subject;
                      }
                    }
                  });
                },
                validator: (val) {
                  if (val == null || val.trim().isEmpty) {
                    return 'Please select a batch';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 14),

              // Subject Field
              TextFormField(
                controller: _subjectController,
                decoration: const InputDecoration(
                  labelText: 'Subject *',
                  hintText: 'e.g., Mathematics, Physics',
                  prefixIcon: Icon(Icons.book_outlined, size: 20),
                ),
                validator: (val) {
                  if (val == null || val.trim().isEmpty) {
                    return 'Subject is required';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 14),

              // Due Date Selector
              InkWell(
                onTap: () => _pickDeadline(context),
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                  decoration: BoxDecoration(
                    border: Border.all(color: borderColor),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.calendar_today_outlined, size: 20, color: AppColors.accent),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Due Date',
                              style: TextStyle(
                                fontSize: 11,
                                color: textSecondary,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              DateFormat('EEE, dd MMM yyyy').format(_selectedDeadline),
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: textPrimary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      TextButton(
                        onPressed: () => _pickDeadline(context),
                        child: const Text('Change'),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),

              // Description Field
              TextFormField(
                controller: _descriptionController,
                maxLines: 3,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Description',
                  hintText: 'Instructions, chapters, or notes for students',
                  alignLabelWithHint: true,
                  prefixIcon: Icon(Icons.notes_outlined, size: 20),
                ),
              ),
              const SizedBox(height: 24),

              // Action Buttons
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _isSaving ? null : () => Navigator.pop(context),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                      child: const Text('Cancel'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: AppGradientButton(
                      expand: true,
                      borderRadius: 10,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      onPressed: _isSaving ? null : _handleSave,
                      child: _isSaving
                          ? const SizedBox(
                              height: 20,
                              width: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : Text(isEditing ? 'Save Changes' : 'Publish Assignment'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
