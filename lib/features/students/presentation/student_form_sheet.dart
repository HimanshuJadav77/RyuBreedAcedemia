import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../providers/app_providers.dart';
import '../../../providers/app_state_provider.dart';
import '../../../state/app_state.dart';
import '../../../theme/app_theme.dart';
import '../../../core/ui/app_dialogs.dart';
import '../../../core/ui/gradient_button.dart';
import '../../batches/presentation/batch_form_sheet.dart';
import 'multi_student_form_sheet.dart';
import '../../../core/subscription/subscription_model.dart';
import '../../../core/subscription/subscription_provider.dart';
import '../../../core/subscription/subscription_guard_modal.dart';
import '../../../core/validation/validators.dart';

/// Clean Material 3 Form Bottom Sheet for Adding and Editing Students.
/// Strictly enforces batch selection via DropdownButtonFormField backed by real batches.
class StudentFormSheet extends ConsumerStatefulWidget {
  final StudentModel? studentToEdit;
  final String? initialBatch;

  const StudentFormSheet({
    super.key,
    this.studentToEdit,
    this.initialBatch,
  });

  static Future<void> show(
    BuildContext context, {
    StudentModel? studentToEdit,
    String? initialBatch,
  }) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      constraints: const BoxConstraints(maxWidth: 640),
      builder: (ctx) => StudentFormSheet(
        studentToEdit: studentToEdit,
        initialBatch: initialBatch,
      ),
    );
  }

  @override
  ConsumerState<StudentFormSheet> createState() => _StudentFormSheetState();
}

class _StudentFormSheetState extends ConsumerState<StudentFormSheet> {
  final _formKey = GlobalKey<FormState>();

  late final TextEditingController _nameController;
  late final TextEditingController _rollController;
  late final TextEditingController _phoneController;
  late final TextEditingController _parentNameController;
  late final TextEditingController _parentPhoneController;
  String? _selectedBatch;
  late String _status;

  bool _isSaving = false;

  bool get isEditing => widget.studentToEdit != null;

  @override
  void initState() {
    super.initState();
    final s = widget.studentToEdit;
    _nameController = TextEditingController(text: s?.name ?? '');
    _rollController = TextEditingController(text: s?.rollNo ?? '');
    _phoneController = TextEditingController(text: s?.phone ?? '');
    _parentNameController = TextEditingController(text: s?.parentName ?? '');
    _parentPhoneController = TextEditingController(text: s?.parentPhone ?? '');
    _selectedBatch = s != null && s.batch.isNotEmpty
        ? s.batch
        : (widget.initialBatch?.isNotEmpty == true ? widget.initialBatch : null);
    _status = _normalizeStudentStatus(s?.status);
    // Defensive: ensure _status matches exactly one dropdown item value
    if (_status != 'Active' && _status != 'Inactive') {
      _status = 'Active';
    }
  }

  static String _normalizeStudentStatus(String? raw) {
    final normalized = (raw ?? '').trim().toLowerCase();
    if (normalized.isEmpty || normalized == 'active') {
      return 'Active';
    }
    return 'Inactive';
  }

  @override
  void dispose() {
    _nameController.dispose();
    _rollController.dispose();
    _phoneController.dispose();
    _parentNameController.dispose();
    _parentPhoneController.dispose();
    super.dispose();
  }

