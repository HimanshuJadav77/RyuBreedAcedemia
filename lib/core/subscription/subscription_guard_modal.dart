import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../theme/app_theme.dart';
import '../../providers/app_state_provider.dart';
import '../../screens/pricing_tier_modal.dart';
import '../ui/app_dialogs.dart';
import '../ui/gradient_button.dart';
import 'subscription_model.dart';
import 'subscription_provider.dart';

class SubscriptionGuardModal extends ConsumerWidget {
  final FeatureKey? feature;
  final AppScreenKey? screen;
  final String? quotaKey; // 'students' | 'batches' | 'staff'
  final String? customMessage;

  const SubscriptionGuardModal({
    super.key,
    this.feature,
    this.screen,
    this.quotaKey,
    this.customMessage,
  });

  static Future<void> show(
    BuildContext context,
    FeatureKey feature, {
    String? customMessage,
  }) {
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

  static Future<void> showForScreen(
    BuildContext context,
    AppScreenKey screen, {
    String? customMessage,
  }) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => SubscriptionGuardModal(
        screen: screen,
        customMessage: customMessage,
      ),
    );
  }

  static Future<void> showForQuota(
    BuildContext context,
    String quotaKey, {
    String? customMessage,
  }) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => SubscriptionGuardModal(
        quotaKey: quotaKey,
        customMessage: customMessage,
      ),
    );
  }

  DynamicPlanInfo? _resolveRecommendedPlan(
    SubscriptionModel sub,
    List<DynamicPlanInfo> plans,
  ) {
    final active = plans.where((p) => p.isActive && !p.archived).toList()
      ..sort((a, b) => a.displayOrder.compareTo(b.displayOrder));
    if (active.isEmpty) return null;

    final currentId = sub.effectivePlanId.toLowerCase();

    if (quotaKey != null) {
      final currentQ = sub.effectiveQuotas;
      for (final p in active) {
        if (sub.isValid && p.id.toLowerCase() == currentId) continue;
        final pq = p.quotas;
        final unlocksMore = switch (quotaKey) {
          'students' =>
            pq.isStudentsUnlimited || (!currentQ.isStudentsUnlimited && pq.maxStudents > currentQ.maxStudents),
          'batches' =>
            pq.isBatchesUnlimited || (!currentQ.isBatchesUnlimited && pq.maxBatches > currentQ.maxBatches),
          'staff' =>
            pq.isStaffUnlimited || (!currentQ.isStaffUnlimited && pq.maxStaff > currentQ.maxStaff),
          _ => false,
        };
        if (unlocksMore) return p;
      }
    }

    if (feature != null) {
      for (final p in active) {
        if (sub.isValid && p.id.toLowerCase() == currentId) continue;
        if (p.featurePermissions[feature!] == AccessMode.full) return p;
      }
    }

    if (screen != null) {
      for (final p in active) {
        if (sub.isValid && p.id.toLowerCase() == currentId) continue;
        if (p.screenPermissions[screen!] == AccessMode.full) return p;
      }
    }

    return active.firstWhere(
      (p) => !sub.isValid || p.id.toLowerCase() != currentId,
      orElse: () => active.last,
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sub = ref.watch(subscriptionProvider);
    final dynamicPlans = ref.watch(dynamicPlansProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surfaceColor = isDark
        ? AppColors.darkSurfaceElevated
        : AppColors.lightSurfaceElevated;
    final textPrimary = isDark
        ? AppColors.darkTextPrimary
        : AppColors.lightTextPrimary;
    final textSecondary = isDark
        ? AppColors.darkTextSecondary
        : AppColors.lightTextSecondary;

    final ent = screen != null
        ? sub.effectiveEntitlements[screen!.name]
        : (feature != null ? sub.effectiveEntitlements[feature!.name] : null);
    final isAdminRestricted =
        ent != null && (!ent.globallyEnabled || ent.instituteRestricted);

    final isExpired = sub.isExpired || !sub.isValid;
    final recommended = _resolveRecommendedPlan(sub, dynamicPlans);
    final targetPlanLabel = recommended != null
        ? '${recommended.name} (${recommended.formattedBasePrice})'
        : 'an eligible subscription plan';

    final subjectLabel = feature?.label ??
        screen?.label ??
        (quotaKey != null ? '${SubscriptionModel.formatPlanTitleCase(quotaKey!)} Limit' : 'Feature');

    final adminReason = ent?.restrictionReason?.trim() ?? '';
    final adminMessage = (adminReason.isNotEmpty &&
            adminReason != 'globally_disabled' &&
            adminReason != 'restricted_by_admin')
        ? '$subjectLabel is currently unavailable ($adminReason).'
        : '$subjectLabel is currently unavailable. Please try again later or contact support.';

    final defaultMessage = isAdminRestricted
        ? adminMessage
        : (sub.clockTampered
            ? 'Device clock rollback detected. Connect to the internet to re-verify your subscription.'
            : (isExpired
                ? 'Subscription inactive. Subscribe to use $subjectLabel.'
                : '$subjectLabel is unlocked on $targetPlanLabel.'));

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
              color: (isAdminRestricted || isExpired || sub.clockTampered)
                  ? AppColors.warning.withValues(alpha: 0.15)
                  : AppColors.accent.withValues(alpha: 0.15),
              shape: BoxShape.circle,
            ),
            child: Icon(
              isAdminRestricted
                  ? Icons.block_outlined
                  : ((isExpired || sub.clockTampered)
                      ? Icons.lock_clock_outlined
                      : Icons.lock_outline),
              size: 28,
              color: isAdminRestricted
                  ? AppColors.warning
                  : ((isExpired || sub.clockTampered)
                      ? AppColors.error
                      : AppColors.accent),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            isAdminRestricted
                ? '$subjectLabel Unavailable'
                : (sub.clockTampered
                    ? 'Clock Verification Required'
                    : (sub.isExpired
                        ? 'Subscription Expired'
                        : (isExpired ? 'Subscription Required' : 'Upgrade Required'))),
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: textPrimary,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            customMessage ?? defaultMessage,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, color: textSecondary, height: 1.4),
          ),
          const SizedBox(height: 24),
          if (isAdminRestricted) ...[
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () => Navigator.pop(context),
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: const Text('OK'),
              ),
            ),
          ] else ...[
            if (sub.trialEligible && !sub.isValid && !sub.clockTampered) ...[
              AppGradientButton(
                expand: true,
                borderRadius: 12,
                padding: const EdgeInsets.symmetric(vertical: 14),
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
                child: const Text('Start 7-Day Free Trial'),
              ),
              const SizedBox(height: 10),
            ],
            AppGradientButton(
              expand: true,
              borderRadius: 12,
              padding: const EdgeInsets.symmetric(vertical: 14),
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
              child: Text(
                sub.isExpired
                    ? 'Renew Subscription'
                    : (isExpired
                        ? 'Subscribe Now'
                        : (recommended != null ? 'Upgrade to $targetPlanLabel' : 'View Plans')),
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
        ],
      ),
    );
  }
}
