import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../state/app_state.dart';
import '../core/security/app_logger.dart';
import '../theme/app_theme.dart';
import 'package:razorpay_flutter/razorpay_flutter.dart';
import '../core/subscription/subscription_service.dart';
import '../database/sqlite_service.dart';

class PricingTierModal extends StatefulWidget {
  final AppState state;

  const PricingTierModal({super.key, required this.state});

  @override
  State<PricingTierModal> createState() => _PricingTierModalState();
}

class _PricingTierModalState extends State<PricingTierModal> {
  late PlanTier _selectedPlan;
  bool _isAnnual = true;

  Razorpay? _razorpay;
  List<Map<String, dynamic>> _dynamicPlans = [];

  @override
  void initState() {
    super.initState();
    // Default to core99 if user is on free tier (free is not a selectable plan in the modal)
    _selectedPlan = widget.state.activePlan == PlanTier.free
        ? PlanTier.core99
        : widget.state.activePlan;
    if (!kIsWeb && (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS)) {
      _razorpay = Razorpay();
      _razorpay!.on(Razorpay.EVENT_PAYMENT_SUCCESS, _handlePaymentSuccess);
      _razorpay!.on(Razorpay.EVENT_PAYMENT_ERROR, _handlePaymentError);
      _razorpay!.on(Razorpay.EVENT_EXTERNAL_WALLET, _handleExternalWallet);
    }
    _loadDynamicPlans();
  }

  void _loadDynamicPlans() async {
    final plans = await SubscriptionService.instance.apiClient.fetchPlans();
    if (mounted && plans.isNotEmpty) {
      setState(() {
        _dynamicPlans = plans;
      });
    }
  }

  int _getMonthlyPrice(PlanTier tier) {
    final planId = (tier == PlanTier.smart199 || tier == PlanTier.smart299) ? 'smart199' : 'core99';
    final p = _dynamicPlans.firstWhere((element) => element['id'] == planId, orElse: () => {});
    return (p['priceINR'] as num?)?.toInt() ?? (tier == PlanTier.core99 ? 99 : 199);
  }

  int _getAnnualPrice(PlanTier tier) {
    final planId = (tier == PlanTier.smart199 || tier == PlanTier.smart299) ? 'smart199' : 'core99';
    final p = _dynamicPlans.firstWhere((element) => element['id'] == planId, orElse: () => {});
    return (p['annualPriceINR'] as num?)?.toInt() ?? (tier == PlanTier.core99 ? 948 : 1908);
  }

  bool _isTrialLoading = false;

