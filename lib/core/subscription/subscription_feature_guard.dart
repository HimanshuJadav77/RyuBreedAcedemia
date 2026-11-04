import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../theme/app_theme.dart';
import 'subscription_model.dart';
import 'subscription_provider.dart';
import 'subscription_guard_modal.dart';

class SubscriptionFeatureGuard extends ConsumerWidget {
  final FeatureKey feature;
  final Widget child;
  final Widget? fallback;

  const SubscriptionFeatureGuard({
    super.key,
    required this.feature,
    required this.child,
    this.fallback,
  });

  /// Check entitlement imperatively before performing an action (e.g. creating homework, exporting PDF)
  static bool protect(
    BuildContext context,
    WidgetRef ref,
    FeatureKey feature,
    VoidCallback onAuthorized, {
    String? customMessage,
  }) {
    final hasAccess = ref.read(featureEntitlementProvider(feature));
    if (hasAccess) {
      onAuthorized();
      return true;
    } else {
      SubscriptionGuardModal.show(context, feature, customMessage: customMessage);
      return false;
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hasAccess = ref.watch(featureEntitlementProvider(feature));

    if (hasAccess) {
      return child;
    }

    if (fallback != null) {
      return fallback!;
    }

    return _buildLockedPlaceholder(context, ref);
  }

  Widget _buildLockedPlaceholder(BuildContext context, WidgetRef ref) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textSecondary = isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary;

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppColors.accent.withValues(alpha: 0.12),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.lock_outline,
                size: 32,
                color: AppColors.accent,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              '${feature.label} Locked',
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'This module requires an active subscription or trial.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                color: textSecondary,
              ),
            ),
            const SizedBox(height: 16),
            FilledButton.tonal(
              onPressed: () {
                SubscriptionGuardModal.show(context, feature);
              },
              child: const Text('View Upgrade Options'),
            ),
          ],
        ),
      ),
    );
  }
}

