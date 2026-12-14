import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../providers/app_providers.dart';
import '../../../providers/app_state_provider.dart';
import '../../../state/app_state.dart';
import '../../../theme/app_theme.dart';
import '../../../core/subscription/subscription_feature_guard.dart';
import '../../../core/subscription/subscription_guard_modal.dart';
import '../../../core/subscription/subscription_model.dart';
import '../../../core/subscription/subscription_provider.dart';
import '../../../core/ui/empty_view.dart';
import '../../../core/ui/app_dialogs.dart';
import '../../students/presentation/student_details_screen.dart';
import '../../students/presentation/student_form_sheet.dart';
import 'batch_form_sheet.dart';

/// Clean Material 3 Batch Details & Student Roster Screen.
class BatchDetailsScreen extends ConsumerWidget {
  final BatchModel batch;

  const BatchDetailsScreen({super.key, required this.batch});

  static Future<void> push(BuildContext context, BatchModel batch) {
    return Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => BatchDetailsScreen(batch: batch)),
    );
  }

  Future<void> _confirmDelete(
    BuildContext context,
    WidgetRef ref,
    BatchModel currentBatch,
  ) async {
    if (!SubscriptionFeatureGuard.protectScreen(
      context,
      ref,
      AppScreenKey.batches,
      () {},
    )) {
      return;
    }
    final confirmed = await AppDialogs.showConfirm(
      context,
      title: 'Delete Batch',
      message:
          'Are you sure you want to delete ${currentBatch.name}? Students assigned to this batch will remain in the database without an active batch.',
      confirmLabel: 'Delete',
      isDestructive: true,
    );

    if (confirmed && context.mounted) {
      final hostContext = Navigator.of(context).context;
      final appState = ref.read(appStateProvider);
      await ref
          .read(batchesProvider.notifier)
          .deleteBatch(currentBatch.id, instituteId: appState.instituteId);
      if (context.mounted) {
        Navigator.pop(context); // Return to batches list
      }
      if (hostContext.mounted) {
        await AppDialogs.showSuccess(
          hostContext,
          'Deleted ${currentBatch.name}.',
          title: 'Batch Deleted',
        );
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final batchesAsync = ref.watch(batchesProvider);
    final currentBatch = (batchesAsync.value ?? []).firstWhere(
      (b) => b.id == batch.id,
      orElse: () => batch,
    );

    final studentsAsync = ref.watch(studentsProvider);
    final enrolledStudents = (studentsAsync.value ?? [])
        .where(
          (s) =>
              s.isActive &&
              s.batch.trim().toLowerCase() ==
                  currentBatch.name.trim().toLowerCase(),
        )
        .toList();

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surfaceColor = isDark
        ? AppColors.darkSurface
        : AppColors.lightSurfaceElevated;
    final borderColor = isDark ? AppColors.darkBorder : AppColors.lightBorder;
    final textPrimary = isDark
        ? AppColors.darkTextPrimary
        : AppColors.lightTextPrimary;
    final textSecondary = isDark
        ? AppColors.darkTextSecondary
        : AppColors.lightTextSecondary;

    final enrolledCount = enrolledStudents.length;
    final capacity = currentBatch.capacity;
    final pct = capacity > 0 ? (enrolledCount / capacity) : 0.0;
    final pctInt = (pct * 100).toInt();

    return Scaffold(
      backgroundColor: isDark ? AppColors.darkBg : AppColors.lightBg,
      appBar: AppBar(
        title: Text(currentBatch.name),
        actions: [
          IconButton(
            icon: const Icon(Icons.edit_outlined),
            tooltip: 'Edit Batch',
            onPressed: () => SubscriptionFeatureGuard.protectScreen(
              context,
              ref,
              AppScreenKey.batches,
              () => BatchFormSheet.show(context, batchToEdit: currentBatch),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.delete_outline, color: AppColors.error),
            tooltip: 'Delete Batch',
            onPressed: () => _confirmDelete(context, ref, currentBatch),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        children: [
          // Batch Overview Card
          Card(
            color: surfaceColor,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(color: borderColor),
            ),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(
                          color: isDark
                              ? const Color(0xFF1E293B)
                              : const Color(0xFFEFF6FF),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Icon(
                          Icons.class_outlined,
                          color: AppColors.accent,
                          size: 26,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              currentBatch.name,
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w700,
                                color: textPrimary,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.accent.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                currentBatch.subject,
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.accent,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Divider(height: 1, color: borderColor),
                  const SizedBox(height: 16),

                  // Metadata Key-Values
                  _buildDetailRow(
                    icon: Icons.person_outline,
                    label: 'Instructor / Teacher',
                    value: currentBatch.teacher.isNotEmpty
                        ? currentBatch.teacher
                        : 'Not assigned',
                    textPrimary: textPrimary,
                    textSecondary: textSecondary,
                  ),
                  const SizedBox(height: 12),
                  _buildDetailRow(
                    icon: Icons.access_time_outlined,
                    label: 'Class Timing',
                    value: currentBatch.displayTime.isNotEmpty
                        ? currentBatch.displayTime
                        : 'Timing not set',
                    textPrimary: textPrimary,
                    textSecondary: textSecondary,
                  ),
                  const SizedBox(height: 12),
                  _buildDetailRow(
                    icon: Icons.play_circle_outline,
                    label: 'Start Time',
                    value: currentBatch.startTime.isNotEmpty
                        ? currentBatch.startTime
                        : 'Not set',
                    textPrimary: textPrimary,
                    textSecondary: textSecondary,
                  ),
                  const SizedBox(height: 12),
                  _buildDetailRow(
                    icon: Icons.stop_circle_outlined,
                    label: 'End Time',
                    value: currentBatch.endTime.isNotEmpty
                        ? currentBatch.endTime
                        : 'Not set',
                    textPrimary: textPrimary,
                    textSecondary: textSecondary,
                  ),
                  const SizedBox(height: 12),
                  _buildDetailRow(
                    icon: Icons.meeting_room_outlined,
                    label: 'Room / Hall',
                    value: currentBatch.room.isNotEmpty
                        ? currentBatch.room
                        : 'Room not set',
                    textPrimary: textPrimary,
                    textSecondary: textSecondary,
                  ),
                  const SizedBox(height: 16),

                  // Capacity Bar
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Enrolled: $enrolledCount / $capacity Students',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: textPrimary,
                        ),
                      ),
                      Text(
                        '$pctInt% Utilized',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: pctInt >= 90
                              ? AppColors.warning
                              : AppColors.accent,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: pct.clamp(0.0, 1.0),
                      minHeight: 8,
                      backgroundColor: isDark
                          ? const Color(0xFF1E293B)
                          : const Color(0xFFE2E8F0),
                      valueColor: AlwaysStoppedAnimation<Color>(
                        pctInt >= 90 ? AppColors.warning : AppColors.accent,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 20),

          // Enrolled Students Header
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Enrolled Students ($enrolledCount)',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: textPrimary,
                ),
              ),
              TextButton.icon(
                icon: const Icon(Icons.person_add_outlined, size: 16),
                label: const Text('Add Student'),
                onPressed: () => SubscriptionFeatureGuard.protectScreen(
                  context,
                  ref,
                  AppScreenKey.students,
                  () {
                    final sub = ref.read(subscriptionProvider);
                    final count = (studentsAsync.value ?? []).length;
                    if (!sub.canAddStudent(count)) {
                      SubscriptionGuardModal.showForQuota(
                        context,
                        'students',
                        customMessage: sub.isValid
                            ? 'Your current plan allows up to ${sub.maxStudents} students. Upgrade to enroll more.'
                            : 'An active subscription or trial is required to enroll students.',
                      );
                      return;
                    }
                    StudentFormSheet.show(context);
                  },
                ),
              ),
            ],
          ),

          const SizedBox(height: 8),

          // Students Roster List
          if (enrolledStudents.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(
                vertical: 24,
                horizontal: 16,
              ),
              child: EmptyView(
                icon: Icons.people_outline,
                title: 'No Students in this Batch',
                subtitle:
                    'Enroll students into ${currentBatch.name} to track attendance and fees.',
                actionLabel: 'Enroll Student',
                onAction: () => SubscriptionFeatureGuard.protectScreen(
                  context,
                  ref,
                  AppScreenKey.students,
                  () {
                    final sub = ref.read(subscriptionProvider);
                    final count = (studentsAsync.value ?? []).length;
                    if (!sub.canAddStudent(count)) {
                      SubscriptionGuardModal.showForQuota(
                        context,
                        'students',
                        customMessage: sub.isValid
                            ? 'Your current plan allows up to ${sub.maxStudents} students. Upgrade to enroll more.'
                            : 'An active subscription or trial is required to enroll students.',
                      );
                      return;
                    }
                    StudentFormSheet.show(context);
                  },
                ),
              ),
            )
          else
            ...enrolledStudents.map((s) {
              final initials = s.name.isNotEmpty
                  ? s.name
                        .trim()
                        .split(' ')
                        .map((p) => p.isNotEmpty ? p[0] : '')
                        .take(2)
                        .join()
                        .toUpperCase()
                  : 'S';

              return Card(
                margin: const EdgeInsets.only(bottom: 8),
                color: surfaceColor,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: BorderSide(color: borderColor),
                ),
                child: ListTile(
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 4,
                  ),
                  leading: CircleAvatar(
                    radius: 20,
                    backgroundColor: isDark
                        ? const Color(0xFF1E293B)
                        : const Color(0xFFEFF6FF),
                    child: Text(
                      initials,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: AppColors.accent,
                      ),
                    ),
                  ),
                  title: Text(
                    s.name,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: textPrimary,
                    ),
                  ),
                  subtitle: Text(
                    'Roll No: ${s.rollNo} • Attendance: ${s.attendancePct.toInt()}%',
                    style: TextStyle(fontSize: 12, color: textSecondary),
                  ),
                  trailing: s.feeDue > 0
                      ? Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.warning.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            'Due: ₹${s.feeDue.toInt()}',
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: AppColors.warning,
                            ),
                          ),
                        )
                      : Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.success.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: const Text(
                            'Paid',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: AppColors.success,
                            ),
                          ),
                        ),
                  onTap: () => StudentDetailsScreen.push(context, s),
                ),
              );
            }),
        ],
      ),
    );
  }

  Widget _buildDetailRow({
    required IconData icon,
    required String label,
    required String value,
    required Color textPrimary,
    required Color textSecondary,
  }) {
    return Row(
      children: [
        Icon(icon, size: 18, color: textSecondary),
        const SizedBox(width: 10),
        Text('$label: ', style: TextStyle(fontSize: 13, color: textSecondary)),
        Expanded(
          child: Text(
            value,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: textPrimary,
            ),
          ),
        ),
      ],
    );
  }
}
