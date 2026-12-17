import 'package:flutter/material.dart';
import '../../../core/ui/app_pickers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../providers/app_providers.dart';
import '../../../providers/app_state_provider.dart';
import '../../../state/app_state.dart';
import '../../../theme/app_theme.dart';
import '../../../core/ui/empty_view.dart';
import '../../../core/ui/loading_view.dart';
import '../../../core/ui/error_view.dart';
import '../../../core/ui/app_dialogs.dart';
import '../../batches/presentation/batch_form_sheet.dart';
import '../../students/presentation/student_form_sheet.dart';
import 'absence_notification_sheet.dart';
import '../../../core/subscription/subscription_feature_guard.dart';
import '../../../core/subscription/subscription_model.dart';

/// Clean Material 3 Attendance Marking and Daily Register Screen.
/// Inspired by Google Classroom simplicity and ease of use.
class AttendanceScreen extends ConsumerStatefulWidget {
  final String? initialBatch;
  final DateTime? initialDate;

  const AttendanceScreen({
    super.key,
    this.initialBatch,
    this.initialDate,
  });

  @override
  ConsumerState<AttendanceScreen> createState() => _AttendanceScreenState();
}

class _AttendanceScreenState extends ConsumerState<AttendanceScreen> {
  String? _selectedBatch;
  late DateTime _selectedDate;
  bool _isSaving = false;

  // Local map tracking current status per studentId for the selected date
  final Map<String, String> _attendanceMap = {};

  @override
  void initState() {
    super.initState();
    _selectedBatch = widget.initialBatch;
    _selectedDate = widget.initialDate ?? DateTime.now();
  }

  String get _dateKey => DateFormat('yyyy-MM-dd').format(_selectedDate);

  void _syncAttendanceMapWithRecords(
    List<StudentModel> batchStudents,
    List<AttendanceRecordModel> allRecords,
  ) {
    final isAllBatches = _selectedBatch == null || _selectedBatch == 'All Batches';
    final dateRecords = allRecords.where((r) {
      if (r.date != _dateKey) return false;
      if (isAllBatches) return true;
      return r.batch.trim().toLowerCase() == _selectedBatch!.trim().toLowerCase();
    }).toList();
    final recordMap = {for (final r in dateRecords) r.studentId: r.status};

    for (final s in batchStudents) {
      if (!_attendanceMap.containsKey(s.id)) {
        _attendanceMap[s.id] = recordMap[s.id] ?? 'Present';
      }
    }
  }

  Future<void> _updateStudentStatus(
    StudentModel student,
    String newStatus,
  ) async {
    if (!SubscriptionFeatureGuard.protectScreen(
      context,
      ref,
      AppScreenKey.attendance,
      () {},
    )) {
      return;
    }
    setState(() {
      _attendanceMap[student.id] = newStatus;
    });

    final appState = ref.read(appStateProvider);
    final studentBatch = student.batch.trim().isNotEmpty
        ? student.batch.trim()
        : ((_selectedBatch != null && _selectedBatch != 'All Batches')
            ? _selectedBatch!
            : 'General Batch');

    final record = AttendanceRecordModel(
      id: 'ATT_${student.id}_$_dateKey',
      studentId: student.id,
      studentName: student.name,
      batch: studentBatch,
      date: _dateKey,
      status: newStatus,
      markedBy: appState.instituteName.isNotEmpty ? appState.instituteName : 'Admin',
      markedAt: DateTime.now(),
    );

    try {
      await ref.read(attendanceRecordsProvider.notifier).saveBatchAttendance(
        records: [record],
        instituteId: appState.instituteId,
      );
      // Invalidate students provider so attendance percentages update across the app
      ref.invalidate(studentsProvider);
    } catch (e) {
      if (mounted) {
        await AppDialogs.showError(
          context,
          'Failed to save status for ${student.name}: $e',
        );
      }
    }
  }

