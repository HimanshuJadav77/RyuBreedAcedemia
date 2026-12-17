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

/// Clean Material 3 Bottom Sheet for Scheduling and Editing Tests and Exams.
/// Inspired by Google Classroom simplicity: Clean inputs, batch dropdown, date selector, marks validation.
class TestFormSheet extends ConsumerStatefulWidget {
  final TestModel? testToEdit;

  const TestFormSheet({
    super.key,
    this.testToEdit,
  });

  static Future<void> show(
    BuildContext context, {
    TestModel? testToEdit,
  }) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      constraints: const BoxConstraints(maxWidth: 640),
      builder: (ctx) => TestFormSheet(testToEdit: testToEdit),
    );
  }

  @override
  ConsumerState<TestFormSheet> createState() => _TestFormSheetState();
}

class _TestFormSheetState extends ConsumerState<TestFormSheet> {
  final _formKey = GlobalKey<FormState>();

  late final TextEditingController _titleController;
  late final TextEditingController _subjectController;
  late final TextEditingController _totalMarksController;
  late final TextEditingController _avgScoreController;
  late final TextEditingController _topPerformerController;
  late final TextEditingController _descriptionController;

  String? _selectedBatch;
  String _selectedStatus = 'Scheduled';
  DateTime _selectedDate = DateTime.now().add(const Duration(days: 3));
  bool _isSaving = false;

  bool get isEditing => widget.testToEdit != null;

  @override
  void initState() {
    super.initState();
    final t = widget.testToEdit;
    _titleController = TextEditingController(text: t?.title ?? '');
    _subjectController = TextEditingController(text: t?.subject ?? '');
    _totalMarksController = TextEditingController(text: (t?.totalMarks ?? 100).toString());
    _avgScoreController = TextEditingController(text: t != null && t.avgScore > 0 ? t.avgScore.toStringAsFixed(1) : '');
    _topPerformerController = TextEditingController(text: t?.topPerformer ?? '');
    _descriptionController = TextEditingController(text: t?.description ?? '');
    _selectedBatch = t?.batch.isNotEmpty == true ? t!.batch : null;
    _selectedStatus = _normalizeTestStatus(t?.status);
    // Defensive: ensure _selectedStatus matches exactly one dropdown item value
    if (_selectedStatus != 'Scheduled' && _selectedStatus != 'Completed') {
      _selectedStatus = 'Scheduled';
    }

    if (t != null && t.date.isNotEmpty) {
      try {
        _selectedDate = DateTime.parse(t.date);
      } catch (_) {
        _selectedDate = DateTime.now().add(const Duration(days: 3));
      }
    }
  }

  static String _normalizeTestStatus(String? raw) {
    final normalized = (raw ?? '').trim().toLowerCase();
    if (normalized == 'completed' || normalized == 'done' || normalized == 'graded') {
      return 'Completed';
    }
    return 'Scheduled';
  }

  @override
  void dispose() {
    _titleController.dispose();
    _subjectController.dispose();
    _totalMarksController.dispose();
    _avgScoreController.dispose();
    _topPerformerController.dispose();
    _descriptionController.dispose();
    super.dispose();
  }

  Future<void> _pickDate(BuildContext context) async {
    final picked = await AppPickers.showAppDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime.now().subtract(const Duration(days: 365)),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (picked != null) {
      setState(() => _selectedDate = picked);
    }
  }

