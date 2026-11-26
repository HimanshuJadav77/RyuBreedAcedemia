import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../theme/app_theme.dart';
import '../../providers/app_state_provider.dart';
import '../../state/app_state.dart';
import '../../screens/pricing_tier_modal.dart';
import '../ui/app_dialogs.dart';
import 'subscription_provider.dart';

class SubscriptionGuardModal extends ConsumerWidget {
  final FeatureKey feature;
  final String? customMessage;

  const SubscriptionGuardModal({
    super.key,
    required this.feature,
    this.customMessage,
  });

  static Future<void> show(BuildContext context, FeatureKey feature, {String? customMessage}) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => SubscriptionGuardModal(
        feature: feature,
        customMessage: customMessage,
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sub = ref.watch(subscriptionProvider);
    final plans = ref.watch(subscriptionPlansProvider).valueOrNull ?? const [];
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surfaceColor = isDark ? AppColors.darkSurfaceElevated : AppColors.lightSurfaceElevated;
    final textPrimary = isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary;
    final textSecondary = isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary;

    final isExpired = sub.status == 'expired' || !sub.isValid;
    final isSmartFeature = feature != FeatureKey.cloudSync &&
        feature != FeatureKey.multiDevice &&
        feature != FeatureKey.feeStructures &&
        feature != FeatureKey.pdfReceipts;
    final targetPlanId = isSmartFeature ? 'smart199' : 'core99';
    final matchedPlan = plans.cast<Map<String, dynamic>?>().firstWhere(
          (p) => p?['id'] == targetPlanId,
          orElse: () => null,
        );
    final targetPlanLabel = matchedPlan != null
        ? '${matchedPlan['name'] ?? (isSmartFeature ? 'Smart Plan' : 'Core Plan')} (₹${matchedPlan['priceINR'] ?? (isSmartFeature ? 199 : 99)})'
        : (isSmartFeature ? 'Smart Plan (₹199)' : 'Core Plan (₹99)');

    return Container(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
      decoration: BoxDecoration(
        color: surfaceColor,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: 40,
            height: 4,
            margin: const EdgeInsets.only(bottom: 20),
            decoration: BoxDecoration(
              color: textSecondary.withValues(alpha: 0.3),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              color: isExpired
                  ? AppColors.error.withValues(alpha: 0.15)
                  : AppColors.accent.withValues(alpha: 0.15),
              shape: BoxShape.circle,
            ),
            child: Icon(
              isExpired ? Icons.lock_clock_outlined : Icons.lock_outline,
              size: 28,
              color: isExpired ? AppColors.error : AppColors.accent,
            ),
          ),
          const SizedBox(height: 16),
          Text(
            isExpired ? 'Subscription Expired' : 'Feature Locked',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: textPrimary,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            customMessage ??
                (isExpired
                    ? 'Your subscription or trial has ended. Renew your plan to continue using ${feature.label} and cloud capabilities.'
                    : '${feature.label} is available exclusively on $targetPlanLabel.'),
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13,
              color: textSecondary,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 24),
          if (sub.trialEligible && isExpired) ...[
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: () async {
                  final hostContext = Navigator.of(context).context;
                  Navigator.pop(context);
                  final success = await ref
                      .read(subscriptionProvider.notifier)
                      .startTrial(sub.instituteId);
                  if (hostContext.mounted) {
                    await AppDialogs.showInfo(
                      hostContext,
                      title: success ? 'Trial Activated' : 'Trial Unavailable',
                      message: success
                          ? '7-Day Free Trial activated successfully!'
                          : 'Failed to activate trial. Please contact support.',
                      tone: success ? AppDialogTone.success : AppDialogTone.error,
                    );
                  }
                },
                icon: const Icon(Icons.flash_on, size: 18),
                label: const Text('Start 7-Day Free Trial'),
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.accent,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
              ),
            ),
            const SizedBox(height: 10),
          ],
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: () {
                Navigator.pop(context);
                final appState = ref.read(appStateProvider);
                showModalBottomSheet(
                  context: context,
                  isScrollControlled: true,
                  backgroundColor: Colors.transparent,
                  builder: (ctx) => PricingTierModal(state: appState),
                );
              },
              icon: const Icon(Icons.star_outline, size: 18),
              label: Text(
                isExpired ? 'Renew Subscription' : 'Upgrade to $targetPlanLabel',
              ),
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.accent,
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
            ),
          ),
          const SizedBox(height: 8),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(
              'Dismiss',
              style: TextStyle(color: textSecondary, fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }
}
