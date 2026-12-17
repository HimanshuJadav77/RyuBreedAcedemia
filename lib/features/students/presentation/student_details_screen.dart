import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import '../../../providers/app_providers.dart';
import '../../../providers/app_state_provider.dart';
import '../../../state/app_state.dart';
import '../../../theme/app_theme.dart';
import '../../../core/subscription/subscription_feature_guard.dart';
import '../../../core/subscription/subscription_model.dart';
import '../../../core/ui/app_dialogs.dart';
import '../../../core/attendance/attendance_summary.dart';
import '../../../core/fees/fee_accounting.dart';
import '../../../routes/app_routes.dart';
import 'student_form_sheet.dart';

/// Material 3 Student Profile and Details Screen.
class StudentDetailsScreen extends ConsumerWidget {
  final StudentModel student;

  const StudentDetailsScreen({
    super.key,
    required this.student,
  });

  static Future<void> push(
    BuildContext context,
    StudentModel student,
  ) {
    return Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => StudentDetailsScreen(student: student),
      ),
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
      title: 'Mark Student as Left',
      message:
          'Mark ${student.name} as Inactive/Left? Their Student ID (${student.studentId}), roll number (${student.rollNo}), attendance, and payment history will be preserved, and the roll number will become available for reuse.',
      confirmLabel: 'Mark Left',
      isDestructive: true,
    );

    if (confirmed && context.mounted) {
      final hostContext = Navigator.of(context).context;
      final appState = ref.read(appStateProvider);
      await ref.read(studentsProvider.notifier).markStudentLeft(
            student.id,
            instituteId: appState.instituteId,
            leftOn: DateTime.now(),
            leftStatus: 'Inactive',
          );
      ref.invalidate(batchesProvider);
      if (context.mounted) {
        Navigator.pop(context); // Go back to student list
      }
      if (hostContext.mounted) {
        await AppDialogs.showSuccess(
          hostContext,
          'Marked ${student.name} as left. Historical records preserved.',
          title: 'Student Marked Left',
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

    final feeStructures = ref.watch(feeStructuresProvider).valueOrNull ?? const <FeeStructureModel>[];
    final feePayments = ref.watch(feePaymentsProvider).valueOrNull ?? const <FeePaymentModel>[];
    final feeSummary = FeeAccounting.calculate(
      student: currentStudent,
      feeStructure: FeeAccounting.resolveFeeStructure(currentStudent, feeStructures),
      payments: feePayments,
    );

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
              if (currentStudent.leftOn != null)
                _InfoItem(
                  'Left On',
                  DateFormat('dd MMM yyyy').format(currentStudent.leftOn!),
                  highlightColor: AppColors.warning,
                ),
            ],
          ),

          const SizedBox(height: 16),

          // Attendance Summary Card (computed from AttendanceRecords)
          Builder(
            builder: (context) {
              final attRecords = ref
                      .watch(
                        studentAttendanceProvider((
                          id: currentStudent.id,
                          studentId: currentStudent.studentId,
                        )),
                      )
                      .valueOrNull ??
                  const <AttendanceRecordModel>[];
              final attSummary = AttendanceAccounting.calculate(
                student: currentStudent,
                records: attRecords,
              );
              final pctColor = attSummary.attendancePct == null
                  ? textSecondary
                  : (attSummary.attendancePct! >= 75
                      ? AppColors.success
                      : AppColors.warning);

              return Column(
                children: [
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
                        attSummary.formattedPercentage,
                        highlightColor: pctColor,
                      ),
                      if (attSummary.hasData)
                        _InfoItem(
                          'Sessions Summary',
                          '${attSummary.presentCount} Present • ${attSummary.absentCount} Absent'
                              '${attSummary.lateCount > 0 ? ' • ${attSummary.lateCount} Late' : ''}'
                              '${attSummary.excusedCount > 0 ? ' • ${attSummary.excusedCount} Excused' : ''}'
                              ' (${attSummary.totalSessions} total)',
                        ),
                      _InfoItem(
                        'Latest Recorded',
                        attSummary.latestStatus != null
                            ? '${attSummary.latestStatus} (${attSummary.latestDate})'
                            : 'No records yet',
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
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
                                Icons.history_outlined,
                                size: 18,
                                color: AppColors.accent,
                              ),
                              const SizedBox(width: 8),
                              Text(
                                'Recent Attendance History',
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                  color: textPrimary,
                                ),
                              ),
                            ],
                          ),
                          const Divider(height: 20),
                          if (attSummary.recentHistory.isEmpty)
                            Text(
                              'No attendance sessions recorded for this student yet.',
                              style: TextStyle(fontSize: 13, color: textSecondary),
                            )
                          else
                            ...attSummary.recentHistory.take(10).map((entry) {
                              final statusColor = switch (entry.status) {
                                'Present' => AppColors.success,
                                'Late' => AppColors.warning,
                                'Excused' => AppColors.accent,
                                _ => AppColors.error,
                              };
                              return Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    Flexible(
                                      child: Text(
                                        entry.batch.isNotEmpty
                                            ? '${entry.date} • ${entry.batch}'
                                            : entry.date,
                                        style: TextStyle(fontSize: 13, color: textSecondary),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Text(
                                      entry.status,
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                        color: statusColor,
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            }),
                        ],
                      ),
                    ),
                  ),
                ],
              );
            },
          ),

          const SizedBox(height: 16),

          // Financial & Fee Status Card (tap to navigate to Home page's Fees tab via bottom navigation)
          _buildInfoSection(
            context,
            title: 'Fee Summary',
            icon: Icons.account_balance_wallet_outlined,
            surfaceColor: surfaceColor,
            borderColor: borderColor,
            textPrimary: textPrimary,
            textSecondary: textSecondary,
            trailingLabel: 'View / Collect →',
            onTap: () {
              final router = GoRouter.maybeOf(context);
              // Navigate to Fees tab (index 4) via AppShell's navigation
              router?.go(AppRoutes.fees);
            },
            items: [
              _InfoItem(
                'Fee Status',
                feeSummary.statusLabel,
                highlightColor: switch (feeSummary.status) {
                  FeeAccountStatus.paidInFull => AppColors.success,
                  FeeAccountStatus.advancePaid => const Color(0xFF0D9488),
                  FeeAccountStatus.partiallyPaid => AppColors.warning,
                  FeeAccountStatus.unpaid => AppColors.error,
                  FeeAccountStatus.unconfigured => textSecondary,
                },
              ),
              if (feeSummary.monthlyFeePaise > 0)
                _InfoItem('Monthly Fee', '₹${feeSummary.monthlyFee.toInt()}'),
              if (feeSummary.totalPayableMonths > 0)
                _InfoItem(
                  'Total Payable (${feeSummary.totalPayableMonths} mo)',
                  '₹${feeSummary.totalPayable.toInt()}',
                ),
              if (feeSummary.totalPayableMonths > 0)
                _InfoItem(
                  'Paid / Unpaid Months',
                  '${feeSummary.fullyPaidMonths} paid • ${feeSummary.unpaidMonths} unpaid'
                      '${feeSummary.partiallyPaidMonths > 0 ? ' • ${feeSummary.partiallyPaidMonths} partial (₹${feeSummary.partialMonthRemaining.toInt()} due)' : ''}',
                ),
              if (feeSummary.advanceCreditPaise > 0)
                _InfoItem(
                  'Advance Paid',
                  '₹${feeSummary.advanceCredit.toInt()} (${feeSummary.advancePaidMonths} mo)',
                  highlightColor: const Color(0xFF0D9488),
                ),
              _InfoItem(
                'Total Fee Paid',
                '₹${feeSummary.totalReceived.toInt()}',
                highlightColor: AppColors.success,
              ),
              _InfoItem(
                'Outstanding Fee Due',
                '₹${feeSummary.outstanding.toInt()}',
                highlightColor: feeSummary.outstandingPaise > 0
                    ? AppColors.error
                    : AppColors.success,
              ),
              if (feeSummary.nextDueDate != null)
                _InfoItem(
                  'Next Due Date',
                  DateFormat('dd MMM yyyy').format(feeSummary.nextDueDate!),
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
    VoidCallback? onTap,
    String? trailingLabel,
  }) {
    final content = Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 18, color: AppColors.accent),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: textPrimary,
                  ),
                ),
              ),
              if (trailingLabel != null)
                Text(
                  trailingLabel,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.accent,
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
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.label,
                      style: TextStyle(fontSize: 13, color: textSecondary),
                    ),
                    const SizedBox(width: 12),
                    Flexible(
                      child: Text(
                        item.value,
                        textAlign: TextAlign.end,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: item.highlightColor ?? textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
              );
            }),
          ],
        ),
      );
    return Card(
      color: surfaceColor,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: borderColor),
      ),
      child: onTap != null
          ? InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: onTap,
              child: content,
            )
          : content,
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
