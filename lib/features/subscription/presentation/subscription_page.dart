import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../core/subscription/subscription_checkout_helper.dart';
import '../../../core/subscription/subscription_model.dart';
import '../../../core/subscription/subscription_provider.dart';
import '../../../core/subscription/subscription_service.dart';
import '../../../core/ui/app_dialogs.dart';
import '../../../database/sqlite_service.dart';
import '../../../providers/app_providers.dart';
import '../../../providers/app_state_provider.dart';
import '../../../state/app_state.dart';
import '../../../theme/app_theme.dart';

/// Full Subscription management page displaying active plan, quotas,
/// plan details, available plans, previous/expired plans, and Renew / Subscribe actions.
class SubscriptionPage extends ConsumerStatefulWidget {
  final bool showAppBar;

  const SubscriptionPage({super.key, this.showAppBar = true});

  @override
  ConsumerState<SubscriptionPage> createState() => _SubscriptionPageState();
}

class _SubscriptionPageState extends ConsumerState<SubscriptionPage> {
  late final SubscriptionCheckoutController _checkoutController;
  late PlanTier _selectedPlan;
  bool _isAnnual = true;
  bool _isPaymentLoading = false;
  bool _isTrialLoading = false;
  int? _sqliteBatches;
  int? _sqliteStudents;

