import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../core/subscription/subscription_checkout_helper.dart';
import '../core/subscription/subscription_service.dart';
import '../core/subscription/subscription_provider.dart';

class PricingTierModal extends ConsumerStatefulWidget {
  final AppState state;

  const PricingTierModal({super.key, required this.state});

  @override
  ConsumerState<PricingTierModal> createState() => _PricingTierModalState();
}

class _PricingTierModalState extends ConsumerState<PricingTierModal> {
  late PlanTier _selectedPlan;
  bool _isAnnual = true;

  late final SubscriptionCheckoutController _checkoutController;
  List<Map<String, dynamic>> _dynamicPlans = [];

  @override
  void initState() {
    super.initState();
    _selectedPlan = widget.state.activePlan == PlanTier.free
        ? PlanTier.core99
        : widget.state.activePlan;
    _checkoutController = SubscriptionCheckoutController(
      onLoadingChanged: ({bool? isPaymentLoading, bool? isTrialLoading}) {
        if (!mounted) return;
        setState(() {
          if (isPaymentLoading != null) _isPaymentLoading = isPaymentLoading;
          if (isTrialLoading != null) _isTrialLoading = isTrialLoading;
        });
      },
      onPaymentVerifiedSuccess: (planTitle, paymentId, licenseKey) {
        if (mounted) {
          _showSuccessDialog(paymentId, licenseKey);
        }
      },
    )..init();
    if (SubscriptionService.instance.cachedPlans.isNotEmpty) {
      _dynamicPlans = SubscriptionService.instance.cachedPlans;
    }
    _loadDynamicPlans();
  }

  void _loadDynamicPlans() async {
    final plans = await SubscriptionService.instance.fetchPlans();
    if (mounted && plans.isNotEmpty) {
      setState(() {
        _dynamicPlans = plans;
      });
    }
  }

  Map<String, dynamic> _getPlanData(PlanTier tier) {
    final planId = (tier == PlanTier.smart199 || tier == PlanTier.smart299) ? 'smart199' : 'core99';
    return _dynamicPlans.firstWhere((element) => element['id'] == planId, orElse: () => {});
  }

  String _getPlanTitle(PlanTier tier) {
    final p = _getPlanData(tier);
    final name = p['name'] as String?;
    if (name != null && name.trim().isNotEmpty) return name.trim();
    return (tier == PlanTier.smart199 || tier == PlanTier.smart299) ? 'Smart Plan' : 'Core Plan';
  }

  int _getMonthlyPrice(PlanTier tier) {
    final p = _getPlanData(tier);
    return (p['priceINR'] as num?)?.toInt() ?? (tier == PlanTier.core99 ? 99 : 199);
  }

  int _getAnnualPrice(PlanTier tier) {
    final p = _getPlanData(tier);
    return (p['annualPriceINR'] as num?)?.toInt() ?? (tier == PlanTier.core99 ? 948 : 1908);
  }

  List<String> _getPlanFeatures(PlanTier tier, List<String> fallback) {
    final p = _getPlanData(tier);
    final raw = p['features'];
    if (raw is List && raw.isNotEmpty) {
      return raw.map((e) => e.toString()).toList();
    }
    return fallback;
  }

  String _formatAnnualPerMonthPrice(int annualPrice) {
    final perMonth = annualPrice / 12.0;
    if (perMonth >= 1.0) {
      return '₹${perMonth.round()} /mo';
    }
    return '₹$annualPrice /yr';
  }

  bool _isTrialLoading = false;
  bool _isPaymentLoading = false;

  Future<void> _handleStartTrial() async {
    await _checkoutController.startTrial(
      context,
      widget.state,
      ref,
      popOnSuccess: true,
    );
  }