  Future<void> _handleSave() async {
    if (!_formKey.currentState!.validate()) return;

    if (_selectedBatch == null || _selectedBatch!.trim().isEmpty) {
      await AppDialogs.showWarning(
        context,
        'Please select an active classroom batch.',
      );
      return;
    }

    final sub = ref.read(subscriptionProvider);
    if (!sub.screenAccess(AppScreenKey.students).isFull) {
      SubscriptionGuardModal.showForScreen(context, AppScreenKey.students);
      return;
    }
    final currentStudents = ref.read(studentsProvider).valueOrNull ?? [];
    final activeCount = currentStudents.where((s) => s.isActive).length;
    if (!isEditing && !sub.canAddStudent(activeCount)) {
      SubscriptionGuardModal.showForQuota(
        context,
        'students',
        customMessage: sub.isValid
            ? 'Your current plan (${sub.resolveDisplayTitle()}) allows up to ${sub.maxStudents} students. Upgrade to enroll more students.'
            : 'An active subscription or trial is required to enroll new students.',
      );
      return;
    }

    // Verify selected batch exists in database
    final batchName = _selectedBatch!.trim();
    final batches = ref.read(batchesProvider).value ?? [];
    final matchingBatch = batches
        .where((x) => x.name.toLowerCase() == batchName.toLowerCase())
        .firstOrNull;
    if (matchingBatch == null) {
      await AppDialogs.showWarning(
        context,
        'Selected batch "$batchName" does not exist in the database. Please refresh or create the batch first.',
      );
      return;
    }

    // Enforce per-batch active roll-number uniqueness (inactive/left students release their roll numbers)
    final rollNo = _rollController.text.trim();
    final targetIsActive = _status.trim().toLowerCase() == 'active';
    final rollExistsInBatch = targetIsActive &&
        currentStudents.any((s) =>
            s.isActive &&
            s.batch.toLowerCase() == batchName.toLowerCase() &&
            s.rollNo.toLowerCase() == rollNo.toLowerCase() &&
            (!isEditing || s.id != widget.studentToEdit!.id));
    if (rollExistsInBatch) {
      await AppDialogs.showWarning(
        context,
        'Roll number "$rollNo" is already assigned to an active student in batch "$batchName". Please use a unique roll number.',
      );
      return;
    }

    final appState = ref.read(appStateProvider);

    setState(() => _isSaving = true);

    try {
      final notifier = ref.read(studentsProvider.notifier);

      if (isEditing) {
        final existing = widget.studentToEdit!;
        final wasActive = existing.status.trim().toLowerCase() == 'active';
        final nowActive = _status.trim().toLowerCase() == 'active';

        await notifier.updateStudent(existing.id, {
          'name': _nameController.text.trim(),
          'rollNo': rollNo,
          'batch': batchName,
          'batchId': matchingBatch.id,
          'phone': Validators.normalizeIndianMobile(_phoneController.text),
          'parentName': _parentNameController.text.trim(),
          'parentPhone': Validators.normalizeIndianMobile(_parentPhoneController.text),
          'status': _status,
          'leftOn': !nowActive
              ? (wasActive
                  ? DateTime.now().millisecondsSinceEpoch
                  : existing.leftOn?.millisecondsSinceEpoch)
              : null,
        });

        // Sync batch enrollment counts when status or batch changes
        if (wasActive && !nowActive) {
          await ref.read(batchesProvider.notifier).decrementEnrolled(matchingBatch.id);
        } else if (!wasActive && nowActive) {
          await ref.read(batchesProvider.notifier).incrementEnrolled(matchingBatch.id);
        } else if (wasActive && nowActive && existing.batch.toLowerCase() != batchName.toLowerCase()) {
          final oldB = batches.where((x) => x.name.toLowerCase() == existing.batch.toLowerCase()).firstOrNull;
          if (oldB != null) await ref.read(batchesProvider.notifier).decrementEnrolled(oldB.id);
          await ref.read(batchesProvider.notifier).incrementEnrolled(matchingBatch.id);
        }

        if (mounted) {
          final hostContext = Navigator.of(context).context;
          Navigator.pop(context);
          if (hostContext.mounted) {
            await AppDialogs.showSuccess(
              hostContext,
              'Student updated successfully.',
            );
          }
        }
      } else {
        int maxNum = currentStudents.length;
        for (final s in currentStudents) {
          final match = RegExp(r'^STD-(\d+)$', caseSensitive: false).firstMatch(s.studentId.trim());
          if (match != null) {
            final parsed = int.tryParse(match.group(1)!) ?? 0;
            if (parsed > maxNum) maxNum = parsed;
          }
        }
        final nextNum = maxNum + 1;
        final now = DateTime.now();
        final newStudent = StudentModel(
          id: 'STU-${now.millisecondsSinceEpoch}',
          studentId: 'STD-${nextNum.toString().padLeft(3, '0')}',
          name: _nameController.text.trim(),
          rollNo: rollNo,
          batch: batchName,
          phone: Validators.normalizeIndianMobile(_phoneController.text),
          parentName: _parentNameController.text.trim(),
          parentPhone: Validators.normalizeIndianMobile(_parentPhoneController.text),
          attendancePct: 100.0,
          feeDue: 0.0,
          feePaid: 0.0,
          status: _status,
          admissionDate: DateTime.utc(now.year, now.month, now.day),
          attendanceToday: 'Present',
          avatarUrl: '👨‍🎓',
          recentRank: '-',
          batchId: matchingBatch.id,
          leftOn: targetIsActive ? null : DateTime.now(),
        );

        await notifier.addStudent(newStudent);
        appState.addStudentLocally(newStudent);

        if (newStudent.status.trim().toLowerCase() == 'active') {
          await ref.read(batchesProvider.notifier).incrementEnrolled(matchingBatch.id);
        }

        if (mounted) {
          final hostContext = Navigator.of(context).context;
          Navigator.pop(context);
          if (hostContext.mounted) {
            await AppDialogs.showSuccess(
              hostContext,
              'Student enrolled successfully.',
            );
          }
        }
      }
    } catch (e) {
      if (mounted) {
        await AppDialogs.showError(context, 'Failed to save student: $e');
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
    final availableBatches = (batchesAsync.value ?? [])
        .map((b) => b.name)
        .where((name) => name.trim().isNotEmpty)
        .toSet()
        .toList();

    // Ensure preselected batch is in the items list even if loaded dynamically
    if (_selectedBatch != null &&
        _selectedBatch!.trim().isNotEmpty &&
        !availableBatches.contains(_selectedBatch)) {
      availableBatches.add(_selectedBatch!);
    }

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
              // Bottom sheet drag handle
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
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
                    isEditing ? 'Edit Student Details' : 'Enroll New Student',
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
                    ? 'Update personal, batch, and contact information'
                    : 'Enter student and parent information for classroom records',
                style: TextStyle(fontSize: 12, color: textSecondary),
              ),
              const SizedBox(height: 16),

              if (!isEditing) ...[
                InkWell(
                  onTap: () {
                    Navigator.pop(context);
                    MultiStudentFormSheet.show(context, initialBatch: _selectedBatch);
                  },
                  borderRadius: BorderRadius.circular(8),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: AppColors.accent.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: AppColors.accent.withValues(alpha: 0.2)),
                    ),
                    child: const Row(
                      children: [
                        Icon(Icons.group_add_outlined, size: 16, color: AppColors.accent),
                        SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Enrolling multiple students? Add Multiple Students',
                            style: TextStyle(fontSize: 12, color: AppColors.accent, fontWeight: FontWeight.w600),
                          ),
                        ),
                        Icon(Icons.arrow_forward_ios, size: 12, color: AppColors.accent),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 14),
              ],

