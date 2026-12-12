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

/// Floating Material 3 Bottom Navigation Bar featuring:
/// - Transparent outer area so underlying page widgets remain visible
/// - Frosted glass container with a subtle, transparent lower vertical gradient
/// - Translucent subtle blue gradient indicator pill synchronized with both taps
///   and horizontal [PageController] swipes
/// - Single-line non-wrapping labels and accessible semantics
class FloatingBottomNavBar extends StatelessWidget {
  final int? selectedIndex;
  final ValueChanged<int> onDestinationSelected;
  final PageController? pageController;

  const FloatingBottomNavBar({
    super.key,
    required this.selectedIndex,
    required this.onDestinationSelected,
    this.pageController,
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

  double? _resolveLivePage() {
    final controller = pageController;
    if (controller == null || !controller.hasClients) return null;
    if (controller.positions.length != 1) return null;
    if (!controller.position.hasPixels) return null;
    final page = controller.page;
    if (page == null) return null;
    return page.clamp(0.0, (destinations.length - 1).toDouble());
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final hasSelection = selectedIndex != null;
    final clampedIndex = (selectedIndex ?? 0).clamp(0, destinations.length - 1);

    final dockGradient = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: isDark
          ? [
              const Color(0xFF0B1120).withValues(alpha: 0.66),
              const Color(0xFF141E36).withValues(alpha: 0.84),
            ]
          : [
              Colors.white.withValues(alpha: 0.72),
              const Color(0xFFEDF3FF).withValues(alpha: 0.88),
            ],
    );

    final dockBorder = isDark
        ? Colors.white.withValues(alpha: 0.14)
        : const Color(0xFFD5E0F2).withValues(alpha: 0.90);

    final selectedColor = AppTheme.selectedNavForeground(isDark);
    final unselectedColor = isDark
        ? const Color(0xFFCBD5E1)
        : const Color(0xFF334155);

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 14),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(28),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.36 : 0.08),
                blurRadius: 20,
                spreadRadius: 0,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(28),
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: dockGradient,
                borderRadius: BorderRadius.circular(28),
                border: Border.all(color: dockBorder, width: 1.0),
              ),
              child: Padding(
                padding: const EdgeInsets.all(6),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final slotWidth =
                        constraints.maxWidth / destinations.length;

                    final pillWidget = IgnorePointer(
                      child: AnimatedOpacity(
                        opacity: hasSelection ? 1.0 : 0.0,
                        duration: const Duration(milliseconds: 200),
                        curve: Curves.easeOutCubic,
                        child: DecoratedBox(
                          decoration: AppTheme.subtleBlueSelectionDecoration(
                            isDark,
                            borderRadius: 21,
                          ),
                        ),
                      ),
                    );

                    final Widget indicatorLayer =
                        (hasSelection && pageController != null)
                        ? Positioned.fill(
                            child: AnimatedBuilder(
                              animation: pageController!,
                              builder: (context, child) {
                                final activePos =
                                    _resolveLivePage() ??
                                    clampedIndex.toDouble();
                                return Stack(
                                  children: [
                                    Positioned(
                                      left: activePos * slotWidth,
                                      top: 0,
                                      bottom: 0,
                                      width: slotWidth,
                                      child: child!,
                                    ),
                                  ],
                                );
                              },
                              child: pillWidget,
                            ),
                          )
                        : AnimatedPositioned(
                            duration: const Duration(milliseconds: 320),
                            curve: Curves.easeOutExpo,
                            left: clampedIndex * slotWidth,
                            top: 0,
                            bottom: 0,
                            width: slotWidth,
                            child: pillWidget,
                          );

                    return Stack(
                      alignment: Alignment.centerLeft,
                      children: [
                        indicatorLayer,
                        Row(
                          children: List.generate(destinations.length, (index) {
                            final item = destinations[index];
                            final isSelected =
                                hasSelection && index == clampedIndex;
                            final fgColor = isSelected
                                ? selectedColor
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
                                      splashColor: AppColors.accent.withValues(
                                        alpha: 0.12,
                                      ),
                                      highlightColor: Colors.transparent,
                                      onTap: () => onDestinationSelected(index),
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
                                              AnimatedSwitcher(
                                                duration: const Duration(
                                                  milliseconds: 240,
                                                ),
                                                transitionBuilder:
                                                    (child, animation) {
                                                      return ScaleTransition(
                                                        scale: CurvedAnimation(
                                                          parent: animation,
                                                          curve: Curves
                                                              .easeOutCubic,
                                                        ),
                                                        child: FadeTransition(
                                                          opacity: animation,
                                                          child: child,
                                                        ),
                                                      );
                                                    },
                                                child: Icon(
                                                  key: ValueKey(isSelected),
                                                  isSelected
                                                      ? item.selectedIcon
                                                      : item.icon,
                                                  size: 21,
                                                  color: fgColor,
                                                ),
                                              ),
                                              const SizedBox(height: 3),
                                              AnimatedSwitcher(
                                                duration: const Duration(
                                                  milliseconds: 240,
                                                ),
                                                transitionBuilder:
                                                    (child, animation) {
                                                      return FadeTransition(
                                                        opacity: animation,
                                                        child: ScaleTransition(
                                                          scale: CurvedAnimation(
                                                            parent: animation,
                                                            curve: Curves
                                                                .easeOutCubic,
                                                          ),
                                                          child: child,
                                                        ),
                                                      );
                                                    },
                                                child: SizedBox(
                                                  key: ValueKey('$isSelected'),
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
    );
  }
}
