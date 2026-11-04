import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../providers/app_providers.dart';
import '../../../providers/app_state_provider.dart';
import '../../../state/app_state.dart';
import '../../../theme/app_theme.dart';
import '../services/student_excel_service.dart';
import '../../../core/subscription/subscription_provider.dart';
import '../../../core/subscription/subscription_guard_modal.dart';

/// Modal bottom sheet implementing the safe multi-step Excel student import workflow:
/// Step 1: Select File & Download Template
/// Step 2: Preview & Column Mapping
/// Step 3: Validation & Conflict Resolution (Row-level report, Duplicate skipping)
/// Step 4: Confirmation & Atomic Persistence
class StudentExcelImportSheet extends ConsumerStatefulWidget {
  const StudentExcelImportSheet({super.key});

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      constraints: const BoxConstraints(maxWidth: 720),
      builder: (ctx) => const StudentExcelImportSheet(),
    );
  }

  @override
  ConsumerState<StudentExcelImportSheet> createState() => _StudentExcelImportSheetState();
}

class _StudentExcelImportSheetState extends ConsumerState<StudentExcelImportSheet> {
  int _currentStep = 0; // 0: Select File, 1: Preview & Validate, 2: Final Summary
  String? _selectedFileName;
  ExcelParseResult? _parseResult;
  bool _isProcessing = false;
  bool _isImporting = false;