              // Student Name Field
              TextFormField(
                controller: _nameController,
                decoration: InputDecoration(
                  labelText: 'Student Full Name *',
                  hintText: 'e.g. Rahul Sharma',
                  prefixIcon: const Icon(Icons.person_outline, size: 20),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                ),
                textCapitalization: TextCapitalization.words,
                validator: (val) => Validators.personName(
                  val,
                  isRequired: true,
                  fieldName: 'Student name',
                ),
              ),
              const SizedBox(height: 14),

              // Roll Number Field
              TextFormField(
                controller: _rollController,
                decoration: InputDecoration(
                  labelText: 'Roll Number *',
                  hintText: 'e.g. 101',
                  prefixIcon: const Icon(Icons.tag_outlined, size: 20),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                ),
                validator: (val) => Validators.rollNumber(val, isRequired: true),
              ),
              const SizedBox(height: 14),

              // Batch Dropdown or Empty Warning
              if (availableBatches.isEmpty)
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF1E293B) : const Color(0xFFEFF6FF),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: AppColors.accent.withValues(alpha: 0.3)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.info_outline, color: AppColors.accent, size: 20),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'No classroom batches found. Please create a batch before enrolling students.',
                          style: TextStyle(fontSize: 12, color: textPrimary),
                        ),
                      ),
                      TextButton(
                        onPressed: () {
                          Navigator.pop(context);
                          BatchFormSheet.show(context);
                        },
                        child: const Text('Create Batch', style: TextStyle(fontWeight: FontWeight.w700)),
                      ),
                    ],
                  ),
                )
              else
                DropdownButtonFormField<String>(
                  initialValue: _selectedBatch,
                  decoration: InputDecoration(
                    labelText: 'Classroom Batch *',
                    hintText: 'Select batch',
                    prefixIcon: const Icon(Icons.menu_book_outlined, size: 20),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  items: availableBatches.map((b) => DropdownMenuItem(
                    value: b,
                    child: Text(b),
                  )).toList(),
                  onChanged: (val) {
                    setState(() => _selectedBatch = val);
                  },
                  validator: (val) {
                    if (val == null || val.trim().isEmpty) return 'Please select a batch';
                    return null;
                  },
                ),
              const SizedBox(height: 14),

              // Student Phone Field
              TextFormField(
                controller: _phoneController,
                keyboardType: TextInputType.phone,
                maxLength: 10,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(10),
                ],
                decoration: InputDecoration(
                  labelText: 'Student Phone',
                  hintText: 'e.g. 9876543210',
                  counterText: '',
                  prefixIcon: const Icon(Icons.phone_outlined, size: 20),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                ),
                validator: (val) => Validators.indianMobile(
                  val,
                  isRequired: false,
                  fieldName: 'phone number',
                ),
              ),
              const SizedBox(height: 14),

              // Guardian / Parent Name Field
              TextFormField(
                controller: _parentNameController,
                decoration: InputDecoration(
                  labelText: 'Parent / Guardian Name',
                  hintText: 'e.g. Suresh Sharma',
                  prefixIcon: const Icon(Icons.family_restroom_outlined, size: 20),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                ),
                textCapitalization: TextCapitalization.words,
                validator: (val) => Validators.personName(
                  val,
                  isRequired: false,
                  fieldName: 'Parent name',
                ),
              ),
              const SizedBox(height: 14),

              // Guardian / Parent Phone Field
              TextFormField(
                controller: _parentPhoneController,
                keyboardType: TextInputType.phone,
                maxLength: 10,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(10),
                ],
                decoration: InputDecoration(
                  labelText: 'Parent Phone (for WhatsApp)',
                  hintText: 'e.g. 9876543211',
                  counterText: '',
                  prefixIcon: const Icon(Icons.phone_android_outlined, size: 20),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                ),
                validator: (val) => Validators.indianMobile(
                  val,
                  isRequired: false,
                  fieldName: 'parent phone number',
                ),
              ),
              const SizedBox(height: 14),

              // Status Selector
              DropdownButtonFormField<String>(
                initialValue: _status,
                decoration: InputDecoration(
                  labelText: 'Enrollment Status',
                  prefixIcon: const Icon(Icons.verified_user_outlined, size: 20),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                ),
                items: const [
                  DropdownMenuItem(value: 'Active', child: Text('Active (Attending classes)')),
                  DropdownMenuItem(value: 'Inactive', child: Text('Inactive (Suspended/Alumni)')),
                ],
                onChanged: (val) {
                  if (val != null) setState(() => _status = val);
                },
              ),
              const SizedBox(height: 24),

              // Submit & Cancel Buttons
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _isSaving ? null : () => Navigator.pop(context),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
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
                              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                            )
                          : Icon(isEditing ? Icons.check_circle_outline : Icons.person_add_alt_1),
                      child: Text(
                        _isSaving
                            ? 'Saving...'
                            : (isEditing ? 'Save Changes' : 'Enroll Student'),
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
