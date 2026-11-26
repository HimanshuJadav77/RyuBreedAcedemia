import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../providers/app_providers.dart';
import '../../../providers/app_state_provider.dart';
import '../../../state/app_state.dart';
import '../../../theme/app_theme.dart';
import '../../../core/ui/app_dialogs.dart';
import '../../../core/ui/gradient_button.dart';
import '../../../core/subscription/subscription_provider.dart';
import '../../../core/subscription/subscription_guard_modal.dart';

/// Material 3 Form Bottom Sheet for Creating and Editing Batches.
class BatchFormSheet extends ConsumerStatefulWidget {
  final BatchModel? batchToEdit;

  const BatchFormSheet({super.key, this.batchToEdit});

  static Future<void> show(BuildContext context, {BatchModel? batchToEdit}) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      constraints: const BoxConstraints(maxWidth: 640),
      builder: (ctx) => BatchFormSheet(batchToEdit: batchToEdit),
    );
  }

  @override
  ConsumerState<BatchFormSheet> createState() => _BatchFormSheetState();
}

class _BatchFormSheetState extends ConsumerState<BatchFormSheet> {
  final _formKey = GlobalKey<FormState>();

  late final TextEditingController _nameController;
  late final TextEditingController _subjectController;
  late final TextEditingController _teacherController;
  late final TextEditingController _roomController;
  late final TextEditingController _timeController;
  late final TextEditingController _capacityController;

  bool _isSaving = false;

  bool get isEditing => widget.batchToEdit != null;

  @override
  void initState() {
    super.initState();
    final b = widget.batchToEdit;
    _nameController = TextEditingController(text: b?.name ?? '');
    _subjectController = TextEditingController(text: b?.subject ?? '');
    _teacherController = TextEditingController(text: b?.teacher ?? '');
    _roomController = TextEditingController(text: b?.room ?? '');
    _timeController = TextEditingController(text: b?.time ?? '');
    _capacityController = TextEditingController(
      text: (b?.capacity ?? 30).toString(),
    );
  }

  @override
  void dispose() {
    _nameController.dispose();
    _subjectController.dispose();
    _teacherController.dispose();
    _roomController.dispose();
    _timeController.dispose();
    _capacityController.dispose();
    super.dispose();
  }

  Future<void> _pickTime() async {
    final currentText = _timeController.text.trim();
    TimeOfDay initial = const TimeOfDay(hour: 10, minute: 0);

    if (currentText.isNotEmpty) {
      try {
        final parts = currentText.split(' ');
        final timeParts = parts[0].split(':');
        int hour = int.parse(timeParts[0]);
        final minute = int.parse(timeParts[1]);
        if (parts.length > 1 && parts[1].toUpperCase() == 'PM' && hour < 12) {
          hour += 12;
        } else if (parts.length > 1 &&
            parts[1].toUpperCase() == 'AM' &&
            hour == 12) {
          hour = 0;
        }
        initial = TimeOfDay(hour: hour, minute: minute);
      } catch (_) {}
    }

    final picked = await showTimePicker(context: context, initialTime: initial);

    if (picked != null) {
      if (!mounted) return;
      setState(() {
        _timeController.text = picked.format(context);
      });
    }
  }

