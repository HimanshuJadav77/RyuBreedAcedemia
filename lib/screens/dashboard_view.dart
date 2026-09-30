import 'package:flutter/material.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';

class DashboardView extends StatelessWidget {
  final AppState state;
  final VoidCallback onQuickAction;

  const DashboardView({
    super.key,
    required this.state,
    required this.onQuickAction,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = state.isDarkMode;
    final currentRole = state.currentRole;
    final filter = state.dashboardTierFilter;

    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Segmented Pill Tabs (matching "Start" & "My Recent" in reference image)
          _buildPillFilterBar(isDark),

          const SizedBox(height: 18),

          // Persona-Specific Greeting Card
          _buildPersonaBanner(currentRole, isDark, context),

          const SizedBox(height: 18),

          // Core Metric Cards Grid (matching the rounded 2-column card style in image)
          // Core Metric Cards Grid
          if (filter == 'all' || filter == 'core') ...[
            _buildSectionHeader('Live Operations (₹99 Starter)', 'Essential classroom & attendance stats', isDark),
            const SizedBox(height: 10),
            _buildMetricGrid(isDark),
            const SizedBox(height: 20),
          ],

          // Quick Action shortcuts row
          _buildQuickActionShortcuts(isDark, context),

          const SizedBox(height: 22),

          // Today's Batches & Room Schedule
          if (filter == 'all' || filter == 'core' || filter == 'smart') ...[
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                _buildSectionHeader("Today's Schedule & Batches", 'Live classroom tracking', isDark),
                TextButton(
                  onPressed: () => state.setTabIndex(1),
                  child: const Text(
                    'View All',
                    style: TextStyle(
                      color: AppColors.accent,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            ...state.batches.take(2).map((batch) => _buildBatchLiveCard(batch, isDark, context)),
            const SizedBox(height: 16),
          ],

          // Smart ₹199 Section (Homework & Upcoming Tests)
          if (filter == 'all' || filter == 'smart') ...[
            _buildSectionHeader('Smart Teaching Hub (₹199 Smart)', 'Homework, tests & digital reports', isDark),
            const SizedBox(height: 10),
            _buildTeachingPreview(isDark, context),
            const SizedBox(height: 20),
          ],

          // Notice Board / Announcements
          _buildSectionHeader('Notice Board & Announcements', 'Instant updates for students & parents', isDark),
          const SizedBox(height: 10),
          ...state.notices.take(2).map((notice) => _buildNoticeCard(notice, isDark)),
        ],
      ),
    );
  }

  Widget _buildPillFilterBar(bool isDark) {
    final current = state.dashboardTierFilter;

    return Container(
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
          _buildPillButton('All Overview', 'all', current == 'all', isDark),
          _buildPillButton('₹99 Starter', 'core', current == 'core', isDark),
          _buildPillButton('₹199 Smart', 'smart', current == 'smart', isDark),
        ],
      ),
    );
  }

  Widget _buildPillButton(String label, String value, bool isSelected, bool isDark) {
    return Expanded(
      child: GestureDetector(
        onTap: () => state.setDashboardTierFilter(value),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            color: isSelected
                ? (isDark ? AppColors.darkSurfaceElevated : Colors.white)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(24),
            border: isSelected
                ? Border.all(color: AppColors.accent, width: 1.2)
                : null,
            boxShadow: isSelected
                ? [
                    BoxShadow(
                      color: AppColors.accent.withValues(alpha: 0.15),
                      blurRadius: 8,
                      offset: const Offset(0, 2),
                    ),
                  ]
                : null,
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

  Widget _buildPersonaBanner(UserRole role, bool isDark, BuildContext context) {
    String title;
    String sub;
    IconData icon;
    Color color;

    switch (role) {
      case UserRole.admin:
        title = 'Institute Executive Dashboard';
        sub = 'All 4 batches running smoothly • ₹42,500 pending fee collection';
        icon = Icons.verified_user_rounded;
        color = AppColors.accent;
        break;
      case UserRole.teacher:
        title = 'Welcome, Dr. Vikram Rao';
        sub = 'Next Lecture: NEET Physics Elite at 08:00 AM • 34 HW submitted';
        icon = Icons.school_rounded;
        color = const Color(0xFF38BDF8);
        break;
      case UserRole.student:
        title = 'Hi Aarav Sharma (Roll: 24P-01)';
        sub = '96.5% Attendance • Rank #1 in Thermodynamics • HW due tomorrow';
        icon = Icons.workspace_premium_rounded;
        color = const Color(0xFFA855F7);
        break;
      case UserRole.parent:
        title = 'Guardian Portal — Ward: Aarav';
        sub = 'Fee Status: All Clear (₹0 Due) • Attendance: 96.5% Present';
        icon = Icons.family_restroom_rounded;
        color = const Color(0xFF22C55E);
        break;
    }

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? AppColors.darkSurfaceElevated : Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
        ),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(18),
            ),
            child: Icon(icon, color: color, size: 24),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  sub,
                  style: TextStyle(
                    fontSize: 11,
                    color: isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSectionHeader(String title, String subtitle, bool isDark) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.3,
            color: isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary,
          ),
        ),
        Text(
          subtitle,
          style: TextStyle(
            fontSize: 11,
            color: isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted,
          ),
        ),
      ],
    );
  }

  Widget _buildMetricGrid(bool isDark) {
    return Row(
      children: [
        // Students Card
        Expanded(
          child: _buildMetricCard(
            title: 'Students',
            value: '${state.students.length * 28}',
            subtext: '+14 this month',
            icon: Icons.people_alt_rounded,
            badge: 'Active',
            badgeColor: AppColors.greenCore,
            isDark: isDark,
          ),
        ),
        const SizedBox(width: 12),
        // Attendance Card
        Expanded(
          child: _buildMetricCard(
            title: 'Today Attn.',
            value: '94.2%',
            subtext: '132 / 140 Present',
            icon: Icons.fact_check_rounded,
            badge: 'Normal',
            badgeColor: AppColors.accent,
            isDark: isDark,
          ),
        ),
      ],
    );
  }

  Widget _buildMetricCard({
    required String title,
    required String value,
    required String subtext,
    required IconData icon,
    required String badge,
    required Color badgeColor,
    required bool isDark,
  }) {
    return Container(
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
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: isDark ? AppColors.darkSurfaceHover : AppColors.lightSurfaceHover,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, size: 18, color: AppColors.accent),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: badgeColor.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  badge,
                  style: TextStyle(
                    fontSize: 9,
                    fontWeight: FontWeight.w800,
                    color: badgeColor,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            value,
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w900,
              letterSpacing: -0.5,
              color: isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            title,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary,
            ),
          ),
          Text(
            subtext,
            style: TextStyle(
              fontSize: 10,
              color: isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildQuickActionShortcuts(bool isDark, BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      physics: const BouncingScrollPhysics(),
      child: Row(
        children: [
          _buildActionChip(
            label: 'Take Attendance',
            icon: Icons.checklist_rounded,
            onTap: () => state.setTabIndex(1),
            isDark: isDark,
          ),
          const SizedBox(width: 8),
          _buildActionChip(
            label: 'Collect Fees',
            icon: Icons.payments_rounded,
            onTap: () => state.setTabIndex(1),
            isDark: isDark,
          ),
          const SizedBox(width: 8),
          _buildActionChip(
            label: 'Add Homework',
            icon: Icons.assignment_add,
            onTap: () => state.setTabIndex(2),
            isDark: isDark,
          ),
          const SizedBox(width: 8),
          _buildActionChip(
            label: 'View Reports',
            icon: Icons.bar_chart_rounded,
            onTap: () => state.setTabIndex(3),
            isDark: isDark,
          ),
        ],
      ),
    );
  }

  Widget _buildActionChip({
    required String label,
    required IconData icon,
    required VoidCallback onTap,
    required bool isDark,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: isDark ? AppColors.darkSurface : AppColors.lightSurface,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 16, color: AppColors.accent),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBatchLiveCard(BatchModel batch, bool isDark, BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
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
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: batch.badgeColor.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  batch.subject,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: batch.badgeColor,
                  ),
                ),
              ),
              Row(
                children: [
                  Icon(
                    Icons.access_time_filled_rounded,
                    size: 14,
                    color: isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    batch.time,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary,
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            batch.name,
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
                Icons.person_outline_rounded,
                size: 14,
                color: isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted,
              ),
              const SizedBox(width: 4),
              Text(
                batch.teacher,
                style: TextStyle(
                  fontSize: 12,
                  color: isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary,
                ),
              ),
              const Spacer(),
              Text(
                '${batch.enrolled}/${batch.capacity} Students',
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: AppColors.accent,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: batch.enrolled / batch.capacity,
              backgroundColor: isDark ? AppColors.darkSurfaceHover : AppColors.lightSurfaceHover,
              valueColor: const AlwaysStoppedAnimation<Color>(AppColors.accent),
              minHeight: 4,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTeachingPreview(bool isDark, BuildContext context) {
    return Container(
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
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: AppColors.blueSmart.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(Icons.assignment_rounded, color: AppColors.blueSmart, size: 18),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Electromagnetic Waves Numerical Set 3',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary,
                      ),
                    ),
                    Text(
                      '34 / 38 Submissions • Due Tomorrow',
                      style: TextStyle(
                        fontSize: 11,
                        color: isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: isDark ? AppColors.darkSurfaceHover : AppColors.lightSurfaceHover,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Row(
                  children: [
                    Icon(Icons.picture_as_pdf_rounded, size: 12, color: Colors.redAccent),
                    SizedBox(width: 4),
                    Text(
                      'Assignment.pdf',
                      style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
              ),
              const Spacer(),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.accent,
                  foregroundColor: AppColors.accentDarkText,
                  elevation: 0,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                onPressed: () => state.setTabIndex(2),
                child: const Text(
                  'Manage Submissions',
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildNoticeCard(NoticeModel notice, bool isDark) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isDark ? AppColors.darkSurface : AppColors.lightSurface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: notice.isUrgent
              ? Colors.redAccent.withValues(alpha: 0.4)
              : (isDark ? AppColors.darkBorder : AppColors.lightBorder),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: (notice.isUrgent ? Colors.redAccent : AppColors.accent).withValues(alpha: 0.15),
              shape: BoxShape.circle,
            ),
            child: Icon(
              notice.isUrgent ? Icons.campaign_rounded : Icons.notifications_rounded,
              color: notice.isUrgent ? Colors.redAccent : AppColors.accent,
              size: 18,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        notice.title,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary,
                        ),
                      ),
                    ),
                    Text(
                      notice.date,
                      style: TextStyle(
                        fontSize: 10,
                        color: isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  notice.message,
                  style: TextStyle(
                    fontSize: 11,
                    color: isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
