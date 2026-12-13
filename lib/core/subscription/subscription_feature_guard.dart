import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../theme/app_theme.dart';
import 'subscription_model.dart';
import 'subscription_provider.dart';
import 'subscription_guard_modal.dart';

class SubscriptionFeatureGuard extends ConsumerWidget {
  final FeatureKey? feature;
  final AppScreenKey? screen;
  final Widget child;
  final Widget? fallback;

  const SubscriptionFeatureGuard({
    super.key,
    required FeatureKey this.feature,
    required this.child,
    this.fallback,
  }) : screen = null;

  const SubscriptionFeatureGuard.screen({
    super.key,
    required AppScreenKey this.screen,
    required this.child,
    this.fallback,
  }) : feature = null;

  /// Imperative check for a [FeatureKey] action (`AccessMode.full` required).
  static bool protect(
    BuildContext context,
    WidgetRef ref,
    FeatureKey feature,
    VoidCallback onAuthorized, {
    String? customMessage,
  }) {
    final mode = ref.read(featureAccessProvider(feature));
    if (mode == AccessMode.full) {
      onAuthorized();
      return true;
    }
    SubscriptionGuardModal.show(
      context,
      feature,
      customMessage: customMessage ??
          (mode == AccessMode.readOnly
              ? '${feature.label} is in Read-Only mode on your current plan. Upgrade or renew to make changes.'
              : null),
    );
    return false;
  }

  /// Imperative check for an [AppScreenKey] mutation (`AccessMode.full` required).
  static bool protectScreen(
    BuildContext context,
    WidgetRef ref,
    AppScreenKey screen,
    VoidCallback onAuthorized, {
    String? customMessage,
  }) {
    final mode = ref.read(screenEntitlementProvider(screen));
    if (mode == AccessMode.full) {
      onAuthorized();
      return true;
    }
    SubscriptionGuardModal.showForScreen(
      context,
      screen,
      customMessage: customMessage ??
          (mode == AccessMode.readOnly
              ? '${screen.label} is in Read-Only mode. Subscribe or renew for full editing access.'
              : null),
    );
    return false;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sub = ref.watch(subscriptionProvider);
    final AccessMode mode = screen != null
        ? sub.screenAccess(screen!)
        : (feature != null ? sub.featureAccess(feature!) : AccessMode.full);

    if (mode == AccessMode.full) {
      return child;
    }

    if (mode == AccessMode.readOnly) {
      return Column(
        children: [
          _ReadOnlyEntitlementBanner(
            label: screen?.label ?? feature?.label ?? 'Module',
            isExpired: sub.isExpired,
            clockTampered: sub.clockTampered,
            onUpgrade: () {
              if (screen != null) {
                SubscriptionGuardModal.showForScreen(context, screen!);
              } else if (feature != null) {
                SubscriptionGuardModal.show(context, feature!);
              }
            },
          ),
          Expanded(child: child),
        ],
      );
    }

    if (fallback != null) {
      return fallback!;
    }

    return _buildLockedPlaceholder(context, ref, sub);
  }

  Widget _buildLockedPlaceholder(
    BuildContext context,
    WidgetRef ref,
    SubscriptionModel sub,
  ) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textSecondary = isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary;
    final targetLabel = screen?.label ?? feature?.label ?? 'Feature';
    final isClockWarning = sub.clockTampered;
    final subtitle = isClockWarning
        ? 'Device clock change detected. Connect to the internet to verify your license.'
        : (sub.isExpired
            ? 'Your subscription or trial has ended. Renew your plan to continue using $targetLabel.'
            : '$targetLabel is not enabled on your current plan. Upgrade or subscribe to unlock access.');

    // Wrap in SingleChildScrollView for accessibility and small screens
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 400),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: (sub.isExpired || isClockWarning ? AppColors.error : AppColors.accent)
                      .withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  sub.isExpired || isClockWarning ? Icons.lock_clock_outlined : Icons.lock_outline,
                  size: 32,
                  color: sub.isExpired || isClockWarning ? AppColors.error : AppColors.accent,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                '$targetLabel Locked',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                subtitle,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  color: textSecondary,
                ),
              ),
              const SizedBox(height: 16),
              _UpgradeButton(
                isExpired: sub.isExpired,
                onPressed: () {
                  if (screen != null) {
                    SubscriptionGuardModal.showForScreen(context, screen!);
                  } else if (feature != null) {
                    SubscriptionGuardModal.show(context, feature!);
                  }
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Upgrade button with loading state, tooltip, and semantics label
class _UpgradeButton extends ConsumerStatefulWidget {
  final bool isExpired;
  final VoidCallback onPressed;

  const _UpgradeButton({
    required this.isExpired,
    required this.onPressed,
  });

  @override
  ConsumerState<_UpgradeButton> createState() => _UpgradeButtonState();
}

class _UpgradeButtonState extends ConsumerState<_UpgradeButton> {
  bool _isLoading = false;

  Future<void> _handlePress() async {
    setState(() => _isLoading = true);
    try {
      widget.onPressed();
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final buttonText = widget.isExpired ? 'Renew Plan' : 'View Subscription Plans';
    final semanticsLabel = widget.isExpired
        ? 'Renew your subscription plan to unlock all features'
        : 'View available subscription plans to upgrade';

    return Tooltip(
      message: semanticsLabel,
      child: Semantics(
        button: true,
        label: semanticsLabel,
        child: FilledButton.tonal(
          onPressed: _isLoading ? null : _handlePress,
          style: FilledButton.styleFrom(
            minimumSize: const Size(double.infinity, 48),
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
          ),
          child: _isLoading
              ? SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary,
                  ),
                )
              : Text(
                  buttonText,
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                ),
        ),
      ),
    );
  }
}

class _ReadOnlyEntitlementBanner extends StatelessWidget {
  final String label;
  final bool isExpired;
  final bool clockTampered;
  final VoidCallback onUpgrade;

  const _ReadOnlyEntitlementBanner({
    required this.label,
    required this.isExpired,
    required this.clockTampered,
    required this.onUpgrade,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark
        ? AppColors.warning.withValues(alpha: 0.14)
        : AppColors.warning.withValues(alpha: 0.10);
    final fgColor = isDark ? const Color(0xFFFCD34D) : const Color(0xFFB45309);
    final msg = clockTampered
        ? '$label: Read-Only (verify time online)'
        : (isExpired
            ? '$label: Read-Only Mode (Subscription Ended)'
            : '$label: Read-Only Mode');

    return Material(
      color: bgColor,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        child: Row(
          children: [
            Icon(Icons.visibility_outlined, size: 15, color: fgColor),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                msg,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: fgColor,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            Tooltip(
              message: isExpired ? 'Renew subscription' : 'Upgrade to unlock editing',
              child: Semantics(
                button: true,
                label: isExpired
                    ? 'Renew your subscription to unlock all features'
                    : 'Upgrade to unlock editing access',
                child: TextButton(
                  onPressed: onUpgrade,
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                    foregroundColor: fgColor,
                  ),
                  child: Text(
                    isExpired ? 'Renew' : 'Upgrade',
                    style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}