  Future<void> _handleStartTrial() async {
    setState(() => _isTrialLoading = true);
    final success = await SubscriptionService.instance.startTrial(widget.state.instituteId);
    setState(() => _isTrialLoading = false);

    if (mounted) {
      if (success) {
        widget.state.activateSmartLicense(
          'smart199',
          SubscriptionService.instance.current.licenseKey ?? 'LIC-TRIAL',
        );
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            backgroundColor: AppColors.success,
            content: Text('7-Day Free Trial activated successfully! Enjoy full access.'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      } else {
        final lastErr = await SQLiteService().getSetting('trial_last_error_${widget.state.instituteId}') ?? '';
        final isOffline = lastErr.contains('offline') ||
            lastErr.contains('unreachable') ||
            lastErr.contains('SocketException') ||
            lastErr.contains('Failed host lookup');
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              backgroundColor: isOffline ? AppColors.warning : AppColors.error,
              content: Text(
                isOffline
                    ? 'Subscription server is currently offline or unreachable. Trial request has been queued and will sync automatically when connected.'
                    : 'Trial activation rejected or already consumed for this institute.',
              ),
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
      }
    }
  }

  void _handlePaymentSuccess(PaymentSuccessResponse response) async {
    final paymentId = response.paymentId;
    if (paymentId == null || paymentId.trim().isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            backgroundColor: AppColors.error,
            content: Text('Payment verification failed: Missing transaction token.'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
      return;
    }

    final planId = (_selectedPlan == PlanTier.smart199 || _selectedPlan == PlanTier.smart299) ? 'smart199' : 'core99';

    // Verify cryptographic payment signature and order status with authoritative Cloudflare Worker backend
    final result = await SubscriptionService.instance.verifyAndActivateSubscription(
      instituteId: widget.state.instituteId,
      planId: planId,
      paymentId: paymentId,
      orderId: response.orderId,
      signature: response.signature,
    );

    if (!result.isSuccess) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: AppColors.error,
            content: Text(result.errorMessage ?? 'Payment verification rejected by server.'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
      return;
    }

    final licenseKey = result.licenseKey ?? 'LIC-RYU-${planId.toUpperCase()}';
    widget.state.activateSmartLicense(planId, licenseKey);
    await SubscriptionService.instance.fetchAndVerifyLicense(widget.state.instituteId);
    if (mounted) {
      _showSuccessDialog(paymentId, licenseKey);
    }
  }

  void _handlePaymentError(PaymentFailureResponse response) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: const Color(0xFFEF4444),
        content: Text('Payment Failed: ${response.message ?? 'Unknown error'}'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  void _handleExternalWallet(ExternalWalletResponse response) {
    // Handling external wallet logic
  }

  void _showSuccessDialog(String paymentId, String licenseKey) {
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
              Text('Your institute has been upgraded to ${_selectedPlan.title}.\nFirebase License created successfully.', textAlign: TextAlign.center, style: const TextStyle(fontSize: 13, color: Color(0xFF475569))),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(color: AppColors.accentLight, borderRadius: BorderRadius.circular(10), border: Border.all(color: AppColors.accentSubtle)),
                child: Column(
                  children: [
                    Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [const Text('License Key:', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppColors.accent)), Text(licenseKey, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: AppColors.accent))]),
                    const SizedBox(height: 4),
                    Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [const Text('Payment ID:', style: TextStyle(fontSize: 11, color: Color(0xFF64748B))), Text(paymentId, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700))]),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(backgroundColor: AppColors.accent, foregroundColor: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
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
    _razorpay?.clear();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = widget.state.isDarkMode;
    final isCurrentActivePlan = SubscriptionService.instance.current.isValid &&
        (((_selectedPlan == PlanTier.smart199 || _selectedPlan == PlanTier.smart299) &&
          (widget.state.activePlan == PlanTier.smart199 || widget.state.activePlan == PlanTier.smart299)) ||
         (_selectedPlan == PlanTier.core99 && widget.state.activePlan == PlanTier.core99));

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
              // Drag Handle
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
                  // Top Row with close & badge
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

                  // Headline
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

                  // Annual billing discount banner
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

                  // 2 Plans: Dynamic Core & Smart
                  Builder(
                    builder: (context) {
                      final coreMonthly = _getMonthlyPrice(PlanTier.core99);
                      final coreAnnual = _getAnnualPrice(PlanTier.core99);
                      final corePerMonthIfAnnual = (coreAnnual / 12).round();

                      final smartMonthly = _getMonthlyPrice(PlanTier.smart199);
                      final smartAnnual = _getAnnualPrice(PlanTier.smart199);
                      final smartPerMonthIfAnnual = (smartAnnual / 12).round();

                      return Column(
                        children: [
                          _buildTierCard(
                            tier: PlanTier.core99,
                            price: _isAnnual ? '₹$corePerMonthIfAnnual /mo' : '₹$coreMonthly /mo',
                            billingNote: _isAnnual ? 'Billed annually (₹$coreAnnual/yr)' : 'Monthly flex',
                            badgeText: 'STARTER',
                            highlightColor: AppColors.core99,
                            features: [
                              'Student profiles & records',
                              'Batch scheduling & rooms',
                              'Daily attendance tracking',
                              'Fee ledger & receipts',
                              'Notice board & broadcasts',
                            ],
                            isDark: isDark,
                          ),
                          const SizedBox(height: 14),
                          _buildTierCard(
                            tier: PlanTier.smart199,
                            price: _isAnnual ? '₹$smartPerMonthIfAnnual /mo' : '₹$smartMonthly /mo',
                            billingNote: _isAnnual ? 'Billed annually (₹$smartAnnual/yr)' : 'Monthly flex',
                            badgeText: 'Most popular',
                            highlightColor: AppColors.smart199,
                            features: [
                              'All Starter features included',
                              'Homework & study materials',
                              'Tests & ranking lists',
                              'Progress report cards',
                              'Parent & student portal',
                              'Timetables & data reports',
                            ],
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

          // Bottom Action Bar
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
                if (SubscriptionService.instance.current.trialEligible) ...[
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
                          ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                          : const Icon(Icons.flash_on, color: AppColors.accent, size: 18),
                      label: Text(
                        _isTrialLoading ? 'Activating Trial...' : 'Start 7-Day Free Trial (Smart Tier)',
                        style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.accent),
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
                    onPressed: isCurrentActivePlan ? null : () async {
                      final planId = (_selectedPlan == PlanTier.smart199 || _selectedPlan == PlanTier.smart299) ? 'smart199' : 'core99';
                      final orderRes = await SubscriptionService.instance.apiClient.createOrder(
                        widget.state.instituteId,
                        planId,
                        isAnnual: _isAnnual,
                      );
                      final orderId = (orderRes['orderId'] as String?) ??
                          (orderRes['data']?['orderId'] as String?);
                      if (orderRes['configured'] == false ||
                          orderRes['success'] == false ||
                          orderId == null) {
                        if (context.mounted) {
                          String msg = orderRes['message'] as String? ??
                              orderRes['error']?['message'] as String? ??
                              'Payment gateway is not currently available. Please use the 7-day free trial or contact administration.';
                          if (msg.contains('SocketException') ||
                              msg.contains('Failed host lookup') ||
                              msg.contains('ClientException') ||
                              msg.contains('Network is unreachable')) {
                            msg = 'Subscription server is offline or unreachable. Please try again later or activate your 7-day free trial.';
                          }
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              backgroundColor: AppColors.warning,
                              content: Text(msg),
                              behavior: SnackBarBehavior.floating,
                            ),
                          );
                        }
                        return;
                      }

                      final razorpayKey = (orderRes['keyId'] as String?)?.isNotEmpty == true
                          ? (orderRes['keyId'] as String)
                          : ((orderRes['data']?['keyId'] as String?)?.isNotEmpty == true
                              ? (orderRes['data']['keyId'] as String)
                              : const String.fromEnvironment('RAZORPAY_KEY', defaultValue: ''));
                      if (razorpayKey.isEmpty) {
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              backgroundColor: AppColors.warning,
                              content: Text('Payment gateway is not configured on the server.'),
                              behavior: SnackBarBehavior.floating,
                            ),
                          );
                        }
                        return;
                      }

                      final isSmart = _selectedPlan == PlanTier.smart199 || _selectedPlan == PlanTier.smart299;
                      final effectiveAmountInPaise = (orderRes['amount'] as num?)?.toInt() ??
                          ((orderRes['data']?['amount'] as num?)?.toInt() ??
                              (_isAnnual
                                  ? (isSmart ? _getAnnualPrice(PlanTier.smart199) : _getAnnualPrice(PlanTier.core99)) * 100
                                  : (isSmart ? _getMonthlyPrice(PlanTier.smart199) : _getMonthlyPrice(PlanTier.core99)) * 100));

                      var options = {
                        'key': razorpayKey,
                        'order_id': orderId,
                        'amount': effectiveAmountInPaise,
                        'name': 'RyuBreed',
                        'description': 'Academia Subscription - ${_selectedPlan.title}',
                        'prefill': {
                          'contact': '8200890630',
                          'email': widget.state.instituteEmail.isNotEmpty ? widget.state.instituteEmail : 'mojtirth@gmail.com',
                        },
                        'theme': {
                          'color': '#2563EB',
                        }
                      };

                      if (_razorpay != null) {
                        try {
                          _razorpay!.open(options);
                        } catch (e) {
                          AppLogger.warning("Error opening Razorpay: $e");
                        }
                      } else {
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            backgroundColor: AppColors.accent,
                            content: Text(
                              'Razorpay mobile SDK is enabled on Android/iOS. For ${_selectedPlan.title} on Web/Desktop, contact institute licensing.',
                            ),
                            behavior: SnackBarBehavior.floating,
                          ),
                        );
                      }
                    },
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(isCurrentActivePlan ? Icons.check_circle_rounded : Icons.payment_rounded, size: 18),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            isCurrentActivePlan ? 'Current Active Plan' : 'Subscribe (${_selectedPlan.title})',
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
                  tier.title,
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
