import 'dart:async';
import 'package:firebase_core/firebase_core.dart' show Firebase;
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../core/security/app_logger.dart';
import '../core/subscription/subscription_service.dart';
import '../core/subscription/subscription_provider.dart';
import '../services/firebase_service.dart';

class SplashScreen extends ConsumerStatefulWidget {
  final AppState state;
  final VoidCallback onFinished;

  const SplashScreen({
    super.key,
    required this.state,
    required this.onFinished,
  });

  @override
  ConsumerState<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends ConsumerState<SplashScreen> with SingleTickerProviderStateMixin {
  late AnimationController _animController;
  late Animation<double> _scaleAnimation;
  late Animation<double> _fadeAnimation;

  @override
  void initState() {
    super.initState();
    _animController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 500),
    );

    _scaleAnimation = Tween<double>(begin: 0.85, end: 1.0).animate(
      CurvedAnimation(parent: _animController, curve: Curves.easeOutCubic),
    );

    _fadeAnimation = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(parent: _animController, curve: Curves.easeIn),
    );

    _animController.forward();
    _initializeDataAndProceed();
  }

  Future<void> _initializeDataAndProceed() async {
    final startTime = DateTime.now();
    await _checkActiveSession();
    final elapsed = DateTime.now().difference(startTime);
    const minDisplay = Duration(milliseconds: 500);
    if (elapsed < minDisplay) {
      await Future.delayed(minDisplay - elapsed);
    }
    if (mounted) {
      widget.onFinished();
    }
  }

  Future<void> _checkActiveSession() async {
    try {
      if (Firebase.apps.isEmpty) return;
      final user = FirebaseAuth.instance.currentUser;
      if (user != null) {
        String name = (user.displayName != null && user.displayName!.isNotEmpty)
            ? user.displayName!
            : (user.email?.split('@').first ?? 'RyuBreed Institute');
        String email = user.email ?? '';

        try {
          final profile = await FirebaseService.instance
              .getInstituteProfile(user.uid)
              .timeout(const Duration(seconds: 4));
          if (profile != null) {
            final cloudName = profile['name']?.toString().trim();
            final cloudEmail = profile['email']?.toString().trim();
            if (cloudName != null && cloudName.isNotEmpty) name = cloudName;
            if (cloudEmail != null && cloudEmail.isNotEmpty) email = cloudEmail;
          }
        } catch (_) {}

        PlanTier plan = PlanTier.free;
        String? licenseKey;
        try {
          final sub = await SubscriptionService.instance
              .fetchAndVerifyLicense(user.uid)
              .timeout(const Duration(seconds: 4));
          plan = sub.plan;
          licenseKey = sub.licenseKey;
          if (mounted) {
            ref.read(subscriptionProvider.notifier).refresh();
          }
        } catch (_) {}

        widget.state.loginInstitute(
          id: user.uid,
          name: name,
          email: email,
          plan: plan,
          licenseKey: licenseKey,
        );
      }
    } catch (e) {
      AppLogger.warning('Error restoring session: $e');
    }
  }

  @override
  void dispose() {
    _animController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = widget.state.isDarkMode;

    return GestureDetector(
      onTap: widget.onFinished,
      child: Scaffold(
        backgroundColor: isDark ? AppColors.darkBg : AppColors.lightBg,
        body: Stack(
          children: [
            Center(
              child: AnimatedBuilder(
                animation: _animController,
                builder: (context, child) {
                  return FadeTransition(
                    opacity: _fadeAnimation,
                    child: ScaleTransition(
                      scale: _scaleAnimation,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 100,
                            height: 100,
                            decoration: BoxDecoration(
                              gradient: const LinearGradient(
                                colors: [Color(0xFF2563EB), Color(0xFF4F46E5)],
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                              ),
                              borderRadius: BorderRadius.circular(28),
                              boxShadow: [
                                BoxShadow(
                                  color: const Color(0xFF2563EB).withValues(alpha: 0.35),
                                  blurRadius: 24,
                                  offset: const Offset(0, 10),
                                ),
                              ],
                            ),
                            child: const Center(
                              child: Icon(
                                Icons.school_rounded,
                                color: Colors.white,
                                size: 48,
                              ),
                            ),
                          ),
                          const SizedBox(height: 24),
                          Text(
                            'RyuBreed Academia',
                            style: TextStyle(
                              fontSize: 24,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.5,
                              color: isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Institute Management Suite',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                              color: isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary,
                            ),
                          ),
                          const SizedBox(height: 36),
                          const SizedBox(
                            width: 24,
                            height: 24,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.5,
                              color: AppColors.accent,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
