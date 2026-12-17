import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../core/fees/fee_accounting.dart';
import '../../../providers/app_providers.dart';
import '../../../providers/app_state_provider.dart';
import '../../../state/app_state.dart';
import '../../../theme/app_theme.dart';
import '../../../core/subscription/subscription_feature_guard.dart';
import '../../../core/subscription/subscription_model.dart';
import '../../../core/ui/app_dialogs.dart';
import '../../../core/ui/gradient_button.dart';
import '../../../core/validation/validators.dart';
import '../../../services/pdf_service.dart';

/// Clean Material 3 Modal Bottom Sheet for Collecting Student Fee Payments.
/// Inspired by Google Classroom simplicity and ease of use.
class PaymentCollectionSheet extends ConsumerStatefulWidget {
  final StudentModel? preselectedStudent;

  const PaymentCollectionSheet({
    super.key,
    this.preselectedStudent,
  });

  static Uri? buildParentWhatsAppUri({
    required StudentModel student,
    required double amount,
    required List<String> paidMonths,
    required String paymentMethod,
    required String receiptNo,
    required DateTime paymentDate,
    String instituteName = 'RyuBreed Academia',
    FeeAccountSummary? feeSummary,
  }) {
    final raw = (student.parentPhone.trim().isNotEmpty
            ? student.parentPhone
            : student.phone)
        .replaceAll(RegExp(r'\D'), '');
    if (raw.length < 10) return null;
    final waDigits = raw.length == 10 ? '91$raw' : raw;
    final monthsStr = paidMonths.isNotEmpty
        ? paidMonths.map(FeePaymentMonths.formatMonthLabel).join(', ')
        : FeePaymentMonths.formatMonthLabel(
            FeePaymentMonths.toYearMonth(paymentDate),
          );
    final inst = instituteName.trim().isNotEmpty
        ? instituteName.trim()
        : 'RyuBreed Academia';
    final summaryLines = feeSummary != null
        ? 'Total Paid: ₹${feeSummary.totalReceived.toInt()} (${feeSummary.fullyPaidMonths} mo)\n'
            'Remaining Dues: ₹${feeSummary.outstanding.toInt()}'
            '${feeSummary.unpaidMonths > 0 ? ' (${feeSummary.unpaidMonths} unpaid mo)' : ''}'
            '${feeSummary.advanceCredit > 0 ? '\nAdvance Credit: ₹${feeSummary.advanceCredit.toInt()}' : ''}\n'
            'Status: ${feeSummary.statusLabel}\n'
        : '';
    final msg =
        'Dear ${student.parentName.isNotEmpty ? student.parentName : 'Parent'},\n'
        'Fee payment of ₹${amount.toInt()} has been received for ${student.name}'
        '${student.rollNo.isNotEmpty ? ' (Roll #${student.rollNo})' : ''}'
        '${student.batch.isNotEmpty ? ' • ${student.batch}' : ''}.\n'
        'Date: ${DateFormat("dd MMM yyyy").format(paymentDate)}\n'
        'Paid Month(s): $monthsStr\n'
        '$summaryLines'
        'Payment Mode: $paymentMethod\n'
        'Receipt: $receiptNo\n\n'
        'Thank you!\n$inst';
    return Uri.parse(
      'https://wa.me/$waDigits?text=${Uri.encodeComponent(msg)}',
    );
  }

  static Future<void> show(
    BuildContext context, {
    StudentModel? preselectedStudent,
  }) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      constraints: const BoxConstraints(maxWidth: 640),
      builder: (ctx) => PaymentCollectionSheet(
        preselectedStudent: preselectedStudent,
      ),
    );
  }

  @override
  ConsumerState<PaymentCollectionSheet> createState() => _PaymentCollectionSheetState();
}

class _PaymentCollectionSheetState extends ConsumerState<PaymentCollectionSheet> {
  final _formKey = GlobalKey<FormState>();

  String? _selectedBatch;
  StudentModel? _selectedStudent;
  late final TextEditingController _amountController;
  late final TextEditingController _notesController;
  String _paymentMethod = 'Cash';
  final Set<String> _selectedMonths = {};
  bool _isSaving = false;

