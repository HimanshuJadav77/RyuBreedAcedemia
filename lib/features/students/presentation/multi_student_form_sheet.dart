import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../providers/app_providers.dart';
import '../../../providers/app_state_provider.dart';
import '../../../state/app_state.dart';
import '../../../theme/app_theme.dart';
import '../../../core/ui/app_dialogs.dart';
import '../../../core/ui/gradient_button.dart';
import '../../../core/subscription/subscription_model.dart';
import '../../../core/subscription/subscription_provider.dart';
import '../../../core/subscription/subscription_guard_modal.dart';
import '../../../core/validation/validators.dart';

/// Internal data holder for each student entry in the multi-enrollment session.
class _StudentEntry {
  final GlobalKey<FormState> formKey = GlobalKey<FormState>();
  final TextEditingController nameController = TextEditingController();
  final TextEditingController rollController = TextEditingController();
  final TextEditingController phoneController = TextEditingController();
  final TextEditingController parentNameController = TextEditingController();
  final TextEditingController parentPhoneController = TextEditingController();
  String? selectedBatch;
  String status = 'Active';
  bool isExpanded = true;
  String? rollError;

  void dispose() {
    nameController.dispose();
    rollController.dispose();
    phoneController.dispose();
    parentNameController.dispose();
    parentPhoneController.dispose();
  }

  bool get hasContent =>
      nameController.text.trim().isNotEmpty ||
      rollController.text.trim().isNotEmpty ||
      phoneController.text.trim().isNotEmpty ||
      parentNameController.text.trim().isNotEmpty ||
      parentPhoneController.text.trim().isNotEmpty;
}

/// Structured, vertically scrollable multi-student enrollment interface.
/// Allows administrators to enroll multiple students for a batch or multiple batches in a single session.
class MultiStudentFormSheet extends ConsumerStatefulWidget {
  final String? initialBatch;

  const MultiStudentFormSheet({
    super.key,
    this.initialBatch,
  });

  static Future<void> show(BuildContext context, {String? initialBatch}) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      constraints: const BoxConstraints(maxWidth: 720),
      builder: (ctx) => MultiStudentFormSheet(initialBatch: initialBatch),
    );
  }

  @override
  ConsumerState<MultiStudentFormSheet> createState() => _MultiStudentFormSheetState();
}