  @override
  void initState() {
    super.initState();
    final currentPlan = ref.read(subscriptionProvider).plan;
    _selectedPlan =
        currentPlan == PlanTier.free ? PlanTier.smart199 : currentPlan;
    _checkoutController = SubscriptionCheckoutController(
      onLoadingChanged: ({bool? isPaymentLoading, bool? isTrialLoading}) {
        if (!mounted) return;
        setState(() {
          if (isPaymentLoading != null) _isPaymentLoading = isPaymentLoading;
          if (isTrialLoading != null) _isTrialLoading = isTrialLoading;
        });
      },
      onPaymentVerifiedSuccess: (planTitle, paymentId, licenseKey) {
        if (!mounted) return;
        AppDialogs.showSuccess(
          context,
          '$planTitle is now active.\nLicense: $licenseKey\nPayment ID: $paymentId',
          title: 'Subscription Activated',
        );
      },
    )..init();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _refreshData();
    });
  }

  @override
  void dispose() {
    _checkoutController.dispose();
    super.dispose();
  }

  Future<void> _refreshData() async {
    final state = ref.read(appStateProvider);
    if (state.instituteId.isNotEmpty && !state.instituteId.startsWith('mock-')) {
      try {
        final sub = await SubscriptionService.instance
            .fetchAndVerifyLicense(state.instituteId);
        state.setPlan(sub.plan);
        if (sub.licenseKey != null && sub.licenseKey!.isNotEmpty) {
          state.activateSmartLicense(sub.plan.name, sub.licenseKey!);
        }
        ref.read(subscriptionProvider.notifier).refresh();
        ref.invalidate(subscriptionPlansProvider);
        ref.invalidate(subscriptionHistoryProvider);
      } catch (_) {}
    }
    try {
      final counts = await SQLiteService().getInstituteCounts(
        instituteId: state.instituteId,
      );
      if (mounted) {
        setState(() {
          _sqliteBatches = counts.batches;
          _sqliteStudents = counts.students;
        });
      }
    } catch (_) {}
  }

  Map<String, dynamic> _findDynamicPlan(
    List<Map<String, dynamic>> plans,
    PlanTier tier,
  ) {
    final id = (tier == PlanTier.smart199 || tier == PlanTier.smart299)
        ? 'smart199'
        : 'core99';
    return plans.firstWhere(
      (element) => element['id'] == id,
      orElse: () => <String, dynamic>{},
    );
  }

  String _planTitle(List<Map<String, dynamic>> plans, PlanTier tier) {
    final raw = _findDynamicPlan(plans, tier)['name'] as String?;
    if (raw != null && raw.trim().isNotEmpty) {
      return SubscriptionModel.formatPlanTitleCase(raw);
    }
    return switch (tier) {
      PlanTier.smart199 || PlanTier.smart299 => 'Smart Plan',
      PlanTier.core99 => 'Core Plan',
      PlanTier.free => 'Local Only',
    };
  }

  int _monthlyPrice(List<Map<String, dynamic>> plans, PlanTier tier) {
    final p = _findDynamicPlan(plans, tier);
    return (p['priceINR'] as num?)?.toInt() ?? tier.monthlyPrice;
  }

  int _annualPrice(List<Map<String, dynamic>> plans, PlanTier tier) {
    final p = _findDynamicPlan(plans, tier);
    return (p['annualPriceINR'] as num?)?.toInt() ??
        (tier == PlanTier.core99 ? 948 : 1908);
  }

  List<String> _planFeatures(
    List<Map<String, dynamic>> plans,
    PlanTier tier,
    List<String> fallback,
  ) {
    final raw = _findDynamicPlan(plans, tier)['features'];
    if (raw is List && raw.isNotEmpty) {
      return raw.map((e) => e.toString()).toList();
    }
    return fallback;
  }

  String _formatDate(DateTime? dt) {
    if (dt == null) return '—';
    return DateFormat('dd MMM yyyy').format(dt.toLocal());
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surfaceColor =
        isDark ? AppColors.darkSurface : AppColors.lightSurfaceElevated;
    final borderColor = isDark ? AppColors.darkBorder : AppColors.lightBorder;
    final textPrimary =
        isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary;
    final textSecondary =
        isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary;

    final state = ref.watch(appStateProvider);
    final sub = ref.watch(subscriptionProvider);
    final plansAsync = ref.watch(subscriptionPlansProvider);
    final dynamicPlans =
        plansAsync.valueOrNull ?? SubscriptionService.instance.cachedPlans;
    final historyAsync = ref.watch(subscriptionHistoryProvider);

    final batchesUsed =
        _sqliteBatches ?? (ref.watch(batchesProvider).valueOrNull ?? []).length;
    final studentsUsed = _sqliteStudents ??
        (ref.watch(studentsProvider).valueOrNull ?? [])
            .where((s) => s.isActive)
            .length;
    final staffUsed = (ref.watch(staffProvider).valueOrNull ?? []).length;

    final activePlanTitle = sub.resolveDisplayTitle(dynamicPlans: dynamicPlans);
    final bool hasActiveSub = sub.isValid && !sub.plan.isFree;
    final bool isExpired = sub.isExpired;

    final bool isSelectedActivePlan = hasActiveSub &&
        !sub.isTrial &&
        (sub.plan == _selectedPlan ||
            (sub.plan == PlanTier.smart199 &&
                _selectedPlan == PlanTier.smart299));

    final String primaryCtaLabel;
    if (isSelectedActivePlan) {
      primaryCtaLabel = 'Active Plan';
    } else if (isExpired) {
      primaryCtaLabel = 'Renew';
    } else if (!hasActiveSub) {
      primaryCtaLabel = 'Subscribe';
    } else {
      primaryCtaLabel = 'Switch to ${_planTitle(dynamicPlans, _selectedPlan)}';
    }

    final body = RefreshIndicator(
      onRefresh: _refreshData,
      color: AppColors.accent,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
        children: [
          // 1. Active Plan Summary Card
          _buildActivePlanCard(
            sub: sub,
            activePlanTitle: activePlanTitle,
            hasActiveSub: hasActiveSub,
            isExpired: isExpired,
            isDark: isDark,
            surfaceColor: surfaceColor,
            borderColor: borderColor,
            textPrimary: textPrimary,
            textSecondary: textSecondary,
          ),
          const SizedBox(height: 20),

          // 2. Available Quotas
          Text(
            'Available Quotas',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: textPrimary,
            ),
          ),
          const SizedBox(height: 8),
          Card(
            color: surfaceColor,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(color: borderColor),
            ),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  _QuotaRow(
                    label: 'Students',
                    used: studentsUsed,
                    limit: sub.isValid ? sub.maxStudents : PlanTier.free.maxStudents,
                    textPrimary: textPrimary,
                    textSecondary: textSecondary,
                  ),
                  const SizedBox(height: 12),
                  _QuotaRow(
                    label: 'Batches',
                    used: batchesUsed,
                    limit: sub.isValid ? sub.maxBatches : PlanTier.free.maxBatches,
                    textPrimary: textPrimary,
                    textSecondary: textSecondary,
                  ),
                  const SizedBox(height: 12),
                  _QuotaRow(
                    label: 'Staff Members',
                    used: staffUsed,
                    limit: sub.isValid ? sub.maxStaff : PlanTier.free.maxStaff,
                    textPrimary: textPrimary,
                    textSecondary: textSecondary,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),

          // 3. Plan Details (Current entitlements)
          Text(
            'Plan Details',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: textPrimary,
            ),
          ),
          const SizedBox(height: 8),
          Card(
            color: surfaceColor,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(color: borderColor),
            ),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _DetailRow(
                    label: 'Current Tier',
                    value: activePlanTitle,
                    textPrimary: textPrimary,
                    textSecondary: textSecondary,
                  ),
                  const Divider(height: 18),
                  _DetailRow(
                    label: 'Status',
                    value: SubscriptionModel.formatPlanTitleCase(sub.status),
                    textPrimary: textPrimary,
                    textSecondary: textSecondary,
                  ),
                  if (sub.activatedAt != null) ...[
                    const Divider(height: 18),
                    _DetailRow(
                      label: 'Activated On',
                      value: _formatDate(sub.activatedAt),
                      textPrimary: textPrimary,
                      textSecondary: textSecondary,
                    ),
                  ],
                  if (sub.validUntil != null) ...[
                    const Divider(height: 18),
                    _DetailRow(
                      label: isExpired ? 'Expired On' : 'Renews / Expires On',
                      value: _formatDate(sub.validUntil),
                      textPrimary: textPrimary,
                      textSecondary: textSecondary,
                    ),
                  ],
                  if (sub.licenseKey != null && sub.licenseKey!.isNotEmpty) ...[
                    const Divider(height: 18),
                    _DetailRow(
                      label: 'License Key',
                      value: sub.licenseKey!,
                      isMonospace: true,
                      textPrimary: textPrimary,
                      textSecondary: textSecondary,
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 24),

          // 4. Available Plans & Billing Toggle
          Row(
            children: [
              Expanded(
                child: Text(
                  'Available Plans',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: textPrimary,
                  ),
                ),
              ),
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: false, label: Text('Monthly')),
                  ButtonSegment(value: true, label: Text('Annual')),
                ],
                selected: {_isAnnual},
                onSelectionChanged: (sel) {
                  setState(() => _isAnnual = sel.first);
                },
                style: ButtonStyle(
                  visualDensity: VisualDensity.compact,
                  textStyle: WidgetStateProperty.all(
                    const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          _AvailablePlanCard(
            title: _planTitle(dynamicPlans, PlanTier.core99),
            subtitle: 'Starter Cloud Operations',
            priceText: _isAnnual
                ? '₹${(_annualPrice(dynamicPlans, PlanTier.core99) / 12).round()}/mo'
                : '₹${_monthlyPrice(dynamicPlans, PlanTier.core99)}/mo',
            billingNote: _isAnnual
                ? 'Billed ₹${_annualPrice(dynamicPlans, PlanTier.core99)} yearly'
                : 'Billed monthly',
            features: _planFeatures(dynamicPlans, PlanTier.core99, const [
              'Up to 150 Students & 10 Batches',
              'Cloud Backup Sync & Multi-Device Access',
              'Fee Structures & Custom PDF Receipts',
            ]),
            isSelected: _selectedPlan == PlanTier.core99,
            isActive: hasActiveSub && sub.plan == PlanTier.core99 && !sub.isTrial,
            isDark: isDark,
            surfaceColor: surfaceColor,
            borderColor: borderColor,
            textPrimary: textPrimary,
            textSecondary: textSecondary,
            onTap: () => setState(() => _selectedPlan = PlanTier.core99),
          ),
          const SizedBox(height: 12),
          _AvailablePlanCard(
            title: _planTitle(dynamicPlans, PlanTier.smart199),
            subtitle: 'Full Academics & Intelligence Hub',
            badge: 'Popular',
            priceText: _isAnnual
                ? '₹${(_annualPrice(dynamicPlans, PlanTier.smart199) / 12).round()}/mo'
                : '₹${_monthlyPrice(dynamicPlans, PlanTier.smart199)}/mo',
            billingNote: _isAnnual
                ? 'Billed ₹${_annualPrice(dynamicPlans, PlanTier.smart199)} yearly'
                : 'Billed monthly',
            features: _planFeatures(dynamicPlans, PlanTier.smart199, const [
              'Unlimited Students, Batches & Staff',
              'Homework, Tests, Study Materials & Lesson Plans',
              'Performance PDF Reports, ID Cards & Certificates',
            ]),
            isSelected: _selectedPlan == PlanTier.smart199 ||
                _selectedPlan == PlanTier.smart299,
            isActive: hasActiveSub && sub.plan.isSmart && !sub.isTrial,
            isDark: isDark,
            surfaceColor: surfaceColor,
            borderColor: borderColor,
            textPrimary: textPrimary,
            textSecondary: textSecondary,
            onTap: () => setState(() => _selectedPlan = PlanTier.smart199),
          ),
          const SizedBox(height: 16),

          if (sub.trialEligible) ...[
            SizedBox(
              width: double.infinity,
              height: 48,
              child: OutlinedButton.icon(
                onPressed: _isTrialLoading
                    ? null
                    : () => _checkoutController.startTrial(context, state, ref),
                icon: _isTrialLoading
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.flash_on_rounded, color: AppColors.accent),
                label: const Text('Start 7-Day Free Trial'),
                style: OutlinedButton.styleFrom(
                  side: const BorderSide(color: AppColors.accent, width: 1.4),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 10),
          ],

          SizedBox(
            width: double.infinity,
            height: 50,
            child: FilledButton.icon(
              onPressed: (isSelectedActivePlan || _isPaymentLoading)
                  ? null
                  : () {
                      final amountINR = _isAnnual
                          ? _annualPrice(dynamicPlans, _selectedPlan)
                          : _monthlyPrice(dynamicPlans, _selectedPlan);
                      _checkoutController.initiateCheckout(
                        context,
                        state,
                        ref,
                        plan: _selectedPlan,
                        planTitle: _planTitle(dynamicPlans, _selectedPlan),
                        isAnnual: _isAnnual,
                        amountINR: amountINR,
                      );
                    },
              icon: _isPaymentLoading
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : Icon(
                      isSelectedActivePlan
                          ? Icons.check_circle_outline
                          : (isExpired
                              ? Icons.refresh_rounded
                              : Icons.payment_rounded),
                    ),
              label: Text(
                primaryCtaLabel,
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
              ),
              style: FilledButton.styleFrom(
                backgroundColor: isSelectedActivePlan
                    ? AppColors.success
                    : AppColors.accent,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
            ),
          ),
          const SizedBox(height: 24),

          // 5. Previous / Expired Plans History
          Text(
            'Previous & Expired Plans',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: textPrimary,
            ),
          ),
          const SizedBox(height: 8),
          historyAsync.when(
            loading: () => const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
            ),
            error: (_, _) => _EmptyHistoryCard(
              surfaceColor: surfaceColor,
              borderColor: borderColor,
              textSecondary: textSecondary,
            ),
            data: (items) {
              final pastItems =
                  items.where((e) => e.isExpiredOrEnded || !hasActiveSub).toList();
              if (pastItems.isEmpty) {
                return _EmptyHistoryCard(
                  surfaceColor: surfaceColor,
                  borderColor: borderColor,
                  textSecondary: textSecondary,
                );
              }
              return Column(
                children: pastItems.map((entry) {
                  final statusLabel =
                      SubscriptionModel.formatPlanTitleCase(entry.status);
                  final isEntryExpired = entry.isExpiredOrEnded;
                  return Card(
                    margin: const EdgeInsets.only(bottom: 10),
                    color: surfaceColor,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                      side: BorderSide(color: borderColor),
                    ),
                    child: ListTile(
                      leading: Icon(
                        isEntryExpired
                            ? Icons.history_toggle_off_rounded
                            : Icons.receipt_long_outlined,
                        color: isEntryExpired
                            ? AppColors.warning
                            : AppColors.accent,
                      ),
                      title: Text(
                        entry.planName,
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: textPrimary,
                        ),
                      ),
                      subtitle: Text(
                        [
                          statusLabel,
                          if (entry.startedAt != null)
                            'From ${_formatDate(entry.startedAt)}',
                          if (entry.endedAt != null)
                            'Ended ${_formatDate(entry.endedAt)}',
                        ].join(' • '),
                        style: TextStyle(fontSize: 12, color: textSecondary),
                      ),
                      trailing: entry.amountINR != null
                          ? Text(
                              '₹${entry.amountINR}',
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                color: textPrimary,
                              ),
                            )
                          : null,
                    ),
                  );
                }).toList(),
              );
            },
          ),
        ],
      ),
    );

    if (!widget.showAppBar) return body;

    return Scaffold(
      backgroundColor: isDark ? AppColors.darkBg : AppColors.lightBg,
      appBar: AppBar(title: const Text('Subscription')),
      body: body,
    );
  }

  Widget _buildActivePlanCard({
    required SubscriptionModel sub,
    required String activePlanTitle,
    required bool hasActiveSub,
    required bool isExpired,
    required bool isDark,
    required Color surfaceColor,
    required Color borderColor,
    required Color textPrimary,
    required Color textSecondary,
  }) {
    final String statusText;
    if (sub.isTrial && sub.isValid) {
      statusText = 'Trial (${sub.remainingDays}d left)';
    } else if (hasActiveSub) {
      statusText = 'Active';
    } else if (isExpired) {
      statusText = 'Expired';
    } else {
      statusText = 'Unsubscribed';
    }

    if (hasActiveSub) {
      return Container(
        decoration: AppTheme.primaryGradientDecoration(
          borderRadius: 20,
          boxShadow: [
            BoxShadow(
              color: AppColors.gradientBlue.withValues(alpha: 0.2),
              blurRadius: 14,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Text(
                  'Active Plan',
                  style: TextStyle(
                    color: Colors.white70,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    statusText,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              activePlanTitle,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 22,
                fontWeight: FontWeight.w800,
              ),
            ),
            if (sub.validUntil != null) ...[
              const SizedBox(height: 6),
              Text(
                'Valid until ${_formatDate(sub.validUntil)}',
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.9),
                  fontSize: 13,
                ),
              ),
            ],
          ],
        ),
      );
    }

    return Card(
      color: surfaceColor,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: borderColor),
      ),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Current Plan',
                    style: TextStyle(fontSize: 12, color: textSecondary),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    activePlanTitle,
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      color: textPrimary,
                    ),
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: (isExpired ? AppColors.warning : AppColors.freeTier)
                    .withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                statusText,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: isExpired ? AppColors.warning : textSecondary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _QuotaRow extends StatelessWidget {
  final String label;
  final int used;
  final int limit;
  final Color textPrimary;
  final Color textSecondary;

  const _QuotaRow({
    required this.label,
    required this.used,
    required this.limit,
    required this.textPrimary,
    required this.textSecondary,
  });

  @override
  Widget build(BuildContext context) {
    final isUnlimited = limit >= 999999;
    final progress = isUnlimited || limit <= 0
        ? 0.0
        : (used / limit).clamp(0.0, 1.0);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: textPrimary,
              ),
            ),
            Text(
              isUnlimited ? '$used / Unlimited' : '$used / $limit',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: textSecondary,
              ),
            ),
          ],
        ),
        if (!isUnlimited) ...[
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 6,
              backgroundColor: AppColors.accent.withValues(alpha: 0.12),
              valueColor: AlwaysStoppedAnimation<Color>(
                progress >= 0.9 ? AppColors.warning : AppColors.accent,
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _DetailRow extends StatelessWidget {
  final String label;
  final String value;
  final bool isMonospace;
  final Color textPrimary;
  final Color textSecondary;

  const _DetailRow({
    required this.label,
    required this.value,
    this.isMonospace = false,
    required this.textPrimary,
    required this.textSecondary,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label, style: TextStyle(fontSize: 13, color: textSecondary)),
        const SizedBox(width: 12),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.end,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              fontFamily: isMonospace ? 'monospace' : null,
              color: textPrimary,
            ),
          ),
        ),
      ],
    );
  }
}