  Future<void> _markAllPresent(List<StudentModel> batchStudents) async {
    if (!SubscriptionFeatureGuard.protectScreen(
      context,
      ref,
      AppScreenKey.attendance,
      () {},
    )) {
      return;
    }
    if (batchStudents.isEmpty) return;

    final hasNonPresent = batchStudents.any((s) => (_attendanceMap[s.id] ?? 'Present') != 'Present');

    if (hasNonPresent) {
      final batchLabel = (_selectedBatch == null || _selectedBatch == 'All Batches')
          ? 'all enrolled students'
          : 'all students in $_selectedBatch';
      final confirm = await AppDialogs.showConfirm(
        context,
        title: 'Mark All Present?',
        message:
            'Mark all ${batchStudents.length} $batchLabel as Present for ${DateFormat("dd MMM yyyy").format(_selectedDate)}?',
        confirmLabel: 'Confirm',
      );

      if (!confirm || !mounted) return;
    }

    setState(() {
      _isSaving = true;
      for (final s in batchStudents) {
        _attendanceMap[s.id] = 'Present';
      }
    });

    final appState = ref.read(appStateProvider);
    final now = DateTime.now();
    final records = batchStudents.map((s) {
      final studentBatch = s.batch.trim().isNotEmpty
          ? s.batch.trim()
          : ((_selectedBatch != null && _selectedBatch != 'All Batches')
              ? _selectedBatch!
              : 'General Batch');

      return AttendanceRecordModel(
        id: 'ATT_${s.id}_$_dateKey',
        studentId: s.id,
        studentName: s.name,
        batch: studentBatch,
        date: _dateKey,
        status: 'Present',
        markedBy: appState.instituteName.isNotEmpty ? appState.instituteName : 'Admin',
        markedAt: now,
      );
    }).toList();

    try {
      await ref.read(attendanceRecordsProvider.notifier).saveBatchAttendance(
        records: records,
        instituteId: appState.instituteId,
      );
      ref.invalidate(studentsProvider);

      if (mounted) {
        await AppDialogs.showSuccess(
          context,
          'Marked all ${batchStudents.length} students as Present.',
          title: 'Attendance Saved',
        );
      }
    } catch (e) {
      if (mounted) {
        await AppDialogs.showError(
          context,
          'Failed to save attendance: $e',
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<void> _showSubmitSummaryDialog({
    required int total,
    required int presentCount,
    required int absentCount,
    required int lateCount,
    required int unmarkedCount,
  }) async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.check_circle_outline, color: Color(0xFF16A34A)),
            SizedBox(width: 8),
            Text('Attendance Submitted'),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Date: $_dateKey'),
            if (_selectedBatch != null) Text('Batch: $_selectedBatch'),
            const SizedBox(height: 12),
            Text('Total Students: $total', style: const TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            Text('Present: $presentCount', style: const TextStyle(color: Color(0xFF16A34A), fontWeight: FontWeight.w600)),
            Text('Absent: $absentCount', style: const TextStyle(color: Color(0xFFDC2626), fontWeight: FontWeight.w600)),
            if (lateCount > 0)
              Text('Late: $lateCount', style: const TextStyle(color: Color(0xFFD97706), fontWeight: FontWeight.w600)),
            if (unmarkedCount > 0)
              Text('Unmarked: $unmarkedCount', style: const TextStyle(color: Color(0xFF64748B))),
          ],
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  Future<void> _notifyAbsentees(List<StudentModel> absentStudents) async {
    if (absentStudents.isEmpty) return;
    final allowed = SubscriptionFeatureGuard.protect(
      context,
      ref,
      FeatureKey.whatsappReports,
      () {},
    );
    if (!allowed) return;
    await AbsenceNotificationSheet.show(
      context,
      date: _selectedDate,
      batchName: _selectedBatch ?? 'All Batches',
      absentStudents: absentStudents,
    );
  }

  Future<void> _pickDate(BuildContext context) async {
    final picked = await AppPickers.showAppDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 30)),
    );
    if (picked != null && picked != _selectedDate) {
      setState(() {
        _selectedDate = picked;
        _attendanceMap.clear(); // Reload records for new date
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surfaceColor = isDark ? AppColors.darkSurface : AppColors.lightSurfaceElevated;
    final borderColor = isDark ? AppColors.darkBorder : AppColors.lightBorder;
    final textPrimary = isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary;
    final textSecondary = isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary;

    final batchesAsync = ref.watch(batchesProvider);
    final studentsAsync = ref.watch(studentsProvider);
    final attendanceAsync = ref.watch(attendanceRecordsProvider);

    return Scaffold(
      backgroundColor: isDark ? AppColors.darkBg : AppColors.lightBg,
      body: batchesAsync.when(
        loading: () => const LoadingView(message: 'Loading classroom batches...'),
        error: (err, _) => ErrorView(
          message: 'Failed to load batches: $err',
          onRetry: () => ref.refresh(batchesProvider),
        ),
        data: (batches) {
          if (batches.isEmpty) {
            return Center(
              child: EmptyView(
                icon: Icons.menu_book_outlined,
                title: 'No Classroom Batches',
                subtitle: 'Create a classroom batch first to start recording student attendance.',
                actionLabel: 'Create Batch',
                onAction: () => BatchFormSheet.show(context),
              ),
            );
          }

          // Preselect first batch or All Batches if none selected or if selected batch is invalid
          final batchNames = batches.map((b) => b.name).toList();
          final availableBatchOptions = ['All Batches', ...batchNames];
          if (_selectedBatch == null || !availableBatchOptions.contains(_selectedBatch)) {
            _selectedBatch = widget.initialBatch != null && availableBatchOptions.contains(widget.initialBatch)
                ? widget.initialBatch
                : (batchNames.isNotEmpty ? batchNames.first : 'All Batches');
          }

          return studentsAsync.when(
            loading: () => const LoadingView(message: 'Loading enrolled students...'),
            error: (err, _) => ErrorView(
              message: 'Failed to load students: $err',
              onRetry: () => ref.refresh(studentsProvider),
            ),
            data: (allStudents) {
              final isAllBatches = _selectedBatch == 'All Batches';
              final activeStudents = allStudents.where((s) => s.isActive).toList();
              final batchStudents = isAllBatches
                  ? activeStudents
                  : activeStudents
                      .where((s) => s.batch.trim().toLowerCase() == _selectedBatch!.trim().toLowerCase())
                      .toList();

              // Synchronize with existing attendance records for this date
              final allRecords = attendanceAsync.value ?? [];
              _syncAttendanceMapWithRecords(batchStudents, allRecords);

              // Calculate summary stats
              final totalStudents = batchStudents.length;
              final presentCount = batchStudents
                  .where((s) => (_attendanceMap[s.id] ?? 'Present') == 'Present')
                  .length;
              final absentStudents = batchStudents
                  .where((s) => (_attendanceMap[s.id] ?? 'Present') == 'Absent')
                  .toList();
              final absentCount = absentStudents.length;
              final lateCount = batchStudents
                  .where((s) => (_attendanceMap[s.id] ?? 'Present') == 'Late')
                  .length;

              return Column(
                children: [
                  // Top Controls Card (Batch Selector & Date Strip)
                  Container(
                    color: surfaceColor,
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                    child: Column(
                      children: [
                        // Row 1: Batch Dropdown
                        DropdownButtonFormField<String>(
                          initialValue: _selectedBatch,
                          decoration: InputDecoration(
                            labelText: 'Classroom Batch',
                            prefixIcon: const Icon(Icons.class_outlined, size: 20, color: AppColors.accent),
                            filled: true,
                            fillColor: isDark ? AppColors.darkBg : AppColors.lightSurface,
                            contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide: BorderSide(color: borderColor),
                            ),
                          ),
                          items: [
                            DropdownMenuItem(
                              value: 'All Batches',
                              child: Row(
                                children: [
                                  const Icon(Icons.groups_rounded, size: 18, color: AppColors.accent),
                                  const SizedBox(width: 8),
                                  Text(
                                    'All Batches',
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                      color: textPrimary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            ...batches.map((b) {
                              return DropdownMenuItem(
                                value: b.name,
                                child: Row(
                                  children: [
                                    Container(
                                      width: 10,
                                      height: 10,
                                      decoration: BoxDecoration(
                                        color: b.badgeColor,
                                        shape: BoxShape.circle,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      b.name,
                                      style: TextStyle(fontSize: 14, color: textPrimary),
                                    ),
                                  ],
                                ),
                              );
                            }),
                          ],
                          onChanged: (val) {
                            if (val != null) {
                              setState(() {
                                _selectedBatch = val;
                                _attendanceMap.clear();
                              });
                            }
                          },
                        ),

                        const SizedBox(height: 10),

                        // Row 2: Date Selector Strip
                        Row(
                          children: [
                            IconButton(
                              icon: const Icon(Icons.chevron_left),
                              tooltip: 'Previous Day',
                              onPressed: () {
                                setState(() {
                                  _selectedDate = _selectedDate.subtract(const Duration(days: 1));
                                  _attendanceMap.clear();
                                });
                              },
                            ),
                            Expanded(
                              child: InkWell(
                                onTap: () => _pickDate(context),
                                borderRadius: BorderRadius.circular(8),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 12),
                                  decoration: BoxDecoration(
                                    border: Border.all(color: borderColor),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      const Icon(Icons.calendar_today_outlined, size: 16, color: AppColors.accent),
                                      const SizedBox(width: 8),
                                      Text(
                                        DateFormat('EEE, dd MMM yyyy').format(_selectedDate),
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w600,
                                          color: textPrimary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            IconButton(
                              icon: const Icon(Icons.chevron_right),
                              tooltip: 'Next Day',
                              onPressed: () {
                                setState(() {
                                  _selectedDate = _selectedDate.add(const Duration(days: 1));
                                  _attendanceMap.clear();
                                });
                              },
                            ),
                            if (!DateUtils.isSameDay(_selectedDate, DateTime.now()))
                              TextButton(
                                onPressed: () {
                                  setState(() {
                                    _selectedDate = DateTime.now();
                                    _attendanceMap.clear();
                                  });
                                },
                                child: const Text('Today'),
                              ),
                          ],
                        ),

                        const SizedBox(height: 10),

                        // Row 3: Compact Attendance Summary Metrics
                        Row(
                          children: [
                            _buildStatChip(
                              label: 'Total',
                              count: totalStudents,
                              color: AppColors.accent,
                              isDark: isDark,
                            ),
                            const SizedBox(width: 8),
                            _buildStatChip(
                              label: 'Present',
                              count: presentCount,
                              color: const Color(0xFF16A34A),
                              isDark: isDark,
                            ),
                            const SizedBox(width: 8),
                            _buildStatChip(
                              label: 'Absent',
                              count: absentCount,
                              color: AppColors.error,
                              isDark: isDark,
                            ),
                            const SizedBox(width: 8),
                            _buildStatChip(
                              label: 'Late',
                              count: lateCount,
                              color: AppColors.warning,
                              isDark: isDark,
                            ),
                          ],
                        ),

                        const SizedBox(height: 10),

                        // Row 4: Action Buttons (Mark All Present & Notify Absentees)
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: _isSaving ? null : () => _markAllPresent(batchStudents),
                                icon: const Icon(Icons.done_all, size: 16),
                                label: const Text('Mark All Present'),
                                style: OutlinedButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(vertical: 10),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            FilledButton.icon(
                              onPressed: batchStudents.isEmpty || _isSaving
                                  ? null
                                  : () => _showSubmitSummaryDialog(
                                        total: batchStudents.length,
                                        presentCount: presentCount,
                                        absentCount: absentCount,
                                        lateCount: lateCount,
                                        unmarkedCount: (batchStudents.length -
                                                presentCount -
                                                absentCount -
                                                lateCount)
                                            .clamp(0, batchStudents.length),
                                      ),
                              icon: const Icon(Icons.check_circle_outline, size: 16),
                              label: const Text('Submit'),
                              style: FilledButton.styleFrom(
                                padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 14),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                              ),
                            ),
                            if (absentCount > 0) ...[
                              const SizedBox(width: 10),
                              FilledButton.icon(
                                onPressed: () => _notifyAbsentees(absentStudents),
                                icon: const Icon(Icons.phone_android_outlined, size: 16),
                                label: Text('Alert ($absentCount)'),
                                style: FilledButton.styleFrom(
                                  backgroundColor: const Color(0xFF16A34A),
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),

                  Divider(height: 1, thickness: 1, color: borderColor),

                  // Main Student Attendance List
                  Expanded(
                    child: batchStudents.isEmpty
                        ? Center(
                            child: EmptyView(
                              icon: Icons.people_outline,
                              title: isAllBatches ? 'No Enrolled Students' : 'No Students in this Batch',
                              subtitle: isAllBatches
                                  ? 'No students are currently enrolled. Enroll a student to take attendance.'
                                  : 'No students are assigned to ${_selectedBatch!}. Enroll a student to take attendance.',
                              actionLabel: 'Enroll Student',
                              onAction: () => StudentFormSheet.show(
                                context,
                                initialBatch: isAllBatches ? (batches.isNotEmpty ? batches.first.name : null) : _selectedBatch,
                              ),
                            ),
                          )
                        : ListView.separated(
                            padding: EdgeInsets.fromLTRB(
                              16,
                              12,
                              16,
                              24 + MediaQuery.paddingOf(context).bottom,
                            ),
                            itemCount: batchStudents.length,
                            separatorBuilder: (_, _) => const SizedBox(height: 8),
                            itemBuilder: (context, index) {
                              final student = batchStudents[index];
                              final status = _attendanceMap[student.id] ?? 'Present';

                              final initials = student.name.isNotEmpty
                                  ? student.name.trim().split(' ').map((p) => p.isNotEmpty ? p[0] : '').take(2).join().toUpperCase()
                                  : 'S';

                              return Card(
                                color: surfaceColor,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                  side: BorderSide(color: borderColor),
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                                  child: Row(
                                    children: [
                                      // Initials Avatar
                                      CircleAvatar(
                                        radius: 18,
                                        backgroundColor: isDark ? const Color(0xFF1E293B) : const Color(0xFFEFF6FF),
                                        child: Text(
                                          initials,
                                          style: const TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w700,
                                            color: AppColors.accent,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 12),

                                      // Student Name & Roll No
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              student.name,
                                              style: TextStyle(
                                                fontSize: 14,
                                                fontWeight: FontWeight.w600,
                                                color: textPrimary,
                                              ),
                                            ),
                                            const SizedBox(height: 2),
                                            Text(
                                              'Roll: #${student.rollNo}${isAllBatches ? " • ${student.batch.isNotEmpty ? student.batch : 'General'}" : ""} • Attn: ${student.attendancePct.toInt()}%',
                                              style: TextStyle(
                                                fontSize: 11,
                                                color: textSecondary,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),

                                      // Status Selector Controls (P, A, L)
                                      Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          _buildStatusButton(
                                            label: 'P',
                                            fullLabel: 'Present',
                                            isSelected: status == 'Present',
                                            activeColor: const Color(0xFF16A34A),
                                            onTap: () => _updateStudentStatus(student, 'Present'),
                                          ),
                                          const SizedBox(width: 6),
                                          _buildStatusButton(
                                            label: 'A',
                                            fullLabel: 'Absent',
                                            isSelected: status == 'Absent',
                                            activeColor: AppColors.error,
                                            onTap: () => _updateStudentStatus(student, 'Absent'),
                                          ),
                                          const SizedBox(width: 6),
                                          _buildStatusButton(
                                            label: 'L',
                                            fullLabel: 'Late',
                                            isSelected: status == 'Late',
                                            activeColor: AppColors.warning,
                                            onTap: () => _updateStudentStatus(student, 'Late'),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                  ),
                ],
              );
            },
          );
        },
      ),
    );
  }

  Widget _buildStatChip({
    required String label,
    required int count,
    required Color color,
    required bool isDark,
  }) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 6),
        decoration: BoxDecoration(
          color: color.withValues(alpha: isDark ? 0.2 : 0.1),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Column(
          children: [
            Text(
              '$count',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: color,
              ),
            ),
            Text(
              label,
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w600,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStatusButton({
    required String label,
    required String fullLabel,
    required bool isSelected,
    required Color activeColor,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        width: 32,
        height: 32,
        decoration: BoxDecoration(
          color: isSelected ? activeColor : Colors.transparent,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(
            color: isSelected ? activeColor : Colors.grey.withValues(alpha: 0.4),
            width: 1.5,
          ),
        ),
        child: Center(
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w800,
              color: isSelected ? Colors.white : Colors.grey,
            ),
          ),
        ),
      ),
    );
  }
}
