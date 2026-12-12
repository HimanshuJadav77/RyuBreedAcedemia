import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../services/firebase_service.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../core/subscription/subscription_service.dart';
import '../core/security/app_logger.dart';
import '../providers/app_state_provider.dart';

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
    // If an authenticated instituteId is present, verify license before proceeding
    // with a short timeout so offline startup never hangs
    final appState = ref.read(appStateProvider);
    if (appState.instituteId.isNotEmpty) {
      unawaited(FirebaseService.instance.initFcmToken(appState.instituteId));
      try {
        await SubscriptionService.instance
            .fetchAndVerifyLicense(appState.instituteId)
            .timeout(const Duration(seconds: 3));
      } on TimeoutException {
        // Timeout is acceptable; proceed offline
        AppLogger.warning('License verification timed out, proceeding offline');
      } catch (e) {
        // License verification failed but startup should not hang
        AppLogger.warning('License verification failed during startup: $e');
      }
    }
    await Future.delayed(const Duration(milliseconds: 500));
    if (mounted) {
      widget.onFinished();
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
                          ClipRRect(
                            borderRadius: BorderRadius.circular(24),
                            child: Image.asset(
                              'assets/images/app_logo.png',
                              width: 100,
                              height: 100,
                              fit: BoxFit.contain,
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
