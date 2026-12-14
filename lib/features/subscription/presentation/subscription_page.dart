import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import '../../../core/subscription/subscription_checkout_helper.dart';
import '../../../core/subscription/subscription_model.dart';
import '../../../core/subscription/subscription_provider.dart';
import '../../../core/subscription/subscription_service.dart';
import '../../../core/ui/app_dialogs.dart';
import '../../../core/ui/gradient_button.dart';
import '../../../database/sqlite_service.dart';
import '../../../providers/app_providers.dart';
import '../../../providers/app_state_provider.dart';
import '../../../routes/app_routes.dart';
import '../../../theme/app_theme.dart';

/// Full Subscription management page displaying active plan, dynamic quotas,
/// plan details, database-driven available plans, previous/expired plans,
/// and Renew / Subscribe actions.
class SubscriptionPage extends ConsumerStatefulWidget {
  final bool showAppBar;

  const SubscriptionPage({super.key, this.showAppBar = true});

  @override
  ConsumerState<SubscriptionPage> createState() => _SubscriptionPageState();
}

class _SubscriptionPageState extends ConsumerState<SubscriptionPage> {
  late final SubscriptionCheckoutController _checkoutController;
  String? _selectedPlanId;
  bool _isAnnual = true;
  bool _isPaymentLoading = false;
  bool _isTrialLoading = false;
  bool _isRefreshing = false;
  Future<void>? _inFlightRefresh;
  int? _sqliteBatches;
  int? _sqliteStudents;

