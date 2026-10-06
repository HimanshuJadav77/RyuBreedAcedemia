import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../providers/app_providers.dart';
import '../widgets/glass_container.dart';

class TeachingTestsView extends ConsumerStatefulWidget {
  final AppState state;

  const TeachingTestsView({super.key, required this.state});

  @override
  ConsumerState<TeachingTestsView> createState() => _TeachingTestsViewState();
}

class _TeachingTestsViewState extends ConsumerState<TeachingTestsView> {
  int _subTabIndex = 0; // 0: Homework, 1: Tests & Marks, 2: Study Material, 3: Timetable
  String _selectedDay = 'Mon';

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final theme = ref.watch(themeModeProvider);
    final isDark = theme == ThemeMode.dark;
    
    final homeworksAsync = ref.watch(homeworksProvider);
    final testsAsync = ref.watch(testsProvider);
    final batchesAsync = ref.watch(batchesProvider);
    
    final homeworksList = homeworksAsync.value ?? state.homeworks;
    final testsList = testsAsync.value ?? state.tests;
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
                _buildSubTabItem('Homework', 0, isDark),
                _buildSubTabItem('Tests & Ranks', 1, isDark),
                _buildSubTabItem('Study Notes', 2, isDark),
                _buildSubTabItem('Timetable', 3, isDark),
              ],
            ),
          ),
        ),

        // Sub-Tab Content View
        Expanded(
          child: IndexedStack(
            index: _subTabIndex,
            children: [
              _buildHomeworkTab(homeworksList, isDark),
              _buildTestsAndRanksTab(testsList, isDark),
              _buildStudyMaterialTab(homeworksList, isDark),
              _buildTimetableTab(batchesList, isDark),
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

  // 1. Homework Tab
  Widget _buildHomeworkTab(List<HomeworkModel> homeworks, bool isDark) {
    final list = homeworks;

    return ListView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 100),
      children: [
        // Action Bar
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Homework & Assignments',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary,
                  ),
                ),
                Text(
                  'Track completions & PDF attachments',
                  style: TextStyle(
                    fontSize: 11,
                    color: isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted,
                  ),
                ),
              ],
            ),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.accent,
                foregroundColor: AppColors.accentDarkText,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              icon: const Icon(Icons.add, size: 16),
              label: const Text('Assign', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800)),
              onPressed: () => _showAssignHomeworkModal(context),
            ),
          ],
        ),

        const SizedBox(height: 12),

        if (list.isEmpty)
          GlassContainer(
            isDark: isDark,
            padding: const EdgeInsets.all(28),
            child: Column(
              children: [
                const Icon(Icons.assignment_outlined, size: 36, color: AppColors.accent),
                const SizedBox(height: 12),
                const Text('No Homework Assigned', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                const SizedBox(height: 4),
                Text(
                  'Create assignments with deadlines and attach reference materials for students.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary),
                ),
              ],
            ),
          )
        else
          ...list.map((hw) {
          final pct = hw.total > 0 ? hw.submitted / hw.total : 0.0;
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
                        color: AppColors.blueSmart.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        hw.subject,
                        style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: AppColors.blueSmart),
                      ),
                    ),
                    Row(
                      children: [
                        const Icon(Icons.timer_outlined, size: 12, color: Colors.orangeAccent),
                        const SizedBox(width: 4),
                        Text(
                          hw.deadline,
                          style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: Colors.orangeAccent),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  hw.title,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  hw.batch,
                  style: TextStyle(
                    fontSize: 11,
                    color: isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary,
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Submission Progress:',
                      style: TextStyle(
                        fontSize: 11,
                        color: isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted,
                      ),
                    ),
                    Text(
                      '${hw.submitted} / ${hw.total} Students (${(pct * 100).toInt()}%)',
                      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: AppColors.accent),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: pct,
                    backgroundColor: isDark ? AppColors.darkSurfaceHover : AppColors.lightSurfaceHover,
                    valueColor: const AlwaysStoppedAnimation<Color>(AppColors.accent),
                    minHeight: 5,
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: hw.attachments.map((att) {
                    return Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: isDark ? AppColors.darkSurfaceHover : AppColors.lightSurfaceHover,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.picture_as_pdf_rounded, size: 12, color: Colors.redAccent),
                          const SizedBox(width: 4),
                          Text(att, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w600)),
                        ],
                      ),
                    );
                  }).toList(),
                ),
              ],
            ),
          );
        }),
      ],
    );
  }

  // 2. Tests & Ranks Tab
  Widget _buildTestsAndRanksTab(List<TestModel> tests, bool isDark) {
    return ListView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 100),
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Assessments & Rank Lists',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary,
                  ),
                ),
                Text(
                  'Subject-wise marks & report cards',
                  style: TextStyle(
                    fontSize: 11,
                    color: isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted,
                  ),
                ),
              ],
            ),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.accent,
                foregroundColor: AppColors.accentDarkText,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              icon: const Icon(Icons.note_add_rounded, size: 16),
              label: const Text('New Test', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800)),
              onPressed: () => _showNewTestModal(context),
            ),
          ],
        ),

        const SizedBox(height: 12),

        if (tests.isEmpty)
          GlassContainer(
            isDark: isDark,
            padding: const EdgeInsets.all(28),
            child: Column(
              children: [
                const Icon(Icons.note_alt_outlined, size: 36, color: AppColors.accent),
                const SizedBox(height: 12),
                const Text('No Tests Scheduled Yet', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                const SizedBox(height: 4),
                Text(
                  'Schedule unit tests, publish marks, and rank top performers across your batches.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary),
                ),
              ],
            ),
          )
        else
          ...tests.map((t) {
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
                          color: (t.status == 'Evaluated' ? const Color(0xFF22C55E) : Colors.orangeAccent).withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          t.status,
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            color: t.status == 'Evaluated' ? const Color(0xFF22C55E) : Colors.orangeAccent,
                          ),
                        ),
                      ),
                      Text(
                        t.date,
                        style: TextStyle(
                          fontSize: 11,
                          color: isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    t.title,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      color: isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${t.subject} • ${t.batch} • Total Marks: ${t.totalMarks}',
                    style: TextStyle(
                      fontSize: 11,
                      color: isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      const Icon(Icons.emoji_events_rounded, color: Colors.amber, size: 16),
                      const SizedBox(width: 6),
                      Text(
                        'Rank 1: ${t.topPerformer}',
                        style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                      ),
                      const Spacer(),
                      OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          side: BorderSide(color: isDark ? AppColors.darkBorder : AppColors.lightBorder),
                        ),
                        onPressed: () => _showReportCardPreview(context, t),
                        child: const Text('Report Card', style: TextStyle(fontSize: 11)),
                      ),
                    ],
                  ),
                ],
              ),
            );
          }),

        const SizedBox(height: 10),

        // Live Leaderboard / Rank List
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: isDark ? AppColors.darkSurface : AppColors.lightSurface,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(
              color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  Icon(Icons.workspace_premium_rounded, color: AppColors.accent, size: 20),
                  SizedBox(width: 8),
                  Text(
                    'Institute Academic Honor Roll',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (widget.state.students.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    'No student performance records available yet. Top scoring students will appear here.',
                    style: TextStyle(fontSize: 12, color: Colors.grey, height: 1.3),
                  ),
                )
              else ...[
                if (widget.state.students.isNotEmpty)
                  _buildRankRow(1, widget.state.students[0].name, '${widget.state.students[0].attendancePct.toStringAsFixed(0)}% Score', '🥇 Gold Medal', Colors.amber),
                if (widget.state.students.length > 1)
                  _buildRankRow(2, widget.state.students[1].name, '${widget.state.students[1].attendancePct.toStringAsFixed(0)}% Score', '🥈 Silver Medal', Colors.grey),
                if (widget.state.students.length > 2)
                  _buildRankRow(3, widget.state.students[2].name, '${widget.state.students[2].attendancePct.toStringAsFixed(0)}% Score', '🥉 Bronze Medal', Colors.brown),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildRankRow(int rank, String name, String score, String badge, Color badgeColor) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Container(
            width: 24,
            height: 24,
            decoration: BoxDecoration(
              color: badgeColor.withValues(alpha: 0.15),
              shape: BoxShape.circle,
            ),
            child: Center(
              child: Text(
                '$rank',
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: badgeColor),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(name, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
          ),
          Text(score, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.accent)),
        ],
      ),
    );
  }

  // 3. Study Material Tab
  Widget _buildStudyMaterialTab(List<HomeworkModel> homeworks, bool isDark) {
    // Dynamically generate study materials from homework attachments
    final materials = <Map<String, String>>[];
    for (final hw in homeworks) {
      for (final attachment in hw.attachments) {
        materials.add({
          'title': attachment, // Using attachment name as title
          'type': attachment.endsWith('.zip') ? 'ZIP' : 'PDF',
          'size': '2.1 MB', // Mock size since we don't have it in model
          'subj': hw.subject,
        });
      }
    }

    return ListView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 100),
      children: [
        Text(
          'Digital Notes & Resource Library',
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w800,
            color: isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary,
          ),
        ),
        Text(
          'Instant cloud sharing for students and parents',
          style: TextStyle(
            fontSize: 11,
            color: isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted,
          ),
        ),
        const SizedBox(height: 14),
        if (materials.isEmpty)
          GlassContainer(
            isDark: isDark,
            padding: const EdgeInsets.all(28),
            child: Column(
              children: [
                const Icon(Icons.picture_as_pdf_outlined, size: 36, color: AppColors.accent),
                const SizedBox(height: 12),
                const Text('No Study Materials Found', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                const SizedBox(height: 4),
                Text(
                  'Attach PDFs to homework assignments to make them appear here.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary),
                ),
              ],
            ),
          )
        else
          ...materials.map((m) {
            return GlassContainer(
              isDark: isDark,
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.redAccent.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Icon(
                      m['type'] == 'ZIP' ? Icons.folder_zip_rounded : Icons.picture_as_pdf_rounded,
                      color: Colors.redAccent,
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          m['title']!,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${m['subj']} • ${m['size']}',
                          style: TextStyle(
                            fontSize: 11,
                            color: isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.download_rounded, color: AppColors.accent),
                    onPressed: () {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('Downloading ${m['title']}...')),
                      );
                    },
                  ),
                ],
              ),
            );
          }),
      ],
    );
  }

  // 4. Timetable Tab
  Widget _buildTimetableTab(List<BatchModel> batches, bool isDark) {
    final days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];

    return ListView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 100),
      children: [
        Text(
          'Weekly Master Timetable',
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w800,
            color: isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary,
          ),
        ),
        Text(
          'Class, faculty and room allocation schedule',
          style: TextStyle(
            fontSize: 11,
            color: isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted,
          ),
        ),
        const SizedBox(height: 12),
        // Day selector pills
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: days.map((day) {
            final isSel = _selectedDay == day;
            return GestureDetector(
              onTap: () => setState(() => _selectedDay = day),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                decoration: BoxDecoration(
                  color: isSel ? AppColors.accent : (isDark ? AppColors.darkSurface : AppColors.lightSurface),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: isSel ? AppColors.accent : (isDark ? AppColors.darkBorder : AppColors.lightBorder),
                  ),
                ),
                child: Text(
                  day,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: isSel ? AppColors.accentDarkText : (isDark ? Colors.white : Colors.black),
                  ),
                ),
              ),
            );
          }).toList(),
        ),
        const SizedBox(height: 14),
        if (batches.isEmpty)
          GlassContainer(
            isDark: isDark,
            padding: const EdgeInsets.all(28),
            child: Column(
              children: [
                const Icon(Icons.calendar_month_outlined, size: 36, color: AppColors.accent),
                const SizedBox(height: 12),
                const Text('No Classes Scheduled', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                const SizedBox(height: 4),
                Text(
                  'Create batches to automatically populate your weekly timetable.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary),
                ),
              ],
            ),
          )
        else
          ...batches.map((b) => _buildTimetableSlot(
            b.time,
            b.name,
            b.teacher,
            b.room,
            isDark,
          )),
      ],
    );
  }

  Widget _buildTimetableSlot(String time, String batch, String teacher, String room, bool isDark) {
    return GlassContainer(
      isDark: isDark,
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: AppColors.accent.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(Icons.access_time_rounded, size: 18, color: AppColors.accent),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  batch,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary,
                  ),
                ),
                Text(
                  '$teacher • $room',
                  style: TextStyle(
                    fontSize: 11,
                    color: isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary,
                  ),
                ),
              ],
            ),
          ),
          Text(
            time,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted,
            ),
          ),
        ],
      ),
    );
  }

  void _showReportCardPreview(BuildContext context, TestModel t) {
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
              const Icon(Icons.military_tech_rounded, size: 36, color: AppColors.accent),
              const SizedBox(height: 8),
              const Text(
                'Student Progress Report Card',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
              ),
              Text(
                t.title,
                style: const TextStyle(fontSize: 12, color: Color(0xFF84CC16), fontWeight: FontWeight.w700),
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
                    _ReportRow(label: 'Candidate:', value: t.topPerformer.isNotEmpty ? t.topPerformer : 'Enrolled Candidate'),
                    _ReportRow(label: 'Total Marks:', value: '${t.totalMarks} Marks'),
                    _ReportRow(label: 'Class Average:', value: '${t.avgScore.toStringAsFixed(1)}%'),
                    _ReportRow(label: 'Batch:', value: t.batch),
                    _ReportRow(label: 'Subject:', value: t.subject),
                    const _ReportRow(label: 'Faculty Feedback:', value: 'Evaluated & verified by faculty'),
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
                  label: const Text('Export Official PDF & Share', style: TextStyle(fontWeight: FontWeight.w800)),
                  onPressed: () {
                    Navigator.pop(ctx);
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Report Card PDF generated!')),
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
  void _showAssignHomeworkModal(BuildContext context) {
    final titleCtrl = TextEditingController();
    final batchCtrl = TextEditingController();
    final subjectCtrl = TextEditingController();
    final dateCtrl = TextEditingController();

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: widget.state.isDarkMode ? AppColors.darkSurfaceElevated : Colors.white,
        title: const Text('Assign Homework', style: TextStyle(fontWeight: FontWeight.w800)),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: titleCtrl, decoration: const InputDecoration(labelText: 'Homework Title')),
              TextField(controller: subjectCtrl, decoration: const InputDecoration(labelText: 'Subject (e.g. Physics)')),
              TextField(controller: batchCtrl, decoration: const InputDecoration(labelText: 'Batch Name')),
              TextField(controller: dateCtrl, decoration: const InputDecoration(labelText: 'Deadline (e.g. Tomorrow, 10 AM)')),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () {
              if (titleCtrl.text.isNotEmpty && batchCtrl.text.isNotEmpty) {
                final newHw = HomeworkModel(
                  id: 'HW-${DateTime.now().millisecondsSinceEpoch}',
                  title: titleCtrl.text,
                  batch: batchCtrl.text,
                  subject: subjectCtrl.text,
                  deadline: dateCtrl.text,
                  submitted: 0,
                  total: 40,
                  attachments: ['instructions.pdf'],
                );
                widget.state.addHomeworkLocally(newHw);
                ref.invalidate(homeworksProvider);
                Navigator.pop(ctx);
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Homework Assigned!')));
              }
            },
            child: const Text('Assign'),
          ),
        ],
      ),
    );
  }

  void _showNewTestModal(BuildContext context) {
    final titleCtrl = TextEditingController();
    final subjectCtrl = TextEditingController();
    final batchCtrl = TextEditingController();
    final marksCtrl = TextEditingController();
    final dateCtrl = TextEditingController();

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: widget.state.isDarkMode ? AppColors.darkSurfaceElevated : Colors.white,
        title: const Text('Schedule New Test', style: TextStyle(fontWeight: FontWeight.w800)),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: titleCtrl, decoration: const InputDecoration(labelText: 'Test Title')),
              TextField(controller: subjectCtrl, decoration: const InputDecoration(labelText: 'Subject')),
              TextField(controller: batchCtrl, decoration: const InputDecoration(labelText: 'Batch Name')),
              TextField(controller: marksCtrl, decoration: const InputDecoration(labelText: 'Total Marks'), keyboardType: TextInputType.number),
              TextField(controller: dateCtrl, decoration: const InputDecoration(labelText: 'Date (e.g. Next Monday)')),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () {
              if (titleCtrl.text.isNotEmpty) {
                final newTest = TestModel(
                  id: 'TEST-${DateTime.now().millisecondsSinceEpoch}',
                  title: titleCtrl.text,
                  subject: subjectCtrl.text,
                  batch: batchCtrl.text,
                  date: dateCtrl.text,
                  totalMarks: int.tryParse(marksCtrl.text) ?? 100,
                  avgScore: 0.0,
                  topPerformer: 'TBD',
                  status: 'Scheduled',
                );
                widget.state.addTestLocally(newTest);
                ref.invalidate(testsProvider);
                Navigator.pop(ctx);
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Test Scheduled!')));
              }
            },
            child: const Text('Schedule'),
          ),
        ],
      ),
    );
  }
}

class _ReportRow extends StatelessWidget {
  final String label;
  final String value;
  const _ReportRow({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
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
}
