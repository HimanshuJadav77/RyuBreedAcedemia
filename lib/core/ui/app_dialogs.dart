import 'package:flutter/material.dart';
import '../../theme/app_theme.dart';

/// Semantic tone for shared informational dialogs.
enum AppDialogTone { info, success, warning, error }

/// Centralized Material 3 information and confirmation dialogs.
/// Replaces transient SnackBars for clearer, accessible user feedback.
class AppDialogs {
  AppDialogs._();

  static Future<void> showInfo(
    BuildContext context, {
    required String message,
    String? title,
    AppDialogTone tone = AppDialogTone.info,
    String buttonLabel = 'OK',
    bool barrierDismissible = true,
  }) async {
    if (!context.mounted) return;

    final resolvedTitle = title ?? _defaultTitle(tone);
    final toneColor = _toneColor(tone);
    final icon = _toneIcon(tone);

    await showDialog<void>(
      context: context,
      barrierDismissible: barrierDismissible,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        titlePadding: const EdgeInsets.fromLTRB(24, 22, 24, 8),
        contentPadding: const EdgeInsets.fromLTRB(24, 4, 24, 16),
        actionsPadding: const EdgeInsets.fromLTRB(24, 0, 20, 16),
        title: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: toneColor.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, color: toneColor, size: 20),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                resolvedTitle,
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
        content: Text(
          message,
          style: const TextStyle(fontSize: 14, height: 1.45),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(),
            style: FilledButton.styleFrom(
              backgroundColor: tone == AppDialogTone.error
                  ? AppColors.error
                  : AppColors.accent,
              foregroundColor: Colors.white,
              minimumSize: const Size(88, 44),
            ),
            child: Text(buttonLabel),
          ),
        ],
      ),
    );
  }

  static Future<void> showSuccess(
    BuildContext context,
    String message, {
    String title = 'Done',
  }) {
    return showInfo(
      context,
      title: title,
      message: message,
      tone: AppDialogTone.success,
    );
  }

  static Future<void> showWarning(
    BuildContext context,
    String message, {
    String title = 'Notice',
  }) {
    return showInfo(
      context,
      title: title,
      message: message,
      tone: AppDialogTone.warning,
    );
  }

  static Future<void> showError(
    BuildContext context,
    String message, {
    String title = 'Error',
  }) {
    return showInfo(
      context,
      title: title,
      message: message,
      tone: AppDialogTone.error,
    );
  }

  static Future<bool> showConfirm(
    BuildContext context, {
    required String title,
    required String message,
    String confirmLabel = 'Confirm',
    String cancelLabel = 'Cancel',
    bool isDestructive = false,
  }) async {
    if (!context.mounted) return false;

    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        titlePadding: const EdgeInsets.fromLTRB(24, 22, 24, 8),
        contentPadding: const EdgeInsets.fromLTRB(24, 4, 24, 16),
        actionsPadding: const EdgeInsets.fromLTRB(24, 0, 20, 16),
        title: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: (isDestructive ? AppColors.error : AppColors.accent)
                    .withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(
                isDestructive
                    ? Icons.warning_amber_rounded
                    : Icons.help_outline_rounded,
                color: isDestructive ? AppColors.error : AppColors.accent,
                size: 20,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                title,
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
        content: Text(
          message,
          style: const TextStyle(fontSize: 14, height: 1.45),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            style: TextButton.styleFrom(
              minimumSize: const Size(76, 44),
            ),
            child: Text(cancelLabel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor:
                  isDestructive ? AppColors.error : AppColors.accent,
              foregroundColor: Colors.white,
              minimumSize: const Size(88, 44),
            ),
            child: Text(confirmLabel),
          ),
        ],
      ),
    );
    return result ?? false;
  }

  static String _defaultTitle(AppDialogTone tone) {
    switch (tone) {
      case AppDialogTone.success:
        return 'Success';
      case AppDialogTone.warning:
        return 'Notice';
      case AppDialogTone.error:
        return 'Error';
      case AppDialogTone.info:
        return 'Information';
    }
  }

  static Color _toneColor(AppDialogTone tone) {
    switch (tone) {
      case AppDialogTone.success:
        return AppColors.success;
      case AppDialogTone.warning:
        return AppColors.warning;
      case AppDialogTone.error:
        return AppColors.error;
      case AppDialogTone.info:
        return AppColors.accent;
    }
  }

  static IconData _toneIcon(AppDialogTone tone) {
    switch (tone) {
      case AppDialogTone.success:
        return Icons.check_circle_outline_rounded;
      case AppDialogTone.warning:
        return Icons.warning_amber_rounded;
      case AppDialogTone.error:
        return Icons.error_outline_rounded;
      case AppDialogTone.info:
        return Icons.info_outline_rounded;
    }
  }
}
