import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../theme/app_theme.dart';

/// Propagates the height of an ancestor floating bottom navigation bar that
/// overlays [Scaffold.body] (via `extendBody: true`) down through nested
/// [Scaffold]s whose `floatingActionButton` slot strips `MediaQuery.padding.bottom`.
class FloatingNavClearanceScope extends InheritedWidget {
  final double bottomClearance;

  const FloatingNavClearanceScope({
    super.key,
    required this.bottomClearance,
    required super.child,
  });

  static double of(BuildContext context) {
    final scope = context
        .dependOnInheritedWidgetOfExactType<FloatingNavClearanceScope>();
    return scope?.bottomClearance ?? 0.0;
  }

  @override
  bool updateShouldNotify(FloatingNavClearanceScope oldWidget) {
    return bottomClearance != oldWidget.bottomClearance;
  }
}

/// Reusable Material 3 primary button styled with [AppTheme.primaryGradient].
/// Preserves native [FilledButton] semantics, ripples, keyboard focus, and
/// accessible minimum tap targets while keeping white foreground contrast.
class AppGradientButton extends StatelessWidget {
  final VoidCallback? onPressed;
  final Widget child;
  final Widget? icon;
  final double borderRadius;
  final EdgeInsetsGeometry? padding;
  final Size? minimumSize;
  final bool expand;
  final Color? solidColor;

  const AppGradientButton({
    super.key,
    required this.onPressed,
    required this.child,
    this.icon,
    this.borderRadius = 12,
    this.padding,
    this.minimumSize,
    this.expand = false,
    this.solidColor,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isEnabled = onPressed != null;
    final useGradient = isEnabled && solidColor == null;

    final Decoration decoration = useGradient
        ? BoxDecoration(
            gradient: AppTheme.primaryGradient,
            borderRadius: BorderRadius.circular(borderRadius),
            boxShadow: [
              BoxShadow(
                color: AppColors.gradientIndigo.withValues(
                  alpha: isDark ? 0.30 : 0.20,
                ),
                blurRadius: 10,
                offset: const Offset(0, 3),
              ),
            ],
          )
        : BoxDecoration(
            color: isEnabled
                ? solidColor
                : (isDark
                      ? Colors.white.withValues(alpha: 0.12)
                      : Colors.black.withValues(alpha: 0.12)),
            borderRadius: BorderRadius.circular(borderRadius),
          );

    final buttonStyle = FilledButton.styleFrom(
      backgroundColor: Colors.transparent,
      disabledBackgroundColor: Colors.transparent,
      shadowColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      foregroundColor: Colors.white,
      disabledForegroundColor: isDark ? Colors.white54 : Colors.black38,
      padding: padding,
      minimumSize: minimumSize,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(borderRadius),
      ),
    );

    final Widget button = icon != null
        ? FilledButton.icon(
            onPressed: onPressed,
            icon: icon!,
            label: child,
            style: buttonStyle,
          )
        : FilledButton(
            onPressed: onPressed,
            style: buttonStyle,
            child: child,
          );

    final Widget decorated = DecoratedBox(
      decoration: decoration,
      child: button,
    );

    if (expand) {
      return SizedBox(width: double.infinity, child: decorated);
    }
    return decorated;
  }
}

/// Reusable extended [FloatingActionButton] styled with [AppTheme.primaryGradient].
/// Automatically clears any parent bottom navigation dock inset injected via
/// [MediaQuery.padding.bottom] when `Scaffold.extendBody` is active.
class AppGradientFab extends StatelessWidget {
  final VoidCallback? onPressed;
  final Widget icon;
  final Widget label;
  final Object? heroTag;

  const AppGradientFab({
    super.key,
    required this.onPressed,
    required this.icon,
    required this.label,
    this.heroTag,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final mq = MediaQuery.of(context);
    final mediaQueryClearance = (mq.padding.bottom - mq.viewPadding.bottom)
        .clamp(0.0, 200.0);
    final dockClearance = math.max(
      FloatingNavClearanceScope.of(context),
      mediaQueryClearance,
    );

    return Padding(
      padding: EdgeInsets.only(bottom: dockClearance),
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: AppTheme.primaryGradient,
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(
              color: AppColors.gradientIndigo.withValues(
                alpha: isDark ? 0.38 : 0.24,
              ),
              blurRadius: 14,
              offset: const Offset(0, 5),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: FloatingActionButton.extended(
            heroTag: heroTag,
            onPressed: onPressed,
            backgroundColor: Colors.transparent,
            foregroundColor: Colors.white,
            elevation: 0,
            focusElevation: 0,
            hoverElevation: 0,
            highlightElevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            icon: icon,
            label: label,
          ),
        ),
      ),
    );
  }
}