  @override
  void initState() {
    super.initState();
    final currentId = ref.read(subscriptionProvider).effectivePlanId;
    if (currentId.isNotEmpty) {
      _selectedPlanId = currentId;
    }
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
        final activeSub = ref.read(subscriptionProvider);
        final validUntilStr = activeSub.validUntil != null
            ? DateFormat('dd MMM yyyy').format(activeSub.validUntil!.toLocal())
            : 'Active';
        AppDialogs.showSuccess(
          context,
          '$planTitle is now active.\nValid Until: $validUntilStr\nLicense: $licenseKey\nPayment ID: $paymentId',
          title: 'Subscription Activated',
        );
      },
    )..init();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      // Stale-while-revalidate: use cached state immediately, refresh in background
      // without forcing a full reload on every navigation unless explicitly needed
      _refreshData(forceRefresh: false);
    });
  }

  @override
  void dispose() {
    _checkoutController.dispose();
    super.dispose();
  }

  Future<void> _refreshData({
    bool forceRefresh = false,
    bool showNoPlanDialog = false,
  }) async {
    if (_inFlightRefresh != null) {
      await _inFlightRefresh;
      if (showNoPlanDialog && mounted) {
        final sub = ref.read(subscriptionProvider);
        if (!sub.isValid) {
          await _showNoPlanDialogFor(sub);
        }
      }
      return;
    }

    final completer = _runRefreshData(
      forceRefresh: forceRefresh,
      showNoPlanDialog: showNoPlanDialog,
    );
    _inFlightRefresh = completer;
    try {
      await completer;
    } finally {
      if (identical(_inFlightRefresh, completer)) {
        _inFlightRefresh = null;
      }
    }
  }

  Future<void> _showNoPlanDialogFor(SubscriptionModel sub) async {
    if (!mounted) return;
    final reason = sub.statusReason;
    final msg = sub.status == 'expired'
        ? 'Subscription expired. Please subscribe or renew a plan.'
        : (sub.status == 'revoked'
              ? 'Subscription revoked${reason != null ? ': $reason' : ''}.'
              : (sub.status == 'cancelled'
                    ? 'Subscription cancelled${reason != null ? ': $reason' : ''}.'
                    : 'No active subscription or trial plan.'));
    await AppDialogs.showInfo(
      context,
      title: 'No Active Plan',
      message: msg,
      tone: AppDialogTone.warning,
    );
  }

  Future<void> _runRefreshData({
    required bool forceRefresh,
    required bool showNoPlanDialog,
  }) async {
    final state = ref.read(appStateProvider);
    final shouldFetchCloud =
        state.instituteId.isNotEmpty &&
        !state.instituteId.startsWith('mock-') &&
        (Firebase.apps.isNotEmpty || showNoPlanDialog);
    if (shouldFetchCloud && mounted) {
      setState(() => _isRefreshing = true);
    }
    try {
      if (shouldFetchCloud) {
        try {
          final sub = await SubscriptionService.instance.fetchAndVerifyLicense(
            state.instituteId,
            forceRefresh: forceRefresh,
          );
          state.setPlan(sub.isValid ? sub.plan : PlanTier.free);
          if (sub.isValid &&
              sub.licenseKey != null &&
              sub.licenseKey!.isNotEmpty) {
            state.activateSmartLicense(sub.effectivePlanId, sub.licenseKey!);
          }
          ref.read(subscriptionProvider.notifier).refresh();
          if (forceRefresh) {
            ref.invalidate(subscriptionPlansProvider);
            ref.invalidate(subscriptionHistoryProvider);
          }
          if (showNoPlanDialog && mounted && !sub.isValid) {
            await _showNoPlanDialogFor(sub);
          }
        } catch (e) {
          if (showNoPlanDialog && mounted) {
            await AppDialogs.showWarning(
              context,
              'Could not verify subscription from cloud records. Please check your internet connection.',
              title: 'Verification Unavailable',
            );
          }
        }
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
    } finally {
      if (mounted) {
        setState(() => _isRefreshing = false);
      }
    }
  }

  String _formatDate(DateTime? dt) {
    if (dt == null) return '—';
    return DateFormat('dd MMM yyyy').format(dt.toLocal());
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surfaceColor = isDark
        ? AppColors.darkSurface
        : AppColors.lightSurfaceElevated;
    final borderColor = isDark ? AppColors.darkBorder : AppColors.lightBorder;
    final textPrimary = isDark
        ? AppColors.darkTextPrimary
        : AppColors.lightTextPrimary;
    final textSecondary = isDark
        ? AppColors.darkTextSecondary
        : AppColors.lightTextSecondary;

    final state = ref.watch(appStateProvider);
    final sub = ref.watch(subscriptionProvider);
    final plansAsync = ref.watch(subscriptionPlansProvider);
    final dynamicPlanMaps =
        plansAsync.valueOrNull ?? SubscriptionService.instance.cachedPlans;
    final availablePlans =
        (dynamicPlanMaps.map(DynamicPlanInfo.fromJson).toList()
          ..removeWhere((p) => !p.isActive || p.archived)
          ..sort((a, b) => a.displayOrder.compareTo(b.displayOrder)));
    final historyAsync = ref.watch(subscriptionHistoryProvider);

    DynamicPlanInfo? selectedPlan;
    if (availablePlans.isNotEmpty) {
      selectedPlan = availablePlans.cast<DynamicPlanInfo?>().firstWhere(
        (p) => p?.id.toLowerCase() == (_selectedPlanId ?? '').toLowerCase(),
        orElse: () => availablePlans.last,
      );
    }

    final batchesUsed =
        _sqliteBatches ?? (ref.watch(batchesProvider).valueOrNull ?? []).length;
    final studentsUsed =
        _sqliteStudents ??
        (ref.watch(studentsProvider).valueOrNull ?? [])
            .where((s) => s.isActive)
            .length;
    final staffUsed = (ref.watch(staffProvider).valueOrNull ?? []).length;

    final activePlanTitle = sub.resolveDisplayTitle(
      dynamicPlans: dynamicPlanMaps,
    );
    final bool hasActiveSub = sub.isValid;
    final bool isExpired = sub.isExpired;
    final effectiveQuotas = sub.effectiveQuotas;

    final bool isSelectedActivePlan =
        hasActiveSub &&
        !sub.isTrial &&
        selectedPlan != null &&
        sub.effectivePlanId.toLowerCase() == selectedPlan.id.toLowerCase();

    final String primaryCtaLabel;
    if (selectedPlan == null) {
      primaryCtaLabel = 'Loading Plans...';
    } else if (isSelectedActivePlan) {
      primaryCtaLabel = 'Active Plan';
    } else if (isExpired) {
      primaryCtaLabel = 'Renew';
    } else if (!hasActiveSub) {
      primaryCtaLabel = 'Subscribe';
    } else {
      primaryCtaLabel =
          'Switch to ${SubscriptionModel.formatPlanTitleCase(selectedPlan.name)}';
    }

    final body = RefreshIndicator(
      onRefresh: () =>
          _refreshData(forceRefresh: true, showNoPlanDialog: true),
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
                    limit: effectiveQuotas.isStudentsUnlimited
                        ? 999999
                        : effectiveQuotas.maxStudents,
                    textPrimary: textPrimary,
                    textSecondary: textSecondary,
                  ),
                  const SizedBox(height: 12),
                  _QuotaRow(
                    label: 'Batches',
                    used: batchesUsed,
                    limit: effectiveQuotas.isBatchesUnlimited
                        ? 999999
                        : effectiveQuotas.maxBatches,
                    textPrimary: textPrimary,
                    textSecondary: textSecondary,
                  ),
                  const SizedBox(height: 12),
                  _QuotaRow(
                    label: 'Staff Members',
                    used: staffUsed,
                    limit: effectiveQuotas.isStaffUnlimited
                        ? 999999
                        : effectiveQuotas.maxStaff,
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
                  if (sub.statusReason != null) ...[
                    const Divider(height: 18),
                    _DetailRow(
                      label: sub.isRevoked
                          ? 'Revocation Reason'
                          : 'Cancellation Reason',
                      value: sub.statusReason!,
                      textPrimary: textPrimary,
                      textSecondary: textSecondary,
                    ),
                  ],
                  if (sub.statusChangedAt != null) ...[
                    const Divider(height: 18),
                    _DetailRow(
                      label: 'Status Updated',
                      value: DateFormat('dd MMM yyyy, hh:mm a').format(
                        sub.statusChangedAt!.toLocal(),
                      ),
                      textPrimary: textPrimary,
                      textSecondary: textSecondary,
                    ),
                  ],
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

          if (plansAsync.isLoading && availablePlans.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 20),
              child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
            )
          else if (availablePlans.isEmpty)
            Card(
              color: surfaceColor,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: BorderSide(color: borderColor),
              ),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  'Plans could not be loaded right now. Pull down to refresh when online.',
                  style: TextStyle(fontSize: 13, color: textSecondary),
                ),
              ),
            )
          else
            ...availablePlans.map((plan) {
              final isSelected = selectedPlan?.id == plan.id;
              final isActiveCard =
                  hasActiveSub &&
                  !sub.isTrial &&
                  sub.effectivePlanId.toLowerCase() == plan.id.toLowerCase();
              final priceText = _isAnnual
                  ? plan.formattedAnnualMonthlyEquivalent
                  : '${plan.formattedBasePrice}/${plan.durationDays}d';
              final billingNote = _isAnnual
                  ? 'Billed ${plan.formattedAnnualPrice} yearly'
                  : 'Billed every ${plan.durationDays} days';

              return Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: _AvailablePlanCard(
                  title: SubscriptionModel.formatPlanTitleCase(plan.name),
                  subtitle: plan.description.isNotEmpty
                      ? plan.description
                      : (plan.quotas.isStudentsUnlimited
                            ? 'Unlimited Capacity'
                            : 'Up to ${plan.quotas.maxStudents} Students & ${plan.quotas.maxBatches} Batches'),
                  badge: plan.badgeText.isNotEmpty ? plan.badgeText : null,
                  priceText: priceText,
                  billingNote: billingNote,
                  features: plan.features,
                  isSelected: isSelected,
                  isActive: isActiveCard,
                  isDark: isDark,
                  surfaceColor: surfaceColor,
                  borderColor: borderColor,
                  textPrimary: textPrimary,
                  textSecondary: textSecondary,
                  onTap: () => setState(() => _selectedPlanId = plan.id),
                ),
              );
            }),

          const SizedBox(height: 4),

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
                    : const Icon(
                        Icons.flash_on_rounded,
                        color: AppColors.accent,
                      ),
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
            child: AppGradientButton(
              expand: true,
              borderRadius: 14,
              solidColor: isSelectedActivePlan ? AppColors.success : null,
              onPressed:
                  (selectedPlan == null ||
                      isSelectedActivePlan ||
                      _isPaymentLoading)
                  ? null
                  : () {
                      final activeSelection = selectedPlan!;
                      final amount = _isAnnual
                          ? activeSelection.annualPrice
                          : activeSelection.price;
                      _checkoutController.initiateCheckout(
                        context,
                        state,
                        ref,
                        planId: activeSelection.id,
                        planTitle: activeSelection.name,
                        isAnnual: _isAnnual,
                        amount: amount,
                        currency: activeSelection.currency,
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
              child: Text(
                primaryCtaLabel,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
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
              final pastItems = items
                  .where((e) => e.isExpiredOrEnded)
                  .toList();
              if (pastItems.isEmpty) {
                return _EmptyHistoryCard(
                  surfaceColor: surfaceColor,
                  borderColor: borderColor,
                  textSecondary: textSecondary,
                );
              }
              return Column(
                children: pastItems.map((entry) {
                  final statusLabel = SubscriptionModel.formatPlanTitleCase(
                    entry.status,
                  );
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
                              '${entry.currencySymbol}${entry.amountINR}',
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

    void handleBackNavigation() {
      final nav = Navigator.of(context);
      if (nav.canPop()) {
        nav.pop();
        return;
      }
      final isLoggedIn = ref.read(appStateProvider).isLoggedIn;
      final fallback = isLoggedIn ? AppRoutes.dashboard : AppRoutes.login;
      final router = GoRouter.maybeOf(context);
      if (router != null) {
        router.go(fallback);
      }
    }

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) handleBackNavigation();
      },
      child: Scaffold(
        backgroundColor: isDark ? AppColors.darkBg : AppColors.lightBg,
        appBar: AppBar(
          leading: IconButton(
            icon: const Icon(Icons.arrow_back),
            tooltip: 'Back',
            onPressed: handleBackNavigation,
          ),
          title: const Text('Subscription'),
        actions: [
          IconButton(
            tooltip: 'Refresh plans & status',
            onPressed: _isRefreshing
                ? null
                : () => _refreshData(
                      forceRefresh: true,
                      showNoPlanDialog: true,
                    ),
            icon: _isRefreshing
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: body,
      ),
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
      statusText = 'Trial (${sub.daysRemaining}d left)';
    } else if (hasActiveSub) {
      statusText = 'Active';
    } else if (sub.isSuspended) {
      statusText = 'Suspended';
    } else if (sub.isRevoked) {
      statusText = 'Revoked';
    } else if (sub.isCancelled) {
      statusText = 'Cancelled';
    } else if (sub.isPending) {
      statusText = 'Pending';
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
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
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
                  if (sub.statusReason != null) ...[
                    const SizedBox(height: 6),
                    Text(
                      'Reason: ${sub.statusReason}',
                      style: TextStyle(fontSize: 12, color: AppColors.error),
                    ),
                  ],
                  if (sub.statusChangedAt != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      'Updated: ${DateFormat('dd MMM yyyy, hh:mm a').format(sub.statusChangedAt!.toLocal())}',
                      style: TextStyle(fontSize: 11, color: textSecondary),
                    ),
                  ],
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
                                horizontal: 8,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.success.withValues(
                                  alpha: 0.14,
                                ),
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
                                horizontal: 8,
                                vertical: 2,
                              ),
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