class _MultiStudentFormSheetState extends ConsumerState<MultiStudentFormSheet> {
  final List<_StudentEntry> _entries = [];
  final ScrollController _scrollController = ScrollController();
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    // Start with 2 initial entries (first expanded, second collapsed)
    _addNewEntry(isExpanded: true);
    _addNewEntry(isExpanded: false);
  }

  @override
  void dispose() {
    for (final e in _entries) {
      e.dispose();
    }
    _scrollController.dispose();
    super.dispose();
  }

  void _addNewEntry({bool isExpanded = true}) {
    final entry = _StudentEntry();
    entry.isExpanded = isExpanded;
    entry.selectedBatch = widget.initialBatch?.isNotEmpty == true ? widget.initialBatch : null;
    _entries.add(entry);
  }

  void _addEntryAndScroll() {
    setState(() {
      _addNewEntry(isExpanded: true);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _removeEntry(int index) async {
    if (_entries.length <= 1) {
      await AppDialogs.showWarning(
        context,
        'At least one student entry must remain.',
      );
      return;
    }

    final entry = _entries[index];
    if (entry.hasContent) {
      final confirm = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Discard Student Entry?'),
          content: Text(
            'Entry ${index + 1} contains entered information. Are you sure you want to remove it?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: AppColors.error),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Remove'),
            ),
          ],
        ),
      );

      if (confirm != true) return;
    }

    setState(() {
      final removed = _entries.removeAt(index);
      removed.dispose();
    });
  }

  Future<void> _handleSaveAll() async {
    // Prevent accidental duplicate submissions
    if (_isSaving) return;

    // 1. Validate all form fields
    bool hasValidationErrors = false;
    for (int i = 0; i < _entries.length; i++) {
      final entry = _entries[i];
      entry.rollError = null;
      final isValid = entry.formKey.currentState?.validate() ?? false;
      if (!isValid || entry.selectedBatch == null || entry.selectedBatch!.trim().isEmpty) {
        hasValidationErrors = true;
        entry.isExpanded = true;
      }
    }

    // 2. Validate duplicate roll numbers within the current form submission
    final rollBatchMap = <String, int>{}; // "batch:roll" -> index
    for (int i = 0; i < _entries.length; i++) {
      final entry = _entries[i];
      final roll = entry.rollController.text.trim();
      final batch = entry.selectedBatch?.trim() ?? '';
      if (roll.isNotEmpty && batch.isNotEmpty) {
        final key = '${batch.toLowerCase()}:${roll.toLowerCase()}';
        if (rollBatchMap.containsKey(key)) {
          hasValidationErrors = true;
          entry.isExpanded = true;
          entry.rollError = 'Duplicate roll #$roll in batch "$batch" within this submission';
          final firstIndex = rollBatchMap[key]!;
          _entries[firstIndex].isExpanded = true;
          _entries[firstIndex].rollError = 'Duplicate roll #$roll in batch "$batch" within this submission';
        } else {
          rollBatchMap[key] = i;
        }
      }
    }

    // 3. Validate duplicate active roll numbers against existing records in SQLite database / state
    final existingStudents = ref.read(studentsProvider).valueOrNull ?? [];
    for (int i = 0; i < _entries.length; i++) {
      final entry = _entries[i];
      final roll = entry.rollController.text.trim();
      final batch = entry.selectedBatch?.trim() ?? '';
      if (roll.isNotEmpty && batch.isNotEmpty) {
        final duplicate = existingStudents.any(
          (s) =>
              s.isActive &&
              s.batch.trim().toLowerCase() == batch.toLowerCase() &&
              s.rollNo.trim().toLowerCase() == roll.toLowerCase(),
        );
        if (duplicate) {
          hasValidationErrors = true;
          entry.isExpanded = true;
          entry.rollError = 'Roll #$roll is already assigned to an active student in batch "$batch"';
        }
      }
    }

    if (hasValidationErrors) {
      setState(() {});
      await AppDialogs.showWarning(
        context,
        'Please correct the highlighted errors before saving.',
      );
      return;
    }

    // 4. Check Subscription & Dynamic Quota Limits
    final sub = ref.read(subscriptionProvider);
    if (!sub.screenAccess(AppScreenKey.students).isFull) {
      SubscriptionGuardModal.showForScreen(context, AppScreenKey.students);
      return;
    }
    final currentCount = existingStudents.where((s) => s.isActive).length;
    if (!sub.canAddStudent(currentCount + _entries.length - 1)) {
      final limitStr = sub.effectiveQuotas.isStudentsUnlimited ? 'Unlimited' : '${sub.maxStudents}';
      SubscriptionGuardModal.showForQuota(
        context,
        'students',
        customMessage: sub.isValid
            ? 'Enrolling ${_entries.length} students would exceed your ${sub.resolveDisplayTitle()} limit of $limitStr students (currently enrolled: $currentCount).'
            : 'An active subscription or trial is required to enroll students.',
      );
      return;
    }

    final appState = ref.read(appStateProvider);

    setState(() => _isSaving = true);

    try {
      final baseTimestamp = DateTime.now().millisecondsSinceEpoch;
      final currentStudents = ref.read(studentsProvider).valueOrNull ?? appState.students;
      int startingCount = currentStudents.length;

      final allBatchesForMap = ref.read(batchesProvider).valueOrNull ?? [];
      final now = DateTime.now();
      final canonicalDate = DateTime.utc(now.year, now.month, now.day);
      final newStudents = <StudentModel>[];
      for (int i = 0; i < _entries.length; i++) {
        final entry = _entries[i];
        final nextNum = ++startingCount;
        final batchName = entry.selectedBatch!.trim();
        final matchedBatch = allBatchesForMap
            .where((b) => b.name.toLowerCase() == batchName.toLowerCase())
            .firstOrNull;
        final student = StudentModel(
          id: 'STU-${baseTimestamp + i}',
          studentId: 'STD-${nextNum.toString().padLeft(3, '0')}',
          name: entry.nameController.text.trim(),
          rollNo: entry.rollController.text.trim(),
          batch: batchName,
          batchId: matchedBatch?.id,
          phone: Validators.normalizeIndianMobile(entry.phoneController.text),
          parentName: entry.parentNameController.text.trim(),
          parentPhone: Validators.normalizeIndianMobile(entry.parentPhoneController.text),
          attendancePct: 100.0,
          feeDue: 0.0,
          feePaid: 0.0,
          status: entry.status,
          admissionDate: canonicalDate,
          attendanceToday: 'Present',
          avatarUrl: '👨‍🎓',
          recentRank: '-',
        );
        newStudents.add(student);
      }

      // Persist in atomic transaction
      await ref.read(studentsProvider.notifier).addStudents(newStudents);
      for (final s in newStudents) {
        appState.addStudentLocally(s);
      }

      // Sync batch enrollment counts in memory
      final batchesNotifier = ref.read(batchesProvider.notifier);
      final allBatches = ref.read(batchesProvider).valueOrNull ?? [];
      for (final s in newStudents) {
        if (s.status.trim().toLowerCase() == 'active') {
          final b = allBatches.where((x) => x.name.toLowerCase() == s.batch.toLowerCase()).firstOrNull;
          if (b != null) {
            await batchesNotifier.incrementEnrolled(b.id);
          }
        }
      }

      if (mounted) {
        final hostContext = Navigator.of(context).context;
        Navigator.pop(context);
        if (hostContext.mounted) {
          await AppDialogs.showSuccess(
            hostContext,
            'Successfully enrolled ${newStudents.length} students.',
          );
        }
      }
    } catch (e) {
      if (mounted) {
        await AppDialogs.showError(
          context,
          'Failed to enroll students: $e',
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
    final textSecondary = isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary;
    final borderColor = isDark ? AppColors.darkBorder : AppColors.lightBorder;

    final batchesAsync = ref.watch(batchesProvider);
    final availableBatches = (batchesAsync.valueOrNull ?? [])
        .map((b) => b.name)
        .where((name) => name.trim().isNotEmpty)
        .toSet()
        .toList();

    return Container(
      decoration: BoxDecoration(
        color: surfaceColor,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      padding: EdgeInsets.only(
        top: 16,
        left: 20,
        right: 20,
        bottom: MediaQuery.of(context).viewInsets.bottom + 20,
      ),
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.90,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Drag handle
          Center(
            child: Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: borderColor,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 12),

          // Header
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Multi-Student Enrollment',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Enroll entire batch or multiple students in one session',
                      style: TextStyle(fontSize: 12, color: textSecondary),
                    ),
                  ],
                ),
              ),
              IconButton(
                icon: const Icon(Icons.close),
                onPressed: () => Navigator.pop(context),
                visualDensity: VisualDensity.compact,
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Entries List
          Flexible(
            child: SingleChildScrollView(
              controller: _scrollController,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (int index = 0; index < _entries.length; index++)
                    _buildStudentCard(
                      index: index,
                      entry: _entries[index],
                      isDark: isDark,
                      borderColor: borderColor,
                      textPrimary: textPrimary,
                      textSecondary: textSecondary,
                      availableBatches: availableBatches,
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),

          // Add Another Student Button
          OutlinedButton.icon(
            onPressed: _isSaving ? null : _addEntryAndScroll,
            icon: const Icon(Icons.add, size: 18),
            label: const Text('Add Another Student'),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(44),
              foregroundColor: AppColors.accent,
              side: const BorderSide(color: AppColors.accent, width: 1.2),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
          ),
          const SizedBox(height: 12),

          // Action Buttons: Cancel + Save All Students
          Row(
            children: [
              Expanded(
                flex: 2,
                child: OutlinedButton(
                  onPressed: _isSaving ? null : () => Navigator.pop(context),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(46),
                    side: BorderSide(color: borderColor),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  child: const Text('Cancel'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 3,
                child: AppGradientButton(
                  expand: true,
                  borderRadius: 10,
                  minimumSize: const Size.fromHeight(46),
                  onPressed: _isSaving ? null : _handleSaveAll,
                  icon: _isSaving
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : const Icon(Icons.save_rounded, size: 18),
                  child: Text(
                    _isSaving ? 'Saving...' : 'Save All Students (${_entries.length})',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildStudentCard({
    required int index,
    required _StudentEntry entry,
    required bool isDark,
    required Color borderColor,
    required Color textPrimary,
    required Color textSecondary,
    required List<String> availableBatches,
  }) {
    final cardBg = isDark ? AppColors.darkSurfaceElevated : const Color(0xFFF8FAFC);
    final hasErrors = entry.rollError != null;

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      elevation: 0,
      color: cardBg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: hasErrors ? AppColors.error : borderColor,
          width: hasErrors ? 1.5 : 1,
        ),
      ),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          initiallyExpanded: entry.isExpanded,
          onExpansionChanged: (val) {
            setState(() => entry.isExpanded = val);
          },
          tilePadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
          leading: CircleAvatar(
            radius: 14,
            backgroundColor: AppColors.accent.withValues(alpha: 0.15),
            child: Text(
              '${index + 1}',
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: AppColors.accent,
              ),
            ),
          ),
          title: Text(
            entry.nameController.text.trim().isNotEmpty
                ? '${entry.nameController.text.trim()}${entry.rollController.text.trim().isNotEmpty ? ' (#${entry.rollController.text.trim()})' : ''}'
                : 'Student ${index + 1}',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: textPrimary,
            ),
          ),
          subtitle: entry.selectedBatch != null
              ? Text(
                  'Batch: ${entry.selectedBatch} • ${entry.status}',
                  style: TextStyle(fontSize: 11, color: textSecondary),
                )
              : null,
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                icon: const Icon(Icons.delete_outline, color: AppColors.error, size: 20),
                tooltip: 'Remove Entry',
                onPressed: () => _removeEntry(index),
                visualDensity: VisualDensity.compact,
              ),
              Icon(
                entry.isExpanded ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_down,
                color: textSecondary,
                size: 20,
              ),
            ],
          ),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
              child: Form(
                key: entry.formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Divider(height: 1),
                    const SizedBox(height: 12),

                    // Student Full Name (Required)
                    TextFormField(
                      controller: entry.nameController,
                      decoration: const InputDecoration(
                        labelText: 'Student Full Name *',
                        prefixIcon: Icon(Icons.person_outline, size: 20),
                        isDense: true,
                      ),
                      validator: (val) => Validators.personName(
                        val,
                        isRequired: true,
                        fieldName: 'Full name',
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                    const SizedBox(height: 10),

                    // Roll Number (Required) & Batch (Required)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          flex: 2,
                          child: TextFormField(
                            controller: entry.rollController,
                            decoration: InputDecoration(
                              labelText: 'Roll No *',
                              prefixIcon: const Icon(Icons.tag, size: 20),
                              isDense: true,
                              errorText: entry.rollError,
                            ),
                            validator: (val) => Validators.rollNumber(val, isRequired: true),
                            onChanged: (_) {
                              if (entry.rollError != null) {
                                setState(() => entry.rollError = null);
                              }
                            },
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          flex: 3,
                          child: DropdownButtonFormField<String>(
                            isExpanded: true,
                            initialValue: entry.selectedBatch,
                            decoration: const InputDecoration(
                              labelText: 'Classroom Batch *',
                              prefixIcon: Icon(Icons.class_outlined, size: 20),
                              isDense: true,
                            ),
                            items: availableBatches.map((b) {
                              return DropdownMenuItem(value: b, child: Text(b, overflow: TextOverflow.ellipsis));
                            }).toList(),
                            onChanged: (val) {
                              setState(() {
                                entry.selectedBatch = val;
                                entry.rollError = null;
                              });
                            },
                            validator: (val) {
                              if (val == null || val.trim().isEmpty) {
                                return 'Select batch';
                              }
                              return null;
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),

                    // Student Phone (Optional)
                    TextFormField(
                      controller: entry.phoneController,
                      keyboardType: TextInputType.phone,
                      maxLength: 10,
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                        LengthLimitingTextInputFormatter(10),
                      ],
                      decoration: const InputDecoration(
                        labelText: 'Student Phone (Optional)',
                        counterText: '',
                        prefixIcon: Icon(Icons.phone_outlined, size: 20),
                        isDense: true,
                      ),
                      validator: (val) => Validators.indianMobile(
                        val,
                        isRequired: false,
                        fieldName: 'phone number',
                      ),
                    ),
                    const SizedBox(height: 10),

                    // Parent Name (Optional) & Parent Phone (Optional)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: TextFormField(
                            controller: entry.parentNameController,
                            decoration: const InputDecoration(
                              labelText: 'Parent Name',
                              prefixIcon: Icon(Icons.family_restroom_outlined, size: 20),
                              isDense: true,
                            ),
                            validator: (val) => Validators.personName(
                              val,
                              isRequired: false,
                              fieldName: 'Parent name',
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextFormField(
                            controller: entry.parentPhoneController,
                            keyboardType: TextInputType.phone,
                            maxLength: 10,
                            inputFormatters: [
                              FilteringTextInputFormatter.digitsOnly,
                              LengthLimitingTextInputFormatter(10),
                            ],
                            decoration: const InputDecoration(
                              labelText: 'Parent Phone (WhatsApp)',
                              counterText: '',
                              prefixIcon: Icon(Icons.chat_bubble_outline, size: 20),
                              isDense: true,
                            ),
                            validator: (val) => Validators.indianMobile(
                              val,
                              isRequired: false,
                              fieldName: 'parent phone',
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),

                    // Enrollment Status
                    DropdownButtonFormField<String>(
                      initialValue: entry.status,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Enrollment Status',
                        prefixIcon: Icon(Icons.verified_user_outlined, size: 20),
                        isDense: true,
                      ),
                      items: const [
                        DropdownMenuItem(value: 'Active', child: Text('Active (Attending classes)')),
                        DropdownMenuItem(value: 'Inactive', child: Text('Inactive')),
                        DropdownMenuItem(value: 'Alumni', child: Text('Alumni (Graduated)')),
                      ],
                      onChanged: (val) {
                        if (val != null) setState(() => entry.status = val);
                      },
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
