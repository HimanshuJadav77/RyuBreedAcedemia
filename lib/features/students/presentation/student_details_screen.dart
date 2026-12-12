import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../providers/app_providers.dart';
import '../../../providers/app_state_provider.dart';
import '../../../state/app_state.dart';
import '../../../theme/app_theme.dart';
import '../../../core/subscription/subscription_feature_guard.dart';
import '../../../core/subscription/subscription_model.dart';
import '../../../core/ui/app_dialogs.dart';
import 'student_form_sheet.dart';

/// Material 3 Student Profile and Details Screen.
class StudentDetailsScreen extends ConsumerWidget {
  final StudentModel student;

  const StudentDetailsScreen({super.key, required this.student});

  static Future<void> push(BuildContext context, StudentModel student) {
    return Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => StudentDetailsScreen(student: student)),
    );
  }

  Future<void> _confirmDelete(BuildContext context, WidgetRef ref) async {
    if (!SubscriptionFeatureGuard.protectScreen(
      context,
      ref,
      AppScreenKey.students,
      () {},
    )) {
      return;
    }
    final confirmed = await AppDialogs.showConfirm(
      context,
      title: 'Delete Student',
      message:
          'Are you sure you want to remove ${student.name} from the institute database? This action cannot be undone.',
      confirmLabel: 'Delete',
      isDestructive: true,
    );

    if (confirmed && context.mounted) {
      final hostContext = Navigator.of(context).context;
      final appState = ref.read(appStateProvider);
      await ref
          .read(studentsProvider.notifier)
          .deleteStudent(student.id, instituteId: appState.instituteId);
      if (student.isActive && student.batch.trim().isNotEmpty) {
        final batches = ref.read(batchesProvider).valueOrNull ?? [];
        final matchingBatch = batches
            .where(
              (b) => b.name.toLowerCase() == student.batch.trim().toLowerCase(),
            )
            .firstOrNull;
        if (matchingBatch != null) {
          await ref
              .read(batchesProvider.notifier)
              .decrementEnrolled(matchingBatch.id);
        }
        ref.invalidate(batchesProvider);
      }
      if (context.mounted) {
        Navigator.pop(context); // Go back to student list
      }
      if (hostContext.mounted) {
        await AppDialogs.showSuccess(
          hostContext,
          'Removed ${student.name}.',
          title: 'Student Removed',
        );
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Watch students list in case student was edited
    final studentsAsync = ref.watch(studentsProvider);
    final currentStudent = (studentsAsync.value ?? []).firstWhere(
      (s) => s.id == student.id,
      orElse: () => student,
    );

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

    final admissionDateStr = DateFormat(
      'dd MMM yyyy',
    ).format(currentStudent.admissionDate);

    return Scaffold(
      backgroundColor: isDark ? AppColors.darkBg : AppColors.lightBg,
      appBar: AppBar(
        title: Text(currentStudent.name),
        actions: [
          IconButton(
            icon: const Icon(Icons.edit_outlined),
            tooltip: 'Edit Student',
            onPressed: () => SubscriptionFeatureGuard.protectScreen(
              context,
              ref,
              AppScreenKey.students,
              () => StudentFormSheet.show(context, studentToEdit: currentStudent),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.delete_outline, color: AppColors.error),
            tooltip: 'Delete Student',
            onPressed: () => _confirmDelete(context, ref),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        children: [
          // Profile Header Card
          Card(
            color: surfaceColor,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(color: borderColor),
            ),
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 32,
                    backgroundColor: AppColors.accent.withValues(alpha: 0.15),
                    child: Text(
                      currentStudent.name.isNotEmpty
                          ? currentStudent.name[0].toUpperCase()
                          : 'S',
                      style: const TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.w700,
                        color: AppColors.accent,
                      ),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          currentStudent.name,
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            color: textPrimary,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Roll No: ${currentStudent.rollNo} • Batch: ${currentStudent.batch}',
                          style: TextStyle(fontSize: 13, color: textSecondary),
                        ),
                        const SizedBox(height: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: currentStudent.status == 'Active'
                                ? AppColors.success.withValues(alpha: 0.15)
                                : AppColors.error.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            currentStudent.status.toUpperCase(),
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: currentStudent.status == 'Active'
                                  ? AppColors.success
                                  : AppColors.error,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 16),

          // Academic & Enrollment Card
          _buildInfoSection(
            context,
            title: 'Academic Details',
            icon: Icons.school_outlined,
            surfaceColor: surfaceColor,
            borderColor: borderColor,
            textPrimary: textPrimary,
            textSecondary: textSecondary,
            items: [
              _InfoItem('Enrolled Batch', currentStudent.batch),
              _InfoItem('Student ID', currentStudent.studentId),
              _InfoItem('Roll Number', currentStudent.rollNo),
              _InfoItem('Admission Date', admissionDateStr),
            ],
          ),

          const SizedBox(height: 16),

          // Attendance Summary Card
          _buildInfoSection(
            context,
            title: 'Attendance Overview',
            icon: Icons.event_available_outlined,
            surfaceColor: surfaceColor,
            borderColor: borderColor,
            textPrimary: textPrimary,
            textSecondary: textSecondary,
            items: [
              _InfoItem(
                'Overall Attendance',
                '${currentStudent.attendancePct.toInt()}%',
                highlightColor: currentStudent.attendancePct >= 75
                    ? AppColors.success
                    : AppColors.warning,
              ),
              _InfoItem("Today's Status", currentStudent.attendanceToday),
            ],
          ),

          const SizedBox(height: 16),

          // Financial & Fee Status Card
          _buildInfoSection(
            context,
            title: 'Fee Summary',
            icon: Icons.account_balance_wallet_outlined,
            surfaceColor: surfaceColor,
            borderColor: borderColor,
            textPrimary: textPrimary,
            textSecondary: textSecondary,
            items: [
              _InfoItem(
                'Total Fee Paid',
                '₹${currentStudent.feePaid.toInt()}',
                highlightColor: AppColors.success,
              ),
              _InfoItem(
                'Outstanding Fee Due',
                '₹${currentStudent.feeDue.toInt()}',
                highlightColor: currentStudent.feeDue > 0
                    ? AppColors.error
                    : AppColors.success,
              ),
            ],
          ),

          const SizedBox(height: 16),

          // Contact Information Card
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
                      const Icon(
                        Icons.contact_phone_outlined,
                        size: 18,
                        color: AppColors.accent,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'Contact & Guardian',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: textPrimary,
                        ),
                      ),
                    ],
                  ),
                  const Divider(height: 20),
                  _buildContactTile(
                    label: 'Student Phone',
                    value: currentStudent.phone.isNotEmpty
                        ? currentStudent.phone
                        : 'Not provided',
                    icon: Icons.phone_outlined,
                    textPrimary: textPrimary,
                    textSecondary: textSecondary,
                  ),
                  const SizedBox(height: 10),
                  _buildContactTile(
                    label: 'Parent / Guardian',
                    value: currentStudent.parentName.isNotEmpty
                        ? currentStudent.parentName
                        : 'Not provided',
                    icon: Icons.family_restroom_outlined,
                    textPrimary: textPrimary,
                    textSecondary: textSecondary,
                  ),
                  const SizedBox(height: 10),
                  _buildContactTile(
                    label: 'Parent Contact',
                    value: currentStudent.parentPhone.isNotEmpty
                        ? currentStudent.parentPhone
                        : 'Not provided',
                    icon: Icons.phone_android_outlined,
                    textPrimary: textPrimary,
                    textSecondary: textSecondary,
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 24),

          // Actions Row
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => StudentFormSheet.show(
                    context,
                    studentToEdit: currentStudent,
                  ),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    side: BorderSide(color: borderColor),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  icon: const Icon(Icons.edit_outlined, size: 18),
                  label: const Text('Edit Details'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton.icon(
                  onPressed: () => _confirmDelete(context, ref),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.error,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  icon: const Icon(Icons.delete_outline, size: 18),
                  label: const Text('Delete Student'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildInfoSection(
    BuildContext context, {
    required String title,
    required IconData icon,
    required Color surfaceColor,
    required Color borderColor,
    required Color textPrimary,
    required Color textSecondary,
    required List<_InfoItem> items,
  }) {
    return Card(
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
                Icon(icon, size: 18, color: AppColors.accent),
                const SizedBox(width: 8),
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: textPrimary,
                  ),
                ),
              ],
            ),
            const Divider(height: 20),
            ...items.map((item) {
              return Padding(
                padding: const EdgeInsets.only(bottom: 8.0),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      item.label,
                      style: TextStyle(fontSize: 13, color: textSecondary),
                    ),
                    Text(
                      item.value,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: item.highlightColor ?? textPrimary,
                      ),
                    ),
                  ],
                ),
              );
            }),
          ],
        ),
      ),
    );
  }

  Widget _buildContactTile({
    required String label,
    required String value,
    required IconData icon,
    required Color textPrimary,
    required Color textSecondary,
  }) {
    return Row(
      children: [
        Icon(icon, size: 16, color: textSecondary),
        const SizedBox(width: 10),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: TextStyle(fontSize: 11, color: textSecondary)),
            Text(
              value,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: textPrimary,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _InfoItem {
  final String label;
  final String value;
  final Color? highlightColor;

  _InfoItem(this.label, this.value, {this.highlightColor});
}
