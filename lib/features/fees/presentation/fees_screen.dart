import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../providers/app_providers.dart';
import '../../../providers/app_state_provider.dart';
import '../../../state/app_state.dart';
import '../../../theme/app_theme.dart';
import '../../../core/ui/empty_view.dart';
import '../../../core/ui/loading_view.dart';
import '../../../core/ui/error_view.dart';
import '../../../core/ui/gradient_button.dart';
import '../../../core/ui/app_pickers.dart';
import 'payment_collection_sheet.dart';
import '../../../core/fees/fee_accounting.dart';
import '../../../core/subscription/subscription_feature_guard.dart';
import '../../../core/subscription/subscription_model.dart';

/// Clean Material 3 Fees Management Screen.
/// Compact batch-filtered student list with payment history on dedicated action.
class FeesScreen extends ConsumerStatefulWidget {
  const FeesScreen({super.key});

  @override
  ConsumerState<FeesScreen> createState() => _FeesScreenState();
}

class _FeesScreenState extends ConsumerState<FeesScreen> {
  final TextEditingController _searchController = TextEditingController();
  String _selectedBatchFilter = 'All';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _openCollectPayment(BuildContext context, StudentModel s) {
    SubscriptionFeatureGuard.protectScreen(
      context,
      ref,
      AppScreenKey.fees,
      () => PaymentCollectionSheet.show(context, preselectedStudent: s),
    );
  }

