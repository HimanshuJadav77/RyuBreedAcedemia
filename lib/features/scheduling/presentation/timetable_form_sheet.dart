import 'package:flutter/material.dart';
import '../../../core/ui/app_pickers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../providers/app_providers.dart';
import '../../../state/app_state.dart';
import '../../../theme/app_theme.dart';
import '../../../core/ui/app_dialogs.dart';
import '../../../core/ui/gradient_button.dart';
import '../../../core/scheduling/schedule_timing.dart';

/// Clean Material 3 Modal Bottom Sheet for Adding and Editing Timetable Slots.
/// Google Classroom simplicity: Batch dropdown, Day selector, Time pickers, Room, and Teacher.
class TimetableFormSheet extends ConsumerStatefulWidget {
  final TimetableSlotModel? slotToEdit;
  final String? initialDay;

  const TimetableFormSheet({
    super.key,
    this.slotToEdit,
    this.initialDay,
  });

  static Future<void> show(
    BuildContext context, {
    TimetableSlotModel? slotToEdit,
    String? initialDay,
  }) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      constraints: const BoxConstraints(maxWidth: 640),
      builder: (ctx) => TimetableFormSheet(
        slotToEdit: slotToEdit,
        initialDay: initialDay,
      ),
    );
  }

  @override
  ConsumerState<TimetableFormSheet> createState() => _TimetableFormSheetState();
}

class _TeacherOption {
  final String id;
  final String name;
  final String subtitle;

  const _TeacherOption({
    required this.id,
    required this.name,
    required this.subtitle,
  });
}

class _TimetableFormSheetState extends ConsumerState<TimetableFormSheet> {
  final _formKey = GlobalKey<FormState>();

  String? _selectedBatchId;
  String _selectedBatchName = '';
  late String _selectedDay;
  late final TextEditingController _subjectController;
  late final TextEditingController _roomController;
  late final TextEditingController _startTimeController;
  late final TextEditingController _endTimeController;

  String? _selectedTeacherId;
  String? _selectedTeacherName;

  bool _isSaving = false;

  bool get isEditing => widget.slotToEdit != null;

  static const List<String> _days = [
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
    'Sunday',
  ];

  @override
  void initState() {
    super.initState();
    final s = widget.slotToEdit;

    _selectedDay = s?.dayOfWeek ?? widget.initialDay ?? 'Monday';
    _selectedBatchId = s?.batchId;
    _selectedBatchName = s?.batchName ?? '';

    _subjectController = TextEditingController(text: s?.subject ?? '');
    _roomController = TextEditingController(text: s?.room ?? '');
    _startTimeController = TextEditingController(text: s?.startTime ?? '09:00 AM');
    _endTimeController = TextEditingController(text: s?.endTime ?? '10:00 AM');

    _selectedTeacherId = s?.teacherId;
    _selectedTeacherName = s?.teacherName;
  }

  @override
  void dispose() {
    _subjectController.dispose();
    _roomController.dispose();
    _startTimeController.dispose();
    _endTimeController.dispose();
    super.dispose();
  }

  Future<void> _pickTime({required bool isStartTime}) async {
    final currentText = isStartTime ? _startTimeController.text : _endTimeController.text;
    TimeOfDay initial = const TimeOfDay(hour: 9, minute: 0);

    try {
      final parts = currentText.split(' ');
      final timeParts = parts[0].split(':');
      int hour = int.parse(timeParts[0]);
      final minute = int.parse(timeParts[1]);
      if (parts.length > 1 && parts[1].toUpperCase() == 'PM' && hour < 12) {
        hour += 12;
      } else if (parts.length > 1 && parts[1].toUpperCase() == 'AM' && hour == 12) {
        hour = 0;
      }
      initial = TimeOfDay(hour: hour, minute: minute);
    } catch (_) {}

    final picked = await AppPickers.showAppTimePicker(
      context: context,
      initialTime: initial,
    );

    if (picked != null) {
      if (!mounted) return;
      final formatted = picked.format(context);
      setState(() {
        if (isStartTime) {
          _startTimeController.text = formatted;
        } else {
          _endTimeController.text = formatted;
        }
      });
    }
  }