  Future<void> _handleSave() async {
    if (!_formKey.currentState!.validate()) return;

    final sub = ref.read(subscriptionProvider);
    final currentCount = ref.read(batchesProvider).valueOrNull?.length ?? 0;
    if (!isEditing && !sub.canAddBatch(currentCount)) {
      SubscriptionGuardModal.show(
        context,
        FeatureKey.cloudSync,
        customMessage: sub.isValid
            ? 'Your current plan (${sub.plan.title}) allows up to ${sub.maxBatches} batches. Upgrade to create more batches.'
            : 'Your subscription or trial has expired. Subscribe to create new batches.',
      );
      return;
    }

    final appState = ref.read(appStateProvider);
    if (!isEditing && appState.isFreeTier && !appState.canAddBatch) {
      await AppDialogs.showWarning(
        context,
        appState.freeTierLimitMessage,
        title: 'Plan Limit Reached',
      );
      return;
    }

    setState(() => _isSaving = true);

    try {
      final capacity = int.tryParse(_capacityController.text.trim()) ?? 30;
      final notifier = ref.read(batchesProvider.notifier);

      if (isEditing) {
        final existing = widget.batchToEdit!;
        final updated = BatchModel(
          id: existing.id,
          name: _nameController.text.trim(),
          subject: _subjectController.text.trim(),
          time: _timeController.text.trim(),
          room: _roomController.text.trim(),
          capacity: capacity,
          enrolled: existing.enrolled,
          teacher: _teacherController.text.trim(),
          badgeColor: existing.badgeColor,
        );

        await notifier.updateBatch(updated);

        if (mounted) {
          final hostContext = Navigator.of(context).context;
          Navigator.pop(context);
          if (hostContext.mounted) {
            await AppDialogs.showSuccess(
              hostContext,
              'Batch updated successfully.',
            );
          }
        }
      } else {
        final newBatch = BatchModel(
          id: 'BAT-${DateTime.now().millisecondsSinceEpoch}',
          name: _nameController.text.trim(),
          subject: _subjectController.text.trim(),
          time: _timeController.text.trim(),
          room: _roomController.text.trim(),
          capacity: capacity,
          enrolled: 0,
          teacher: _teacherController.text.trim(),
          badgeColor: AppColors.accent,
        );

        await notifier.addBatch(newBatch);

        if (mounted) {
          final hostContext = Navigator.of(context).context;
          Navigator.pop(context);
          if (hostContext.mounted) {
            await AppDialogs.showSuccess(
              hostContext,
              'Batch created successfully.',
            );
          }
        }
      }
    } catch (e) {
      if (mounted) {
        await AppDialogs.showError(context, 'Failed to save batch: $e');
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surfaceColor = isDark ? AppColors.darkSurface : Colors.white;
    final textPrimary = isDark
        ? AppColors.darkTextPrimary
        : AppColors.lightTextPrimary;
    final textSecondary = isDark
        ? AppColors.darkTextSecondary
        : AppColors.lightTextSecondary;
    final borderColor = isDark ? AppColors.darkBorder : AppColors.lightBorder;

    return Container(
      decoration: BoxDecoration(
        color: surfaceColor,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      padding: EdgeInsets.only(
        top: 16,
        left: 20,
        right: 20,
        bottom: MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      child: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Drag handle
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: isDark
                        ? AppColors.darkBorder
                        : AppColors.lightBorder,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 16),

              // Title Header
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    isEditing ? 'Edit Batch Details' : 'Create New Batch',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: textPrimary,
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close, size: 20),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                isEditing
                    ? 'Update schedule, classroom, teacher, or capacity'
                    : 'Set up a new classroom batch for students and attendance',
                style: TextStyle(fontSize: 12, color: textSecondary),
              ),
              const SizedBox(height: 20),

              // Batch Name Field
              TextFormField(
                controller: _nameController,
                decoration: InputDecoration(
                  labelText: 'Batch Name *',
                  hintText: 'e.g. Grade 12 Physics - Batch A',
                  prefixIcon: const Icon(Icons.class_outlined, size: 20),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                textCapitalization: TextCapitalization.words,
                validator: (val) {
                  if (val == null || val.trim().isEmpty) {
                    return 'Please enter batch name';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 14),

              // Subject Field
              TextFormField(
                controller: _subjectController,
                decoration: InputDecoration(
                  labelText: 'Subject *',
                  hintText: 'e.g. Physics / Mathematics',
                  prefixIcon: const Icon(Icons.menu_book_outlined, size: 20),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                textCapitalization: TextCapitalization.words,
                validator: (val) {
                  if (val == null || val.trim().isEmpty) {
                    return 'Please enter subject';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 14),

              // Teacher Name Field
              TextFormField(
                controller: _teacherController,
                decoration: InputDecoration(
                  labelText: 'Teacher / Instructor',
                  hintText: 'e.g. Dr. H. Bose',
                  prefixIcon: const Icon(Icons.person_outline, size: 20),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                textCapitalization: TextCapitalization.words,
              ),
              const SizedBox(height: 14),

              // Room & Timing Row
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _roomController,
                      decoration: InputDecoration(
                        labelText: 'Room / Hall',
                        hintText: 'e.g. Room 204',
                        prefixIcon: const Icon(
                          Icons.meeting_room_outlined,
                          size: 20,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextFormField(
                      controller: _timeController,
                      readOnly: true,
                      onTap: _pickTime,
                      decoration: InputDecoration(
                        labelText: 'Timing',
                        hintText: 'e.g. 10:00 AM',
                        prefixIcon: const Icon(
                          Icons.access_time_outlined,
                          size: 20,
                        ),
                        suffixIcon: _timeController.text.isNotEmpty
                            ? IconButton(
                                icon: const Icon(Icons.clear, size: 18),
                                onPressed: () =>
                                    setState(() => _timeController.clear()),
                              )
                            : null,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),

              // Maximum Capacity Field
              TextFormField(
                controller: _capacityController,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: 'Maximum Student Capacity *',
                  hintText: 'e.g. 30',
                  prefixIcon: const Icon(Icons.groups_outlined, size: 20),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                validator: (val) {
                  if (val == null || val.trim().isEmpty) {
                    return 'Enter capacity';
                  }
                  final num = int.tryParse(val.trim());
                  if (num == null || num <= 0) {
                    return 'Enter a valid positive number';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 24),

              // Submit & Cancel Buttons
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _isSaving
                          ? null
                          : () => Navigator.pop(context),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                        side: BorderSide(color: borderColor),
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
                      icon: _isSaving
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : Icon(
                              isEditing
                                  ? Icons.check_circle_outline
                                  : Icons.add,
                            ),
                      child: Text(
                        _isSaving
                            ? 'Saving...'
                            : (isEditing ? 'Save Changes' : 'Create Batch'),
                      ),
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
