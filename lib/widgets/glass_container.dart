import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

/// Clean, high-performance Material 3 container replacing legacy heavy blur effects.
/// Follows Google-app simplicity with flat/subtle elevation, clean borders, and accessible contrast.
class GlassContainer extends StatelessWidget {
  final Widget child;
  final double width;
  final double height;
  final double borderRadius;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final bool isDark;
  final Color? borderColor;
  final double? borderWidth;

  const GlassContainer({
    super.key,
    required this.child,
    this.width = double.infinity,
    this.height = double.infinity,
    this.borderRadius = 12.0,
    this.padding,
    this.margin,
    this.isDark = false,
    this.borderColor,
    this.borderWidth,
  });

  @override
  Widget build(BuildContext context) {
    final effectiveBorderColor = borderColor ?? (isDark ? AppColors.darkBorder : AppColors.lightBorder);
    final surfaceColor = isDark ? AppColors.darkSurface : AppColors.lightSurfaceElevated;

    return Container(
      width: width == double.infinity ? null : width,
      height: height == double.infinity ? null : height,
      margin: margin,
      padding: padding,
      decoration: BoxDecoration(
        color: surfaceColor,
        borderRadius: BorderRadius.circular(borderRadius),
        border: Border.all(
          color: effectiveBorderColor,
          width: borderWidth ?? 1.0,
        ),
      ),
      child: child,
    );
  }
}
