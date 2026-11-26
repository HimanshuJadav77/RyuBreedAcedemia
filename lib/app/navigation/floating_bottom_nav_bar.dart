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

/// Floating Material 3 Bottom Navigation Bar with rounded corners, balanced spacing,
/// single-line non-wrapping labels, and a unified pill highlight enclosing both icon and label.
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
      selectedIcon: Icons.home,
    ),
    FloatingNavDestination(
      label: 'Students',
      icon: Icons.people_outline,
      selectedIcon: Icons.people,
    ),
    FloatingNavDestination(
      label: 'Batches',
      icon: Icons.menu_book_outlined,
      selectedIcon: Icons.menu_book,
    ),
    FloatingNavDestination(
      label: 'Attendance',
      icon: Icons.event_available_outlined,
      selectedIcon: Icons.event_available,
    ),
    FloatingNavDestination(
      label: 'Fees',
      icon: Icons.account_balance_wallet_outlined,
      selectedIcon: Icons.account_balance_wallet,
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final barSurface = isDark
        ? const Color(0xFF141821)
        : AppColors.lightSurfaceElevated;
    final barBorder = isDark ? const Color(0xFF262D3D) : AppColors.lightBorder;
    final unselectedColor = isDark
        ? const Color(0xFFCBD5E1)
        : AppColors.lightTextSecondary;
    final selectedFg = isDark ? Colors.white : AppColors.accentHover;

    final selectedDecoration = BoxDecoration(
      gradient: LinearGradient(
        colors: isDark
            ? const [Color(0xFF1E3A8A), Color(0xFF312E81)]
            : const [Color(0xFFE6EEFF), Color(0xFFEDE9FE)],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ),
      borderRadius: BorderRadius.circular(18),
      border: Border.all(
        color: isDark ? const Color(0xFF3B82F6) : const Color(0xFFC7D2FE),
        width: 1,
      ),
    );

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
        child: Material(
          elevation: isDark ? 8 : 6,
          shadowColor: Colors.black.withValues(alpha: isDark ? 0.5 : 0.12),
          color: barSurface,
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
            side: BorderSide(color: barBorder),
          ),
          clipBehavior: Clip.antiAlias,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
            child: Row(
              children: List.generate(destinations.length, (index) {
                final item = destinations[index];
                final isSelected = index == selectedIndex;
                final fgColor = isSelected ? selectedFg : unselectedColor;

                return Expanded(
                  child: Semantics(
                    container: true,
                    button: true,
                    selected: isSelected,
                    child: MergeSemantics(
                      child: Material(
                        color: Colors.transparent,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(18),
                          onTap: () => onDestinationSelected(index),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(minHeight: 54),
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 180),
                              curve: Curves.easeOutCubic,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                                vertical: 6,
                              ),
                              decoration: isSelected
                                  ? selectedDecoration
                                  : BoxDecoration(
                                      color: Colors.transparent,
                                      borderRadius: BorderRadius.circular(18),
                                    ),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(
                                    isSelected ? item.selectedIcon : item.icon,
                                    size: 21,
                                    color: fgColor,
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
                                          overflow: TextOverflow.visible,
                                          style: TextStyle(
                                            fontSize: 11,
                                            height: 1.15,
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
          ),
        ),
      ),
    );
  }
}
