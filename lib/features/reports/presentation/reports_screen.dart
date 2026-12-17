import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import '../../../providers/app_providers.dart';
import '../../../providers/app_state_provider.dart';
import '../../../state/app_state.dart';
import '../../../theme/app_theme.dart';
import '../../../core/ui/empty_view.dart';
import '../../../core/ui/loading_view.dart';
import '../../../core/ui/app_dialogs.dart';
import '../../../core/ui/gradient_button.dart';
import '../../../services/pdf_service.dart';
import '../../../core/subscription/subscription_model.dart';
import '../../../core/subscription/subscription_feature_guard.dart';
import '../../../core/fees/fee_accounting.dart';

/// Clean Material 3 Reports & Analytics Screen.
/// Google Classroom simplicity: Structured KPIs, batch utilization analysis, instant PDF/CSV export.
class ReportsScreen extends ConsumerStatefulWidget {
  const ReportsScreen({super.key});

  @override
  ConsumerState<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends ConsumerState<ReportsScreen> with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  StudentModel? _selectedStudentForReport;
  String _selectedPaymentMonth = 'All';
  bool _isExporting = false;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _exportInstitutePdf({
    required String instituteName,
    required int totalStudents,
    required int totalBatches,
    required double totalFeeCollected,
    required double totalFeeDue,
    required double averageAttendancePct,
    required List<BatchModel> batches,
  }) async {
    final allowed = SubscriptionFeatureGuard.protect(
      context,
      ref,
      FeatureKey.advancedPdfReports,
      () {},
    );
    if (!allowed) return;

    if (_isExporting) return;
    setState(() => _isExporting = true);

    try {
      await PdfService.instance.printOrShareInstituteReport(
        instituteName: instituteName,
        totalStudents: totalStudents,
        totalBatches: totalBatches,
        totalFeeCollected: totalFeeCollected,
        totalFeeDue: totalFeeDue,
        averageAttendancePct: averageAttendancePct,
        batches: batches,
      );
    } catch (e) {
      if (mounted) {
        await AppDialogs.showError(context, 'Failed to generate PDF: $e');
      }
    } finally {
      if (mounted) setState(() => _isExporting = false);
    }
  }

  Future<void> _exportParentPdf(String instituteName) async {
    final allowed = SubscriptionFeatureGuard.protect(
      context,
      ref,
      FeatureKey.advancedPdfReports,
      () {},
    );
    if (!allowed) return;

    if (_selectedStudentForReport == null) {
      await AppDialogs.showWarning(
        context,
        'Please select a student first.',
      );
      return;
    }

    if (_isExporting) return;
    setState(() => _isExporting = true);

    try {
      final student = _selectedStudentForReport!;
      final homeworks = ref.read(homeworksProvider).valueOrNull ?? [];
      final tests = ref.read(testsProvider).valueOrNull ?? [];

      final batchHw = homeworks.where((h) => h.batch == student.batch).toList();
      final batchTests = tests.where((t) => t.batch == student.batch).toList();

      await PdfService.instance.printOrShareParentReport(
        instituteName: instituteName,
        student: student,
        recentClasswork: batchHw,
        recentTests: batchTests,
      );
    } catch (e) {
      if (mounted) {
        await AppDialogs.showError(context, 'Failed to generate report: $e');
      }
    } finally {
      if (mounted) setState(() => _isExporting = false);
    }
  }

