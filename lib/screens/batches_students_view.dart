import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../services/pdf_service.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../providers/app_providers.dart';
import '../widgets/glass_container.dart';
import 'pricing_tier_modal.dart';
import 'package:url_launcher/url_launcher.dart';

class BatchesStudentsView extends ConsumerStatefulWidget {
  final AppState state;

  const BatchesStudentsView({super.key, required this.state});

  @override
  ConsumerState<BatchesStudentsView> createState() => _BatchesStudentsViewState();
}

class _BatchesStudentsViewState extends ConsumerState<BatchesStudentsView> {
  int _subTabIndex = 0; // 0: Students, 1: Batches, 2: Attendance, 3: Fees
  String _searchQuery = '';
  final Set<String> _selectedStudentsForReport = {};

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final theme = ref.watch(themeModeProvider);
    final isDark = theme == ThemeMode.dark;
    
    final studentsAsync = ref.watch(studentsProvider);
    final batchesAsync = ref.watch(batchesProvider);
    
    final studentsList = studentsAsync.value ?? state.students;
    final batchesList = batchesAsync.value ?? state.batches;

    return Column(
      children: [
        // Sub-navigation segmented bar
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: isDark ? AppColors.darkSurface : AppColors.lightSurface,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(
                color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
              ),
            ),
            child: Row(
              children: [
                _buildSubTabItem('Students', 0, isDark),
                _buildSubTabItem('Batches', 1, isDark),
                _buildSubTabItem('Attendance', 2, isDark),
                _buildSubTabItem('Fee Ledger', 3, isDark),
              ],
            ),
          ),
        ),

        // Search Bar & Action Strip
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Row(
            children: [
              Expanded(
                child: Container(
                  height: 42,
                  decoration: BoxDecoration(
                    color: isDark ? AppColors.darkSurface : AppColors.lightSurface,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
                    ),
                  ),
                  child: TextField(
                    onChanged: (v) => setState(() => _searchQuery = v),
                    style: TextStyle(
                      fontSize: 13,
                      color: isDark ? Colors.white : Colors.black,
                    ),
                    decoration: InputDecoration(
                      prefixIcon: Icon(
                        Icons.search_rounded,
                        size: 18,
                        color: isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted,
                      ),
                      hintText: _subTabIndex == 0
                          ? 'Search student name, roll no...'
                          : _subTabIndex == 1
                              ? 'Search batch or room...'
                              : 'Filter list...',
                      hintStyle: TextStyle(
                        fontSize: 12,
                        color: isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted,
                      ),
                      border: InputBorder.none,
                      contentPadding: const EdgeInsets.symmetric(vertical: 10),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              if (_subTabIndex == 0)
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.accent,
                    foregroundColor: AppColors.accentDarkText,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  icon: const Icon(Icons.person_add_alt_1_rounded, size: 16),
                  label: const Text('Add', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                  onPressed: () => _showAddStudentModal(context),
                )
              else if (_subTabIndex == 1)
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.accent,
                    foregroundColor: AppColors.accentDarkText,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  icon: const Icon(Icons.add_home_work_rounded, size: 16),
                  label: const Text('New Batch', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                  onPressed: () => _showAddBatchModal(context),
                ),
            ],
          ),
        ),

        const SizedBox(height: 6),

        // Sub-Tab Content View
        Expanded(
          child: IndexedStack(
            index: _subTabIndex,
            children: [
              _buildStudentsList(studentsList, isDark),
              _buildBatchesList(batchesList, isDark),
              _buildAttendanceTracker(studentsList, isDark),
              _buildFeeLedger(studentsList, isDark),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildSubTabItem(String label, int index, bool isDark) {
    final isSelected = _subTabIndex == index;
    return Expanded(
      child: GestureDetector(
        onTap: () => setState(() => _subTabIndex = index),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(vertical: 7),
          decoration: BoxDecoration(
            color: isSelected
                ? (isDark ? AppColors.darkSurfaceElevated : Colors.white)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(20),
            border: isSelected ? Border.all(color: AppColors.accent, width: 1.2) : null,
          ),
          child: Center(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                color: isSelected
                    ? (isDark ? Colors.white : Colors.black)
                    : (isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary),
              ),
            ),
          ),
        ),
      ),
    );
  }

  // 1. Students List
  Widget _buildStudentsList(List<StudentModel> allStudents, bool isDark) {
    final list = allStudents.where((s) {
      if (_searchQuery.isEmpty) return true;
      return s.name.toLowerCase().contains(_searchQuery.toLowerCase()) ||
          s.rollNo.toLowerCase().contains(_searchQuery.toLowerCase()) ||
          s.batch.toLowerCase().contains(_searchQuery.toLowerCase());
    }).toList();

    return ListView.builder(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 100),
      itemCount: list.length,
      itemBuilder: (context, index) {
        final s = list[index];
        return GlassContainer(
          isDark: isDark,
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.all(14),
          child: InkWell(
            onTap: () => _showStudentProfileModal(context, s),
            borderRadius: BorderRadius.circular(20),
            child: Row(
              children: [
                // Avatar
                Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    color: isDark ? AppColors.darkSurfaceHover : AppColors.lightSurfaceHover,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
                    ),
                  ),
                  child: Center(
                    child: Text(s.avatarUrl, style: const TextStyle(fontSize: 22)),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            s.name,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                              color: isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: AppColors.accent.withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              s.rollNo,
                              style: const TextStyle(
                                fontSize: 9,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFF84CC16),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        s.batch,
                        style: TextStyle(
                          fontSize: 11,
                          color: isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Text(
                            'Attn: ${s.attendancePct}%',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: s.attendancePct >= 85 ? const Color(0xFF22C55E) : Colors.orangeAccent,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Text(
                            s.feeDue == 0 ? 'Fees: Paid' : 'Due: ₹${s.feeDue.toInt()}',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: s.feeDue == 0 ? const Color(0xFF22C55E) : const Color(0xFFEF4444),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                Icon(
                  Icons.arrow_forward_ios_rounded,
                  size: 14,
                  color: isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted,
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  // 2. Batches List
  Widget _buildBatchesList(List<BatchModel> batches, bool isDark) {
    return ListView.builder(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 100),
      itemCount: batches.length,
      itemBuilder: (context, index) {
        final b = batches[index];
        return GlassContainer(
          isDark: isDark,
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: b.badgeColor.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      b.subject,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: b.badgeColor,
                      ),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: isDark ? AppColors.darkSurfaceHover : AppColors.lightSurfaceHover,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.meeting_room_rounded, size: 12, color: AppColors.accent),
                        const SizedBox(width: 4),
                        Text(
                          b.room,
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                            color: isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                b.name,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary,
                ),
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  Icon(
                    Icons.access_time_filled_rounded,
                    size: 13,
                    color: isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    b.time,
                    style: TextStyle(
                      fontSize: 11,
                      color: isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary,
                    ),
                  ),
                  const Spacer(),
                  Icon(
                    Icons.person_pin_rounded,
                    size: 13,
                    color: isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    b.teacher,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Capacity: ${b.enrolled} / ${b.capacity} Students',
                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
                  ),
                  Text(
                    '${((b.enrolled / b.capacity) * 100).toInt()}% Full',
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: AppColors.accent,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: b.enrolled / b.capacity,
                  backgroundColor: isDark ? AppColors.darkSurfaceHover : AppColors.lightSurfaceHover,
                  valueColor: const AlwaysStoppedAnimation<Color>(AppColors.accent),
                  minHeight: 5,
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  // 3. Attendance Tracker
  Widget _buildAttendanceTracker(List<StudentModel> students, bool isDark) {
    if (students.isEmpty) {
      return _buildEmptyState(
        icon: Icons.checklist_rounded,
        title: 'No Students to Track',
        subtitle: 'Enroll students into batches to take daily attendance.',
        buttonLabel: 'Enroll First Student',
        onAction: () => _showAddStudentModal(context),
        isDark: isDark,
      );
    }

    final presentCount = students.where((s) => s.attendanceToday == 'Present').length;
    final absentCount = students.where((s) => s.attendanceToday == 'Absent').length;
    final lateCount = students.where((s) => s.attendanceToday == 'Late').length;

    final isAllSelected = students.isNotEmpty && _selectedStudentsForReport.length == students.length;

    return Column(
      children: [
        // Summary Bar
        Container(
          margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: isDark ? AppColors.darkSurface : AppColors.lightSurface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              _buildAttendanceStatChip('Present', '$presentCount', const Color(0xFF22C55E)),
              _buildAttendanceStatChip('Absent', '$absentCount', const Color(0xFFEF4444)),
              _buildAttendanceStatChip('Late', '$lateCount', const Color(0xFFF59E0B)),
            ],
          ),
        ),

        // Bulk Attendance & Sync Action Strip
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFF22C55E),
                    side: const BorderSide(color: Color(0xFF22C55E), width: 1),
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  icon: const Icon(Icons.done_all_rounded, size: 14),
                  label: const Text('All Present', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
                  onPressed: () {
                    for (final s in students) {
                      widget.state.updateStudentAttendance(s.id, 'Present');
                    }
                    ref.invalidate(studentsProvider);
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('All marked Present locally!'),
                        duration: Duration(seconds: 2),
                        behavior: SnackBarBehavior.floating,
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFFEF4444),
                    side: const BorderSide(color: Color(0xFFEF4444), width: 1),
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  icon: const Icon(Icons.close_rounded, size: 14),
                  label: const Text('All Absent', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
                  onPressed: () {
                    for (final s in students) {
                      widget.state.updateStudentAttendance(s.id, 'Absent');
                    }
                    ref.invalidate(studentsProvider);
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('All marked Absent locally!'),
                        duration: Duration(seconds: 2),
                        behavior: SnackBarBehavior.floating,
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),

        // WhatsApp Report Action Strip
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Row(
            children: [
              Checkbox(
                value: isAllSelected,
                activeColor: const Color(0xFF10B981),
                onChanged: (val) {
                  setState(() {
                    if (val == true) {
                      _selectedStudentsForReport.addAll(students.map((s) => s.id));
                    } else {
                      _selectedStudentsForReport.clear();
                    }
                  });
                },
              ),
              const Text('Select All', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
              const Spacer(),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF10B981),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  elevation: 0,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                ),
                icon: const Icon(Icons.send_rounded, size: 14),
                label: Text('Send Report (${_selectedStudentsForReport.length})', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800)),
                onPressed: _selectedStudentsForReport.isEmpty
                    ? null
                    : () {
                        if (!widget.state.hasSmartLicense) {
                          showModalBottomSheet(
                            context: context,
                            isScrollControlled: true,
                            backgroundColor: Colors.transparent,
                            builder: (c) => PricingTierModal(state: widget.state),
                          );
                          return;
                        }
                        _sendBulkWhatsAppReports(_selectedStudentsForReport.toList());
                        setState(() {
                          _selectedStudentsForReport.clear();
                        });
                      },
              ),
              const SizedBox(width: 8),
              // Sync button — gated behind ₹99 Core tier
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.accent,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  elevation: 0,
                ),
                icon: const Icon(Icons.cloud_upload_outlined, size: 14),
                label: const Text('Sync', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800)),
                onPressed: () {
                  if (!widget.state.hasCoreLicense) {
                    showModalBottomSheet(
                      context: context,
                      isScrollControlled: true,
                      backgroundColor: Colors.transparent,
                      builder: (c) => PricingTierModal(state: widget.state),
                    );
                    return;
                  }
                  _performSync();
                },
              ),
            ],
          ),
        ),

        Expanded(
          child: ListView.builder(
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 100),
            itemCount: students.length,
            itemBuilder: (context, index) {
              final s = students[index];
              return Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: isDark ? AppColors.darkSurface : AppColors.lightSurface,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
                  ),
                ),
                child: Row(
                  children: [
                    Checkbox(
                      value: _selectedStudentsForReport.contains(s.id),
                      activeColor: const Color(0xFF10B981),
                      onChanged: (val) {
                        setState(() {
                          if (val == true) {
                            _selectedStudentsForReport.add(s.id);
                          } else {
                            _selectedStudentsForReport.remove(s.id);
                          }
                        });
                      },
                    ),
                    Text(s.avatarUrl, style: const TextStyle(fontSize: 20)),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            s.name,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary,
                            ),
                          ),
                          Text(
                            'Roll: ${s.rollNo} • ${s.batch}',
                            style: TextStyle(
                              fontSize: 10,
                              color: isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    // Attendance Toggle Buttons
                    Row(
                      children: [
                        _buildAttendanceBtn('P', s.attendanceToday == 'Present', const Color(0xFF22C55E), () {
                          widget.state.updateStudentAttendance(s.id, 'Present');
                          ref.invalidate(studentsProvider);
                        }),
                        const SizedBox(width: 6),
                        _buildAttendanceBtn('L', s.attendanceToday == 'Late', const Color(0xFFF59E0B), () {
                          widget.state.updateStudentAttendance(s.id, 'Late');
                          ref.invalidate(studentsProvider);
                        }),
                        const SizedBox(width: 6),
                        _buildAttendanceBtn('A', s.attendanceToday == 'Absent', const Color(0xFFEF4444), () {
                          widget.state.updateStudentAttendance(s.id, 'Absent');
                          ref.invalidate(studentsProvider);
                        }),
                        const SizedBox(width: 6),
                        // PDF Report — gated behind ₹199 Smart
                        GestureDetector(
                          onTap: () => _generateParentReportForStudent(s),
                          child: Container(
                            padding: const EdgeInsets.all(7),
                            decoration: BoxDecoration(
                              color: AppColors.accentLight,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: AppColors.accentSubtle),
                            ),
                            child: const Icon(
                              Icons.picture_as_pdf_rounded,
                              size: 16,
                              color: AppColors.accent,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  void _performSync() async {
    final messenger = ScaffoldMessenger.of(context);
    messenger.showSnackBar(
      const SnackBar(
        content: Text('Syncing attendance to Firebase...'),
        duration: Duration(seconds: 1),
        behavior: SnackBarBehavior.floating,
      ),
    );
    final res = await widget.state.syncToFirebaseWithComparison();
    if (res['success'] == true) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Synced! Quota preserved with single-entry batch upload.'),
          backgroundColor: Color(0xFF10B981),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _sendBulkWhatsAppReports(List<String> studentIds) async {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Launching WhatsApp for ${studentIds.length} parents...')),
    );
    for (String id in studentIds) {
      final s = widget.state.students.firstWhere((st) => st.id == id, orElse: () => widget.state.students.first);
      final phone = s.parentPhone.replaceAll(RegExp(r'\D'), '');
      if (phone.isEmpty) continue;
      
      final String msg = 'Dear ${s.parentName},\nThis is an attendance update from RyuBreed Academia for ${s.name}.\nDate: ${DateTime.now().toLocal().toString().split(' ')[0]}\nStatus: ${s.attendanceToday}\n\nThank you.';
      final Uri uri = Uri.parse('https://wa.me/91$phone?text=${Uri.encodeComponent(msg)}');
      
      try {
        if (await canLaunchUrl(uri)) {
          await launchUrl(uri, mode: LaunchMode.externalApplication);
        }
      } catch (e) {
        debugPrint('Error launching WhatsApp for $phone: $e');
      }
      // Brief pause between launches
      await Future.delayed(const Duration(milliseconds: 500));
    }
  }

  void _generateParentReportForStudent(StudentModel s) async {
    if (!widget.state.hasSmartLicense) {
      showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (c) => PricingTierModal(state: widget.state),
      );
      return;
    }

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Generating PDF Report for ${s.name}...'),
        behavior: SnackBarBehavior.floating,
      ),
    );

    try {
      await PdfService.instance.printOrShareParentReport(
        instituteName: widget.state.instituteName,
        student: s,
        recentClasswork: widget.state.homeworks,
        recentTests: widget.state.tests,
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error generating report: $e'), backgroundColor: Colors.red),
      );
    }
  }

  Widget _buildAttendanceStatChip(String title, String count, Color color) {
    return Row(
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Text(
          '$title: ',
          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
        ),
        Text(
          count,
          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w900, color: color),
        ),
      ],
    );
  }

  Widget _buildAttendanceBtn(String label, bool isSelected, Color activeColor, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        width: 32,
        height: 32,
        decoration: BoxDecoration(
          color: isSelected ? activeColor : Colors.transparent,
          shape: BoxShape.circle,
          border: Border.all(
            color: isSelected ? activeColor : const Color(0xFF3F3F46),
            width: 1.2,
          ),
        ),
        child: Center(
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: isSelected ? Colors.black : const Color(0xFFA1A1AA),
            ),
          ),
        ),
      ),
    );
  }

  // 4. Fee Ledger & Payments
  Widget _buildFeeLedger(List<StudentModel> students, bool isDark) {
    // Fee Ledger is a Smart (₹199) feature
    if (!widget.state.hasSmartLicense) {
      return _buildEmptyState(
        icon: Icons.monetization_on_outlined,
        title: 'Fee Ledger — Smart Plan',
        subtitle: 'Upgrade to Smart (₹199/mo) to track student fees, collect payments, and generate PDF receipts.',
        buttonLabel: 'View Plans',
        onAction: () {
          showModalBottomSheet(
            context: context,
            isScrollControlled: true,
            backgroundColor: Colors.transparent,
            builder: (c) => PricingTierModal(state: widget.state),
          );
        },
        isDark: isDark,
      );
    }

    return ListView.builder(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 100),
      itemCount: students.length,
      itemBuilder: (context, index) {
        final s = students[index];
        final hasDue = s.feeDue > 0;

        return GlassContainer(
          isDark: isDark,
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(s.avatarUrl, style: const TextStyle(fontSize: 20)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          s.name,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                            color: isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary,
                          ),
                        ),
                        Text(
                          '${s.batch} • Roll ${s.rollNo}',
                          style: TextStyle(
                            fontSize: 10,
                            color: isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: (hasDue ? const Color(0xFFEF4444) : const Color(0xFF22C55E)).withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      hasDue ? 'Due: ₹${s.feeDue.toInt()}' : 'Paid in Full',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: hasDue ? const Color(0xFFEF4444) : const Color(0xFF22C55E),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Paid: ₹${s.feePaid.toInt()}  |  Cycle: Monthly Q3',
                    style: TextStyle(
                      fontSize: 11,
                      color: isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted,
                    ),
                  ),
                  Row(
                    children: [
                      if (hasDue)
                        ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.accent,
                            foregroundColor: AppColors.accentDarkText,
                            elevation: 0,
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                          onPressed: () => _showRecordPaymentModal(context, s),
                          child: const Text('Collect', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800)),
                        ),
                      const SizedBox(width: 6),
                      OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          side: BorderSide(color: isDark ? AppColors.darkBorder : AppColors.lightBorder),
                        ),
                        onPressed: () => _showReceiptModal(context, s),
                        child: Text(
                          'Receipt',
                          style: TextStyle(
                            fontSize: 11,
                            color: isDark ? Colors.white : Colors.black,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  // Modals
  void _showStudentProfileModal(BuildContext context, StudentModel s) {
    final isDark = widget.state.isDarkMode;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: isDark ? AppColors.darkSurfaceElevated : Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Container(
                    width: 54,
                    height: 54,
                    decoration: BoxDecoration(
                      color: isDark ? AppColors.darkSurfaceHover : AppColors.lightSurfaceHover,
                      shape: BoxShape.circle,
                    ),
                    child: Center(child: Text(s.avatarUrl, style: const TextStyle(fontSize: 28))),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          s.name,
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary,
                          ),
                        ),
                        Text(
                          'ID: ${s.id} • Roll: ${s.rollNo}',
                          style: TextStyle(
                            fontSize: 12,
                            color: isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: const Color(0xFF22C55E).withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Text(
                      'ACTIVE',
                      style: TextStyle(fontSize: 10, fontWeight: FontWeight.w900, color: Color(0xFF22C55E)),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              const Divider(),
              const SizedBox(height: 10),
              _buildProfileRow('Enrolled Batch:', s.batch, isDark),
              _buildProfileRow('Parent / Guardian:', '${s.parentName} (${s.parentPhone})', isDark),
              _buildProfileRow('Contact Phone:', s.phone, isDark),
              _buildProfileRow('Attendance Status:', '${s.attendancePct}% (${s.attendanceToday} today)', isDark),
              _buildProfileRow('Fee Balance:', 'Due: ₹${s.feeDue.toInt()}  |  Paid: ₹${s.feePaid.toInt()}', isDark),
              _buildProfileRow('Recent Exam Rank:', s.recentRank, isDark),
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        side: const BorderSide(color: Color(0xFF22C55E)),
                      ),
                      icon: const Icon(Icons.chat_bubble_rounded, size: 16, color: Color(0xFF22C55E)),
                      label: const Text('WhatsApp Parent', style: TextStyle(fontSize: 12, color: Color(0xFF22C55E))),
                      onPressed: () {
                        Navigator.pop(ctx);
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text('Opening WhatsApp chat with ${s.parentName}...')),
                        );
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.accent,
                        foregroundColor: AppColors.accentDarkText,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        elevation: 0,
                      ),
                      icon: const Icon(Icons.receipt_long_rounded, size: 16),
                      label: const Text('View Card', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                      onPressed: () {
                        Navigator.pop(ctx);
                        _showReceiptModal(context, s);
                      },
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildProfileRow(String label, String value, bool isDark) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 130,
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _showRecordPaymentModal(BuildContext context, StudentModel s) {
    final isDark = widget.state.isDarkMode;
    final controller = TextEditingController(text: s.feeDue.toInt().toString());

    showDialog(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          backgroundColor: isDark ? AppColors.darkSurfaceElevated : Colors.white,
          title: Text(
            'Record Fee Payment',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary,
            ),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Student: ${s.name} (${s.rollNo})', style: const TextStyle(fontSize: 13)),
              const SizedBox(height: 6),
              Text('Total Outstanding: ₹${s.feeDue.toInt()}', style: const TextStyle(fontSize: 12, color: Colors.redAccent)),
              const SizedBox(height: 14),
              TextField(
                controller: controller,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: 'Payment Amount (₹)',
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () {
                controller.dispose();
                Navigator.pop(ctx);
              },
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.accent,
                foregroundColor: AppColors.accentDarkText,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              onPressed: () {
                final amount = double.tryParse(controller.text) ?? 0.0;
                widget.state.recordFeePayment(s.id, amount);
                ref.invalidate(studentsProvider);
                controller.dispose();
                Navigator.pop(ctx);
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text('Payment of ₹${amount.toInt()} recorded for ${s.name}!'),
                    behavior: SnackBarBehavior.floating,
                  ),
                );
              },
              child: const Text('Confirm Payment', style: TextStyle(fontWeight: FontWeight.w800)),
            ),
          ],
        );
      },
    );
  }

  void _showReceiptModal(BuildContext context, StudentModel s) {
    final isDark = widget.state.isDarkMode;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: isDark ? AppColors.darkSurfaceElevated : Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) {
        return Padding(
          padding: const EdgeInsets.all(22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
              const SizedBox(height: 16),
              const Icon(Icons.receipt_long_rounded, size: 36, color: AppColors.accent),
              const SizedBox(height: 8),
              const Text(
                'RyuBreed Academia',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
              ),
              const Text(
                'Official Tuition Fee Receipt',
                style: TextStyle(fontSize: 12, color: Color(0xFF84CC16), fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: isDark ? AppColors.darkSurface : AppColors.lightSurface,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: isDark ? AppColors.darkBorder : AppColors.lightBorder),
                ),
                child: Column(
                  children: [
                    _buildReceiptRow('Receipt No:', 'REC-2026-9812'),
                    _buildReceiptRow('Date:', '26 Sep 2026'),
                    _buildReceiptRow('Student:', s.name),
                    _buildReceiptRow('Roll No:', s.rollNo),
                    _buildReceiptRow('Batch:', s.batch),
                    _buildReceiptRow('Amount Paid:', '₹${s.feePaid.toInt()}'),
                    _buildReceiptRow('Remaining Due:', '₹${s.feeDue.toInt()}'),
                    _buildReceiptRow('Status:', s.feeDue == 0 ? 'Fully Paid' : 'Partial Paid'),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.accent,
                    foregroundColor: AppColors.accentDarkText,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  icon: const Icon(Icons.share_rounded),
                  label: const Text('Share Receipt on WhatsApp', style: TextStyle(fontWeight: FontWeight.w800)),
                  onPressed: () {
                    Navigator.pop(ctx);
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Receipt shared with parent!')),
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildReceiptRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: const TextStyle(fontSize: 11, color: Color(0xFFA1A1AA))),
          Text(value, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800)),
        ],
      ),
    );
  }

  void _showAddStudentModal(BuildContext context) {
    final nameCtrl = TextEditingController();
    final batchCtrl = TextEditingController();
    final rollCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: widget.state.isDarkMode ? AppColors.darkSurfaceElevated : Colors.white,
        title: const Text('Enroll New Student', style: TextStyle(fontWeight: FontWeight.w800)),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'Student Name')),
              TextField(controller: batchCtrl, decoration: const InputDecoration(labelText: 'Batch Name')),
              TextField(controller: rollCtrl, decoration: const InputDecoration(labelText: 'Roll No')),
              TextField(controller: phoneCtrl, decoration: const InputDecoration(labelText: 'Phone Number')),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () {
              if (nameCtrl.text.isNotEmpty && batchCtrl.text.isNotEmpty) {
                final newStudent = StudentModel(
                  id: 'STU-${DateTime.now().millisecondsSinceEpoch}',
                  name: nameCtrl.text,
                  batch: batchCtrl.text,
                  rollNo: rollCtrl.text,
                  phone: phoneCtrl.text,
                  parentName: '',
                  parentPhone: '',
                  attendancePct: 0.0,
                  feeDue: 0.0,
                  feePaid: 0.0,
                  avatarUrl: '',
                  recentRank: '-',
                );
                widget.state.addStudentLocally(newStudent);
                ref.invalidate(studentsProvider);
                Navigator.pop(ctx);
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Student Added!')));
              }
            },
            child: const Text('Enroll'),
          ),
        ],
      ),
    );
  }

  void _showAddBatchModal(BuildContext context) {
    final nameCtrl = TextEditingController();
    final subjectCtrl = TextEditingController();
    final teacherCtrl = TextEditingController();
    final roomCtrl = TextEditingController();
    final timeCtrl = TextEditingController();

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: widget.state.isDarkMode ? AppColors.darkSurfaceElevated : Colors.white,
        title: const Text('Create New Batch', style: TextStyle(fontWeight: FontWeight.w800)),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'Batch Name (e.g. XI Science)')),
              TextField(controller: subjectCtrl, decoration: const InputDecoration(labelText: 'Subject (e.g. Physics)')),
              TextField(controller: teacherCtrl, decoration: const InputDecoration(labelText: 'Teacher Name')),
              TextField(controller: roomCtrl, decoration: const InputDecoration(labelText: 'Room/Hall')),
              TextField(controller: timeCtrl, decoration: const InputDecoration(labelText: 'Timing (e.g. 10:00 AM)')),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () {
              if (nameCtrl.text.isNotEmpty) {
                final newBatch = BatchModel(
                  id: 'BAT-${DateTime.now().millisecondsSinceEpoch}',
                  name: nameCtrl.text,
                  subject: subjectCtrl.text,
                  teacher: teacherCtrl.text,
                  room: roomCtrl.text,
                  time: timeCtrl.text,
                  capacity: 40,
                  enrolled: 0,
                  badgeColor: const Color(0xFF38BDF8),
                );
                widget.state.addBatchLocally(newBatch);
                ref.invalidate(batchesProvider);
                Navigator.pop(ctx);
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Batch Created!')));
              }
            },
            child: const Text('Create'),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState({
    required IconData icon,
    required String title,
    required String subtitle,
    required String buttonLabel,
    required VoidCallback onAction,
    required bool isDark,
  }) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 64, color: isDark ? AppColors.darkBorder : AppColors.lightBorder),
            const SizedBox(height: 16),
            Text(
              title,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                color: isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary,
              ),
            ),
            const SizedBox(height: 24),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.accent,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              ),
              onPressed: onAction,
              child: Text(buttonLabel, style: const TextStyle(fontWeight: FontWeight.w800)),
            ),
          ],
        ),
      ),
    );
  }
}