  Future<void> _handleDownloadTemplate() async {
    try {
      final batches = (ref.read(batchesProvider).valueOrNull ?? []).map((b) => b.name).toList();
      final bytes = StudentExcelService.generateSampleTemplate(sampleBatches: batches);

      const typeGroup = XTypeGroup(
        label: 'Excel Files',
        extensions: ['xlsx'],
      );

      final saveLocation = await getSaveLocation(
        suggestedName: 'students_enrollment_template.xlsx',
        acceptedTypeGroups: [typeGroup],
      );

      if (saveLocation == null) return; // User cancelled

      final xFile = XFile.fromData(
        bytes,
        name: 'students_enrollment_template.xlsx',
        mimeType: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      );
      await xFile.saveTo(saveLocation.path);

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Sample Excel template saved successfully.'),
            backgroundColor: Color(0xFF16A34A),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to save template: $e'),
            backgroundColor: AppColors.error,
          ),
        );
      }
    }
  }

  Future<void> _handlePickFile() async {
    setState(() => _isProcessing = true);
    try {
      const typeGroup = XTypeGroup(
        label: 'Excel files',
        extensions: ['xlsx', 'xls'],
      );

      final file = await openFile(acceptedTypeGroups: [typeGroup]);
      if (file == null) {
        setState(() => _isProcessing = false);
        return; // User cancelled
      }

      final bytes = await file.readAsBytes();
      if (bytes.isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('The selected file is empty. Please choose a valid .xlsx workbook.'),
              backgroundColor: AppColors.error,
            ),
          );
        }
        setState(() => _isProcessing = false);
        return;
      }

      final batches = (ref.read(batchesProvider).valueOrNull ?? []).map((b) => b.name).toList();
      final existing = ref.read(studentsProvider).valueOrNull ?? [];

      final result = StudentExcelService.parseAndValidate(
        bytes: bytes,
        availableBatches: batches,
        existingStudents: existing,
      );

      setState(() {
        _selectedFileName = file.name;
        _parseResult = result;
        _currentStep = 1; // Move to preview & validation
        _isProcessing = false;
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to read Excel workbook: $e'),
            backgroundColor: AppColors.error,
          ),
        );
      }
      setState(() => _isProcessing = false);
    }
  }

  Future<void> _handleConfirmImport() async {
    if (_isImporting || _parseResult == null) return;

    final selectedRows = _parseResult!.rows.where((r) => r.isSelected && r.isValid).toList();
    if (selectedRows.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No valid rows selected for import.'),
          backgroundColor: AppColors.warning,
        ),
      );
      return;
    }

    final sub = ref.read(subscriptionProvider);
    final appState = ref.read(appStateProvider);
    final currentStudents = ref.read(studentsProvider).valueOrNull ?? appState.students;
    int startingCount = currentStudents.length;

    if (!sub.isValid) {
      SubscriptionGuardModal.show(
        context,
        FeatureKey.cloudSync,
        customMessage: 'Your subscription or trial has expired. Subscribe to import students.',
      );
      return;
    }

    if (startingCount + selectedRows.length > sub.maxStudents) {
      SubscriptionGuardModal.show(
        context,
        FeatureKey.cloudSync,
        customMessage: 'Importing ${selectedRows.length} students would exceed your plan limit of ${sub.maxStudents} students (currently enrolled: $startingCount).',
      );
      return;
    }

    setState(() => _isImporting = true);

    try {
      final baseTimestamp = DateTime.now().millisecondsSinceEpoch;

      final newStudents = <StudentModel>[];
      for (int i = 0; i < selectedRows.length; i++) {
        final row = selectedRows[i];
        final nextNum = ++startingCount;
        final student = row.toStudentModel(
          studentId: 'STD-${nextNum.toString().padLeft(3, '0')}',
          id: 'STU-${baseTimestamp + i}',
        );
        newStudents.add(student);
      }

      // 1. Transactional persistence in SQLite
      await ref.read(studentsProvider.notifier).addStudents(newStudents);

      // 2. Local state sync
      for (final s in newStudents) {
        appState.addStudentLocally(s);
      }

      // 3. Batch enrollment counts sync
      final batchesNotifier = ref.read(batchesProvider.notifier);
      final allBatches = ref.read(batchesProvider).valueOrNull ?? [];
      for (final s in newStudents) {
        if (s.status.trim().toLowerCase() == 'active') {
          final b = allBatches.where((x) => x.name.toLowerCase() == s.batch.toLowerCase()).firstOrNull;
          if (b != null) {
            await batchesNotifier.incrementEnrolled(b.id);
          }
        }
      }

      if (mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Successfully imported ${newStudents.length} students!'),
            backgroundColor: const Color(0xFF16A34A),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Import failed: $e'),
            backgroundColor: AppColors.error,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isImporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surfaceColor = isDark ? AppColors.darkSurface : Colors.white;
    final textPrimary = isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary;
    final textSecondary = isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary;
    final borderColor = isDark ? AppColors.darkBorder : AppColors.lightBorder;

    return Container(
      decoration: BoxDecoration(
        color: surfaceColor,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      padding: EdgeInsets.only(
        top: 16,
        left: 20,
        right: 20,
        bottom: MediaQuery.of(context).viewInsets.bottom + 20,
      ),
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.90,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Drag handle
          Center(
            child: Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: borderColor,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 12),

          // Header
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Import Students from Excel',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _currentStep == 0
                          ? 'Upload .xlsx workbook to enroll students in bulk'
                          : 'Review validation report and select rows to commit',
                      style: TextStyle(fontSize: 12, color: textSecondary),
                    ),
                  ],
                ),
              ),
              IconButton(
                icon: const Icon(Icons.close),
                onPressed: () => Navigator.pop(context),
                visualDensity: VisualDensity.compact,
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Step Content
          Flexible(
            child: _currentStep == 0
                ? _buildStepSelectFile(isDark, borderColor, textPrimary, textSecondary)
                : _buildStepPreviewAndReport(isDark, borderColor, textPrimary, textSecondary),
          ),
        ],
      ),
    );
  }

  Widget _buildStepSelectFile(
    bool isDark,
    Color borderColor,
    Color textPrimary,
    Color textSecondary,
  ) {
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Drag & Drop / File Picker Zone
          InkWell(
            onTap: _isProcessing ? null : _handlePickFile,
            borderRadius: BorderRadius.circular(16),
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 20),
              decoration: BoxDecoration(
                color: isDark ? AppColors.darkSurfaceElevated : const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppColors.accent, width: 1.5, style: BorderStyle.solid),
              ),
              child: Column(
                children: [
                  Container(
                    width: 56,
                    height: 56,
                    decoration: BoxDecoration(
                      color: AppColors.accent.withValues(alpha: 0.12),
                      shape: BoxShape.circle,
                    ),
                    child: _isProcessing
                        ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.cloud_upload_outlined, color: AppColors.accent, size: 28),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Choose Excel File (.xlsx)',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: textPrimary),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Tap to select a spreadsheet from your device',
                    style: TextStyle(fontSize: 12, color: textSecondary),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),

          // Column Requirements Card
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: isDark ? AppColors.darkSurfaceElevated : const Color(0xFFF1F5F9),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: borderColor),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.info_outline, size: 16, color: AppColors.accent),
                    const SizedBox(width: 8),
                    Text(
                      'Supported Column Headers',
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: textPrimary),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                _buildColumnSpec('Student Name', 'Required', true),
                _buildColumnSpec('Roll Number', 'Required (unique per batch)', true),
                _buildColumnSpec('Batch', 'Required (must match existing batch)', true),
                _buildColumnSpec('Student Phone', 'Optional (10 digits)', false),
                _buildColumnSpec('Parent Name', 'Optional', false),
                _buildColumnSpec('Parent Phone', 'Optional (WhatsApp alert contact)', false),
                _buildColumnSpec('Enrollment Status', 'Optional (defaults to Active)', false),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Download Template Button
          OutlinedButton.icon(
            onPressed: _handleDownloadTemplate,
            icon: const Icon(Icons.file_download_outlined, size: 18),
            label: const Text('Download Sample Excel Template'),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(44),
              foregroundColor: AppColors.accent,
              side: const BorderSide(color: AppColors.accent, width: 1.2),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildColumnSpec(String colName, String desc, bool isRequired) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('• ', style: TextStyle(fontWeight: FontWeight.bold, color: isRequired ? AppColors.accent : Colors.grey)),
          Text(colName, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              desc,
              style: TextStyle(
                fontSize: 11,
                color: isRequired ? AppColors.accent : Colors.grey,
                fontStyle: FontStyle.italic,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStepPreviewAndReport(
    bool isDark,
    Color borderColor,
    Color textPrimary,
    Color textSecondary,
  ) {
    final res = _parseResult!;
    final selectedCount = res.rows.where((r) => r.isSelected && r.isValid).length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Summary Metrics Bar
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: isDark ? AppColors.darkSurfaceElevated : const Color(0xFFF8FAFC),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: borderColor),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Workbook: ${_selectedFileName ?? 'File'} (${res.totalRows} data rows)',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: textPrimary),
              ),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  _buildMetricBadge('Valid', res.validRows, const Color(0xFF16A34A)),
                  _buildMetricBadge('Invalid', res.invalidRows, AppColors.error),
                  _buildMetricBadge('Duplicates', res.duplicateRows, const Color(0xFFD97706)),
                  _buildMetricBadge('To Import', selectedCount, AppColors.accent),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),

        // Missing Columns Warning
        if (res.missingRequiredColumns.isNotEmpty) ...[
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: AppColors.error.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: AppColors.error),
            ),
            child: Row(
              children: [
                const Icon(Icons.error_outline, color: AppColors.error, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Missing required columns: ${res.missingRequiredColumns.join(", ")}',
                    style: const TextStyle(fontSize: 12, color: AppColors.error, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
        ],

        // Rows List
        Expanded(
          child: ListView.builder(
            itemCount: res.rows.length,
            itemBuilder: (ctx, index) {
              final row = res.rows[index];
              return _buildRowCard(
                row: row,
                isDark: isDark,
                borderColor: borderColor,
                textPrimary: textPrimary,
                textSecondary: textSecondary,
              );
            },
          ),
        ),
        const SizedBox(height: 12),

        // Action Buttons
        Row(
          children: [
            Expanded(
              flex: 2,
              child: OutlinedButton(
                onPressed: _isImporting ? null : () => setState(() => _currentStep = 0),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(46),
                  side: BorderSide(color: borderColor),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                child: const Text('Back / Reselect'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              flex: 3,
              child: FilledButton.icon(
                onPressed: (_isImporting || selectedCount == 0) ? null : _handleConfirmImport,
                icon: _isImporting
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                      )
                    : const Icon(Icons.download_done_rounded, size: 18),
                label: Text(
                  _isImporting ? 'Importing...' : 'Confirm Import ($selectedCount)',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.accent,
                  minimumSize: const Size.fromHeight(46),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildMetricBadge(String label, int count, Color color) {
    return Column(
      children: [
        Text(
          '$count',
          style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: color),
        ),
        Text(
          label,
          style: TextStyle(fontSize: 11, color: color, fontWeight: FontWeight.w500),
        ),
      ],
    );
  }

  Widget _buildRowCard({
    required StudentImportRow row,
    required bool isDark,
    required Color borderColor,
    required Color textPrimary,
    required Color textSecondary,
  }) {
    final hasErrors = row.errors.isNotEmpty;
    final isDup = row.isDuplicate;

    Color statusColor = const Color(0xFF16A34A);
    String statusText = 'Valid';
    if (hasErrors) {
      statusColor = AppColors.error;
      statusText = 'Errors';
    } else if (isDup) {
      statusColor = const Color(0xFFD97706);
      statusText = 'Duplicate (Skipped)';
    }

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      elevation: 0,
      color: isDark ? AppColors.darkSurfaceElevated : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(
          color: hasErrors ? AppColors.error : (isDup ? const Color(0xFFD97706) : borderColor),
          width: (hasErrors || isDup) ? 1.2 : 1,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                if (!hasErrors && !isDup)
                  Checkbox(
                    value: row.isSelected,
                    onChanged: (val) {
                      setState(() => row.isSelected = val ?? false);
                    },
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    visualDensity: VisualDensity.compact,
                  ),
                Text(
                  'Row ${row.rowNumber}: ',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: textSecondary),
                ),
                Expanded(
                  child: Text(
                    row.rawName.isNotEmpty ? '${row.rawName} (Roll #${row.rawRollNo})' : 'Empty Name',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: textPrimary),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: statusColor.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    statusText,
                    style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: statusColor),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'Batch: ${row.rawBatch.isNotEmpty ? row.rawBatch : "-"} • Phone: ${row.rawPhone.isNotEmpty ? row.rawPhone : "-"} • Parent: ${row.rawParentName.isNotEmpty ? row.rawParentName : "-"}',
              style: TextStyle(fontSize: 11, color: textSecondary),
            ),
            if (hasErrors) ...[
              const SizedBox(height: 6),
              ...row.errors.map(
                (err) => Row(
                  children: [
                    const Icon(Icons.cancel_outlined, size: 12, color: AppColors.error),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        err,
                        style: const TextStyle(fontSize: 11, color: AppColors.error, fontWeight: FontWeight.w500),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (isDup && !hasErrors) ...[
              const SizedBox(height: 4),
              Row(
                children: [
                  const Icon(Icons.info_outline, size: 12, color: Color(0xFFD97706)),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      'Roll #${row.rawRollNo} is already registered in "${row.rawBatch}". Policy: Skip.',
                      style: const TextStyle(fontSize: 11, color: Color(0xFFD97706)),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
