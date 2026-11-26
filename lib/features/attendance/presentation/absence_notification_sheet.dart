import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../state/app_state.dart';
import '../../../theme/app_theme.dart';
import '../../../core/ui/gradient_button.dart';

enum AbsenceAlertStatus {
  pending,
  launched,
  confirmedSent,
  skipped,
  failed,
  invalidPhone,
}

class AbsenteeQueueItem {
  final StudentModel student;
  final String parentName;
  final String rawPhone;
  final String cleanedPhone;
  final bool hasValidPhone;
  AbsenceAlertStatus status;
  String? errorMessage;

  AbsenteeQueueItem({
    required this.student,
    required this.parentName,
    required this.rawPhone,
    required this.cleanedPhone,
    required this.hasValidPhone,
    required this.status,
    this.errorMessage,
  });

  factory AbsenteeQueueItem.fromStudent(StudentModel s) {
    final parent = s.parentName.trim().isNotEmpty
        ? s.parentName.trim()
        : 'Parent';
    final raw = s.parentPhone.trim();
    final digits = raw.replaceAll(RegExp(r'\D'), '');
    final bool valid = digits.length >= 10;
    return AbsenteeQueueItem(
      student: s,
      parentName: parent,
      rawPhone: raw,
      cleanedPhone: digits,
      hasValidPhone: valid,
      status: valid
          ? AbsenceAlertStatus.pending
          : AbsenceAlertStatus.invalidPhone,
    );
  }
}

/// Clean Material 3 Modal Bottom Sheet for sequential WhatsApp absence alerts.
/// Features:
/// - Step-by-step queue with state tracking per student (Pending, Launched, Sent, Skipped, Invalid).
/// - Resumes cleanly when user returns from WhatsApp without restarting.
/// - Duplicate launches within the active queue are strictly prevented.
/// - Supports Skip, Retry, and user confirmation of message dispatch.
class AbsenceNotificationSheet extends StatefulWidget {
  final DateTime date;
  final String batchName;
  final List<StudentModel> absentStudents;

  const AbsenceNotificationSheet({
    super.key,
    required this.date,
    required this.batchName,
    required this.absentStudents,
  });

  static Future<void> show(
    BuildContext context, {
    required DateTime date,
    required String batchName,
    required List<StudentModel> absentStudents,
  }) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      constraints: const BoxConstraints(maxWidth: 640),
      builder: (ctx) => AbsenceNotificationSheet(
        date: date,
        batchName: batchName,
        absentStudents: absentStudents,
      ),
    );
  }

  @override
  State<AbsenceNotificationSheet> createState() =>
      _AbsenceNotificationSheetState();
}

class _AbsenceNotificationSheetState extends State<AbsenceNotificationSheet> {
  late final List<AbsenteeQueueItem> _queue;
  int _currentIndex = 0;
  bool _isLaunching = false;

  @override
  void initState() {
    super.initState();
    _queue = widget.absentStudents
        .map((s) => AbsenteeQueueItem.fromStudent(s))
        .toList();
    final firstPending = _queue.indexWhere(
      (i) => i.status == AbsenceAlertStatus.pending,
    );
    _currentIndex = firstPending != -1 ? firstPending : 0;
  }

  int get _sentCount =>
      _queue.where((i) => i.status == AbsenceAlertStatus.confirmedSent).length;
  int get _skippedCount =>
      _queue.where((i) => i.status == AbsenceAlertStatus.skipped).length;
  int get _invalidCount =>
      _queue.where((i) => i.status == AbsenceAlertStatus.invalidPhone).length;
  int get _remainingCount => _queue
      .where(
        (i) =>
            i.status == AbsenceAlertStatus.pending ||
            i.status == AbsenceAlertStatus.launched,
      )
      .length;
  bool get _isAllDone => _remainingCount == 0;

  void _advanceToNext() {
    final nextPending = _queue.indexWhere(
      (item) =>
          item.status == AbsenceAlertStatus.pending ||
          item.status == AbsenceAlertStatus.launched,
      _currentIndex + 1,
    );
    if (nextPending != -1) {
      _currentIndex = nextPending;
    } else {
      final anyPending = _queue.indexWhere(
        (item) =>
            item.status == AbsenceAlertStatus.pending ||
            item.status == AbsenceAlertStatus.launched,
      );
      if (anyPending != -1) {
        _currentIndex = anyPending;
      } else {
        _currentIndex = _queue.length;
      }
    }
  }

