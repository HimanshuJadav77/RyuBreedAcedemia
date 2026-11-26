import 'dart:ui';
import 'package:flutter/material.dart';
import '../../theme/app_theme.dart';

/// Descriptor for a destination in [FloatingBottomNavBar].
class FloatingNavDestination {
  final String label;
  final IconData icon;
  final IconData selectedIcon;

  const FloatingNavDestination({
    required this.label,
    required this.icon,
    required this.selectedIcon,
  });
}

/// Floating Material 3 Bottom Navigation Bar with frosted-glass depth,
/// a smoothly sliding blue-purple gradient capsule enclosing both icon and label,
/// and single-line non-wrapping typography.
class FloatingBottomNavBar extends StatelessWidget {
  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;

  const FloatingBottomNavBar({
    super.key,
    required this.selectedIndex,
    required this.onDestinationSelected,
  });

  static const List<FloatingNavDestination> destinations = [
    FloatingNavDestination(
      label: 'Home',
      icon: Icons.home_outlined,
      selectedIcon: Icons.home_rounded,
    ),
    FloatingNavDestination(
      label: 'Students',
      icon: Icons.people_outline_rounded,
      selectedIcon: Icons.people_rounded,
    ),
    FloatingNavDestination(
      label: 'Batches',
      icon: Icons.menu_book_outlined,
      selectedIcon: Icons.menu_book_rounded,
    ),
    FloatingNavDestination(
      label: 'Attendance',
      icon: Icons.event_available_outlined,
      selectedIcon: Icons.event_available_rounded,
    ),
    FloatingNavDestination(
      label: 'Fees',
      icon: Icons.account_balance_wallet_outlined,
      selectedIcon: Icons.account_balance_wallet_rounded,
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final safeIndex = selectedIndex.clamp(0, destinations.length - 1);

    final dockSurface = isDark
        ? const Color(0xEB101521)
        : const Color(0xF5FFFFFF);
    final dockBorder = isDark
        ? const Color(0xFF2B354B)
        : const Color(0xFFE2E8F0);
    final unselectedColor = isDark
        ? const Color(0xFFCBD5E1)
        : AppColors.lightTextSecondary;

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 14),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(28),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.55 : 0.10),
                blurRadius: 24,
                spreadRadius: 0,
                offset: const Offset(0, 10),
              ),
              BoxShadow(
                color: AppColors.gradientIndigo.withValues(
                  alpha: isDark ? 0.16 : 0.08,
                ),
                blurRadius: 16,
                spreadRadius: -2,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(28),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
              child: Material(
                color: dockSurface,
                surfaceTintColor: Colors.transparent,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(28),
                  side: BorderSide(color: dockBorder, width: 1.1),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(6),
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final slotWidth =
                          constraints.maxWidth / destinations.length;

                      return Stack(
                        alignment: Alignment.centerLeft,
                        children: [
                          // Smoothly sliding jewel-like gradient capsule behind active tab
                          AnimatedPositioned(
                            duration: const Duration(milliseconds: 240),
                            curve: Curves.easeOutCubic,
                            left: safeIndex * slotWidth,
                            top: 0,
                            bottom: 0,
                            width: slotWidth,
                            child: IgnorePointer(
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  gradient: AppTheme.primaryGradient,
                                  borderRadius: BorderRadius.circular(21),
                                  border: Border.all(
                                    color: Colors.white.withValues(
                                      alpha: isDark ? 0.22 : 0.30,
                                    ),
                                    width: 0.9,
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color: AppColors.gradientIndigo
                                          .withValues(alpha: isDark ? 0.42 : 0.30),
                                      blurRadius: 12,
                                      offset: const Offset(0, 4),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          // Interactive destination items
                          Row(
                            children: List.generate(destinations.length, (
                              index,
                            ) {
                              final item = destinations[index];
                              final isSelected = index == safeIndex;
                              final fgColor = isSelected
                                  ? Colors.white
                                  : unselectedColor;

                              return Expanded(
                                child: Semantics(
                                  container: true,
                                  button: true,
                                  selected: isSelected,
                                  child: MergeSemantics(
                                    child: Material(
                                      color: Colors.transparent,
                                      child: InkWell(
                                        borderRadius: BorderRadius.circular(21),
                                        splashColor: AppColors.accent
                                            .withValues(alpha: 0.14),
                                        highlightColor: Colors.transparent,
                                        onTap: () =>
                                            onDestinationSelected(index),
                                        child: ConstrainedBox(
                                          constraints: const BoxConstraints(
                                            minHeight: 56,
                                          ),
                                          child: Padding(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 4,
                                              vertical: 7,
                                            ),
                                            child: Column(
                                              mainAxisSize: MainAxisSize.min,
                                              mainAxisAlignment:
                                                  MainAxisAlignment.center,
                                              children: [
                                                AnimatedScale(
                                                  scale: isSelected
                                                      ? 1.08
                                                      : 0.96,
                                                  duration: const Duration(
                                                    milliseconds: 200,
                                                  ),
                                                  curve: Curves.easeOutCubic,
                                                  child: Icon(
                                                    isSelected
                                                        ? item.selectedIcon
                                                        : item.icon,
                                                    size: 21,
                                                    color: fgColor,
                                                  ),
                                                ),
                                                const SizedBox(height: 3),
                                                SizedBox(
                                                  width: double.infinity,
                                                  child: Center(
                                                    child: FittedBox(
                                                      fit: BoxFit.scaleDown,
                                                      child: Text(
                                                        item.label,
                                                        maxLines: 1,
                                                        softWrap: false,
                                                        overflow: TextOverflow
                                                            .visible,
                                                        style: TextStyle(
                                                          fontSize: 11,
                                                          height: 1.15,
                                                          letterSpacing:
                                                              isSelected
                                                              ? 0.1
                                                              : 0,
                                                          fontWeight: isSelected
                                                              ? FontWeight.w700
                                                              : FontWeight.w500,
                                                          color: fgColor,
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            }),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
