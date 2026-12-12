import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../providers/app_providers.dart';
import '../../../providers/app_state_provider.dart';
import '../../../state/app_state.dart';
import '../../../theme/app_theme.dart';
import '../../../core/subscription/subscription_feature_guard.dart';
import '../../../core/subscription/subscription_model.dart';
import '../../../core/ui/app_dialogs.dart';
import '../../../core/ui/gradient_button.dart';
import '../../../services/pdf_service.dart';

/// Clean Material 3 Modal Bottom Sheet for Collecting Student Fee Payments.
/// Inspired by Google Classroom simplicity and ease of use.
class PaymentCollectionSheet extends ConsumerStatefulWidget {
  final StudentModel? preselectedStudent;

  const PaymentCollectionSheet({
    super.key,
    this.preselectedStudent,
  });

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
  bool _isSaving = false;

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

    if (_selectedStudent!.feeDue > 0 && amount > _selectedStudent!.feeDue + 0.001) {
      await AppDialogs.showWarning(
        context,
        'Payment amount (₹${amount.toStringAsFixed(0)}) cannot exceed remaining due (₹${_selectedStudent!.feeDue.toStringAsFixed(0)}).',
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

      final payment = FeePaymentModel(
        id: 'PAY-${now.millisecondsSinceEpoch}-$entropy',
        studentId: student.id,
        studentName: student.name,
        batch: student.batch,
        amount: amount,
        paymentMethod: _paymentMethod,
        receiptNo: receiptNo,
        paymentDate: now,
        notes: _notesController.text.trim(),
        status: FeePaymentStatus.success,
      );

      // Record payment and update student fee balances atomically
      await ref.read(feePaymentsProvider.notifier).recordPayment(
        payment: payment,
        instituteId: appState.instituteId,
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
                'Record payment collection, update dues, and issue receipt',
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
                    final count = allStudents.where((s) => s.batch == name).length;
                    return DropdownMenuItem(
                      value: name,
                      child: Text(
                        '$name ($count students)',
                        style: TextStyle(fontSize: 13, color: textPrimary),
                      ),
                    );
                  }).toList(),
                  onChanged: (val) {
                    setState(() {
                      _selectedBatch = val;
                      if (_selectedStudent != null && _selectedStudent!.batch != val) {
                        _selectedStudent = null;
                        _amountController.text = '';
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
                    final dueStr = s.feeDue > 0 ? ' (Due: ₹${s.feeDue.toInt()})' : ' (Paid)';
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
                      if (val != null && val.feeDue > 0) {
                        _amountController.text = val.feeDue.toInt().toString();
                      }
                    });
                  },
                  validator: (val) {
                    if (val == null) return 'Please select a student';
                    return null;
                  },
                ),
              const SizedBox(height: 14),

              // Outstanding Due Info Pill (if student selected)
              if (_selectedStudent != null) ...[
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: borderColor),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Batch: ${_selectedStudent!.batch}',
                        style: TextStyle(fontSize: 12, color: textSecondary),
                      ),
                      Text(
                        _selectedStudent!.feeDue > 0
                            ? 'Outstanding Due: ₹${_selectedStudent!.feeDue.toInt()}'
                            : 'All Dues Cleared (₹0 Due)',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: _selectedStudent!.feeDue > 0 ? AppColors.warning : const Color(0xFF16A34A),
                        ),
                      ),
                    ],
                  ),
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
                validator: (val) {
                  if (val == null || val.trim().isEmpty) return 'Enter amount paid';
                  final num = double.tryParse(val.trim());
                  if (num == null || num <= 0) return 'Enter a valid positive amount';
                  return null;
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
}
