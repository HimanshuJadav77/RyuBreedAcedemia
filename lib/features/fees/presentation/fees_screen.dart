import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../providers/app_providers.dart';
import '../../../providers/app_state_provider.dart';
import '../../../state/app_state.dart';
import '../../../theme/app_theme.dart';
import '../../../core/ui/empty_view.dart';
import '../../../core/ui/loading_view.dart';
import '../../../core/ui/error_view.dart';
import '../../../core/ui/gradient_button.dart';
import '../../../services/pdf_service.dart';
import 'payment_collection_sheet.dart';
import '../../../core/fees/fee_accounting.dart';
import '../../../core/subscription/subscription_provider.dart';
import '../../../core/subscription/subscription_feature_guard.dart';
import '../../../core/subscription/subscription_guard_modal.dart';
import '../../../core/subscription/subscription_model.dart';

/// Clean Material 3 Fees Management Screen.
/// Inspired by Google Classroom simplicity: Outstanding dues list, payment ledger, and instant PDF receipts.
class FeesScreen extends ConsumerStatefulWidget {
  const FeesScreen({super.key});

  @override
  ConsumerState<FeesScreen> createState() => _FeesScreenState();
}

class _FeesScreenState extends ConsumerState<FeesScreen> with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  final TextEditingController _duesSearchController = TextEditingController();
  final TextEditingController _historySearchController = TextEditingController();
  bool _onlyWithDuesFilter = true;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    _duesSearchController.dispose();
    _historySearchController.dispose();
    super.dispose();
  }

  void _shareReceipt(FeePaymentModel payment, StudentModel? student) {
    final sub = ref.read(subscriptionProvider);
    if (!sub.canAccess(FeatureKey.pdfReceipts)) {
      SubscriptionGuardModal.show(
        context,
        FeatureKey.pdfReceipts,
        customMessage: 'Custom PDF receipt generation is not enabled on your current plan.',
      );
      return;
    }
    final appState = ref.read(appStateProvider);
    final mockOrRealStudent = student ?? StudentModel(
      id: payment.studentId,
      studentId: payment.studentId,
      name: payment.studentName,
      batch: payment.batch,
      rollNo: '-',
      phone: '',
      parentName: '',
      parentPhone: '',
      attendancePct: 100.0,
      feeDue: 0.0,
      feePaid: payment.amount,
      status: 'Active',
      admissionDate: payment.paymentDate,
      attendanceToday: 'Present',
      avatarUrl: '👨‍🎓',
      recentRank: '-',
    );

    PdfService.instance.printOrShareReceipt(
      instituteName: appState.instituteName.isNotEmpty ? appState.instituteName : 'RyuBreed Academia',
      receiptNo: payment.receiptNo,
      student: mockOrRealStudent,
      amountPaidNow: payment.amount,
      paymentMode: payment.paymentMethod,
    );
  }

  void _openCollectPayment(BuildContext context, StudentModel s) {
    SubscriptionFeatureGuard.protectScreen(
      context,
      ref,
      AppScreenKey.fees,
      () => PaymentCollectionSheet.show(context, preselectedStudent: s),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surfaceColor = isDark ? AppColors.darkSurface : AppColors.lightSurfaceElevated;
    final borderColor = isDark ? AppColors.darkBorder : AppColors.lightBorder;
    final textPrimary = isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary;
    final textSecondary = isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary;

    final studentsAsync = ref.watch(studentsProvider);
    final paymentsAsync = ref.watch(feePaymentsProvider);
    final structuresAsync = ref.watch(feeStructuresProvider);
    final feeStructures = structuresAsync.valueOrNull ?? const <FeeStructureModel>[];
    final feePayments = paymentsAsync.valueOrNull ?? const <FeePaymentModel>[];

    final summariesByStudentId = <String, FeeAccountSummary>{};
    if (studentsAsync.hasValue) {
      for (final s in studentsAsync.value!) {
        summariesByStudentId[s.id] = FeeAccounting.calculate(
          student: s,
          feeStructure: FeeAccounting.resolveFeeStructure(s, feeStructures),
          payments: feePayments,
        );
      }
    }

    return Scaffold(
      backgroundColor: isDark ? AppColors.darkBg : AppColors.lightBg,
      body: Column(
        children: [
          // Top Financial Overview Card
          Container(
                    color: surfaceColor,
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                    child: Column(
                      children: [
                        // Row 1: 3 Financial Metrics
                        Row(
                          children: [
                            _buildOverviewMetric(
                              label: 'Total Collected',
                              amount: studentsAsync.maybeWhen(
                                data: (students) => students.fold<double>(
                                  0.0,
                                  (sum, s) => sum + (summariesByStudentId[s.id]?.totalReceived ?? s.feePaid),
                                ),
                                orElse: () => 0.0,
                              ),
                              color: const Color(0xFF16A34A),
                              isDark: isDark,
                            ),
                            const SizedBox(width: 8),
                            _buildOverviewMetric(
                              label: 'Outstanding Dues',
                              amount: studentsAsync.maybeWhen(
                                data: (students) => students.fold<double>(
                                  0.0,
                                  (sum, s) => sum + (summariesByStudentId[s.id]?.outstanding ?? s.feeDue),
                                ),
                                orElse: () => 0.0,
                              ),
                              color: AppColors.warning,
                              isDark: isDark,
                            ),
                            const SizedBox(width: 8),
                            _buildOverviewCount(
                              label: 'Students Due',
                              count: studentsAsync.maybeWhen(
                                data: (students) => students
                                    .where((s) => (summariesByStudentId[s.id]?.outstandingPaise ?? 0) > 0)
                                    .length,
                                orElse: () => 0,
                              ),
                              color: AppColors.accent,
                              isDark: isDark,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),

                  Divider(height: 1, thickness: 1, color: borderColor),

                  // Material 3 Tabs Bar
                  Container(
                    color: surfaceColor,
                    child: TabBar(
                      controller: _tabController,
                      indicatorColor: AppColors.accent,
                      labelColor: AppColors.accent,
                      unselectedLabelColor: textSecondary,
                      labelStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                      unselectedLabelStyle: const TextStyle(fontWeight: FontWeight.w500, fontSize: 13),
                      tabs: const [
                        Tab(
                          icon: Icon(Icons.pending_actions_outlined, size: 18),
                          text: 'Outstanding Dues',
                        ),
                        Tab(
                          icon: Icon(Icons.receipt_long_outlined, size: 18),
                          text: 'Payment History',
                        ),
                      ],
                    ),
                  ),
          Expanded(
            child: TabBarView(
              controller: _tabController,
              children: [
                // Tab 1: Outstanding Dues List
                _buildDuesTab(
                  studentsAsync: studentsAsync,
                  surfaceColor: surfaceColor,
                  borderColor: borderColor,
                  textPrimary: textPrimary,
                  textSecondary: textSecondary,
                  isDark: isDark,
                ),

                // Tab 2: Payment History Ledger
                _buildHistoryTab(
                  paymentsAsync: paymentsAsync,
                  studentsAsync: studentsAsync,
                  surfaceColor: surfaceColor,
                  borderColor: borderColor,
                  textPrimary: textPrimary,
                  textSecondary: textSecondary,
                  isDark: isDark,
                ),
              ],
            ),
          ),
        ],
      ),
      floatingActionButton: AppGradientFab(
        heroTag: null,
        onPressed: () => SubscriptionFeatureGuard.protectScreen(
          context,
          ref,
          AppScreenKey.fees,
          () => PaymentCollectionSheet.show(context),
        ),
        icon: const Icon(Icons.add_card_outlined),
        label: const Text('Collect Fee'),
      ),
    );
  }

  Widget _buildDuesTab({
    required AsyncValue<List<StudentModel>> studentsAsync,
    required Color surfaceColor,
    required Color borderColor,
    required Color textPrimary,
    required Color textSecondary,
    required bool isDark,
  }) {
    return studentsAsync.when(
      loading: () => const LoadingView(message: 'Loading student fee records...'),
      error: (err, _) => ErrorView(
        message: 'Failed to load fee dues: $err',
        onRetry: () => ref.refresh(studentsProvider),
      ),
      data: (students) {
        final structures = ref.watch(feeStructuresProvider).valueOrNull ?? const <FeeStructureModel>[];
        final payments = ref.watch(feePaymentsProvider).valueOrNull ?? const <FeePaymentModel>[];
        final query = _duesSearchController.text.trim().toLowerCase();
        final filtered = students.where((s) {
          final summary = FeeAccounting.calculate(
            student: s,
            feeStructure: FeeAccounting.resolveFeeStructure(s, structures),
            payments: payments,
          );
          if (_onlyWithDuesFilter && summary.outstandingPaise <= 0) return false;
          if (query.isEmpty) return true;
          return s.name.toLowerCase().contains(query) ||
              s.rollNo.toLowerCase().contains(query) ||
              s.batch.toLowerCase().contains(query);
        }).toList();

        return Column(
          children: [
            // Search Bar & Filter Strip
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _duesSearchController,
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(
                        hintText: 'Search student, roll, batch...',
                        hintStyle: TextStyle(fontSize: 13, color: textSecondary),
                        prefixIcon: const Icon(Icons.search, size: 20, color: AppColors.accent),
                        suffixIcon: _duesSearchController.text.isNotEmpty
                            ? IconButton(
                                icon: const Icon(Icons.clear, size: 18),
                                onPressed: () {
                                  _duesSearchController.clear();
                                  setState(() {});
                                },
                              )
                            : null,
                        filled: true,
                        fillColor: isDark ? AppColors.darkSurface : AppColors.lightSurface,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: BorderSide(color: borderColor),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilterChip(
                    selected: _onlyWithDuesFilter,
                    label: const Text('Dues Only'),
                    labelStyle: TextStyle(
                      fontSize: 11,
                      fontWeight: _onlyWithDuesFilter ? FontWeight.w700 : FontWeight.w500,
                      color: _onlyWithDuesFilter ? AppColors.accent : textSecondary,
                    ),
                    selectedColor: AppColors.accent.withValues(alpha: 0.15),
                    checkmarkColor: AppColors.accent,
                    onSelected: (val) {
                      setState(() => _onlyWithDuesFilter = val);
                    },
                  ),
                ],
              ),
            ),

            // Students Dues List
            Expanded(
              child: filtered.isEmpty
                  ? Center(
                      child: EmptyView(
                        icon: Icons.check_circle_outline,
                        title: _onlyWithDuesFilter ? 'No Outstanding Dues' : 'No Matching Students',
                        subtitle: _onlyWithDuesFilter
                            ? 'All students in this filter have cleared their fee balances.'
                            : 'No students found matching "$query".',
                        actionLabel: _onlyWithDuesFilter ? 'View All Students' : null,
                        onAction: _onlyWithDuesFilter
                            ? () => setState(() => _onlyWithDuesFilter = false)
                            : null,
                      ),
                    )
                  : ListView.separated(
                      padding: EdgeInsets.fromLTRB(
                        16,
                        8,
                        16,
                        24 + MediaQuery.paddingOf(context).bottom,
                      ),
                      itemCount: filtered.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (context, index) {
                        final s = filtered[index];
                        final summary = FeeAccounting.calculate(
                          student: s,
                          feeStructure: FeeAccounting.resolveFeeStructure(s, structures),
                          payments: payments,
                        );
                        final badgeColor = switch (summary.status) {
                          FeeAccountStatus.paidInFull => const Color(0xFF16A34A),
                          FeeAccountStatus.advancePaid => const Color(0xFF0D9488),
                          FeeAccountStatus.partiallyPaid => AppColors.warning,
                          FeeAccountStatus.unpaid => AppColors.error,
                          FeeAccountStatus.unconfigured => textSecondary,
                        };
                        final badgeText = switch (summary.status) {
                          FeeAccountStatus.paidInFull => 'Paid in Full',
                          FeeAccountStatus.advancePaid =>
                            'Advance: ₹${summary.advanceCredit.toInt()} (${summary.advancePaidMonths}m)',
                          FeeAccountStatus.partiallyPaid =>
                            'Due: ₹${summary.outstanding.toInt()} (${summary.fullyPaidMonths}/${summary.totalPayableMonths}m)',
                          FeeAccountStatus.unpaid => 'Unpaid: ₹${summary.outstanding.toInt()}',
                          FeeAccountStatus.unconfigured => 'No Fee Set',
                        };
                        final initials = s.name.isNotEmpty
                            ? s.name.trim().split(' ').map((p) => p.isNotEmpty ? p[0] : '').take(2).join().toUpperCase()
                            : 'S';

                        return Card(
                          color: surfaceColor,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                            side: BorderSide(color: borderColor),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Row(
                              children: [
                                CircleAvatar(
                                  radius: 20,
                                  backgroundColor: isDark ? const Color(0xFF1E293B) : const Color(0xFFEFF6FF),
                                  child: Text(
                                    initials,
                                    style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.accent,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        s.name,
                                        style: TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w600,
                                          color: textPrimary,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        'Roll #${s.rollNo} • ${s.batch}',
                                        style: TextStyle(fontSize: 11, color: textSecondary),
                                      ),
                                      const SizedBox(height: 4),
                                      Row(
                                        children: [
                                          Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                            decoration: BoxDecoration(
                                              color: badgeColor.withValues(alpha: 0.12),
                                              borderRadius: BorderRadius.circular(4),
                                            ),
                                            child: Text(
                                              badgeText,
                                              style: TextStyle(
                                                fontSize: 11,
                                                fontWeight: FontWeight.w700,
                                                color: badgeColor,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          Text(
                                            'Paid: ₹${summary.totalReceived.toInt()}',
                                            style: TextStyle(fontSize: 11, color: textSecondary),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                                OutlinedButton(
                                  onPressed: () => _openCollectPayment(context, s),
                                  style: OutlinedButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                  ),
                                  child: const Text('Collect'),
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
  }

  Widget _buildHistoryTab({
    required AsyncValue<List<FeePaymentModel>> paymentsAsync,
    required AsyncValue<List<StudentModel>> studentsAsync,
    required Color surfaceColor,
    required Color borderColor,
    required Color textPrimary,
    required Color textSecondary,
    required bool isDark,
  }) {
    return paymentsAsync.when(
      loading: () => const LoadingView(message: 'Loading transaction ledger...'),
      error: (err, _) => ErrorView(
        message: 'Failed to load payments: $err',
        onRetry: () => ref.refresh(feePaymentsProvider),
      ),
      data: (payments) {
        final query = _historySearchController.text.trim().toLowerCase();
        final filtered = payments.where((p) {
          if (query.isEmpty) return true;
          return p.studentName.toLowerCase().contains(query) ||
              p.receiptNo.toLowerCase().contains(query) ||
              p.batch.toLowerCase().contains(query) ||
              p.paymentMethod.toLowerCase().contains(query);
        }).toList();

        final allStudents = studentsAsync.value ?? [];

        return Column(
          children: [
            // Search Bar
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
              child: TextField(
                controller: _historySearchController,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  hintText: 'Search receipt #, student, method...',
                  hintStyle: TextStyle(fontSize: 13, color: textSecondary),
                  prefixIcon: const Icon(Icons.search, size: 20, color: AppColors.accent),
                  suffixIcon: _historySearchController.text.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.clear, size: 18),
                          onPressed: () {
                            _historySearchController.clear();
                            setState(() {});
                          },
                        )
                      : null,
                  filled: true,
                  fillColor: isDark ? AppColors.darkSurface : AppColors.lightSurface,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide(color: borderColor),
                  ),
                ),
              ),
            ),

            // Payments List
            Expanded(
              child: filtered.isEmpty
                  ? Center(
                      child: EmptyView(
                        icon: Icons.receipt_long_outlined,
                        title: payments.isEmpty ? 'No Payments Recorded' : 'No Matching Payments',
                        subtitle: payments.isEmpty
                            ? 'Collect fees from students to populate the payment ledger.'
                            : 'No payment record matching "$query".',
                      ),
                    )
                  : ListView.separated(
                      padding: EdgeInsets.fromLTRB(
                        16,
                        8,
                        16,
                        24 + MediaQuery.paddingOf(context).bottom,
                      ),
                      itemCount: filtered.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (context, index) {
                        final p = filtered[index];
                        final dateStr = DateFormat('dd MMM yyyy').format(p.paymentDate);

                        StudentModel? matchedStudent;
                        try {
                          matchedStudent = allStudents.firstWhere((s) => s.id == p.studentId);
                        } catch (_) {}

                        return Card(
                          color: surfaceColor,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                            side: BorderSide(color: borderColor),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Row(
                              children: [
                                Container(
                                  width: 40,
                                  height: 40,
                                  decoration: BoxDecoration(
                                    color: isDark ? const Color(0xFF1E293B) : const Color(0xFFEFF6FF),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: const Icon(
                                    Icons.receipt_outlined,
                                    color: AppColors.accent,
                                    size: 20,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        p.studentName,
                                        style: TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w600,
                                          color: textPrimary,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        '${p.receiptNo} • ${p.batch}',
                                        style: TextStyle(fontSize: 11, color: textSecondary),
                                      ),
                                      const SizedBox(height: 3),
                                      Row(
                                        children: [
                                          Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                            decoration: BoxDecoration(
                                              color: AppColors.accent.withValues(alpha: 0.1),
                                              borderRadius: BorderRadius.circular(4),
                                            ),
                                            child: Text(
                                              p.paymentMethod,
                                              style: const TextStyle(
                                                fontSize: 10,
                                                fontWeight: FontWeight.w700,
                                                color: AppColors.accent,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 6),
                                          Text(
                                            dateStr,
                                            style: TextStyle(fontSize: 11, color: textSecondary),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: [
                                    Text(
                                      '₹${p.amount.toInt()}',
                                      style: const TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w700,
                                        color: Color(0xFF16A34A),
                                      ),
                                    ),
                                    IconButton(
                                      icon: const Icon(Icons.share_outlined, size: 18),
                                      tooltip: 'Share Receipt',
                                      padding: EdgeInsets.zero,
                                      constraints: const BoxConstraints(),
                                      onPressed: () => _shareReceipt(p, matchedStudent),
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
  }

  Widget _buildOverviewMetric({
    required String label,
    required double amount,
    required Color color,
    required bool isDark,
  }) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 10),
        decoration: BoxDecoration(
          color: color.withValues(alpha: isDark ? 0.2 : 0.1),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '₹${amount.toInt()}',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: color,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 2),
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

  Widget _buildOverviewCount({
    required String label,
    required int count,
    required Color color,
    required bool isDark,
  }) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 10),
        decoration: BoxDecoration(
          color: color.withValues(alpha: isDark ? 0.2 : 0.1),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '$count',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: color,
              ),
            ),
            const SizedBox(height: 2),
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
}