  Future<void> _exportCsv({
    required String title,
    required String csvContent,
  }) async {
    SubscriptionFeatureGuard.protectScreen(
      context,
      ref,
      AppScreenKey.reports,
      () async {
        try {
          await Clipboard.setData(ClipboardData(text: csvContent));
          if (mounted) {
            await AppDialogs.showSuccess(
              context,
              '$title copied to clipboard.',
              title: 'CSV Copied',
            );
          }
        } catch (e) {
          if (mounted) {
            await AppDialogs.showError(context, 'Failed to copy CSV: $e');
          }
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surfaceColor = isDark ? AppColors.darkSurface : AppColors.lightSurfaceElevated;
    final textPrimary = isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary;
    final textSecondary = isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary;
    final borderColor = isDark ? AppColors.darkBorder : AppColors.lightBorder;

    final appState = ref.watch(appStateProvider);
    final studentsAsync = ref.watch(studentsProvider);
    final batchesAsync = ref.watch(batchesProvider);

    final instituteName = appState.instituteName.isNotEmpty ? appState.instituteName : 'RyuBreed Academia';

    return Scaffold(
      backgroundColor: isDark ? AppColors.darkBg : AppColors.lightBg,
      body: Column(
        children: [
          // Top Tab Bar
          Container(
            color: surfaceColor,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: TabBar(
              controller: _tabController,
              indicatorColor: AppColors.accent,
              labelColor: AppColors.accent,
              unselectedLabelColor: textSecondary,
              labelStyle: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
              unselectedLabelStyle: const TextStyle(fontWeight: FontWeight.normal, fontSize: 13),
              tabs: const [
                Tab(icon: Icon(Icons.analytics_outlined, size: 20), text: 'Overview'),
                Tab(icon: Icon(Icons.menu_book_outlined, size: 20), text: 'Batches'),
                Tab(icon: Icon(Icons.picture_as_pdf_outlined, size: 20), text: 'Export Reports'),
              ],
            ),
          ),
          Divider(height: 1, thickness: 1, color: borderColor),

          // Tab Content
          Expanded(
            child: studentsAsync.when(
              loading: () => const LoadingView(message: 'Loading report analytics...'),
              error: (err, _) => Center(child: Text('Error loading data: $err')),
              data: (students) {
                final batches = batchesAsync.value ?? [];
                final feeStructures = ref.watch(feeStructuresProvider).valueOrNull ?? const <FeeStructureModel>[];
                final feePayments = ref.watch(feePaymentsProvider).valueOrNull ?? const <FeePaymentModel>[];

                // Computed metrics via deterministic FeeAccounting
                final activeStudents = students.where((s) => s.isActive).toList();
                final totalStudents = activeStudents.length;
                final totalBatches = batches.length;
                double totalFees = 0.0;
                double totalFeePaid = 0.0;
                double totalFeeDue = 0.0;
                for (final s in students) {
                  final acct = FeeAccounting.calculate(
                    student: s,
                    feeStructure: FeeAccounting.resolveFeeStructure(s, feeStructures),
                    payments: feePayments,
                  );
                  totalFees += acct.totalPayable > 0 ? acct.totalPayable : (acct.totalReceived + acct.outstanding);
                  totalFeePaid += acct.totalReceived;
                  totalFeeDue += acct.outstanding;
                }
                final avgAttendance = totalStudents > 0
                    ? activeStudents.fold<double>(0.0, (acc, s) => acc + s.attendancePct) / totalStudents
                    : 100.0;
                final presentToday = activeStudents.where((s) => s.attendanceToday.toLowerCase() == 'present').length;
                final absentToday = activeStudents.where((s) => s.attendanceToday.toLowerCase() == 'absent').length;
                final totalCapacity = batches.fold<int>(0, (acc, b) => acc + b.capacity);

                return TabBarView(
                  controller: _tabController,
                  children: [
                    // Tab 1: Overview
                    _buildOverviewTab(
                      isDark: isDark,
                      borderColor: borderColor,
                      textPrimary: textPrimary,
                      textSecondary: textSecondary,
                      totalStudents: totalStudents,
                      totalBatches: totalBatches,
                      totalFees: totalFees,
                      totalFeePaid: totalFeePaid,
                      totalFeeDue: totalFeeDue,
                      avgAttendance: avgAttendance,
                      presentToday: presentToday,
                      absentToday: absentToday,
                      totalCapacity: totalCapacity,
                      activeStudents: activeStudents,
                      feeStructures: feeStructures,
                      feePayments: feePayments,
                    ),

                    // Tab 2: Batches Analysis
                    _buildBatchesTab(
                      isDark: isDark,
                      borderColor: borderColor,
                      textPrimary: textPrimary,
                      textSecondary: textSecondary,
                      batches: batches,
                      students: students,
                    ),

                    // Tab 3: Export & PDF Reports
                    _buildExportTab(
                      isDark: isDark,
                      borderColor: borderColor,
                      textPrimary: textPrimary,
                      textSecondary: textSecondary,
                      instituteName: instituteName,
                      totalStudents: totalStudents,
                      totalBatches: totalBatches,
                      totalFeePaid: totalFeePaid,
                      totalFeeDue: totalFeeDue,
                      avgAttendance: avgAttendance,
                      batches: batches,
                      students: students,
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  // --- TAB 1: OVERVIEW & PERFORMANCE METRICS ---
  Widget _buildOverviewTab({
    required bool isDark,
    required Color borderColor,
    required Color textPrimary,
    required Color textSecondary,
    required int totalStudents,
    required int totalBatches,
    required double totalFees,
    required double totalFeePaid,
    required double totalFeeDue,
    required double avgAttendance,
    required int presentToday,
    required int absentToday,
    required int totalCapacity,
    required List<StudentModel> activeStudents,
    required List<FeeStructureModel> feeStructures,
    required List<FeePaymentModel> feePayments,
  }) {
    final cardColor = isDark ? AppColors.darkSurface : Colors.white;
    final totalFeeBilled = totalFees > 0 ? totalFees : (totalFeePaid + totalFeeDue);
    final collectionRate = totalFeeBilled > 0 ? (totalFeePaid / totalFeeBilled) * 100 : 100.0;
    final capacityRate = totalCapacity > 0 ? (totalStudents / totalCapacity) * 100 : 0.0;

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        16,
        16,
        16,
        24 + MediaQuery.paddingOf(context).bottom,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Section 1: Attendance Health Card
          Card(
            color: cardColor,
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(color: borderColor),
            ),
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: AppColors.accent.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Icon(Icons.event_available, color: AppColors.accent, size: 18),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Attendance Health',
                          style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: textPrimary),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: _buildMetricItem(
                          label: 'Institute Average',
                          value: '${avgAttendance.toStringAsFixed(1)}%',
                          color: avgAttendance >= 80 ? const Color(0xFF16A34A) : AppColors.accent,
                        ),
                      ),
                      Expanded(
                        child: _buildMetricItem(
                          label: 'Present Today',
                          value: '$presentToday',
                          color: const Color(0xFF16A34A),
                        ),
                      ),
                      Expanded(
                        child: _buildMetricItem(
                          label: 'Absent Today',
                          value: '$absentToday',
                          color: absentToday > 0 ? AppColors.error : textSecondary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: LinearProgressIndicator(
                      value: (avgAttendance / 100.0).clamp(0.0, 1.0),
                      backgroundColor: isDark ? AppColors.darkBorder : const Color(0xFFE2E8F0),
                      color: avgAttendance >= 80 ? const Color(0xFF16A34A) : AppColors.accent,
                      minHeight: 6,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text('Target: 85%', style: TextStyle(fontSize: 11, color: textSecondary), overflow: TextOverflow.ellipsis),
                      ),
                      Text('${avgAttendance.toStringAsFixed(1)}% achieved', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: textPrimary)),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

          // Section 2: Financial Summary Card
          Card(
            color: cardColor,
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(color: borderColor),
            ),
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: const Color(0xFF16A34A).withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Icon(Icons.account_balance_wallet, color: Color(0xFF16A34A), size: 18),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Fee Collection Summary',
                          style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: textPrimary),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: _buildMetricItem(
                          label: 'Total Fees',
                          value: '₹${totalFeeBilled.toStringAsFixed(0)}',
                          color: textPrimary,
                        ),
                      ),
                      Expanded(
                        child: _buildMetricItem(
                          label: 'Paid',
                          value: '₹${totalFeePaid.toStringAsFixed(0)}',
                          color: const Color(0xFF16A34A),
                        ),
                      ),
                      Expanded(
                        child: _buildMetricItem(
                          label: 'Dues',
                          value: '₹${totalFeeDue.toStringAsFixed(0)}',
                          color: totalFeeDue > 0 ? AppColors.error : const Color(0xFF16A34A),
                        ),
                      ),
                      Expanded(
                        child: _buildMetricItem(
                          label: 'Rate',
                          value: '${collectionRate.toStringAsFixed(0)}%',
                          color: AppColors.accent,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: LinearProgressIndicator(
                      value: (collectionRate / 100.0).clamp(0.0, 1.0),
                      backgroundColor: isDark ? AppColors.darkBorder : const Color(0xFFE2E8F0),
                      color: collectionRate >= 75 ? const Color(0xFF16A34A) : Colors.orange,
                      minHeight: 6,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text('Efficiency', style: TextStyle(fontSize: 11, color: textSecondary), overflow: TextOverflow.ellipsis),
                      ),
                      Text('${collectionRate.toStringAsFixed(1)}% collected', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: textPrimary)),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

          // Section 3: Capacity & Operations Card
          Card(
            color: cardColor,
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(color: borderColor),
            ),
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: AppColors.accent.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Icon(Icons.people_outline, color: AppColors.accent, size: 18),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Classroom Capacity Utilization',
                          style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: textPrimary),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: _buildMetricItem(
                          label: 'Enrolled Students',
                          value: '$totalStudents',
                          color: textPrimary,
                        ),
                      ),
                      Expanded(
                        child: _buildMetricItem(
                          label: 'Total Capacity',
                          value: '$totalCapacity',
                          color: textSecondary,
                        ),
                      ),
                      Expanded(
                        child: _buildMetricItem(
                          label: 'Seat Utilization',
                          value: '${capacityRate.toStringAsFixed(0)}%',
                          color: AppColors.accent,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: LinearProgressIndicator(
                      value: (capacityRate / 100.0).clamp(0.0, 1.0),
                      backgroundColor: isDark ? AppColors.darkBorder : const Color(0xFFE2E8F0),
                      color: AppColors.accent,
                      minHeight: 6,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text('Campus Capacity', style: TextStyle(fontSize: 11, color: textSecondary), overflow: TextOverflow.ellipsis),
                      ),
                      Text('$totalStudents / $totalCapacity seats', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: textPrimary)),
                    ],
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 16),

          // Paid Months Breakdown & Monthly Payment Details Card
          Builder(
            builder: (context) {
              final successfulPayments = feePayments
                  .where((p) => p.status == FeePaymentStatus.success)
                  .toList()
                ..sort((a, b) => b.paymentDate.compareTo(a.paymentDate));
              final monthSet = <String>{
                FeePaymentMonths.toYearMonth(DateTime.now()),
              };
              for (final p in successfulPayments) {
                monthSet.addAll(FeePaymentMonths.extractMonths(p));
              }
              final monthOptions = ['All', ...(monthSet.toList()..sort((a, b) => b.compareTo(a)))];
              final selectedMonth = monthOptions.contains(_selectedPaymentMonth)
                  ? _selectedPaymentMonth
                  : 'All';

              final matchingPayments = selectedMonth == 'All'
                  ? successfulPayments
                  : successfulPayments
                      .where((p) => FeePaymentMonths.extractMonths(p).contains(selectedMonth))
                      .toList();

              final studentById = {for (final s in activeStudents) s.id: s};

              final studentsForBreakdown = selectedMonth == 'All'
                  ? activeStudents
                  : activeStudents.where((s) {
                      return FeePaymentMonths.paidMonthsForStudent(s.id, feePayments)
                          .contains(selectedMonth);
                    }).toList();

              final selectedMonthTotal = matchingPayments.fold<double>(
                0.0,
                (sum, p) => sum + p.amount,
              );

              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Card(
                    elevation: 0,
                    color: isDark ? AppColors.darkSurface : Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                      side: BorderSide(color: borderColor),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(Icons.calendar_month_outlined, size: 18, color: AppColors.accent),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'Paid Months Breakdown',
                                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: textPrimary),
                                ),
                              ),
                              DropdownButton<String>(
                                value: selectedMonth,
                                underline: const SizedBox.shrink(),
                                isDense: true,
                                items: monthOptions.map((m) {
                                  return DropdownMenuItem<String>(
                                    value: m,
                                    child: Text(
                                      m == 'All'
                                          ? 'All Months'
                                          : FeePaymentMonths.formatMonthLabel(m),
                                      style: TextStyle(fontSize: 12, color: textPrimary),
                                    ),
                                  );
                                }).toList(),
                                onChanged: (val) {
                                  if (val != null) {
                                    setState(() => _selectedPaymentMonth = val);
                                  }
                                },
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          if (studentsForBreakdown.isEmpty)
                            Text(
                              selectedMonth == 'All'
                                  ? 'No active students.'
                                  : 'No students have paid for ${FeePaymentMonths.formatMonthLabel(selectedMonth)}.',
                              style: TextStyle(fontSize: 12, color: textSecondary),
                            )
                          else
                            ...studentsForBreakdown.take(25).map((s) {
                              final allPaidMonths = FeePaymentMonths.paidMonthsForStudent(s.id, feePayments);
                              final displayMonths = selectedMonth == 'All'
                                  ? allPaidMonths
                                  : allPaidMonths
                                      .where((m) => m == selectedMonth)
                                      .toList();
                              final acct = FeeAccounting.calculate(
                                student: s,
                                feeStructure: FeeAccounting.resolveFeeStructure(s, feeStructures),
                                payments: feePayments,
                              );
                              final studentTotal = acct.totalPayable > 0
                                  ? acct.totalPayable
                                  : (acct.totalReceived + acct.outstanding);
                              final monthsLabel = displayMonths.isEmpty
                                  ? 'No months paid yet'
                                  : displayMonths.map(FeePaymentMonths.formatMonthLabel).join(', ');
                              return Padding(
                                padding: const EdgeInsets.only(bottom: 10),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            '${s.name} (${s.batch})',
                                            style: TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w600,
                                              color: textPrimary,
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            monthsLabel,
                                            style: TextStyle(
                                              fontSize: 11,
                                              color: displayMonths.isEmpty ? textSecondary : const Color(0xFF0D9488),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Column(
                                      crossAxisAlignment: CrossAxisAlignment.end,
                                      children: [
                                        Text(
                                          'Total ₹${studentTotal.toInt()}',
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w600,
                                            color: textPrimary,
                                          ),
                                        ),
                                        Text(
                                          'Paid ₹${acct.totalReceived.toInt()}',
                                          style: const TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w600,
                                            color: Color(0xFF16A34A),
                                          ),
                                        ),
                                        Text(
                                          'Due ₹${acct.outstanding.toInt()}',
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w600,
                                            color: acct.outstanding > 0 ? AppColors.error : textSecondary,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              );
                            }),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Card(
                    elevation: 0,
                    color: isDark ? AppColors.darkSurface : Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                      side: BorderSide(color: borderColor),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(Icons.receipt_long_outlined, size: 18, color: AppColors.accent),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  selectedMonth == 'All'
                                      ? 'Monthly Payment Details'
                                      : 'Monthly Payment Details (${FeePaymentMonths.formatMonthLabel(selectedMonth)})',
                                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: textPrimary),
                                ),
                              ),
                              Text(
                                '₹${selectedMonthTotal.toInt()}',
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF16A34A),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          if (matchingPayments.isEmpty)
                            Text(
                              selectedMonth == 'All'
                                  ? 'No fee payments recorded yet.'
                                  : 'No payments recorded for ${FeePaymentMonths.formatMonthLabel(selectedMonth)}.',
                              style: TextStyle(fontSize: 12, color: textSecondary),
                            )
                          else
                            ...matchingPayments.take(25).map((p) {
                              final stu = studentById[p.studentId];
                              final stuLabel = stu != null
                                  ? '${stu.name} (${stu.batch})'
                                  : 'Student ${p.studentId}';
                              final months = FeePaymentMonths.extractMonths(p)
                                  .map(FeePaymentMonths.formatMonthLabel)
                                  .join(', ');
                              return Padding(
                                padding: const EdgeInsets.only(bottom: 10),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            stuLabel,
                                            style: TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w600,
                                              color: textPrimary,
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            '${DateFormat("dd MMM yyyy").format(p.paymentDate)} • ${p.paymentMethod} • Paid Months: $months',
                                            style: TextStyle(fontSize: 11, color: textSecondary),
                                          ),
                                          if (p.receiptNo.isNotEmpty)
                                            Text(
                                              'Receipt: ${p.receiptNo}',
                                              style: TextStyle(fontSize: 10, color: textSecondary),
                                            ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      '₹${p.amount.toInt()}',
                                      style: const TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                        color: Color(0xFF16A34A),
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
        ],
      ),
    );
  }

  // --- TAB 2: BATCH ANALYSIS ---
  Widget _buildBatchesTab({
    required bool isDark,
    required Color borderColor,
    required Color textPrimary,
    required Color textSecondary,
    required List<BatchModel> batches,
    required List<StudentModel> students,
  }) {
    if (batches.isEmpty) {
      return const EmptyView(
        title: 'No Batches Created',
        subtitle: 'Batch performance analysis will appear once batches are established.',
        icon: Icons.menu_book_outlined,
      );
    }

    final cardColor = isDark ? AppColors.darkSurface : Colors.white;

    return ListView.separated(
      padding: EdgeInsets.fromLTRB(
        16,
        16,
        16,
        24 + MediaQuery.paddingOf(context).bottom,
      ),
      itemCount: batches.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final b = batches[index];
        final enrolledStudents = students.where((s) => s.isActive && s.batch == b.name).toList();
        final batchCount = enrolledStudents.length;
        final batchDue = enrolledStudents.fold<double>(0.0, (acc, s) => acc + s.feeDue);
        final batchAvgAtt = batchCount > 0
            ? enrolledStudents.fold<double>(0.0, (acc, s) => acc + s.attendancePct) / batchCount
            : 100.0;
        final capacityFraction = b.capacity > 0 ? (batchCount / b.capacity).clamp(0.0, 1.0) : 0.0;

        return Card(
          color: cardColor,
          elevation: 0,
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
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            b.name,
                            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: textPrimary),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${b.subject} • ${b.teacher.isNotEmpty ? b.teacher : 'Unassigned'} • ${b.time}',
                            style: TextStyle(fontSize: 12, color: textSecondary),
                          ),
                        ],
                      ),
                    ),
                    Text(
                      '$batchCount / ${b.capacity}',
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: AppColors.accent),
                    ),
                  ],
                ),
                const SizedBox(height: 10),

                // Capacity Progress Bar
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: capacityFraction,
                    backgroundColor: borderColor,
                    color: AppColors.accent,
                    minHeight: 6,
                  ),
                ),
                const SizedBox(height: 12),

                // Operational stats row
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Avg Attendance: ${batchAvgAtt.toStringAsFixed(1)}%',
                      style: TextStyle(fontSize: 12, color: textSecondary),
                    ),
                    Text(
                      'Pending Dues: ₹${batchDue.toStringAsFixed(0)}',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: batchDue > 0 ? AppColors.error : Colors.green,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  // --- TAB 3: EXPORT & PDF ENGINE ---
  Widget _buildExportTab({
    required bool isDark,
    required Color borderColor,
    required Color textPrimary,
    required Color textSecondary,
    required String instituteName,
    required int totalStudents,
    required int totalBatches,
    required double totalFeePaid,
    required double totalFeeDue,
    required double avgAttendance,
    required List<BatchModel> batches,
    required List<StudentModel> students,
  }) {
    final cardColor = isDark ? AppColors.darkSurface : Colors.white;

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        16,
        16,
        16,
        24 + MediaQuery.paddingOf(context).bottom,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 1. Executive Summary PDF Card
          Card(
            color: cardColor,
            elevation: 0,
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
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: AppColors.accent.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Icon(Icons.picture_as_pdf, color: AppColors.accent, size: 20),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Institute Summary PDF',
                              style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: textPrimary),
                            ),
                            Text(
                              'Official executive report covering enrollment, attendance, and finances.',
                              style: TextStyle(fontSize: 12, color: textSecondary),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  AppGradientButton(
                    expand: true,
                    borderRadius: 10,
                    minimumSize: const Size.fromHeight(44),
                    onPressed: _isExporting
                        ? null
                        : () => _exportInstitutePdf(
                              instituteName: instituteName,
                              totalStudents: totalStudents,
                              totalBatches: totalBatches,
                              totalFeeCollected: totalFeePaid,
                              totalFeeDue: totalFeeDue,
                              averageAttendancePct: avgAttendance,
                              batches: batches,
                            ),
                    icon: const Icon(Icons.share, size: 18),
                    child: const Text('Export & Share PDF'),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),

          // 2. Student Progress Parent Report PDF Card
          Card(
            color: cardColor,
            elevation: 0,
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
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: Colors.green.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Icon(Icons.school, color: Colors.green, size: 20),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Student Academic Progress Report',
                              style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: textPrimary),
                            ),
                            Text(
                              'Generate student progress card for parent-teacher conferences.',
                              style: TextStyle(fontSize: 12, color: textSecondary),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),

                  // Student Selector Dropdown
                  DropdownButtonFormField<StudentModel>(
                    initialValue: _selectedStudentForReport != null && students.any((s) => s.id == _selectedStudentForReport!.id)
                        ? students.firstWhere((s) => s.id == _selectedStudentForReport!.id)
                        : (students.isNotEmpty ? students.first : null),
                    decoration: const InputDecoration(
                      labelText: 'Select Student',
                      prefixIcon: Icon(Icons.person_outline, size: 20),
                    ),
                    items: students.map((s) {
                      return DropdownMenuItem(
                        value: s,
                        child: Text('${s.name} (${s.batch})', style: TextStyle(color: textPrimary)),
                      );
                    }).toList(),
                    onChanged: (val) => setState(() => _selectedStudentForReport = val),
                  ),
                  const SizedBox(height: 12),

                  OutlinedButton.icon(
                    onPressed: _isExporting || students.isEmpty
                        ? null
                        : () {
                            if (_selectedStudentForReport == null && students.isNotEmpty) {
                              _selectedStudentForReport = students.first;
                            }
                            _exportParentPdf(instituteName);
                          },
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(42),
                    ),
                    icon: const Icon(Icons.print_outlined, size: 18),
                    label: const Text('Generate Student PDF'),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),

          // 3. CSV Data Export
          Card(
            color: cardColor,
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(color: borderColor),
            ),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Spreadsheet CSV Export',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: textPrimary),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Export raw structured data for external accounting and record keeping.',
                    style: TextStyle(fontSize: 12, color: textSecondary),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () {
                            final rows = students.map((s) => '${s.rollNo},"${s.name}","${s.batch}",${s.attendancePct},${s.feePaid},${s.feeDue}');
                            final csv = ['RollNo,Name,Batch,AttendancePct,FeePaid,FeeDue', ...rows].join('\n');
                            _exportCsv(title: 'Students Attendance Export', csvContent: csv);
                          },
                          icon: const Icon(Icons.table_chart_outlined, size: 16),
                          label: const Text('Roster CSV'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () {
                            final duesOnly = students.where((s) => s.feeDue > 0);
                            final rows = duesOnly.map((s) => '${s.rollNo},"${s.name}","${s.batch}","${s.parentName}",${s.parentPhone},${s.feeDue}');
                            final csv = ['RollNo,Name,Batch,ParentName,ParentPhone,FeeDue', ...rows].join('\n');
                            _exportCsv(title: 'Outstanding Dues Ledger CSV', csvContent: csv);
                          },
                          icon: const Icon(Icons.receipt_long_outlined, size: 16),
                          label: const Text('Dues Ledger CSV'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMetricItem({
    required String label,
    required String value,
    required Color color,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.bold,
              color: color,
              letterSpacing: -0.2,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            label,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 12,
              color: Colors.grey,
              height: 1.25,
            ),
          ),
        ],
      ),
    );
  }
}