class _AvailablePlanCard extends StatelessWidget {
  final String title;
  final String subtitle;
  final String? badge;
  final String priceText;
  final String billingNote;
  final List<String> features;
  final bool isSelected;
  final bool isActive;
  final bool isDark;
  final Color surfaceColor;
  final Color borderColor;
  final Color textPrimary;
  final Color textSecondary;
  final VoidCallback onTap;

  const _AvailablePlanCard({
    required this.title,
    required this.subtitle,
    this.badge,
    required this.priceText,
    required this.billingNote,
    required this.features,
    required this.isSelected,
    required this.isActive,
    required this.isDark,
    required this.surfaceColor,
    required this.borderColor,
    required this.textPrimary,
    required this.textSecondary,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: isSelected
              ? (isDark
                  ? AppColors.darkSurfaceHover
                  : AppColors.accentLight.withValues(alpha: 0.7))
              : surfaceColor,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isSelected ? AppColors.accent : borderColor,
            width: isSelected ? 2 : 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            title,
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              color: textPrimary,
                            ),
                          ),
                          if (isActive)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 2),
                              decoration: BoxDecoration(
                                color: AppColors.success.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: const Text(
                                'Current',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.success,
                                ),
                              ),
                            )
                          else if (badge != null)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 2),
                              decoration: BoxDecoration(
                                color: AppColors.accent.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                badge!,
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.accent,
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: TextStyle(fontSize: 12, color: textSecondary),
                      ),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      priceText,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: AppColors.accent,
                      ),
                    ),
                    Text(
                      billingNote,
                      style: TextStyle(fontSize: 11, color: textSecondary),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 12),
            ...features.map(
              (f) => Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(
                  children: [
                    const Icon(
                      Icons.check_circle_outline_rounded,
                      size: 15,
                      color: AppColors.accent,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        f,
                        style: TextStyle(fontSize: 12, color: textSecondary),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyHistoryCard extends StatelessWidget {
  final Color surfaceColor;
  final Color borderColor;
  final Color textSecondary;

  const _EmptyHistoryCard({
    required this.surfaceColor,
    required this.borderColor,
    required this.textSecondary,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      color: surfaceColor,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: borderColor),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Icon(Icons.history_rounded, color: textSecondary, size: 20),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'No previous or expired plans found.',
                style: TextStyle(fontSize: 13, color: textSecondary),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