  void _showSuccessDialog(String paymentId, String licenseKey) {
    final planTitle = _getPlanTitle(_selectedPlan);
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        return AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
          contentPadding: const EdgeInsets.all(24),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(16),
                decoration: const BoxDecoration(
                  color: Color(0xFFD1FAE5),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.check_circle_rounded, color: Color(0xFF10B981), size: 40),
              ),
              const SizedBox(height: 16),
              const Text('License Activated!', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
              const SizedBox(height: 6),
              Text(
                'Your institute has been upgraded to $planTitle.\nFirebase License created successfully.',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 13, color: Color(0xFF475569)),
              ),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: AppColors.accentLight,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppColors.accentSubtle),
                ),
                child: Column(
                  children: [
                    Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                      const Text('License Key:', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppColors.accent)),
                      Flexible(child: Text(licenseKey, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: AppColors.accent), overflow: TextOverflow.ellipsis)),
                    ]),
                    const SizedBox(height: 4),
                    Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                      const Text('Payment ID:', style: TextStyle(fontSize: 11, color: Color(0xFF64748B))),
                      Flexible(child: Text(paymentId, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700), overflow: TextOverflow.ellipsis)),
                    ]),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.accent,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  onPressed: () {
                    Navigator.pop(ctx);
                    Navigator.pop(context);
                  },
                  child: const Text('Back to Dashboard', style: TextStyle(fontWeight: FontWeight.w700)),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  void dispose() {
    _checkoutController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = widget.state.isDarkMode;
    final currentSub = ref.watch(subscriptionProvider);
    final isCurrentActivePlan = currentSub.isValid && !currentSub.isTrial &&
        (((_selectedPlan == PlanTier.smart199 || _selectedPlan == PlanTier.smart299) &&
          (widget.state.activePlan == PlanTier.smart199 || widget.state.activePlan == PlanTier.smart299)) ||
         (_selectedPlan == PlanTier.core99 && widget.state.activePlan == PlanTier.core99));

    final selectedPlanTitle = _getPlanTitle(_selectedPlan);

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: Container(
          height: MediaQuery.of(context).size.height * 0.82,
          decoration: BoxDecoration(
            color: isDark ? AppColors.darkSurface : Colors.white,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          ),
          child: Column(
            children: [
              const SizedBox(height: 12),
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              const SizedBox(height: 14),

              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 6),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                            decoration: BoxDecoration(
                              color: AppColors.accentLight,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(color: AppColors.accentSubtle),
                            ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.verified_rounded, size: 13, color: AppColors.accent),
                                SizedBox(width: 4),
                                Text(
                                  'TRANSPARENT PRICING',
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 0.6,
                                    color: AppColors.accent,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.close_rounded),
                            onPressed: () => Navigator.pop(context),
                            color: isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary,
                          ),
                        ],
                      ),

                      const SizedBox(height: 10),

                      Text(
                        'Simple Plans for Growing Academies',
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.4,
                          color: isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary,
                          height: 1.2,
                        ),
                      ),

                      const SizedBox(height: 6),

                      Text(
                        'Select plan for your institute.',
                        style: TextStyle(
                          fontSize: 13,
                          color: isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary,
                        ),
                      ),

                      const SizedBox(height: 16),

                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                        decoration: BoxDecoration(
                          color: isDark ? AppColors.darkSurfaceHover : AppColors.lightSurface,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
                          ),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.discount_rounded,
                              color: AppColors.accent,
                              size: 18,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Annual billing saves 20%',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary,
                                ),
                              ),
                            ),
                            Switch(
                              value: _isAnnual,
                              activeThumbColor: AppColors.accent,
                              activeTrackColor: AppColors.accentLight,
                              onChanged: (val) {
                                setState(() {
                                  _isAnnual = val;
                                });
                              },
                            ),
                          ],
                        ),
                      ),

                      const SizedBox(height: 18),

                      Builder(
                        builder: (context) {
                          final coreTitle = _getPlanTitle(PlanTier.core99);
                          final coreMonthly = _getMonthlyPrice(PlanTier.core99);
                          final coreAnnual = _getAnnualPrice(PlanTier.core99);

                          final smartTitle = _getPlanTitle(PlanTier.smart199);
                          final smartMonthly = _getMonthlyPrice(PlanTier.smart199);
                          final smartAnnual = _getAnnualPrice(PlanTier.smart199);

                          return Column(
                            children: [
                              _buildTierCard(
                                tier: PlanTier.core99,
                                title: coreTitle,
                                price: _isAnnual ? _formatAnnualPerMonthPrice(coreAnnual) : '₹$coreMonthly /mo',
                                billingNote: _isAnnual ? 'Billed annually (₹$coreAnnual/yr)' : 'Monthly flex',
                                badgeText: 'STARTER',
                                highlightColor: AppColors.core99,
                                features: _getPlanFeatures(PlanTier.core99, const [
                                  'Up to 150 Students',
                                  'Up to 10 Batches',
                                  'Up to 5 Staff Members',
                                  'Attendance & Fee Tracking',
                                  'Cloud Sync & Multi-Device Access',
                                  'Basic PDF Receipts',
                                ]),
                                isDark: isDark,
                              ),
                              const SizedBox(height: 14),
                              _buildTierCard(
                                tier: PlanTier.smart199,
                                title: smartTitle,
                                price: _isAnnual ? _formatAnnualPerMonthPrice(smartAnnual) : '₹$smartMonthly /mo',
                                billingNote: _isAnnual ? 'Billed annually (₹$smartAnnual/yr)' : 'Monthly flex',
                                badgeText: 'Most popular',
                                highlightColor: AppColors.smart199,
                                features: _getPlanFeatures(PlanTier.smart199, const [
                                  'Unlimited Students, Batches & Staff',
                                  'Full Academics Hub (Homework & Tests)',
                                  'Study Materials & Lesson Plans',
                                  'Automated WhatsApp Reports & Queue',
                                  'Graphical Performance PDF Reports',
                                  'Student ID Cards & Merit Certificates',
                                ]),
                                isDark: isDark,
                              ),
                            ],
                          );
                        },
                      ),

                      const SizedBox(height: 16),
                    ],
                  ),
                ),
              ),

              Container(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
                decoration: BoxDecoration(
                  color: isDark ? AppColors.darkSurfaceElevated : Colors.white,
                  border: Border(
                    top: BorderSide(
                      color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
                    ),
                  ),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (currentSub.trialEligible) ...[
                      SizedBox(
                        width: double.infinity,
                        height: 48,
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            side: const BorderSide(color: AppColors.accent, width: 1.5),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                          ),
                          onPressed: _isTrialLoading ? null : _handleStartTrial,
                          icon: _isTrialLoading
                              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                              : const Icon(Icons.flash_on_rounded, color: AppColors.accent),
                          label: const Text(
                            'Start 7-Day Free Trial (Full Access)',
                            style: TextStyle(fontWeight: FontWeight.w800, color: AppColors.accent),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                    ],
                    SizedBox(
                      width: double.infinity,
                      height: 50,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: isCurrentActivePlan ? const Color(0xFF16A34A) : AppColors.accent,
                          foregroundColor: Colors.white,
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                        ),
                        onPressed: (isCurrentActivePlan || _isPaymentLoading)
                            ? null
                            : () {
                                final isSmart = _selectedPlan == PlanTier.smart199 ||
                                    _selectedPlan == PlanTier.smart299;
                                final amountINR = _isAnnual
                                    ? (isSmart
                                        ? _getAnnualPrice(PlanTier.smart199)
                                        : _getAnnualPrice(PlanTier.core99))
                                    : (isSmart
                                        ? _getMonthlyPrice(PlanTier.smart199)
                                        : _getMonthlyPrice(PlanTier.core99));
                                _checkoutController.initiateCheckout(
                                  context,
                                  widget.state,
                                  ref,
                                  plan: _selectedPlan,
                                  planTitle: selectedPlanTitle,
                                  isAnnual: _isAnnual,
                                  amountINR: amountINR,
                                );
                              },
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            if (_isPaymentLoading)
                              const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                            else
                              Icon(isCurrentActivePlan ? Icons.check_circle_rounded : Icons.payment_rounded, size: 18),
                            const SizedBox(width: 8),
                            Flexible(
                              child: Text(
                                isCurrentActivePlan
                                    ? 'Current Active Plan'
                                    : (currentSub.isExpired
                                        ? 'Renew ($selectedPlanTitle)'
                                        : 'Subscribe ($selectedPlanTitle)'),
                                style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w800,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Instant activation • Switch plans anytime • 24/7 Support',
                      style: TextStyle(
                        fontSize: 11,
                        color: isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTierCard({
    required PlanTier tier,
    required String title,
    required String price,
    required String billingNote,
    required String badgeText,
    required Color highlightColor,
    required List<String> features,
    required bool isDark,
  }) {
    final isSelected = _selectedPlan == tier;

    return GestureDetector(
      onTap: () {
        setState(() {
          _selectedPlan = tier;
        });
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: isSelected
              ? (isDark ? AppColors.darkSurfaceHover : AppColors.accentLight.withValues(alpha: 0.5))
              : (isDark ? AppColors.darkSurface : AppColors.lightSurface),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isSelected ? AppColors.accent : (isDark ? AppColors.darkBorder : AppColors.lightBorder),
            width: isSelected ? 2 : 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: highlightColor.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    badgeText,
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      color: highlightColor,
                    ),
                  ),
                ),
                const Spacer(),
                Container(
                  width: 22,
                  height: 22,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: isSelected ? AppColors.accent : Colors.transparent,
                    border: Border.all(
                      color: isSelected ? AppColors.accent : (isDark ? AppColors.darkBorder : AppColors.lightBorder),
                      width: 1.5,
                    ),
                  ),
                  child: isSelected
                      ? const Icon(Icons.check, size: 14, color: Colors.white)
                      : null,
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary,
                  ),
                ),
                Text(
                  price,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w900,
                    color: AppColors.accent,
                  ),
                ),
              ],
            ),
            Text(
              billingNote,
              style: TextStyle(
                fontSize: 11,
                color: isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted,
              ),
            ),
            const SizedBox(height: 12),
            const Divider(height: 1),
            const SizedBox(height: 10),
            ...features.map(
              (f) => Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  children: [
                    Icon(
                      Icons.check_circle_outline_rounded,
                      size: 15,
                      color: isSelected ? AppColors.accent : (isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        f,
                        style: TextStyle(
                          fontSize: 12,
                          color: isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary,
                        ),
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
