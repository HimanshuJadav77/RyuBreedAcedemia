import 'package:flutter/material.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';

class AppDock extends StatelessWidget {
  final AppState state;
  final VoidCallback onQuickAction;

  const AppDock({
    super.key,
    required this.state,
    required this.onQuickAction,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = state.isDarkMode;
    final currentIndex = state.currentTabIndex;

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Container(
          height: 66,
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF111827) : Colors.white,
            borderRadius: BorderRadius.circular(33),
            border: Border.all(
              color: isDark ? const Color(0xFF1F2937) : AppColors.lightBorder,
              width: 1.5,
            ),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF2563EB).withValues(alpha: isDark ? 0.2 : 0.08),
                blurRadius: 20,
                offset: const Offset(0, 6),
              ),
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.5 : 0.04),
                blurRadius: 10,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              // Tab 0: Dashboard
              _buildNavItem(
                icon: Icons.grid_view_rounded,
                label: 'Home',
                index: 0,
                isSelected: currentIndex == 0,
                isDark: isDark,
                context: context,
              ),

              // Tab 1: Batches & Students
              _buildNavItem(
                icon: Icons.groups_rounded,
                label: 'Batches',
                index: 1,
                isSelected: currentIndex == 1,
                isDark: isDark,
                context: context,
              ),

              // Center Quick Action "+" button
              GestureDetector(
                onTap: onQuickAction,
                child: Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: AppColors.accent,
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                        color: AppColors.accent.withValues(alpha: 0.35),
                        blurRadius: 12,
                        offset: const Offset(0, 3),
                      ),
                    ],
                  ),
                  child: const Center(
                    child: Icon(
                      Icons.add_rounded,
                      size: 28,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),

              // Tab 2: Academics & Teaching
              _buildNavItem(
                icon: Icons.menu_book_rounded,
                label: 'Academics',
                index: 2,
                isSelected: currentIndex == 2,
                isDark: isDark,
                context: context,
              ),

              // Tab 3: Reports & Notices
              _buildNavItem(
                icon: Icons.bar_chart_rounded,
                label: 'Reports',
                index: 3,
                isSelected: currentIndex == 3,
                isDark: isDark,
                context: context,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildNavItem({
    required IconData icon,
    required String label,
    required int index,
    required bool isSelected,
    required bool isDark,
    required BuildContext context,
  }) {
    final activeColor = AppColors.accent;
    final inactiveColor = isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);

    return InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: () {
        state.setTabIndex(index);
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: isSelected
                    ? (isDark ? const Color(0xFF1E293B) : AppColors.accentLight)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(
                icon,
                size: 22,
                color: isSelected ? activeColor : inactiveColor,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              style: TextStyle(
                fontSize: 10,
                fontWeight: isSelected ? FontWeight.w800 : FontWeight.w500,
                color: isSelected ? activeColor : inactiveColor,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
