import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import '../routes/app_routes.dart';
import '../state/app_state.dart';
import '../providers/app_providers.dart';
import '../theme/app_theme.dart';
import '../core/ui/app_dialogs.dart';
import '../widgets/glass_container.dart';
import '../widgets/modern_widgets.dart';

class ParentStudentPortal extends ConsumerStatefulWidget {
  final AppState state;

  const ParentStudentPortal({super.key, required this.state});

  @override
  ConsumerState<ParentStudentPortal> createState() => _ParentStudentPortalState();
}

class _ParentStudentPortalState extends ConsumerState<ParentStudentPortal> {
  static bool _matchesStudent(String recordStudentId, StudentModel student) {
    return recordStudentId == student.id ||
        (student.studentId.isNotEmpty && recordStudentId == student.studentId);
  }

  int _activeTab = 0;

  @override
  Widget build(BuildContext context) {
    final isDark = widget.state.isDarkMode;
    final portalUser = widget.state.portalUser;
    final isStudent = portalUser?.role == UserRole.student;
    final isParent = portalUser?.role == UserRole.parent;

    final students = ref.watch(studentsProvider).valueOrNull ?? widget.state.students;
    final allAttendance = ref.watch(attendanceRecordsProvider).valueOrNull ?? widget.state.attendanceRecords;
    final allFeePayments = ref.watch(feePaymentsProvider).valueOrNull ?? widget.state.feePayments;
    final allHomeworks = ref.watch(homeworksProvider).valueOrNull ?? widget.state.homeworks;
    final allTests = ref.watch(testsProvider).valueOrNull ?? widget.state.tests;

    StudentModel? linkedStudent;
    if ((isStudent || isParent) && portalUser != null) {
      final pid = (portalUser.studentId ?? '').trim().toLowerCase();
      final pname = portalUser.name.trim().toLowerCase();
      linkedStudent = students.where((s) {
        if (pid.isNotEmpty) {
          return s.studentId.trim().toLowerCase() == pid ||
              s.id.trim().toLowerCase() == pid ||
              s.rollNo.trim().toLowerCase() == pid;
        }
        return s.name.trim().toLowerCase() == pname;
      }).firstOrNull;
    }

    return Scaffold(
      backgroundColor: isDark ? AppColors.darkBg : AppColors.lightBg,
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              isStudent ? 'Student Portal' : 'Parent Portal',
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            ),
            if (portalUser != null)
              Text(
                portalUser.name,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                  color: isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary,
                ),
              ),
          ],
        ),
        backgroundColor: isDark ? AppColors.darkSurface : AppColors.lightSurface,
        foregroundColor: isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary,
        elevation: 0,
        actions: [
          IconButton(
            icon: const Icon(Icons.logout_rounded),
            onPressed: () {
              widget.state.logoutPortal();
              final router = GoRouter.maybeOf(context);
              if (router != null) {
                router.go(AppRoutes.login);
              } else if (context.mounted) {
                Navigator.pop(context);
              }
            },
            tooltip: 'Logout',
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(48),
          child: Container(
            decoration: BoxDecoration(
              color: isDark ? AppColors.darkSurface : AppColors.lightSurface,
              border: Border(
                bottom: BorderSide(color: isDark ? AppColors.darkBorder : AppColors.lightBorder),
              ),
            ),
            child: Row(
              children: [
                _buildPortalTab('Dashboard', 0, Icons.dashboard_rounded, isDark),
                _buildPortalTab('Attendance', 1, Icons.assignment_rounded, isDark),
                _buildPortalTab('Fees', 2, Icons.receipt_long_rounded, isDark),
                _buildPortalTab('Academics', 3, Icons.school_rounded, isDark),
              ],
            ),
          ),
        ),
      ),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1080),
          child: IndexedStack(
            index: _activeTab,
            children: [
              _buildDashboardTab(linkedStudent, isDark, isStudent, isParent, allAttendance, allFeePayments),
              _buildAttendanceTab(linkedStudent, isDark, allAttendance),
              _buildFeesTab(linkedStudent, isDark, allFeePayments),
              _buildAcademicsTab(linkedStudent, isDark, allHomeworks, allTests),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPortalTab(String label, int index, IconData icon, bool isDark) {
    final isSelected = _activeTab == index;
    return Expanded(
      child: GestureDetector(
        onTap: () => setState(() => _activeTab = index),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(
            color: isSelected
                ? AppColors.accent.withValues(alpha: 0.15)
                : Colors.transparent,
            border: Border(
              bottom: BorderSide(
                color: isSelected ? AppColors.accent : Colors.transparent,
                width: 3,
              ),
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 18, color: isSelected ? AppColors.accent : (isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted)),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                  color: isSelected ? AppColors.accent : (isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ──────────────────────────────────────────────────────────────
  // DASHBOARD TAB
  // ──────────────────────────────────────────────────────────────
  Widget _buildDashboardTab(
    StudentModel? student,
    bool isDark,
    bool isStudent,
    bool isParent,
    List<AttendanceRecordModel> allAttendance,
    List<FeePaymentModel> allFeePayments,
  ) {
    if (student == null) return _buildNoStudentView(isDark);

    final attendanceRecords = allAttendance
        .where((r) => _matchesStudent(r.studentId, student))
        .toList();
    final feePayments = allFeePayments
        .where((p) => _matchesStudent(p.studentId, student))
        .toList();

    final presentCount = attendanceRecords.where((r) => r.status == 'Present').length;
    final totalAttendance = attendanceRecords.length;
    final attendancePct = totalAttendance > 0 ? (presentCount / totalAttendance * 100) : 0.0;
    final totalPaid = feePayments.fold<double>(0, (sum, p) => sum + p.amount);
    final dueAmount = student.feeDue;

    return ListView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
      children: [
        // Profile Card
        GlassContainer(
          isDark: isDark,
          padding: const EdgeInsets.all(20),
          child: Row(
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: isDark ? AppColors.darkSurfaceHover : AppColors.lightSurfaceHover,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
                    width: 1,
                  ),
                ),
                child: Center(
                  child: Text(
                    student.avatarUrl,
                    style: const TextStyle(fontSize: 24),
                  ),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      student.name,
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                        color: isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Roll: ${student.rollNo} • ${student.batch}',
                      style: TextStyle(
                        fontSize: 12,
                        color: isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(
                        color: student.isActive
                            ? AppColors.success.withValues(alpha: 0.15)
                            : AppColors.warning.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        student.status.toUpperCase(),
                        style: TextStyle(
                          fontSize: 9,
                          fontWeight: FontWeight.w700,
                          color: student.isActive ? AppColors.success : AppColors.warning,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // KPI Cards
        Row(
          children: [
            Expanded(child: _buildPortalKPI('Attendance', '${attendancePct.toStringAsFixed(1)}%', attendancePct >= 85 ? AppColors.success : AppColors.warning, Icons.assignment_rounded, isDark)),
            const SizedBox(width: 8),
            Expanded(child: _buildPortalKPI('Fees Paid', '₹${totalPaid.toInt()}', AppColors.success, Icons.payment_rounded, isDark)),
            const SizedBox(width: 8),
            Expanded(child: _buildPortalKPI('Due', '₹${dueAmount.toInt()}', dueAmount == 0 ? AppColors.success : AppColors.error, Icons.warning_rounded, isDark)),
          ],
        ),
        const SizedBox(height: 16),

        // Quick Actions
        ModernSectionHeader(
          title: 'Quick Actions',
          subtitle: 'Access common features',
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(child: _buildActionCard('Mark Attendance', Icons.check_circle_rounded, AppColors.success, isDark, () => setState(() => _activeTab = 1))),
            const SizedBox(width: 8),
            Expanded(child: _buildActionCard('Pay Fees', Icons.payment_rounded, AppColors.accent, isDark, () => setState(() => _activeTab = 2))),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(child: _buildActionCard('View Homework', Icons.assignment_rounded, AppColors.info, isDark, () => setState(() => _activeTab = 3))),
            const SizedBox(width: 8),
            Expanded(child: _buildActionCard('View Tests', Icons.quiz_rounded, AppColors.warning, isDark, () => setState(() => _activeTab = 3))),
          ],
        ),
        const SizedBox(height: 16),

        // Recent Activity
        if (feePayments.isNotEmpty || attendanceRecords.isNotEmpty) ...[
          ModernSectionHeader(title: 'Recent Activity', subtitle: 'Latest updates'),
          const SizedBox(height: 8),
          ...feePayments.take(3).map((p) => _buildActivityItem(
            'Fee Payment',
            '₹${p.amount.toInt()} paid via ${p.paymentMethod}',
            DateFormat('dd MMM, HH:mm').format(p.paymentDate),
            AppColors.success,
            isDark,
          )),
          ...attendanceRecords.take(3).map((r) => _buildActivityItem(
            'Attendance',
            '${r.status} marked',
            DateFormat('dd MMM').format(DateTime.tryParse(r.date) ?? DateTime.now()),
            r.status == 'Present' ? AppColors.success : (r.status == 'Late' ? AppColors.warning : AppColors.error),
            isDark,
          )),
        ],
      ],
    );
  }

  Widget _buildPortalKPI(String label, String value, Color color, IconData icon, bool isDark) {
    return GlassContainer(
      isDark: isDark,
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: color.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(12)),
            child: Icon(icon, color: color, size: 24),
          ),
          const SizedBox(height: 10),
          Text(value, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: color)),
          const SizedBox(height: 2),
          Text(label, style: TextStyle(fontSize: 10, color: isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted)),
        ],
      ),
    );
  }

  Widget _buildActionCard(String label, IconData icon, Color color, bool isDark, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: GlassContainer(
        isDark: isDark,
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: color.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(12)),
              child: Icon(icon, color: color, size: 24),
            ),
            const SizedBox(height: 8),
            Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary)),
          ],
        ),
      ),
    );
  }

  Widget _buildActivityItem(String title, String subtitle, String time, Color color, bool isDark) {
    return GlassContainer(
      isDark: isDark,
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(color: color.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(8)),
            child: Icon(_getActivityIcon(title), color: color, size: 18),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary)),
                Text(subtitle, style: TextStyle(fontSize: 11, color: isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary)),
              ],
            ),
          ),
          Text(time, style: TextStyle(fontSize: 10, color: isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted)),
        ],
      ),
    );
  }

  IconData _getActivityIcon(String title) {
    switch (title) {
      case 'Fee Payment': return Icons.payment_rounded;
      case 'Attendance': return Icons.assignment_rounded;
      default: return Icons.info_rounded;
    }
  }

  // ──────────────────────────────────────────────────────────────
  // ATTENDANCE TAB
  // ──────────────────────────────────────────────────────────────
  Widget _buildAttendanceTab(StudentModel? student, bool isDark, List<AttendanceRecordModel> allAttendance) {
    if (student == null) return _buildNoStudentView(isDark);

    final records = allAttendance
        .where((r) => _matchesStudent(r.studentId, student))
        .toList()
      ..sort((a, b) => b.date.compareTo(a.date));

    final present = records.where((r) => r.status == 'Present').length;
    final absent = records.where((r) => r.status == 'Absent').length;
    final late = records.where((r) => r.status == 'Late').length;
    final total = records.length;
    final pct = total > 0 ? (present / total * 100) : 0.0;

    return ListView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
      children: [
        // Summary Cards
        Row(
          children: [
            Expanded(child: _buildStatCard('Present', present.toString(), AppColors.success, isDark)),
            const SizedBox(width: 8),
            Expanded(child: _buildStatCard('Absent', absent.toString(), AppColors.error, isDark)),
            const SizedBox(width: 8),
            Expanded(child: _buildStatCard('Late', late.toString(), AppColors.warning, isDark)),
            const SizedBox(width: 8),
            Expanded(child: _buildStatCard('Rate', '${pct.toStringAsFixed(1)}%', pct >= 85 ? AppColors.success : AppColors.warning, isDark)),
          ],
        ),
        const SizedBox(height: 16),

        // Progress Bar
        GlassContainer(
          isDark: isDark,
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('Monthly Attendance', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary)),
                  Text('${pct.toStringAsFixed(1)}%', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: pct >= 85 ? AppColors.success : AppColors.warning)),
                ],
              ),
              const SizedBox(height: 12),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: pct / 100,
                  backgroundColor: isDark ? Colors.white10 : Colors.black12,
                  valueColor: AlwaysStoppedAnimation<Color>(pct >= 85 ? AppColors.success : AppColors.warning),
                  minHeight: 8,
                ),
              ),
              const SizedBox(height: 4),
              Text('Target: 85%', style: TextStyle(fontSize: 10, color: isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted)),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // Records List
        ModernSectionHeader(title: 'Attendance Records', subtitle: 'Last 30 days', itemCount: records.length),
        const SizedBox(height: 8),

        if (records.isEmpty)
          _buildEmptyState(isDark, 'No attendance records', 'Attendance will appear here')
        else
          ...records.map((r) => GlassContainer(
                isDark: isDark,
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: r.status == 'Present'
                            ? AppColors.success.withValues(alpha: 0.15)
                            : r.status == 'Late'
                                ? AppColors.warning.withValues(alpha: 0.15)
                                : AppColors.error.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(
                        r.status == 'Present' ? Icons.check_circle_rounded : r.status == 'Late' ? Icons.access_time_rounded : Icons.cancel_rounded,
                        color: r.status == 'Present' ? AppColors.success : r.status == 'Late' ? AppColors.warning : AppColors.error,
                        size: 22,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(r.status, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary)),
                          Text('Date: ${r.date} • Marked by: ${r.markedBy}', style: TextStyle(fontSize: 11, color: isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary)),
                        ],
                      ),
                    ),
                  ],
                ),
              )),
      ],
    );
  }

  Widget _buildStatCard(String label, String value, Color color, bool isDark) {
    return GlassContainer(
      isDark: isDark,
      padding: const EdgeInsets.all(14),
      child: Column(
        children: [
          Text(value, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: color)),
          const SizedBox(height: 4),
          Text(label, style: TextStyle(fontSize: 10, color: isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted)),
        ],
      ),
    );
  }

  // ──────────────────────────────────────────────────────────────
  // FEES TAB
  // ──────────────────────────────────────────────────────────────
  Widget _buildFeesTab(StudentModel? student, bool isDark, List<FeePaymentModel> allFeePayments) {
    if (student == null) return _buildNoStudentView(isDark);

    final payments = allFeePayments
        .where((p) => _matchesStudent(p.studentId, student))
        .toList()
      ..sort((a, b) => b.paymentDate.compareTo(a.paymentDate));

    final totalPaid = payments.fold<double>(0, (sum, p) => sum + p.amount);
    final due = student.feeDue;

    final children = <Widget>[
      // Summary
      Row(
        children: [
          Expanded(child: _buildStatCard('Total Paid', '₹${totalPaid.toInt()}', AppColors.success, isDark)),
          const SizedBox(width: 8),
          Expanded(child: _buildStatCard('Outstanding', '₹${due.toInt()}', due == 0 ? AppColors.success : AppColors.error, isDark)),
          const SizedBox(width: 8),
          Expanded(child: _buildStatCard('Transactions', payments.length.toString(), AppColors.info, isDark)),
        ],
      ),
      const SizedBox(height: 16),

      // Due Amount Card
      if (due > 0)
        GlassContainer(
          isDark: isDark,
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(color: AppColors.error.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(12)),
                    child: const Icon(Icons.warning_rounded, color: AppColors.error, size: 24),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Outstanding Fee', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary)),
                        Text('₹${due.toInt()}', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w900, color: AppColors.error)),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              ModernButton(
                onPressed: () {
                  showDialog<void>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      title: const Text('Fee Payment Instructions'),
                      content: Text(
                        'Outstanding Balance: ₹${due.toInt()}\n'
                        'Student: ${student.name} (${student.studentId})\n\n'
                        'Please pay the fee directly at the ${widget.state.instituteName} office counter or via your institute\'s official payment request, and ask the admin to record your receipt.',
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(ctx),
                          child: const Text('OK'),
                        ),
                      ],
                    ),
                  );
                },
                backgroundColor: AppColors.accent,
                foregroundColor: Colors.white,
                icon: Icons.payment_rounded,
                child: const Text('Pay Now'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // Payment History
        ModernSectionHeader(title: 'Payment History', subtitle: 'All fee transactions', itemCount: payments.length),
        const SizedBox(height: 8),
      ];

      // Add payment history items
      children.addAll(_buildPaymentHistoryList(payments, isDark));

      return ListView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
        children: children,
      );
  }

  List<Widget> _buildPaymentHistoryList(List<FeePaymentModel> payments, bool isDark) {
    if (payments.isEmpty) {
      return [_buildEmptyState(isDark, 'No payments recorded', 'Payments will appear here')];
    }
    return payments.map<Widget>((p) => GlassContainer(
      isDark: isDark,
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text('₹${p.amount.toInt()}', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: AppColors.success)),
                    const SizedBox(width: 12),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(
                        color: p.paymentMethod == 'Cash' ? AppColors.success.withValues(alpha: 0.15) : AppColors.info.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(p.paymentMethod, style: TextStyle(fontSize: 9, fontWeight: FontWeight.w700, color: p.paymentMethod == 'Cash' ? AppColors.success : AppColors.info)),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text('Receipt: ${p.receiptNo} \u2022 ${DateFormat('dd MMM yyyy, HH:mm').format(p.paymentDate)}', style: TextStyle(fontSize: 11, color: isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary)),
              ],
            ),
          ),
          if (p.receiptUrl.isNotEmpty)
            TextButton.icon(
              onPressed: () => AppDialogs.showInfo(
                context,
                title: 'Fee Receipt',
                message: 'Receipt #${p.receiptNo} (${p.paymentMethod}) — ₹${p.amount.toInt()}',
              ),
              icon: const Icon(Icons.picture_as_pdf_rounded, size: 14),
              label: const Text('Receipt', style: TextStyle(fontSize: 10)),
            ),
        ],
      ),
    )).toList();
  }

  Widget _buildEmptyState(bool isDark, String title, String subtitle) {
    return Center(
      child: GlassContainer(
        isDark: isDark,
        margin: const EdgeInsets.all(40),
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.inbox_rounded, size: 48, color: AppColors.accent),
            const SizedBox(height: 12),
            Text(title, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary)),
            const SizedBox(height: 4),
            Text(subtitle, style: TextStyle(fontSize: 12, color: isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary)),
          ],
        ),
      ),
    );
  }

  // ──────────────────────────────────────────────────────────────
  // ACADEMICS TAB
  // ──────────────────────────────────────────────────────────────
  Widget _buildAcademicsTab(StudentModel? student, bool isDark, List<HomeworkModel> allHomeworks, List<TestModel> allTests) {
    if (student == null) return _buildNoStudentView(isDark);

    final batchHomeworks = allHomeworks
        .where((h) => h.batch == student.batch)
        .toList();
    final batchTests = allTests
        .where((t) => t.batch == student.batch)
        .toList();

    return DefaultTabController(
      length: 2,
      child: Column(
        children: [
          Container(
            color: isDark ? AppColors.darkSurface : AppColors.lightSurface,
            child: TabBar(
              indicatorColor: AppColors.accent,
              labelColor: AppColors.accent,
              unselectedLabelColor: isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted,
              tabs: const [
                Tab(icon: Icon(Icons.assignment_rounded), text: 'Homework'),
                Tab(icon: Icon(Icons.quiz_rounded), text: 'Tests'),
              ],
            ),
          ),
          Expanded(
            child: TabBarView(
              children: [
                _buildHomeworkList(batchHomeworks, student, isDark),
                _buildTestsList(batchTests, student, isDark),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHomeworkList(List<HomeworkModel> homeworks, StudentModel student, bool isDark) {
    if (homeworks.isEmpty) {
      return _buildEmptyState(isDark, 'No homework assigned', 'Homework will appear here');
    }

    return ListView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.all(16),
      children: homeworks.map((h) => GlassContainer(
            isDark: isDark,
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(h.title, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary)),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: h.isCompleted ? AppColors.success.withValues(alpha: 0.15) : AppColors.warning.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(h.isCompleted ? 'DONE' : 'PENDING', style: TextStyle(fontSize: 9, fontWeight: FontWeight.w700, color: h.isCompleted ? AppColors.success : AppColors.warning)),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text('Subject: ${h.subject}', style: TextStyle(fontSize: 11, color: isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary)),
                const SizedBox(height: 4),
                Row(
                  children: [
                    const Icon(Icons.calendar_today_rounded, size: 14, color: AppColors.accentLight),
                    const SizedBox(width: 4),
                    Text('Due: ${h.deadline}', style: TextStyle(fontSize: 11, color: isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted)),
                    const Spacer(),
                    Text('${h.submitted}/${h.total} submitted', style: TextStyle(fontSize: 10, color: isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted)),
                  ],
                ),
                if (h.attachments.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    children: h.attachments.map((a) => Chip(
                      label: Text(a.split('/').last, style: const TextStyle(fontSize: 10)),
                      backgroundColor: isDark ? AppColors.darkSurfaceHover : AppColors.lightSurfaceHover,
                    )).toList(),
                  ),
                ],
              ],
            ),
          )).toList(),
    );
  }

  Widget _buildTestsList(List<TestModel> tests, StudentModel student, bool isDark) {
    if (tests.isEmpty) {
      return _buildEmptyState(isDark, 'No tests scheduled', 'Tests will appear here');
    }

    return ListView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.all(16),
      children: tests.map((t) => GlassContainer(
            isDark: isDark,
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(t.title, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary)),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: t.status == 'Pass' ? AppColors.success.withValues(alpha: 0.15) : AppColors.warning.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(t.status, style: TextStyle(fontSize: 9, fontWeight: FontWeight.w700, color: t.status == 'Pass' ? AppColors.success : AppColors.warning)),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Text('Subject: ${t.subject}', style: TextStyle(fontSize: 11, color: isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary)),
                    const SizedBox(width: 16),
                    Text('Date: ${t.date}', style: TextStyle(fontSize: 11, color: isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary)),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Text('Max Marks: ${t.totalMarks}', style: TextStyle(fontSize: 11, color: isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted)),
                    const SizedBox(width: 16),
                    Text('Avg Score: ${t.avgScore.toStringAsFixed(1)}', style: TextStyle(fontSize: 11, color: isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted)),
                    const SizedBox(width: 16),
                    Text('Top: ${t.topPerformer}', style: TextStyle(fontSize: 11, color: isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted)),
                  ],
                ),
              ],
            ),
          )).toList(),
    );
  }

  // ──────────────────────────────────────────────────────────────
  // HELPER METHODS
  // ──────────────────────────────────────────────────────────────
  Widget _buildNoStudentView(bool isDark) {
    return Center(
      child: GlassContainer(
        isDark: isDark,
        margin: const EdgeInsets.all(40),
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.person_search_rounded, size: 48, color: AppColors.accent),
            const SizedBox(height: 16),
            Text('No Student Linked', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary)),
            const SizedBox(height: 8),
            Text('Please contact admin to link your account', style: TextStyle(fontSize: 13, color: isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary)),
          ],
        ),
      ),
    );
  }
}