  Future<void> _handleSave() async {
    if (_isSaving) return;
    if (!_formKey.currentState!.validate()) return;

    final startMin = ScheduleTiming.parseTimeToMinutes(_startTimeController.text);
    final endMin = ScheduleTiming.parseTimeToMinutes(_endTimeController.text);
    if (startMin == null || endMin == null || endMin <= startMin) {
      await AppDialogs.showWarning(
        context,
        'End time must be strictly after start time.',
      );
      return;
    }

    setState(() => _isSaving = true);

    try {
      final id = widget.slotToEdit?.id ?? 'slot_${DateTime.now().millisecondsSinceEpoch}';
      final slot = TimetableSlotModel(
        id: id,
        batchId: _selectedBatchId ?? '',
        batchName: _selectedBatchName,
        dayOfWeek: _selectedDay,
        startTime: _startTimeController.text.trim(),
        endTime: _endTimeController.text.trim(),
        subject: _subjectController.text.trim(),
        teacherName: _selectedTeacherName ?? '',
        teacherId: _selectedTeacherId,
        room: _roomController.text.trim(),
      );

      final notifier = ref.read(timetableProvider.notifier);
      if (isEditing) {
        await notifier.updateSlot(slot);
      } else {
        await notifier.addSlot(slot);
      }

      if (mounted) {
        final hostContext = Navigator.of(context).context;
        Navigator.pop(context);
        if (hostContext.mounted) {
          await AppDialogs.showSuccess(
            hostContext,
            isEditing
                ? 'Class slot updated.'
                : 'Class slot added to timetable.',
          );
        }
      }
    } catch (e) {
      if (mounted) {
        await AppDialogs.showError(context, 'Error saving class slot: $e');
      }
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surfaceColor = isDark ? AppColors.darkSurfaceElevated : AppColors.lightSurface;
    final textPrimary = isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary;
    final textSecondary = isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary;
    final borderColor = isDark ? AppColors.darkBorder : AppColors.lightBorder;

    final batchesAsync = ref.watch(batchesProvider);
    final batches = batchesAsync.value ?? [];
    final staffAsync = ref.watch(staffProvider);
    final staffList = staffAsync.value ?? [];

    BatchModel? selectedBatch;
    if (_selectedBatchId != null && batches.isNotEmpty) {
      selectedBatch = batches.where((b) => b.id == _selectedBatchId).firstOrNull;
    }

    final eligibleTeachers = <_TeacherOption>[];
    final seenTeacherKeys = <String>{};

    final batch = selectedBatch;
    if (batch != null) {
      final batchNameLower = batch.name.trim().toLowerCase();
      final batchIdLower = batch.id.trim().toLowerCase();
      final batchTeacherLower = batch.teacher.trim().toLowerCase();

      for (final s in staffList) {
        if (!s.isActive) continue;
        final isTeacher = s.role.toLowerCase() == 'teacher';
        if (!isTeacher) continue;

        final isAssigned = s.batchIds.any((b) =>
            b.trim().toLowerCase() == batchNameLower ||
            b.trim().toLowerCase() == batchIdLower);
        final isInstructor = batch.teacher.isNotEmpty &&
            s.name.trim().toLowerCase() == batchTeacherLower;

        if (isAssigned || isInstructor) {
          if (seenTeacherKeys.add(s.name.toLowerCase())) {
            eligibleTeachers.add(_TeacherOption(
              id: s.id,
              name: s.name,
              subtitle: isInstructor ? 'Batch Instructor' : 'Faculty for ${batch.name}',
            ));
          }
        }
      }

      // If batch has a designated teacher not found in Staff list
      if (batch.teacher.trim().isNotEmpty &&
          !seenTeacherKeys.contains(batchTeacherLower)) {
        final customId = 'inst_${batch.id}';
        seenTeacherKeys.add(batchTeacherLower);
        eligibleTeachers.add(_TeacherOption(
          id: customId,
          name: batch.teacher.trim(),
          subtitle: 'Batch Instructor',
        ));
      }
    }

    // Preserve existing slot teacher if editing an older record
    if (widget.slotToEdit != null && widget.slotToEdit!.teacherName.isNotEmpty) {
      final editName = widget.slotToEdit!.teacherName;
      if (!seenTeacherKeys.contains(editName.toLowerCase())) {
        final editId = widget.slotToEdit!.teacherId ?? 'legacy_$editName';
        seenTeacherKeys.add(editName.toLowerCase());
        eligibleTeachers.add(_TeacherOption(
          id: editId,
          name: editName,
          subtitle: 'Current Slot Teacher',
        ));
      }
    }

    final currentTeacherValue = eligibleTeachers.any((t) => t.id == _selectedTeacherId)
        ? _selectedTeacherId
        : (eligibleTeachers.any((t) => t.name.toLowerCase() == _selectedTeacherName?.toLowerCase())
            ? eligibleTeachers.firstWhere((t) => t.name.toLowerCase() == _selectedTeacherName?.toLowerCase()).id
            : null);

    return Container(
      decoration: BoxDecoration(
        color: surfaceColor,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
      ),
      padding: EdgeInsets.only(
        top: 20,
        left: 20,
        right: 20,
        bottom: MediaQuery.of(context).viewInsets.bottom + 20,
      ),
      child: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Header
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    isEditing ? 'Edit Class Slot' : 'Add Class Slot',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: textPrimary,
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.pop(context),
                    visualDensity: VisualDensity.compact,
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // Batch Selector Dropdown
              if (batches.isEmpty)
                Container(
                  padding: const EdgeInsets.all(12),
                  margin: const EdgeInsets.only(bottom: 16),
                  decoration: BoxDecoration(
                    color: AppColors.accent.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: AppColors.accent.withValues(alpha: 0.3)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.info_outline, size: 20, color: AppColors.accent),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'No batches created yet. Please create a batch before adding schedule slots.',
                          style: TextStyle(fontSize: 12, color: textSecondary),
                        ),
                      ),
                    ],
                  ),
                )
              else
                DropdownButtonFormField<String>(
                  initialValue: _selectedBatchId,
                  decoration: InputDecoration(
                    labelText: 'Batch *',
                    prefixIcon: const Icon(Icons.groups_outlined),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  items: batches.map((b) => DropdownMenuItem(
                    value: b.id,
                    child: Text(b.name, overflow: TextOverflow.ellipsis),
                  )).toList(),
                  onChanged: (val) {
                    setState(() {
                      _selectedBatchId = val;
                      final selected = batches.firstWhere((b) => b.id == val, orElse: () => batches.first);
                      _selectedBatchName = selected.name;
                      if (_subjectController.text.isEmpty) {
                        _subjectController.text = selected.subject;
                      }
                      if (_roomController.text.isEmpty && selected.room.isNotEmpty) {
                        _roomController.text = selected.room;
                      }
                      _selectedTeacherId = null;
                      _selectedTeacherName = null;
                    });
                  },
                  validator: (val) => val == null || val.isEmpty ? 'Please select a batch' : null,
                ),
              const SizedBox(height: 14),

              // Day of Week Dropdown
              DropdownButtonFormField<String>(
                initialValue: _selectedDay,
                decoration: InputDecoration(
                  labelText: 'Day of Week *',
                  prefixIcon: const Icon(Icons.calendar_today_outlined),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                ),
                items: _days.map((d) => DropdownMenuItem(
                  value: d,
                  child: Text(d),
                )).toList(),
                onChanged: (val) {
                  if (val != null) setState(() => _selectedDay = val);
                },
              ),
              const SizedBox(height: 14),

              // Time Row (Start Time & End Time)
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _startTimeController,
                      readOnly: true,
                      onTap: () => _pickTime(isStartTime: true),
                      decoration: InputDecoration(
                        labelText: 'Start Time *',
                        prefixIcon: const Icon(Icons.access_time_outlined),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      validator: (val) => val == null || val.isEmpty ? 'Required' : null,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextFormField(
                      controller: _endTimeController,
                      readOnly: true,
                      onTap: () => _pickTime(isStartTime: false),
                      decoration: InputDecoration(
                        labelText: 'End Time *',
                        prefixIcon: const Icon(Icons.access_time_filled_outlined),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      validator: (val) => val == null || val.isEmpty ? 'Required' : null,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),

              // Subject Input
              TextFormField(
                controller: _subjectController,
                decoration: InputDecoration(
                  labelText: 'Subject *',
                  hintText: 'e.g., Mathematics, Physics',
                  prefixIcon: const Icon(Icons.menu_book_outlined),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                ),
                validator: (val) => val == null || val.trim().isEmpty ? 'Please enter subject' : null,
              ),
              const SizedBox(height: 14),

              // Teacher & Room Row
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      key: ValueKey('teacher_${_selectedBatchId ?? "none"}'),
                      initialValue: currentTeacherValue,
                      isExpanded: true,
                      decoration: InputDecoration(
                        labelText: 'Teacher / Faculty *',
                        hintText: _selectedBatchId == null
                            ? 'Select batch first'
                            : (eligibleTeachers.isEmpty
                                ? 'No teachers assigned'
                                : 'Choose teacher'),
                        prefixIcon: const Icon(Icons.person_outline),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      items: eligibleTeachers.map((t) => DropdownMenuItem(
                        value: t.id,
                        child: Text(t.name, overflow: TextOverflow.ellipsis),
                      )).toList(),
                      onChanged: eligibleTeachers.isEmpty
                          ? null
                          : (val) {
                              if (val != null) {
                                final selected = eligibleTeachers.firstWhere((t) => t.id == val);
                                setState(() {
                                  _selectedTeacherId = selected.id;
                                  _selectedTeacherName = selected.name;
                                });
                              }
                            },
                      validator: (val) {
                        if (_selectedBatchId == null || _selectedBatchId!.isEmpty) {
                          return 'Select batch first';
                        }
                        if (eligibleTeachers.isEmpty) {
                          return 'No teachers for $_selectedBatchName';
                        }
                        if (val == null || val.isEmpty) {
                          return 'Please select a teacher';
                        }
                        return null;
                      },
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextFormField(
                      controller: _roomController,
                      decoration: InputDecoration(
                        labelText: 'Classroom / Room *',
                        hintText: 'e.g., Room 101, Lab 2',
                        prefixIcon: const Icon(Icons.meeting_room_outlined),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      validator: (val) => val == null || val.trim().isEmpty ? 'Enter room' : null,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 24),

              // Action Buttons
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.pop(context),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        side: BorderSide(color: borderColor),
                      ),
                      child: Text('Cancel', style: TextStyle(color: textPrimary)),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 2,
                    child: AppGradientButton(
                      expand: true,
                      borderRadius: 10,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      onPressed: _isSaving ? null : _handleSave,
                      child: _isSaving
                          ? const SizedBox(
                              height: 20,
                              width: 20,
                              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                            )
                          : Text(
                              isEditing ? 'Save Changes' : 'Add to Schedule',
                              style: const TextStyle(fontWeight: FontWeight.w600),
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
