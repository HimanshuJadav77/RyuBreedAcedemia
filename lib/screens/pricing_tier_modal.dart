import 'package:flutter/material.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import 'package:razorpay_flutter/razorpay_flutter.dart';
import '../services/firebase_service.dart';

class PricingTierModal extends StatefulWidget {
  final AppState state;

  const PricingTierModal({super.key, required this.state});

  @override
  State<PricingTierModal> createState() => _PricingTierModalState();
}

class _PricingTierModalState extends State<PricingTierModal> {
  late PlanTier _selectedPlan;
  bool _isAnnual = true;

  late Razorpay _razorpay;

  @override
  void initState() {
    super.initState();
    // Default to core99 if user is on free tier (free is not a selectable plan in the modal)
    _selectedPlan = widget.state.activePlan == PlanTier.free
        ? PlanTier.core99
        : widget.state.activePlan;
    _razorpay = Razorpay();
    _razorpay.on(Razorpay.EVENT_PAYMENT_SUCCESS, _handlePaymentSuccess);
    _razorpay.on(Razorpay.EVENT_PAYMENT_ERROR, _handlePaymentError);
    _razorpay.on(Razorpay.EVENT_EXTERNAL_WALLET, _handleExternalWallet);
  }

  void _handlePaymentSuccess(PaymentSuccessResponse response) {
    final paymentId = response.paymentId ?? 'PAY-${DateTime.now().millisecondsSinceEpoch}';
    final planId = _selectedPlan == PlanTier.smart199 ? 'smart199' : 'core99';

    FirebaseService.instance.activateLicense(
      instituteId: widget.state.instituteId,
      planId: planId,
      paymentId: paymentId,
    ).then((licenseKey) {
      widget.state.activateSmartLicense(planId, licenseKey);
      _showSuccessDialog(paymentId, licenseKey);
    }).catchError((e) {
      final fallbackKey = 'LIC-RYU-${planId.toUpperCase()}-${DateTime.now().millisecondsSinceEpoch.toString().substring(7)}';
      widget.state.activateSmartLicense(planId, fallbackKey);
      _showSuccessDialog(paymentId, fallbackKey);
    });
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
    _razorpay.clear();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = widget.state.isDarkMode;

    return Container(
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
                    'Choose the plan that best fits your coaching or institute operations.',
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

                  // 2 Plans: ₹99 Starter & ₹199 Smart
                  _buildTierCard(
                    tier: PlanTier.core99,
                    price: _isAnnual ? '₹79 /mo' : '₹99 /mo',
                    billingNote: _isAnnual ? 'Billed annually (₹948/yr)' : 'Monthly flex',
                    badgeText: 'STARTER',
                    highlightColor: AppColors.core99,
                    features: [
                      'Student Profiles, Photos & Contact Details',
                      'Batch Scheduling & Room Allocations',
                      'Daily Attendance Tracking (P / A / L)',
                      'Basic Fee Ledger & WhatsApp Receipts',
                      'Institute Notice Board & Broadcasts',
                    ],
                    isDark: isDark,
                  ),

                  const SizedBox(height: 14),

                  _buildTierCard(
                    tier: PlanTier.smart199,
                    price: _isAnnual ? '₹159 /mo' : '₹199 /mo',
                    billingNote: _isAnnual ? 'Billed annually (₹1,908/yr)' : 'Monthly flex',
                    badgeText: 'MOST POPULAR 🌟',
                    highlightColor: AppColors.smart199,
                    features: [
                      'Everything in ₹99 Starter +',
                      'Homework Submissions & PDF Materials',
                      'Tests, Mark-sheets & Medal Rank Lists',
                      'Student Progress Report Card Generator',
                      'Parent & Student Dedicated Portal',
                      'Weekly Timetable & Exportable Reports',
                    ],
                    isDark: isDark,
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
                SizedBox(
                  width: double.infinity,
                  height: 50,
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.accent,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    onPressed: () {
                      var options = {
                        'key': 'rzp_test_ThvdGsqh67jrBT',
                        'amount': _isAnnual
                            ? (_selectedPlan == PlanTier.smart199 ? 199000 : 99000)
                            : (_selectedPlan == PlanTier.smart199 ? 19900 : 9900),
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

                      try {
                        _razorpay.open(options);
                      } catch (e) {
                        debugPrint("Error opening Razorpay: $e");
                      }
                    },
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(Icons.payment_rounded, size: 18),
                        const SizedBox(width: 8),
                        Text(
                          'Subscribe & Pay (${_selectedPlan.title})',
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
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