  Future<void> _launchWhatsApp(AbsenteeQueueItem item) async {
    if (!item.hasValidPhone || _isLaunching) return;

    setState(() => _isLaunching = true);

    final phoneDigits = item.cleanedPhone.length == 10
        ? '91${item.cleanedPhone}'
        : item.cleanedPhone;
    final msg =
        'Dear ${item.parentName},\n'
        'This is an attendance alert from RyuBreed Academia for ${item.student.name} (${item.student.batch}).\n'
        'Date: ${DateFormat("dd MMM yyyy").format(widget.date)}\n'
        'Status: Absent from class.\n\n'
        'Please contact the institute administration if you have questions.';

    final uri = Uri.parse(
      'https://wa.me/$phoneDigits?text=${Uri.encodeComponent(msg)}',
    );

    try {
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
        if (mounted) {
          setState(() {
            item.status = AbsenceAlertStatus.launched;
            item.errorMessage = null;
          });
        }
      } else {
        if (mounted) {
          setState(() {
            item.status = AbsenceAlertStatus.failed;
            item.errorMessage = 'WhatsApp application could not be opened.';
          });
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          item.status = AbsenceAlertStatus.failed;
          item.errorMessage = 'Failed to launch WhatsApp: $e';
        });
      }
    } finally {
      if (mounted) setState(() => _isLaunching = false);
    }
  }

  void _markConfirmedSent(AbsenteeQueueItem item) {
    setState(() {
      item.status = AbsenceAlertStatus.confirmedSent;
      _advanceToNext();
    });
  }

  void _skipStudent(AbsenteeQueueItem item) {
    setState(() {
      if (item.status != AbsenceAlertStatus.invalidPhone) {
        item.status = AbsenceAlertStatus.skipped;
      }
      _advanceToNext();
    });
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surfaceColor = isDark
        ? AppColors.darkSurface
        : AppColors.lightSurface;
    final borderColor = isDark ? AppColors.darkBorder : AppColors.lightBorder;
    final textPrimary = isDark
        ? AppColors.darkTextPrimary
        : AppColors.lightTextPrimary;
    final textSecondary = isDark
        ? AppColors.darkTextSecondary
        : AppColors.lightTextSecondary;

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
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.88,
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
                color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 14),

          // Header
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Absence Notifications Queue',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${DateFormat("dd MMM yyyy").format(widget.date)} • ${widget.batchName}',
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

          // Summary Progress Bar Chips
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              _buildProgressBadge(
                label: 'Sent',
                count: _sentCount,
                color: const Color(0xFF16A34A),
                isDark: isDark,
              ),
              _buildProgressBadge(
                label: 'Pending',
                count: _remainingCount,
                color: AppColors.accent,
                isDark: isDark,
              ),
              _buildProgressBadge(
                label: 'Skipped',
                count: _skippedCount + _invalidCount,
                color: textSecondary,
                isDark: isDark,
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Main Queue Body
          Flexible(
            child: SingleChildScrollView(
              child: _isAllDone
                  ? _buildCompletedView(
                      isDark,
                      textPrimary,
                      textSecondary,
                      borderColor,
                    )
                  : _buildActiveQueueView(
                      isDark,
                      surfaceColor,
                      borderColor,
                      textPrimary,
                      textSecondary,
                    ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildProgressBadge({
    required String label,
    required int count,
    required Color color,
    required bool isDark,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '$count',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              color: isDark
                  ? AppColors.darkTextSecondary
                  : AppColors.lightTextSecondary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActiveQueueView(
    bool isDark,
    Color surfaceColor,
    Color borderColor,
    Color textPrimary,
    Color textSecondary,
  ) {
    final activeItem = (_currentIndex >= 0 && _currentIndex < _queue.length)
        ? _queue[_currentIndex]
        : _queue.first;

    final isLaunched = activeItem.status == AbsenceAlertStatus.launched;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Active Student Card
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: isDark ? AppColors.darkSurfaceElevated : Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: isLaunched ? const Color(0xFF16A34A) : borderColor,
              width: isLaunched ? 1.5 : 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  CircleAvatar(
                    radius: 22,
                    backgroundColor: AppColors.error.withValues(alpha: 0.12),
                    child: Text(
                      activeItem.student.name.isNotEmpty
                          ? activeItem.student.name[0].toUpperCase()
                          : 'A',
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                        color: AppColors.error,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          activeItem.student.name,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: textPrimary,
                          ),
                        ),
                        Text(
                          'Roll #${activeItem.student.rollNo} • Batch: ${activeItem.student.batch}',
                          style: TextStyle(fontSize: 12, color: textSecondary),
                        ),
                      ],
                    ),
                  ),
                  _buildStatusBadge(activeItem.status),
                ],
              ),
              const SizedBox(height: 14),

              // Parent Info Row
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: isDark ? AppColors.darkBg : const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(
                          Icons.person_outline,
                          size: 16,
                          color: AppColors.accent,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          'Parent: ${activeItem.parentName}',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: textPrimary,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Icon(
                          activeItem.hasValidPhone
                              ? Icons.phone_outlined
                              : Icons.phone_disabled_outlined,
                          size: 16,
                          color: activeItem.hasValidPhone
                              ? const Color(0xFF16A34A)
                              : AppColors.error,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          activeItem.hasValidPhone
                              ? '+91 ${activeItem.cleanedPhone}'
                              : (activeItem.rawPhone.isNotEmpty
                                    ? activeItem.rawPhone
                                    : 'No phone number provided'),
                          style: TextStyle(
                            fontSize: 13,
                            color: activeItem.hasValidPhone
                                ? textPrimary
                                : AppColors.error,
                            fontWeight: activeItem.hasValidPhone
                                ? FontWeight.normal
                                : FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),

              if (activeItem.errorMessage != null) ...[
                const SizedBox(height: 10),
                Text(
                  activeItem.errorMessage!,
                  style: const TextStyle(fontSize: 12, color: AppColors.error),
                ),
              ],

              if (isLaunched) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFF16A34A).withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Row(
                    children: [
                      Icon(
                        Icons.check_circle_outline,
                        size: 16,
                        color: Color(0xFF16A34A),
                      ),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'WhatsApp was launched. Confirm sending to advance.',
                          style: TextStyle(
                            fontSize: 12,
                            color: Color(0xFF16A34A),
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],

              const SizedBox(height: 16),

              // Action Buttons for Active Student
              if (activeItem.hasValidPhone) ...[
                if (isLaunched) ...[
                  // Row 1: Primary confirmation action (full width)
                  SizedBox(
                    width: double.infinity,
                    height: 46,
                    child: AppGradientButton(
                      expand: true,
                      borderRadius: 10,
                      icon: const Icon(Icons.done_all, size: 18),
                      onPressed: () => _markConfirmedSent(activeItem),
                      child: const Text(
                        'Mark as Sent',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.2,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  // Row 2: Secondary & Skip actions side-by-side
                  Row(
                    children: [
                      Expanded(
                        child: SizedBox(
                          height: 42,
                          child: OutlinedButton.icon(
                            icon: _isLaunching
                                ? const SizedBox(
                                    width: 14,
                                    height: 14,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Color(0xFF16A34A),
                                    ),
                                  )
                                : const Icon(
                                    Icons.send_rounded,
                                    size: 16,
                                    color: Color(0xFF16A34A),
                                  ),
                            label: const Text(
                              'Re-open WhatsApp',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: Color(0xFF16A34A),
                              ),
                            ),
                            style: OutlinedButton.styleFrom(
                              side: const BorderSide(
                                color: Color(0xFF16A34A),
                                width: 1.2,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                            onPressed: _isLaunching
                                ? null
                                : () => _launchWhatsApp(activeItem),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      SizedBox(
                        height: 42,
                        child: OutlinedButton.icon(
                          icon: const Icon(Icons.skip_next_outlined, size: 16),
                          label: const Text(
                            'Skip',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: isDark
                                ? AppColors.darkTextSecondary
                                : AppColors.lightTextSecondary,
                            side: BorderSide(color: borderColor),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          onPressed: () => _skipStudent(activeItem),
                        ),
                      ),
                    ],
                  ),
                ] else ...[
                  // Initial Send Row: Open WhatsApp + Skip
                  Row(
                    children: [
                      Expanded(
                        child: SizedBox(
                          height: 46,
                          child: FilledButton.icon(
                            icon: _isLaunching
                                ? const SizedBox(
                                    width: 14,
                                    height: 14,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  )
                                : const Icon(Icons.send_rounded, size: 18),
                            label: Text(
                              activeItem.status == AbsenceAlertStatus.failed
                                  ? 'Retry WhatsApp'
                                  : 'Open WhatsApp',
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                letterSpacing: 0.2,
                              ),
                            ),
                            style: FilledButton.styleFrom(
                              backgroundColor: const Color(0xFF16A34A),
                              foregroundColor: Colors.white,
                              elevation: 0,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                            onPressed: _isLaunching
                                ? null
                                : () => _launchWhatsApp(activeItem),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      SizedBox(
                        height: 46,
                        child: OutlinedButton.icon(
                          icon: const Icon(Icons.skip_next_outlined, size: 16),
                          label: const Text(
                            'Skip',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: isDark
                                ? AppColors.darkTextSecondary
                                : AppColors.lightTextSecondary,
                            side: BorderSide(color: borderColor),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          onPressed: () => _skipStudent(activeItem),
                        ),
                      ),
                    ],
                  ),
                ],
              ] else ...[
                // Invalid Phone Row
                SizedBox(
                  width: double.infinity,
                  height: 46,
                  child: OutlinedButton.icon(
                    icon: const Icon(
                      Icons.phone_disabled_outlined,
                      size: 18,
                      color: AppColors.error,
                    ),
                    label: const Text(
                      'Skip (Invalid Phone Number)',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: AppColors.error,
                      ),
                    ),
                    style: OutlinedButton.styleFrom(
                      side: const BorderSide(
                        color: AppColors.error,
                        width: 1.2,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    onPressed: () => _skipStudent(activeItem),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 18),

        // Queue Checklist Header
        Text(
          'Queue Checklist (${_queue.length} Absentees)',
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: textSecondary,
          ),
        ),
        const SizedBox(height: 8),

        // Roster of items
        ..._queue.asMap().entries.map((entry) {
          final idx = entry.key;
          final item = entry.value;
          final isSelected = idx == _currentIndex;

          return Card(
            margin: const EdgeInsets.only(bottom: 6),
            color: isSelected
                ? AppColors.accent.withValues(alpha: 0.08)
                : surfaceColor,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
              side: BorderSide(
                color: isSelected ? AppColors.accent : borderColor,
                width: isSelected ? 1.5 : 1,
              ),
            ),
            child: ListTile(
              dense: true,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 2,
              ),
              title: Text(
                '${item.student.name} (#${item.student.rollNo})',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                  color: textPrimary,
                ),
              ),
              subtitle: Text(
                item.hasValidPhone
                    ? 'Parent: ${item.parentName} (${item.cleanedPhone})'
                    : 'Invalid parent contact',
                style: TextStyle(fontSize: 11, color: textSecondary),
              ),
              trailing: _buildStatusBadge(item.status),
              onTap: () {
                setState(() => _currentIndex = idx);
              },
            ),
          );
        }),
      ],
    );
  }

  Widget _buildCompletedView(
    bool isDark,
    Color textPrimary,
    Color textSecondary,
    Color borderColor,
  ) {
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: isDark ? AppColors.darkSurfaceElevated : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              color: const Color(0xFF16A34A).withValues(alpha: 0.15),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.done_all,
              color: Color(0xFF16A34A),
              size: 32,
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'Absence Alerts Completed',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: textPrimary,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Processed all ${_queue.length} absent students.\n$_sentCount confirmed sent • $_skippedCount skipped • $_invalidCount invalid numbers.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, color: textSecondary),
          ),
          const SizedBox(height: 20),
          AppGradientButton(
            borderRadius: 10,
            padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 12),
            onPressed: () => Navigator.pop(context),
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }

  Widget _buildStatusBadge(AbsenceAlertStatus status) {
    switch (status) {
      case AbsenceAlertStatus.confirmedSent:
        return const Chip(
          label: Text(
            'Sent',
            style: TextStyle(fontSize: 11, color: Color(0xFF16A34A)),
          ),
          backgroundColor: Color(0x1F16A34A),
          visualDensity: VisualDensity.compact,
          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
        );
      case AbsenceAlertStatus.launched:
        return const Chip(
          label: Text(
            'Launched',
            style: TextStyle(fontSize: 11, color: Color(0xFFF59E0B)),
          ),
          backgroundColor: Color(0x1FF59E0B),
          visualDensity: VisualDensity.compact,
          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
        );
      case AbsenceAlertStatus.skipped:
        return const Chip(
          label: Text(
            'Skipped',
            style: TextStyle(fontSize: 11, color: Colors.grey),
          ),
          backgroundColor: Color(0x1F9E9E9E),
          visualDensity: VisualDensity.compact,
          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
        );
      case AbsenceAlertStatus.invalidPhone:
        return const Chip(
          label: Text(
            'No Phone',
            style: TextStyle(fontSize: 11, color: AppColors.error),
          ),
          backgroundColor: Color(0x1FEF4444),
          visualDensity: VisualDensity.compact,
          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
        );
      case AbsenceAlertStatus.failed:
        return const Chip(
          label: Text(
            'Failed',
            style: TextStyle(fontSize: 11, color: AppColors.error),
          ),
          backgroundColor: Color(0x1FEF4444),
          visualDensity: VisualDensity.compact,
          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
        );
      case AbsenceAlertStatus.pending:
        return const Chip(
          label: Text(
            'Pending',
            style: TextStyle(fontSize: 11, color: AppColors.accent),
          ),
          backgroundColor: Color(0x1F0284C7),
          visualDensity: VisualDensity.compact,
          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
        );
    }
  }
}