  // Month categorization state
  String _viewMode = 'all'; // 'unpaid', 'current', 'advance', 'all'

  @override
  void initState() {
    super.initState();
    _selectedStudent = widget.preselectedStudent;
    _selectedBatch = widget.preselectedStudent?.batch;
    final initialAmount = (_selectedStudent?.feeDue != null && _selectedStudent!.feeDue > 0)
        ? _selectedStudent!.feeDue.toInt().toString()
        : '';
    _amountController = TextEditingController(text: initialAmount);
    _notesController = TextEditingController();
    _selectedMonths.add(FeePaymentMonths.toYearMonth(DateTime.now()));
  }

  @override
  void dispose() {
    _amountController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _handleSave() async {
    if (_isSaving) return;
    if (!_formKey.currentState!.validate()) return;

    if (_selectedBatch == null || _selectedBatch!.trim().isEmpty) {
      await AppDialogs.showWarning(
        context,
        'Please select a classroom batch first.',
      );
      return;
    }

    if (_selectedStudent == null) {
      await AppDialogs.showWarning(
        context,
        'Please select a student for fee payment.',
      );
      return;
    }

    final amount = double.tryParse(_amountController.text.trim());
    if (amount == null || amount <= 0) {
      await AppDialogs.showWarning(
        context,
        'Please enter a valid positive payment amount.',
      );
      return;
    }

    if (_selectedMonths.isEmpty) {
      await AppDialogs.showWarning(
        context,
        'Please select at least one month for this payment.',
      );
      return;
    }

    if (!SubscriptionFeatureGuard.protectScreen(
      context,
      ref,
      AppScreenKey.fees,
      () {},
    )) {
      return;
    }

    setState(() => _isSaving = true);

    try {
      final appState = ref.read(appStateProvider);
      final student = _selectedStudent!;
      final now = DateTime.now();
      final entropy = (Random.secure().nextInt(9000) + 1000).toString();
      final receiptNo = 'RCP-${now.millisecondsSinceEpoch}-$entropy';

      final selectedMonthsSorted = _selectedMonths.toList()..sort();
      final notesWithMonths = FeePaymentMonths.attachMonths(
        _notesController.text.trim(),
        selectedMonthsSorted,
      );
      final payment = FeePaymentModel(
        id: 'PAY-${now.millisecondsSinceEpoch}-$entropy',
        studentId: student.id,
        studentName: student.name,
        batch: student.batch,
        amount: amount,
        paymentMethod: _paymentMethod,
        receiptNo: receiptNo,
        paymentDate: now,
        notes: notesWithMonths,
        status: FeePaymentStatus.success,
      );

      // Record payment and update student fee balances atomically
      await ref.read(feePaymentsProvider.notifier).recordPayment(
        payment: payment,
        instituteId: appState.instituteId,
      );

      // Compute updated FeeAccountSummary for receipts before dismissing sheet
      final structuresAfter = ref.read(feeStructuresProvider).valueOrNull ?? const <FeeStructureModel>[];
      final paymentsAfter = ref.read(feePaymentsProvider).valueOrNull ?? const <FeePaymentModel>[];
      final updatedSummary = FeeAccounting.calculate(
        student: student,
        feeStructure: FeeAccounting.resolveFeeStructure(student, structuresAfter),
        payments: paymentsAfter,
      );

      // Invalidate students provider so updated balance reflects immediately
      ref.invalidate(studentsProvider);

      if (mounted) {
        final hostContext = Navigator.of(context).context;
        Navigator.pop(context); // Close bottom sheet

        if (hostContext.mounted) {
          await showDialog<void>(
            context: hostContext,
            builder: (ctx) => AlertDialog(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
              ),
              title: const Row(
                children: [
                  Icon(Icons.check_circle_outline_rounded,
                      color: AppColors.success),
                  SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Payment Recorded',
                      style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
              content: Text(
                'Collected ₹${amount.toInt()} for ${student.name}.\nReceipt: $receiptNo',
              ),
              actions: [
                TextButton.icon(
                  onPressed: () async {
                    final uri = PaymentCollectionSheet.buildParentWhatsAppUri(
                      student: student,
                      amount: amount,
                      paidMonths: selectedMonthsSorted,
                      paymentMethod: _paymentMethod,
                      receiptNo: receiptNo,
                      paymentDate: now,
                      instituteName: appState.instituteName,
                      feeSummary: updatedSummary,
                    );
                    Navigator.of(ctx).pop();
                    if (uri == null) {
                      if (hostContext.mounted) {
                        ScaffoldMessenger.of(hostContext).showSnackBar(
                          const SnackBar(
                            content: Text('No valid parent mobile number found for WhatsApp.'),
                          ),
                        );
                      }
                      return;
                    }
                    try {
                      if (await canLaunchUrl(uri)) {
                        await launchUrl(uri, mode: LaunchMode.externalApplication);
                      } else if (hostContext.mounted) {
                        ScaffoldMessenger.of(hostContext).showSnackBar(
                          const SnackBar(
                            content: Text('WhatsApp application could not be opened.'),
                          ),
                        );
                      }
                    } catch (e) {
                      if (hostContext.mounted) {
                        ScaffoldMessenger.of(hostContext).showSnackBar(
                          SnackBar(content: Text('Failed to launch WhatsApp: $e')),
                        );
                      }
                    }
                  },
                  icon: const Icon(Icons.chat_outlined, size: 16, color: Color(0xFF16A34A)),
                  label: const Text('WhatsApp Parent', style: TextStyle(color: Color(0xFF16A34A))),
                ),
                TextButton(
                  onPressed: () {
                    Navigator.of(ctx).pop();
                    PdfService.instance.printOrShareReceipt(
                      instituteName: appState.instituteName.isNotEmpty
                          ? appState.instituteName
                          : 'RyuBreed Academia',
                      receiptNo: receiptNo,
                      student: student,
                      amountPaidNow: amount,
                      paymentMode: _paymentMethod,
                      feeSummary: updatedSummary,
                      paidMonths: selectedMonthsSorted,
                      paymentDate: now,
                      notes: FeePaymentMonths.stripMonthsTag(payment.notes),
                    );
                  },
                  child: const Text('Receipt'),
                ),
                AppGradientButton(
                  borderRadius: 10,
                  minimumSize: const Size(80, 42),
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text('OK'),
                ),
              ],
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        await AppDialogs.showError(context, 'Failed to record payment: $e');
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
    final batchesList = batchesAsync.valueOrNull ?? [];
    final studentsAsync = ref.watch(studentsProvider);
    final allStudents = (studentsAsync.valueOrNull ?? []).where((s) => s.isActive || s.id == _selectedStudent?.id).toList();
    final allFeeStructures = ref.watch(feeStructuresProvider).valueOrNull ?? const <FeeStructureModel>[];
    final allPayments = ref.watch(feePaymentsProvider).valueOrNull ?? const <FeePaymentModel>[];
    final selectedSummary = _selectedStudent != null
        ? FeeAccounting.calculate(
            student: _selectedStudent!,
            feeStructure: FeeAccounting.resolveFeeStructure(_selectedStudent!, allFeeStructures),
            payments: allPayments,
          )
        : null;

    final batchNames = batchesList.map((b) => b.name).toSet().toList();
    if (_selectedBatch != null && _selectedBatch!.isNotEmpty && !batchNames.contains(_selectedBatch)) {
      batchNames.insert(0, _selectedBatch!);
    }
    for (final s in allStudents) {
      if (s.batch.isNotEmpty && !batchNames.contains(s.batch)) {
        batchNames.add(s.batch);
      }
    }

    // Filter students belonging to the selected batch
    final eligibleStudents = _selectedBatch == null
        ? <StudentModel>[]
        : allStudents.where((s) => s.batch == _selectedBatch).toList();

    // Ensure preselected student is matched with current list instance
    if (_selectedStudent != null && eligibleStudents.isNotEmpty) {
      try {
        _selectedStudent = eligibleStudents.firstWhere((s) => s.id == _selectedStudent!.id);
      } catch (_) {}
    }

    // Categorize months for the selected student
    final alreadyPaid = _selectedStudent != null
        ? FeePaymentMonths.paidMonthsForStudent(_selectedStudent!.id, allPayments).toSet()
        : <String>{};
    final allSelectableMonths = FeePaymentMonths.generateSelectableMonthsForStudent(_selectedStudent);
    final currentMonth = FeePaymentMonths.toYearMonth(DateTime.now());
    
    final unpaidMonths = allSelectableMonths.where((m) => !alreadyPaid.contains(m) && m.compareTo(currentMonth) <= 0).toList();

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

              // Title Header
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Collect Fee Payment',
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
                'Record payment, allocate to dues, and issue receipt',
                style: TextStyle(fontSize: 12, color: textSecondary),
              ),
              const SizedBox(height: 20),

              // Step 1: Classroom Batch Dropdown
              if (batchNames.isEmpty)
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
                          'No classroom batches found. Please create a batch first.',
                          style: TextStyle(fontSize: 12, color: textPrimary),
                        ),
                      ),
                    ],
                  ),
                )
              else
                DropdownButtonFormField<String>(
                  initialValue: _selectedBatch,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: 'Classroom Batch *',
                    hintText: 'Select batch first',
                    prefixIcon: const Icon(Icons.class_outlined, size: 20),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  items: batchNames.map((name) {
                    return DropdownMenuItem(
                      value: name,
                      child: Text(
                        name,
                        style: TextStyle(fontSize: 13, color: textPrimary),
                        overflow: TextOverflow.ellipsis,
                      ),
                    );
                  }).toList(),
                  onChanged: (val) {
                    setState(() {
                      _selectedBatch = val;
                      if (_selectedStudent != null && _selectedStudent!.batch != val) {
                        _selectedStudent = null;
                        _amountController.text = '';
                        _selectedMonths.clear();
                      }
                    });
                  },
                  validator: (val) {
                    if (val == null || val.isEmpty) return 'Please select a batch';
                    return null;
                  },
                ),
              const SizedBox(height: 14),

              // Step 2: Student Selector Dropdown (filtered by batch)
              if (_selectedBatch == null)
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
                          'Select a classroom batch above to view eligible students.',
                          style: TextStyle(fontSize: 12, color: textPrimary),
                        ),
                      ),
                    ],
                  ),
                )
              else if (eligibleStudents.isEmpty)
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF1E293B) : const Color(0xFFFEF2F2),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: AppColors.error.withValues(alpha: 0.3)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.person_off_outlined, color: AppColors.error, size: 20),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'No active students found in $_selectedBatch.',
                          style: TextStyle(fontSize: 12, color: textPrimary),
                        ),
                      ),
                    ],
                  ),
                )
              else
                DropdownButtonFormField<StudentModel>(
                  key: ValueKey('${_selectedBatch}_${_selectedStudent?.id}'),
                  initialValue: eligibleStudents.any((s) => s.id == _selectedStudent?.id)
                      ? eligibleStudents.firstWhere((s) => s.id == _selectedStudent!.id)
                      : null,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: 'Select Student *',
                    hintText: 'Choose student from $_selectedBatch',
                    prefixIcon: const Icon(Icons.person_outline, size: 20),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  items: eligibleStudents.map((s) {
                    final sSummary = FeeAccounting.calculate(
                      student: s,
                      feeStructure: FeeAccounting.resolveFeeStructure(s, allFeeStructures),
                      payments: allPayments,
                    );
                    final dueStr = sSummary.outstanding > 0
                        ? ' (Due: ₹${sSummary.outstanding.toInt()})'
                        : ' (Paid)';
                    return DropdownMenuItem(
                      value: s,
                      child: Text(
                        '${s.name} - Roll #${s.rollNo}$dueStr',
                        style: TextStyle(fontSize: 13, color: textPrimary),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    );
                  }).toList(),
                  onChanged: (val) {
                    setState(() {
                      _selectedStudent = val;
                      if (val != null) {
                        final sSummary = FeeAccounting.calculate(
                          student: val,
                          feeStructure: FeeAccounting.resolveFeeStructure(val, allFeeStructures),
                          payments: allPayments,
                        );
                        if (sSummary.outstanding > 0) {
                          _amountController.text = sSummary.outstanding.toInt().toString();
                        } else if (sSummary.monthlyFee > 0) {
                          _amountController.text = sSummary.monthlyFee.toInt().toString();
                        }
                        // Auto-select first unpaid month
                        final dynamicMonths = FeePaymentMonths.generateSelectableMonthsForStudent(val);
                        final paidSet = FeePaymentMonths.paidMonthsForStudent(val.id, allPayments).toSet();
                        final firstUnpaid = dynamicMonths.where((m) => !paidSet.contains(m)).firstOrNull;
                        _selectedMonths
                          ..clear()
                          ..add(firstUnpaid ?? FeePaymentMonths.toYearMonth(DateTime.now()));
                      }
                    });
                  },
                  validator: (val) {
                    if (val == null) return 'Please select a student';
                    return null;
                  },
                ),
              const SizedBox(height: 14),

              // Outstanding Due Info Pill + Payment Allocation Preview
              if (_selectedStudent != null && selectedSummary != null) ...[
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: borderColor),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Student batch & joining date
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Batch: ${_selectedStudent!.batch}',
                            style: TextStyle(fontSize: 12, color: textSecondary),
                          ),
                          Text(
                            'Joined: ${DateFormat("dd MMM yyyy").format(_selectedStudent!.admissionDate)}',
                            style: TextStyle(fontSize: 12, color: textSecondary),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      // Outstanding due
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Outstanding Due',
                            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: textSecondary),
                          ),
                          Text(
                            selectedSummary.outstanding > 0
                                ? '₹${selectedSummary.outstanding.toInt()}'
                                : '₹0 (All Clear)',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: selectedSummary.outstanding > 0
                                  ? AppColors.warning
                                  : const Color(0xFF16A34A),
                            ),
                          ),
                        ],
                      ),
                      if (selectedSummary.nextDueDate != null) ...[
                        const SizedBox(height: 4),
                        Text(
                          'Next Due: ${DateFormat("dd MMM yyyy").format(selectedSummary.nextDueDate!)} (${DateFormat("d").format(selectedSummary.nextDueDate!)}th of each month)',
                          style: TextStyle(fontSize: 11, color: textSecondary),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 14),
              ],

              // Payment Allocation Preview
              if (_selectedStudent != null && selectedSummary != null) ...[
                _buildAllocationPreview(
                  context,
                  amount: double.tryParse(_amountController.text.trim()) ?? 0,
                  summary: selectedSummary,
                  unpaidMonths: unpaidMonths,
                  currentMonth: currentMonth,
                  isDark: isDark,
                  textPrimary: textPrimary,
                  textSecondary: textSecondary,
                  borderColor: borderColor,
                ),
                const SizedBox(height: 14),
              ],

              // Amount to Collect Field
              TextFormField(
                controller: _amountController,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  labelText: 'Amount Paid (₹) *',
                  hintText: 'e.g. 5000',
                  prefixIcon: const Icon(Icons.currency_rupee, size: 20),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                ),
                validator: (val) => Validators.positiveAmount(
                  val,
                  isRequired: true,
                  fieldName: 'Amount paid',
                ),
                onChanged: (val) {
                  setState(() {}); // Refresh allocation preview
                },
              ),
              const SizedBox(height: 14),

              // Paid Month(s) Selection - Categorized Chips
              Builder(
                builder: (context) {
                  final monthOptions = FeePaymentMonths.generateSelectableMonthsForStudent(_selectedStudent);
                  final alreadyPaid = _selectedStudent != null
                      ? FeePaymentMonths.paidMonthsForStudent(_selectedStudent!.id, allPayments).toSet()
                      : <String>{};
                  
                  // Categorize months
                  final unpaidMonths = monthOptions.where((m) => !alreadyPaid.contains(m) && m.compareTo(currentMonth) <= 0).toList();
                  final futureMonths = monthOptions.where((m) => !alreadyPaid.contains(m) && m.compareTo(currentMonth) > 0).toList();

                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Category filter tabs
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            _buildViewModeChip('All', 'all', isDark, textPrimary, textSecondary),
                            const SizedBox(width: 8),
                            _buildViewModeChip('Unpaid (${unpaidMonths.length})', 'unpaid', isDark, textPrimary, textSecondary),
                            const SizedBox(width: 8),
                            _buildViewModeChip('Current', 'current', isDark, textPrimary, textSecondary),
                            const SizedBox(width: 8),
                            _buildViewModeChip('Advance (${futureMonths.length})', 'advance', isDark, textPrimary, textSecondary),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      
                      // Month chips based on selected view mode
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: _getMonthChipsForMode(
                          mode: _viewMode,
                          monthOptions: monthOptions,
                          alreadyPaid: alreadyPaid,
                          currentMonth: currentMonth,
                          textPrimary: textPrimary,
                          textSecondary: textSecondary,
                          isDark: isDark,
                        ),
                      ),
                    ],
                  );
                },
              ),
              const SizedBox(height: 14),

              // Payment Method Dropdown
              DropdownButtonFormField<String>(
                initialValue: _paymentMethod,
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: 'Payment Method *',
                  prefixIcon: const Icon(Icons.payment_outlined, size: 20),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                ),
                items: const [
                  DropdownMenuItem(value: 'Cash', child: Text('Cash')),
                  DropdownMenuItem(value: 'UPI', child: Text('UPI / Google Pay / PhonePe')),
                  DropdownMenuItem(value: 'Card', child: Text('Debit / Credit Card')),
                  DropdownMenuItem(value: 'Bank Transfer', child: Text('Bank Transfer (NEFT/IMPS)')),
                  DropdownMenuItem(value: 'Cheque', child: Text('Cheque')),
                ],
                onChanged: (val) {
                  if (val != null) setState(() => _paymentMethod = val);
                },
              ),
              const SizedBox(height: 14),

              // Notes / Reference Field
              TextFormField(
                controller: _notesController,
                decoration: InputDecoration(
                  labelText: 'Notes / Transaction ID (Optional)',
                  hintText: 'e.g. UPI Ref: 12345678 or Term 1 Fee',
                  prefixIcon: const Icon(Icons.note_alt_outlined, size: 20),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                ),
              ),
              const SizedBox(height: 24),

              // Submit & Cancel Action Buttons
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
                          : const Icon(Icons.check_circle_outline),
                      child: Text(_isSaving ? 'Processing...' : 'Confirm Payment'),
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

  Widget _buildViewModeChip(String label, String mode, bool isDark, Color textPrimary, Color textSecondary) {
    final isSelected = _viewMode == mode;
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
        if (checked) setState(() => _viewMode = mode);
      },
    );
  }

  List<Widget> _getMonthChipsForMode({
    required String mode,
    required List<String> monthOptions,
    required Set<String> alreadyPaid,
    required String currentMonth,
    required Color textPrimary,
    required Color textSecondary,
    required bool isDark,
  }) {
    List<String> displayMonths = [];
    
    switch (mode) {
      case 'unpaid':
        displayMonths = monthOptions.where((m) => !alreadyPaid.contains(m) && m.compareTo(currentMonth) <= 0).toList();
        break;
      case 'current':
        displayMonths = monthOptions.where((m) => !alreadyPaid.contains(m) && m == currentMonth).toList();
        break;
      case 'advance':
        displayMonths = monthOptions.where((m) => !alreadyPaid.contains(m) && m.compareTo(currentMonth) > 0).toList();
        break;
      default:
        displayMonths = monthOptions.where((m) => !alreadyPaid.contains(m)).toList();
    }

    return displayMonths.map((ym) {
      final isSelected = _selectedMonths.contains(ym);
      final isPaid = alreadyPaid.contains(ym);
      final isCurrentMonth = ym == currentMonth;
      final isFutureMonth = ym.compareTo(currentMonth) > 0;
      
      String label;
      Color chipColor;
      if (isSelected) {
        label = FeePaymentMonths.formatMonthLabel(ym);
        chipColor = AppColors.accent;
      } else if (isPaid) {
        label = '${FeePaymentMonths.formatMonthLabel(ym)} ✓';
        chipColor = AppColors.success;
      } else if (isCurrentMonth) {
        label = '${FeePaymentMonths.formatMonthLabel(ym)} • Current';
        chipColor = AppColors.warning;
      } else if (isFutureMonth) {
        label = '${FeePaymentMonths.formatMonthLabel(ym)} • Advance';
        chipColor = const Color(0xFF0D9488);
      } else {
        label = FeePaymentMonths.formatMonthLabel(ym);
        chipColor = textSecondary;
      }
      
      return FilterChip(
        selected: isSelected,
        label: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
            color: isSelected ? AppColors.accent : chipColor,
          ),
        ),
        selectedColor: AppColors.accent.withValues(alpha: 0.14),
        checkmarkColor: AppColors.accent,
        onSelected: (checked) {
          setState(() {
            if (checked) {
              _selectedMonths.add(ym);
            } else if (_selectedMonths.length > 1) {
              _selectedMonths.remove(ym);
            }
          });
        },
      );
    }).toList();
  }

  Widget _buildAllocationPreview(
    BuildContext context, {
    required double amount,
    required FeeAccountSummary summary,
    required List<String> unpaidMonths,
    required String currentMonth,
    required bool isDark,
    required Color textPrimary,
    required Color textSecondary,
    required Color borderColor,
  }) {
    if (amount <= 0 || summary.monthlyFee <= 0) return const SizedBox.shrink();

    final monthlyFee = summary.monthlyFee;
    var allocated = 0.0;
    final allocations = <_AllocationItem>[];

    // 1. Previous unpaid dues (oldest first)
    if (summary.unpaidMonths > 0) {
      for (int i = 0; i < summary.unpaidMonths && allocated < amount; i++) {
        final thisAlloc = (amount - allocated) >= monthlyFee ? monthlyFee : (amount - allocated);
        if (thisAlloc <= 0) break;
        allocations.add(_AllocationItem(
          label: 'Previous Month Due',
          amount: thisAlloc,
          color: AppColors.warning,
        ));
        allocated += thisAlloc;
      }
    }

    // 2. Current month due
    if (summary.partiallyPaidMonths > 0 || (summary.remainingPayableMonths > 0 && allocated < amount)) {
      final currentMonthObligation = (summary.totalPayableMonths > summary.fullyPaidMonths)
          ? (summary.totalPayablePaise - summary.monthlyFeePaise * summary.fullyPaidMonths) / 100.0
          : monthlyFee;
      final thisAlloc = (amount - allocated) >= currentMonthObligation ? currentMonthObligation : (amount - allocated);
      if (thisAlloc > 0 && allocated < amount) {
        allocations.add(_AllocationItem(
          label: 'Current Month (${FeePaymentMonths.formatMonthLabel(currentMonth)})',
          amount: thisAlloc,
          color: AppColors.accent,
        ));
        allocated += thisAlloc;
      }
    }

    // 3. Advance months
    while (allocated < amount) {
      final thisAlloc = (amount - allocated) >= monthlyFee ? monthlyFee : (amount - allocated);
      if (thisAlloc <= 0) break;
      final nextMonthIdx = summary.fullyPaidMonths + summary.advancePaidMonths + (allocated / monthlyFee).floor();
      final advanceMonth = FeeAccounting.addMonthsClamped(
        DateTime.now(),
        nextMonthIdx,
      );
      allocations.add(_AllocationItem(
        label: 'Advance: ${FeePaymentMonths.formatMonthLabel(FeePaymentMonths.toYearMonth(advanceMonth))}',
        amount: thisAlloc,
        color: const Color(0xFF0D9488),
      ));
      allocated += thisAlloc;
    }

    if (allocations.isEmpty) return const SizedBox.shrink();

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B).withValues(alpha: 0.5) : const Color(0xFFF1F5F9).withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.account_tree_outlined, size: 16, color: textSecondary),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Payment Allocation Preview (FIFO: Oldest → Current → Advance)',
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: textSecondary),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ...allocations.map((a) => Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(color: a.color, shape: BoxShape.circle),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    a.label,
                    style: TextStyle(fontSize: 12, color: textPrimary),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Text(
                  '₹${a.amount.toInt()}',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: a.color,
                  ),
                ),
              ],
            ),
          )),
          const Divider(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Total Allocated',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: textSecondary),
              ),
              Text(
                '₹${allocated.toInt()}',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: textPrimary,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _AllocationItem {
  final String label;
  final double amount;
  final Color color;

  _AllocationItem({
    required this.label,
    required this.amount,
    required this.color,
  });
}