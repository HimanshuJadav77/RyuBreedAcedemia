import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../providers/app_providers.dart';
import '../../../providers/app_state_provider.dart';
import '../../../state/app_state.dart';
import '../../../theme/app_theme.dart';
import '../../../core/ui/app_dialogs.dart';
import '../../../core/ui/app_pickers.dart';
import '../../../core/ui/gradient_button.dart';
import '../../../repositories/fee_repository.dart';
import '../../../repositories/scheduling_repository.dart';
import '../../../core/subscription/subscription_model.dart';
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
  late final TextEditingController _startTimeController;
  late final TextEditingController _endTimeController;
  late final TextEditingController _capacityController;
  late final TextEditingController _feeAmountController;
  String _feeFrequency = 'monthly';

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
    _startTimeController = TextEditingController(text: b?.startTime ?? '');
    _endTimeController = TextEditingController(text: b?.endTime ?? '');
    _capacityController = TextEditingController(
      text: (b?.capacity ?? 30).toString(),
    );
    _feeAmountController = TextEditingController();
    if (b != null) {
      Future.microtask(() async {
        final structures = await FeeRepository().getAllStructures();
        final match = structures.where((s) => s.batchId == b.id).firstOrNull;
        if (match != null && mounted) {
          setState(() {
            _feeAmountController.text = match.amount > 0
                ? match.amount.toStringAsFixed(0)
                : '';
            _feeFrequency = match.frequency.toLowerCase();
          });
        }
      });
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _subjectController.dispose();
    _teacherController.dispose();
    _roomController.dispose();
    _startTimeController.dispose();
    _endTimeController.dispose();
    _capacityController.dispose();
    _feeAmountController.dispose();
    super.dispose();
  }

  TimeOfDay _parseInitialTime(String raw, TimeOfDay fallback) {
    final mins = BatchModel.toMinutes(raw);
    if (mins == null) return fallback;
    return TimeOfDay(hour: mins ~/ 60, minute: mins % 60);
  }

  Future<void> _pickStartTime() async {
    final picked = await AppPickers.showAppTimePicker(
      context: context,
      helpText: 'Select Batch Start Time',
      initialTime: _parseInitialTime(
        _startTimeController.text,
        const TimeOfDay(hour: 9, minute: 0),
      ),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _startTimeController.text = BatchModel.formatHhMm(
        picked.hour,
        picked.minute,
      );
    });
  }

  Future<void> _pickEndTime() async {
    final startInitial = _parseInitialTime(
      _startTimeController.text,
      const TimeOfDay(hour: 9, minute: 0),
    );
    final picked = await AppPickers.showAppTimePicker(
      context: context,
      helpText: 'Select Batch End Time',
      initialTime: _parseInitialTime(
        _endTimeController.text,
        TimeOfDay(
          hour: (startInitial.hour + 1) % 24,
          minute: startInitial.minute,
        ),
      ),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _endTimeController.text = BatchModel.formatHhMm(
        picked.hour,
        picked.minute,
      );
    });
  }

  Future<void> _handleSave() async {
    if (_isSaving) return;
    if (!_formKey.currentState!.validate()) return;

    final sub = ref.read(subscriptionProvider);
    if (!sub.screenAccess(AppScreenKey.batches).isFull) {
      SubscriptionGuardModal.showForScreen(context, AppScreenKey.batches);
      return;
    }
    final currentCount = ref.read(batchesProvider).valueOrNull?.length ?? 0;
    if (!isEditing && !sub.canAddBatch(currentCount)) {
      SubscriptionGuardModal.showForQuota(
        context,
        'batches',
        customMessage: sub.isValid
            ? 'Your current plan (${sub.resolveDisplayTitle()}) allows up to ${sub.maxBatches} batches. Upgrade to create more batches.'
            : 'An active subscription or trial is required to create new batches.',
      );
      return;
    }

    setState(() => _isSaving = true);

    try {
      final capacity = int.tryParse(_capacityController.text.trim()) ?? 30;
      final notifier = ref.read(batchesProvider.notifier);

      final startStr = _startTimeController.text.trim();
      final endStr = _endTimeController.text.trim();
      final combinedTime = (startStr.isNotEmpty && endStr.isNotEmpty)
          ? '$startStr - $endStr'
          : (isEditing ? widget.batchToEdit!.time.trim() : '');

      if (isEditing) {
        final existing = widget.batchToEdit!;
        final updated = BatchModel(
          id: existing.id,
          name: _nameController.text.trim(),
          subject: _subjectController.text.trim(),
          time: combinedTime,
          startTime: startStr,
          endTime: endStr,
          room: _roomController.text.trim(),
          capacity: capacity,
          enrolled: existing.enrolled,
          teacher: _teacherController.text.trim(),
          badgeColor: existing.badgeColor,
        );

        await notifier.updateBatch(updated);
        if (existing.time.trim() != updated.time.trim() &&
            updated.time.trim().isNotEmpty) {
          await SchedulingRepository().syncSlotsForBatchTimeChange(
            batchId: updated.id,
            newBatchTime: updated.time,
          );
          ref.invalidate(timetableProvider);
        }
        final instId = ref.read(appStateProvider).instituteId;
        final feeAmt = double.tryParse(_feeAmountController.text.trim()) ?? 0.0;
        if (feeAmt >= 0 && instId.isNotEmpty) {
          await FeeRepository().upsertBatchFeeStructure(
            instituteId: instId,
            batchId: updated.id,
            batchName: updated.name,
            amount: feeAmt,
            frequency: _feeFrequency,
          );
          ref.invalidate(feeStructuresProvider);
        }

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
          time: combinedTime,
          startTime: startStr,
          endTime: endStr,
          room: _roomController.text.trim(),
          capacity: capacity,
          enrolled: 0,
          teacher: _teacherController.text.trim(),
          badgeColor: AppColors.accent,
        );

        await notifier.addBatch(newBatch);
        final instId = ref.read(appStateProvider).instituteId;
        final feeAmt = double.tryParse(_feeAmountController.text.trim()) ?? 0.0;
        if (feeAmt > 0 && instId.isNotEmpty) {
          await FeeRepository().upsertBatchFeeStructure(
            instituteId: instId,
            batchId: newBatch.id,
            batchName: newBatch.name,
            amount: feeAmt,
            frequency: _feeFrequency,
          );
          ref.invalidate(feeStructuresProvider);
        }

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

              // Teacher Dropdown (shows only added staff/teachers)
              Builder(
                builder: (context) {
                  final staffList = ref.watch(staffProvider).value ?? [];
                  final teacherNames = staffList
                      .map((s) => s.name.trim())
                      .where((name) => name.isNotEmpty)
                      .toSet()
                      .toList();
                  final currentTeacher = _teacherController.text.trim();
                  if (currentTeacher.isNotEmpty &&
                      !teacherNames.contains(currentTeacher)) {
                    teacherNames.add(currentTeacher);
                  }
                  final selectedTeacher = currentTeacher.isNotEmpty
                      ? currentTeacher
                      : null;

                  return DropdownButtonFormField<String>(
                    initialValue: selectedTeacher,
                    isExpanded: true,
                    decoration: InputDecoration(
                      labelText: 'Teacher / Instructor',
                      hintText: teacherNames.isEmpty
                          ? 'No teachers added yet'
                          : 'Select teacher',
                      prefixIcon: const Icon(Icons.person_outline, size: 20),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    items: teacherNames
                        .map(
                          (name) => DropdownMenuItem<String>(
                            value: name,
                            child: Text(name),
                          ),
                        )
                        .toList(),
                    onChanged: (val) {
                      setState(() {
                        _teacherController.text = val ?? '';
                      });
                    },
                  );
                },
              ),
              const SizedBox(height: 14),

              // Room / Hall Field
              TextFormField(
                controller: _roomController,
                decoration: InputDecoration(
                  labelText: 'Room / Hall',
                  hintText: 'e.g. Room 204',
                  prefixIcon: const Icon(Icons.meeting_room_outlined, size: 20),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
              const SizedBox(height: 14),

              // Start Time & End Time Side by Side Row
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _startTimeController,
                      readOnly: true,
                      onTap: _pickStartTime,
                      validator: (v) {
                        final s = (v ?? '').trim();
                        final e = _endTimeController.text.trim();
                        if (s.isEmpty && e.isEmpty) return null;
                        if (s.isEmpty) return 'Select start time';
                        if (!BatchModel.isValidHhMm(s)) return 'Use HH:mm';
                        return null;
                      },
                      decoration: InputDecoration(
                        labelText: 'Start Time',
                        hintText: '09:00',
                        prefixIcon: const Icon(
                          Icons.access_time_outlined,
                          size: 20,
                        ),
                        suffixIcon: _startTimeController.text.isNotEmpty
                            ? IconButton(
                                icon: const Icon(Icons.clear, size: 18),
                                onPressed: () => setState(
                                  () => _startTimeController.clear(),
                                ),
                              )
                            : null,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextFormField(
                      controller: _endTimeController,
                      readOnly: true,
                      onTap: _pickEndTime,
                      validator: (v) {
                        final s = _startTimeController.text.trim();
                        final e = (v ?? '').trim();
                        if (s.isEmpty && e.isEmpty) return null;
                        if (e.isEmpty) return 'Select end time';
                        if (!BatchModel.isValidHhMm(e)) return 'Use HH:mm';
                        if (s.isNotEmpty && !BatchModel.isEndAfterStart(s, e)) {
                          return 'End time must be after start time';
                        }
                        return null;
                      },
                      decoration: InputDecoration(
                        labelText: 'End Time',
                        hintText: '10:30',
                        prefixIcon: const Icon(
                          Icons.schedule_outlined,
                          size: 20,
                        ),
                        suffixIcon: _endTimeController.text.isNotEmpty
                            ? IconButton(
                                icon: const Icon(Icons.clear, size: 18),
                                onPressed: () =>
                                    setState(() => _endTimeController.clear()),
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
              if (isEditing &&
                  _startTimeController.text.isEmpty &&
                  _endTimeController.text.isEmpty &&
                  (widget.batchToEdit?.time.trim().isNotEmpty ?? false)) ...[
                const SizedBox(height: 6),
                Text(
                  'Legacy timing: ${widget.batchToEdit!.time}',
                  style: TextStyle(fontSize: 12, color: textSecondary),
                ),
              ],
              const SizedBox(height: 14),

              // Maximum Capacity & Batch Fee Row
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _capacityController,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                        labelText: 'Max Capacity *',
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
                          return 'Enter positive number';
                        }
                        return null;
                      },
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextFormField(
                      controller: _feeAmountController,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        labelText: 'Batch Fee (₹)',
                        hintText: 'e.g. 5000',
                        prefixIcon: const Icon(Icons.currency_rupee, size: 18),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      validator: (val) {
                        if (val == null || val.trim().isEmpty) return null;
                        final amt = double.tryParse(val.trim());
                        if (amt == null || amt < 0) {
                          return 'Enter valid fee >= 0';
                        }
                        return null;
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              DropdownButtonFormField<String>(
                initialValue: _feeFrequency,
                decoration: InputDecoration(
                  labelText: 'Fee Frequency',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                items: const [
                  DropdownMenuItem(value: 'monthly', child: Text('Monthly')),
                  DropdownMenuItem(
                    value: 'quarterly',
                    child: Text('Quarterly'),
                  ),
                  DropdownMenuItem(value: 'annually', child: Text('Annually')),
                  DropdownMenuItem(value: 'one-time', child: Text('One-Time')),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _feeFrequency = v);
                },
              ),
              const SizedBox(height: 20),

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