  Future<void> _handleSave() async {
    if (_isSaving) return;
    if (!_formKey.currentState!.validate()) return;

    if (_selectedBatch == null || _selectedBatch!.trim().isEmpty) {
      await AppDialogs.showWarning(
        context,
        'Please select a batch for this test.',
      );
      return;
    }

    final sub = ref.read(subscriptionProvider);
    if (!sub.canAccess(FeatureKey.tests)) {
      SubscriptionGuardModal.show(context, FeatureKey.tests);
      return;
    }

    setState(() => _isSaving = true);

    try {
      final formattedDate = DateFormat('yyyy-MM-dd').format(_selectedDate);
      final title = _titleController.text.trim();
      final subject = _subjectController.text.trim();
      final batch = _selectedBatch!.trim();
      final totalMarks = int.tryParse(_totalMarksController.text.trim()) ?? 100;
      final avgScore = double.tryParse(_avgScoreController.text.trim()) ?? 0.0;
      final topPerformer = _topPerformerController.text.trim();

      if (isEditing) {
        final existing = widget.testToEdit!;
        final updated = TestModel(
          id: existing.id,
          title: title,
          subject: subject,
          batch: batch,
          date: formattedDate,
          totalMarks: totalMarks,
          avgScore: avgScore,
          topPerformer: topPerformer,
          status: _selectedStatus,
          description: _descriptionController.text.trim(),
        );
        await ref.read(testsProvider.notifier).updateTest(updated);
      } else {
        final newTest = TestModel(
          id: 'test_${DateTime.now().millisecondsSinceEpoch}',
          title: title,
          subject: subject,
          batch: batch,
          date: formattedDate,
          totalMarks: totalMarks,
          avgScore: avgScore,
          topPerformer: topPerformer,
          status: _selectedStatus,
          description: _descriptionController.text.trim(),
        );
        await ref.read(testsProvider.notifier).addTest(newTest);
      }

      if (mounted) {
        final hostContext = Navigator.of(context).context;
        Navigator.pop(context);
        if (hostContext.mounted) {
          await AppDialogs.showSuccess(
            hostContext,
            isEditing
                ? 'Test updated successfully.'
                : 'Test scheduled successfully.',
          );
        }
      }
    } catch (e) {
      if (mounted) {
        await AppDialogs.showError(context, 'Failed to save test: $e');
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
                    child: const Icon(Icons.quiz_outlined, color: AppColors.accent, size: 22),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      isEditing ? 'Edit Test' : 'Schedule Test',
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
                  labelText: 'Test / Exam Title *',
                  hintText: 'e.g., Weekly Mathematics Test',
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
                  hintText: 'e.g., Physics, Chemistry',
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

              // Total Marks and Status
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _totalMarksController,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Total Marks *',
                        hintText: '100',
                        prefixIcon: Icon(Icons.score_outlined, size: 20),
                      ),
                      validator: (val) {
                        if (val == null || val.trim().isEmpty) {
                          return 'Enter marks';
                        }
                        final marks = int.tryParse(val.trim());
                        if (marks == null || marks <= 0) {
                          return 'Invalid number';
                        }
                        return null;
                      },
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: _selectedStatus,
                      decoration: const InputDecoration(
                        labelText: 'Status',
                        prefixIcon: Icon(Icons.flag_outlined, size: 20),
                      ),
                      items: const [
                        DropdownMenuItem(value: 'Scheduled', child: Text('Scheduled')),
                        DropdownMenuItem(value: 'Completed', child: Text('Completed')),
                      ],
                      onChanged: (val) {
                        if (val != null) setState(() => _selectedStatus = val);
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),

              // If completed, show average score and top performer
              if (_selectedStatus == 'Completed') ...[
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _avgScoreController,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: const InputDecoration(
                          labelText: 'Class Average',
                          hintText: 'e.g., 75.5',
                          prefixIcon: Icon(Icons.analytics_outlined, size: 20),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextFormField(
                        controller: _topPerformerController,
                        textCapitalization: TextCapitalization.words,
                        decoration: const InputDecoration(
                          labelText: 'Top Scorer',
                          hintText: 'e.g., Aarav',
                          prefixIcon: Icon(Icons.emoji_events_outlined, size: 20),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
              ],

              // Date Selector
              InkWell(
                onTap: () => _pickDate(context),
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
                              'Test Date',
                              style: TextStyle(
                                fontSize: 11,
                                color: textSecondary,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              DateFormat('EEE, dd MMM yyyy').format(_selectedDate),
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
                        onPressed: () => _pickDate(context),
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
                  hintText: 'Syllabus, topics covered, or exam instructions',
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
                          : Text(isEditing ? 'Save Changes' : 'Schedule Test'),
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
