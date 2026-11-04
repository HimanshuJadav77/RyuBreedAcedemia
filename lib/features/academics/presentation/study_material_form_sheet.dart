import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../providers/app_providers.dart';
import '../../../state/app_state.dart';
import '../../../theme/app_theme.dart';
import '../../../core/subscription/subscription_provider.dart';
import '../../../core/subscription/subscription_guard_modal.dart';

/// Clean Material 3 Bottom Sheet for adding and sharing Study Materials.
/// Google Classroom simplicity: Material title, batch, subject, chapter, notes.
class StudyMaterialFormSheet extends ConsumerStatefulWidget {
  final StudyMaterialModel? materialToEdit;

  const StudyMaterialFormSheet({
    super.key,
    this.materialToEdit,
  });

  static Future<void> show(
    BuildContext context, {
    StudyMaterialModel? materialToEdit,
  }) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      constraints: const BoxConstraints(maxWidth: 640),
      builder: (ctx) => StudyMaterialFormSheet(materialToEdit: materialToEdit),
    );
  }

  @override
  ConsumerState<StudyMaterialFormSheet> createState() => _StudyMaterialFormSheetState();
}

class _StudyMaterialFormSheetState extends ConsumerState<StudyMaterialFormSheet> {
  final _formKey = GlobalKey<FormState>();

  late final TextEditingController _titleController;
  late final TextEditingController _subjectController;
  late final TextEditingController _chapterController;
  late final TextEditingController _descriptionController;

  String? _selectedBatch;
  bool _isSaving = false;

  bool get isEditing => widget.materialToEdit != null;

  @override
  void initState() {
    super.initState();
    final m = widget.materialToEdit;
    _titleController = TextEditingController(text: m?.title ?? '');
    _subjectController = TextEditingController(text: m?.subject ?? '');
    _chapterController = TextEditingController(text: m?.chapter ?? '');
    _descriptionController = TextEditingController(text: m?.description ?? '');
    _selectedBatch = m?.batch.isNotEmpty == true ? m!.batch : null;
  }

  @override
  void dispose() {
    _titleController.dispose();
    _subjectController.dispose();
    _chapterController.dispose();
    _descriptionController.dispose();
    super.dispose();
  }

  Future<void> _handleSave() async {
    if (_isSaving) return;
    if (!_formKey.currentState!.validate()) return;

    if (_selectedBatch == null || _selectedBatch!.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please select a batch for this study material'),
          backgroundColor: AppColors.error,
        ),
      );
      return;
    }

    final sub = ref.read(subscriptionProvider);
    if (!sub.canAccess(FeatureKey.studyMaterials)) {
      SubscriptionGuardModal.show(context, FeatureKey.studyMaterials);
      return;
    }

    setState(() => _isSaving = true);

    try {
      final title = _titleController.text.trim();
      final subject = _subjectController.text.trim();
      final chapter = _chapterController.text.trim();
      final description = _descriptionController.text.trim();
      final batch = _selectedBatch!.trim();

      if (isEditing) {
        final existing = widget.materialToEdit!;
        final updated = existing.copyWith(
          title: title,
          subject: subject,
          chapter: chapter,
          description: description,
          batch: batch,
        );
        await ref.read(studyMaterialsProvider.notifier).updateMaterial(updated);
      } else {
        final newMaterial = StudyMaterialModel(
          id: 'mat_${DateTime.now().millisecondsSinceEpoch}',
          title: title,
          batch: batch,
          subject: subject,
          chapter: chapter,
          topic: '',
          attachmentPaths: [],
          description: description,
          createdAt: DateTime.now(),
          createdBy: 'Teacher',
          isPublished: true,
        );
        await ref.read(studyMaterialsProvider.notifier).addMaterial(newMaterial);
      }

      if (mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(isEditing ? 'Study material updated successfully' : 'Study material added successfully'),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to save study material: $e'),
            backgroundColor: AppColors.error,
          ),
        );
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
                    child: const Icon(Icons.menu_book_outlined, color: AppColors.accent, size: 22),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      isEditing ? 'Edit Study Material' : 'Add Study Material',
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
                  labelText: 'Material Title *',
                  hintText: 'e.g., Chapter 1 Notes & Key Formulas',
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
                  hintText: 'e.g., Mathematics, Chemistry',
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

              // Chapter Field
              TextFormField(
                controller: _chapterController,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: 'Chapter / Unit',
                  hintText: 'e.g., Unit 2: Kinematics',
                  prefixIcon: Icon(Icons.bookmark_border, size: 20),
                ),
              ),
              const SizedBox(height: 14),

              // Description / Summary
              TextFormField(
                controller: _descriptionController,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Description / Instructions',
                  hintText: 'Add reading notes, important questions, or instructions for students...',
                  alignLabelWithHint: true,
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
                    child: FilledButton(
                      onPressed: _isSaving ? null : _handleSave,
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.accent,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                      child: _isSaving
                          ? const SizedBox(
                              height: 20,
                              width: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : Text(isEditing ? 'Save Changes' : 'Add Material'),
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