  Future<void> _openPaymentHistory(BuildContext context) async {
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      constraints: const BoxConstraints(maxWidth: 640),
      builder: (ctx) => _PaymentHistorySheet(
        onClose: () {},
      ),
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
          // Compact Financial Overview Card
          Container(
            color: surfaceColor,
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
            child: Row(
              children: [
                _buildCompactMetric(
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
                const SizedBox(width: 6),
                _buildCompactMetric(
                  label: 'Outstanding',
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
                const SizedBox(width: 6),
                _buildCompactMetric(
                  label: 'Students Due',
                  amount: studentsAsync.maybeWhen(
                    data: (students) => students
                        .where((s) => (summariesByStudentId[s.id]?.outstandingPaise ?? 0) > 0)
                        .length.toDouble(),
                    orElse: () => 0.0,
                  ),
                  color: AppColors.accent,
                  isDark: isDark,
                  isCount: true,
                ),
              ],
            ),
          ),

          Divider(height: 1, thickness: 1, color: borderColor),

          // Batch Filter + Search Bar
          Container(
            color: surfaceColor,
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
            child: Row(
              children: [
                // Batch Filter Dropdown
                Expanded(
                  flex: 2,
                  child: DropdownButtonFormField<String>(
                    initialValue: _selectedBatchFilter,
                    isExpanded: true,
                    decoration: InputDecoration(
                      labelText: 'Batch',
                      hintText: 'All Batches',
                      prefixIcon: const Icon(Icons.filter_list_outlined, size: 18),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                      isDense: true,
                    ),
                    items: [
                      const DropdownMenuItem(value: 'All', child: Text('All Batches')),
                      ..._getBatchNames(studentsAsync).map((b) => DropdownMenuItem(
                        value: b,
                        child: Text(b),
                      )),
                    ],
                    onChanged: (val) {
                      if (val != null) setState(() => _selectedBatchFilter = val);
                    },
                  ),
                ),
                const SizedBox(width: 8),
                // Search Field
                Expanded(
                  flex: 3,
                  child: TextField(
                    controller: _searchController,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      hintText: 'Search name, roll, batch...',
                      hintStyle: TextStyle(fontSize: 13, color: textSecondary),
                      prefixIcon: const Icon(Icons.search, size: 18, color: AppColors.accent),
                      suffixIcon: _searchController.text.isNotEmpty
                          ? IconButton(
                              icon: const Icon(Icons.clear, size: 16),
                              onPressed: () {
                                _searchController.clear();
                                setState(() {});
                              },
                            )
                          : null,
                      filled: true,
                      fillColor: isDark ? AppColors.darkSurface : AppColors.lightSurface,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                        borderSide: BorderSide(color: borderColor),
                      ),
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                // Payment History Button
                IconButton(
                  icon: const Icon(Icons.receipt_long_outlined, size: 20, color: AppColors.accent),
                  tooltip: 'Payment History',
                  onPressed: () => _openPaymentHistory(context),
                ),
              ],
            ),
          ),

          // Students Dues List
          Expanded(
            child: studentsAsync.when(
              loading: () => const LoadingView(message: 'Loading fee records...'),
              error: (err, _) => ErrorView(
                message: 'Failed to load fee dues: $err',
                onRetry: () => ref.refresh(studentsProvider),
              ),
              data: (students) {
                final structures = ref.watch(feeStructuresProvider).valueOrNull ?? const <FeeStructureModel>[];
                final payments = ref.watch(feePaymentsProvider).valueOrNull ?? const <FeePaymentModel>[];
                final query = _searchController.text.trim().toLowerCase();
                final filtered = students.where((s) {
                  final matchesBatch = _selectedBatchFilter == 'All' || s.batch == _selectedBatchFilter;
                  if (!matchesBatch) return false;
                  if (query.isEmpty) return true;
                  return s.name.toLowerCase().contains(query) ||
                      s.rollNo.toLowerCase().contains(query) ||
                      s.batch.toLowerCase().contains(query);
                }).toList();

                return filtered.isEmpty
                    ? Center(
                        child: EmptyView(
                          icon: Icons.check_circle_outline,
                          title: 'No Matching Students',
                          subtitle: 'All students in this filter have cleared their fee balances.',
                        ),
                      )
                    : ListView.separated(
                        padding: EdgeInsets.fromLTRB(
                          16,
                          10,
                          16,
                          24 + MediaQuery.paddingOf(context).bottom,
                        ),
                        itemCount: filtered.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 6),
                        itemBuilder: (context, index) {
                          final s = filtered[index];
                          final summary = FeeAccounting.calculate(
                            student: s,
                            feeStructure: FeeAccounting.resolveFeeStructure(s, structures),
                            payments: payments,
                          );
                          final badgeColor = _statusColor(summary.status, isDark);
                          final badgeText = _statusLabel(summary.status);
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
                              padding: const EdgeInsets.all(10),
                              child: Row(
                                children: [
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
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          s.name,
                                          style: TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w600,
                                            color: textPrimary,
                                          ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                        const SizedBox(height: 1),
                                        Text(
                                          'Roll #${s.rollNo} • ${s.batch}',
                                          style: TextStyle(fontSize: 10, color: textSecondary),
                                        ),
                                        const SizedBox(height: 3),
                                        Row(
                                          children: [
                                            Container(
                                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                                              decoration: BoxDecoration(
                                                color: badgeColor.withValues(alpha: 0.12),
                                                borderRadius: BorderRadius.circular(4),
                                              ),
                                              child: Text(
                                                badgeText,
                                                style: TextStyle(
                                                  fontSize: 10,
                                                  fontWeight: FontWeight.w700,
                                                  color: badgeColor,
                                                ),
                                              ),
                                            ),
                                            const SizedBox(width: 8),
                                            Text(
                                              'Paid: ₹${summary.totalReceived.toInt()}',
                                              style: TextStyle(fontSize: 10, color: textSecondary),
                                            ),
                                            const SizedBox(width: 8),
                                            if (summary.outstanding > 0)
                                              Text(
                                                'Due: ₹${summary.outstanding.toInt()}',
                                                style: TextStyle(
                                                  fontSize: 10,
                                                  fontWeight: FontWeight.w600,
                                                  color: AppColors.warning,
                                                ),
                                              ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                  OutlinedButton(
                                    onPressed: () => _openCollectPayment(context, s),
                                    style: OutlinedButton.styleFrom(
                                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                      minimumSize: const Size(0, 32),
                                    ),
                                    child: const Text('Collect', style: TextStyle(fontSize: 12)),
                                  ),
                                ],
                              ),
                            )
                          );
                        },
                      );
              },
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

  List<String> _getBatchNames(AsyncValue<List<StudentModel>> studentsAsync) {
    return (studentsAsync.valueOrNull ?? [])
        .map((s) => s.batch)
        .where((b) => b.isNotEmpty)
        .toSet()
        .toList()
      ..sort();
  }

  Widget _buildCompactMetric({
    required String label,
    required double amount,
    required Color color,
    required bool isDark,
    bool isCount = false,
  }) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 8),
        decoration: BoxDecoration(
          color: color.withValues(alpha: isDark ? 0.18 : 0.08),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              isCount ? amount.toInt().toString() : '₹${amount.toInt()}',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: color,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 1),
            Text(
              label,
              style: TextStyle(
                fontSize: 9,
                fontWeight: FontWeight.w600,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }

  static Color _statusColor(FeeAccountStatus status, bool isDark) {
    switch (status) {
      case FeeAccountStatus.paidInFull:
        return const Color(0xFF16A34A);
      case FeeAccountStatus.advancePaid:
        return const Color(0xFF0D9488);
      case FeeAccountStatus.partiallyPaid:
        return AppColors.warning;
      case FeeAccountStatus.unpaid:
        return AppColors.error;
      case FeeAccountStatus.unconfigured:
        return isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary;
    }
  }

  static String _statusLabel(FeeAccountStatus status) {
    switch (status) {
      case FeeAccountStatus.paidInFull:
        return 'Paid';
      case FeeAccountStatus.advancePaid:
        return 'Advance';
      case FeeAccountStatus.partiallyPaid:
        return 'Partial';
      case FeeAccountStatus.unpaid:
        return 'Unpaid';
      case FeeAccountStatus.unconfigured:
        return 'No Fee';
    }
  }
}

/// Payment History Modal Bottom Sheet
class _PaymentHistorySheet extends ConsumerStatefulWidget {
  final VoidCallback onClose;

  const _PaymentHistorySheet({required this.onClose});

  @override
  ConsumerState<_PaymentHistorySheet> createState() => _PaymentHistorySheetState();
}

class _PaymentHistorySheetState extends ConsumerState<_PaymentHistorySheet> {
  final TextEditingController _searchController = TextEditingController();
  String _selectedFilter = 'All'; // All, This Month, Last Month, Custom
  DateTime? _customStart;
  DateTime? _customEnd;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surfaceColor = isDark ? AppColors.darkSurface : Colors.white;
    final textPrimary = isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary;
    final textSecondary = isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary;
    final borderColor = isDark ? AppColors.darkBorder : AppColors.lightBorder;

    final paymentsAsync = ref.watch(feePaymentsProvider);
    final studentsAsync = ref.watch(studentsProvider);
    final allStudents = studentsAsync.value ?? [];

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
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Drag handle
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

          // Header
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Payment History',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: textPrimary,
                ),
              ),
              IconButton(
                icon: const Icon(Icons.close, size: 20),
                onPressed: () {
                  Navigator.pop(context);
                  widget.onClose();
                },
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Search + Filter Chips
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: _searchController,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  hintText: 'Search receipt, student, method...',
                  hintStyle: TextStyle(fontSize: 13, color: textSecondary),
                  prefixIcon: const Icon(Icons.search, size: 18, color: AppColors.accent),
                  suffixIcon: _searchController.text.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.clear, size: 16),
                          onPressed: () {
                            _searchController.clear();
                            setState(() {});
                          },
                        )
                      : null,
                  filled: true,
                  fillColor: isDark ? AppColors.darkSurface : AppColors.lightSurface,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: BorderSide(color: borderColor),
                  ),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    _buildFilterChip('All', 'All', isDark, textPrimary, textSecondary),
                    const SizedBox(width: 6),
                    _buildFilterChip('This Month', 'This Month', isDark, textPrimary, textSecondary),
                    const SizedBox(width: 6),
                    _buildFilterChip('Last Month', 'Last Month', isDark, textPrimary, textSecondary),
                    const SizedBox(width: 6),
                    _buildFilterChip('Custom Range', 'Custom', isDark, textPrimary, textSecondary),
                  ],
                ),
              ),
              if (_selectedFilter == 'Custom') ...[
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.calendar_today, size: 16),
                        label: Text(
                          _customStart != null
                              ? DateFormat('dd MMM yyyy').format(_customStart!)
                              : 'Start Date',
                          style: TextStyle(fontSize: 12),
                        ),
                        onPressed: () async {
                          final picked = await AppPickers.showAppDatePicker(
                            context: context,
                            initialDate: _customStart ?? DateTime.now(),
                            firstDate: DateTime(2020),
                            lastDate: DateTime.now(),
                          );
                          if (picked != null) setState(() => _customStart = picked);
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.calendar_today, size: 16),
                        label: Text(
                          _customEnd != null
                              ? DateFormat('dd MMM yyyy').format(_customEnd!)
                              : 'End Date',
                          style: TextStyle(fontSize: 12),
                        ),
                        onPressed: () async {
                          final picked = await AppPickers.showAppDatePicker(
                            context: context,
                            initialDate: _customEnd ?? DateTime.now(),
                            firstDate: DateTime(2020),
                            lastDate: DateTime.now(),
                          );
                          if (picked != null) setState(() => _customEnd = picked);
                        },
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
          const SizedBox(height: 16),

          // Payments List
          Flexible(
            child: paymentsAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (err, _) => Center(child: Text('Error: $err')),
              data: (payments) {
                final query = _searchController.text.trim().toLowerCase();
                final now = DateTime.now();
                final thisMonthStart = DateTime(now.year, now.month, 1);
                final lastMonthStart = DateTime(now.year, now.month - 1, 1);
                final lastMonthEnd = DateTime(now.year, now.month, 0, 23, 59, 59);

                final filtered = payments.where((p) {
                  // Search filter
                  if (query.isNotEmpty) {
                    final student = allStudents.firstWhere(
                      (s) => s.id == p.studentId,
                      orElse: () => StudentModel(
                        id: '',
                        studentId: '',
                        name: '',
                        batch: '',
                        rollNo: '',
                        phone: '',
                        parentName: '',
                        parentPhone: '',
                        attendancePct: 0,
                        feeDue: 0,
                        feePaid: 0,
                        status: 'Active',
                        admissionDate: DateTime.now(),
                        attendanceToday: 'Present',
                        avatarUrl: '',
                        recentRank: '-',
                      ),
                    );
                    if (!(p.studentName.toLowerCase().contains(query) ||
                        p.receiptNo.toLowerCase().contains(query) ||
                        p.batch.toLowerCase().contains(query) ||
                        p.paymentMethod.toLowerCase().contains(query) ||
                        student.name.toLowerCase().contains(query))) {
                      return false;
                    }
                  }

                  // Date filter
                  final pDate = p.paymentDate;
                  switch (_selectedFilter) {
                    case 'This Month':
                      return pDate.isAfter(thisMonthStart);
                    case 'Last Month':
                      return pDate.isAfter(lastMonthStart) && pDate.isBefore(lastMonthEnd);
                    case 'Custom':
                      if (_customStart != null && pDate.isBefore(_customStart!)) return false;
                      if (_customEnd != null && pDate.isAfter(_customEnd!.add(const Duration(days: 1)))) return false;
                      return true;
                    default:
                      return true;
                  }
                }).toList()
                  ..sort((a, b) => b.paymentDate.compareTo(a.paymentDate));

                return filtered.isEmpty
                    ? Center(
                        child: EmptyView(
                          icon: Icons.receipt_long_outlined,
                          title: payments.isEmpty ? 'No Payments Recorded' : 'No Matching Payments',
                          subtitle: payments.isEmpty
                              ? 'Collect fees to populate the payment ledger.'
                              : 'No payment records match your filters.',
                        ),
                      )
                    : ListView.separated(
                        padding: EdgeInsets.fromLTRB(
                          0,
                          0,
                          0,
                          24 + MediaQuery.paddingOf(context).bottom,
                        ),
                        shrinkWrap: true,
                        itemCount: filtered.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 6),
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
                              padding: const EdgeInsets.all(10),
                              child: Row(
                                children: [
                                  Container(
                                    width: 36,
                                    height: 36,
                                    decoration: BoxDecoration(
                                      color: isDark ? const Color(0xFF1E293B) : const Color(0xFFEFF6FF),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: const Icon(
                                      Icons.receipt_outlined,
                                      color: AppColors.accent,
                                      size: 18,
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          p.studentName,
                                          style: TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w600,
                                            color: textPrimary,
                                          ),
                                        ),
                                        const SizedBox(height: 1),
                                        Text(
                                          '${p.receiptNo} • ${p.batch}',
                                          style: TextStyle(fontSize: 10, color: textSecondary),
                                        ),
                                        const SizedBox(height: 2),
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
                                                  fontSize: 9,
                                                  fontWeight: FontWeight.w700,
                                                  color: AppColors.accent,
                                                ),
                                              ),
                                            ),
                                            const SizedBox(width: 6),
                                            Text(
                                              dateStr,
                                              style: TextStyle(fontSize: 10, color: textSecondary),
                                            ),
                                            const SizedBox(width: 8),
                                            Text(
                                              'Month(s): ${FeePaymentMonths.extractMonths(p).map(FeePaymentMonths.formatMonthLabel).join(', ')}',
                                              style: const TextStyle(
                                                fontSize: 10,
                                                fontWeight: FontWeight.w500,
                                                color: Color(0xFF0D9488),
                                              ),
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
                                          fontSize: 14,
                                          fontWeight: FontWeight.w700,
                                          color: Color(0xFF16A34A),
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      IconButton(
                                        icon: const Icon(
                                          Icons.chat_outlined,
                                          size: 18,
                                          color: Color(0xFF16A34A),
                                        ),
                                        tooltip: 'Share to Parent WhatsApp',
                                        padding: EdgeInsets.zero,
                                        constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                                        onPressed: () => _shareToParentWhatsApp(p, matchedStudent),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            )
                          );
                        },
                      );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterChip(String label, String value, bool isDark, Color textPrimary, Color textSecondary) {
    final isSelected = _selectedFilter == value;
    return FilterChip(
      selected: isSelected,
      label: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
          color: isSelected ? AppColors.accent : textSecondary,
        ),
      ),
      selectedColor: AppColors.accent.withValues(alpha: 0.14),
      checkmarkColor: AppColors.accent,
      onSelected: (checked) {
        if (checked) setState(() => _selectedFilter = value);
      },
    );
  }

  void _shareToParentWhatsApp(FeePaymentModel payment, StudentModel? student) {
    final appState = ref.read(appStateProvider);
    final rawPhone = (student != null && student.parentPhone.trim().isNotEmpty)
        ? student.parentPhone
        : (student?.phone ?? '');
    final cleaned = rawPhone.replaceAll(RegExp(r'\D'), '');
    if (cleaned.length < 10) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No valid parent mobile number found.')),
      );
      return;
    }
    final waDigits = cleaned.length == 10 ? '91$cleaned' : cleaned;
    final parentName = (student != null && student.parentName.trim().isNotEmpty)
        ? student.parentName.trim()
        : 'Parent';
    final months = FeePaymentMonths.extractMonths(payment)
        .map(FeePaymentMonths.formatMonthLabel)
        .join(', ');
    final institute = appState.instituteName.isNotEmpty ? appState.instituteName : 'RyuBreed Academia';
    final msg =
        'Dear $parentName,\n'
        'Fee payment of ₹${payment.amount.toInt()} has been received for ${payment.studentName} (${payment.batch}).\n'
        'Paid Month(s): $months\n'
        'Mode: ${payment.paymentMethod}\n'
        'Receipt: ${payment.receiptNo}\n'
        'Date: ${DateFormat('dd MMM yyyy').format(payment.paymentDate)}\n\n'
        'Thank you!\n$institute';
    final uri = Uri.parse('https://wa.me/$waDigits?text=${Uri.encodeComponent(msg)}');
    launchUrl(uri, mode: LaunchMode.externalApplication);
  }
}