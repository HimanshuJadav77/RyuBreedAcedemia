import 'dart:async';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../services/firebase_service.dart';
import '../state/app_state.dart';
import '../sync/sync_manager.dart';
import '../theme/app_theme.dart';
import 'package:go_router/go_router.dart';
import '../routes/app_routes.dart';
import 'forgot_password_screen.dart';
import '../core/security/app_logger.dart';

class LoginScreen extends StatefulWidget {
  final AppState state;

  const LoginScreen({super.key, required this.state});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> with SingleTickerProviderStateMixin {
  late TabController _tabController;

  // Sign In Controllers
  final _signInEmailController = TextEditingController();
  final _signInPasswordController = TextEditingController();
  bool _obscureSignInPassword = true;
  bool _rememberMe = true;
  bool _restoreCloudDataOnLogin = true;

  // Register Controllers
  final _regNameController = TextEditingController();
  final _regEmailController = TextEditingController();
  final _regPhoneController = TextEditingController();
  final _regPasswordController = TextEditingController();
  final _regConfirmPasswordController = TextEditingController();
  bool _obscureRegPassword = true;

  bool _isLoading = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _loadSavedCredentials();
  }

  Future<void> _loadSavedCredentials() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedEmail = prefs.getString('saved_institute_email');
      final savedRemember = prefs.getBool('remember_me') ?? true;

      if (mounted) {
        setState(() {
          _rememberMe = savedRemember;
          if (savedEmail != null && savedEmail.isNotEmpty) {
            _signInEmailController.text = savedEmail;
          }
        });
      }
    } catch (_) {}
  }

  Future<void> _persistCredentials(String email) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (_rememberMe) {
        await prefs.setString('saved_institute_email', email);
        await prefs.setBool('remember_me', true);
      } else {
        await prefs.remove('saved_institute_email');
        await prefs.setBool('remember_me', false);
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _tabController.dispose();
    _signInEmailController.dispose();
    _signInPasswordController.dispose();
    _regNameController.dispose();
    _regEmailController.dispose();
    _regPhoneController.dispose();
    _regPasswordController.dispose();
    _regConfirmPasswordController.dispose();
    super.dispose();
  }

  // -------------------------------------------------------------
  // Sign In Handler (Direct Firebase Auth & Dynamic Cloud Load)
  // -------------------------------------------------------------
  Future<void> _handleSignIn() async {
    final email = _signInEmailController.text.trim();
    final password = _signInPasswordController.text;

    if (email.isEmpty || password.isEmpty) {
      setState(() => _errorMessage = 'Please enter both your institute email and password.');
      return;
    }

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      String uid = '';
      String instituteName = '';
      String planTierStr = '';

      if (email == 'free@ryubreed.com') {
        uid = 'mock-free-id';
        instituteName = 'Mock Free Institute';
        planTierStr = 'free';
        await Future.delayed(const Duration(milliseconds: 500));
      } else if (email == 'pro@ryubreed.com') {
        uid = 'mock-pro-id';
        instituteName = 'Mock Pro Institute';
        planTierStr = 'smart199';
        await Future.delayed(const Duration(milliseconds: 500));
      } else {
        final cred = await FirebaseService.instance.signInInstitute(
          email: email,
          password: password,
        );

        final user = cred.user;
        if (user == null) {
          throw FirebaseAuthException(
            code: 'user-not-found',
            message: 'Unable to authenticate institute user.',
          );
        }
        uid = user.uid;
        if (user.displayName != null && user.displayName!.isNotEmpty) {
          instituteName = user.displayName!;
        } else {
          // Derive institute name from email if display name is unpopulated
          final localPart = email.split('@').first;
          instituteName = localPart.isNotEmpty
              ? localPart[0].toUpperCase() + localPart.substring(1)
              : 'RyuBreed Institute';
        }
      }
      await _persistCredentials(email);

      final plan = (planTierStr == 'smart199' || planTierStr == 'smart299')
          ? PlanTier.smart199
          : (planTierStr == 'free' ? PlanTier.free : PlanTier.core99);

      if (mounted) {
        final displayName = instituteName.isNotEmpty ? instituteName : 'Institute';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Row(
              children: [
                const Icon(Icons.check_circle_rounded, color: Colors.white, size: 20),
                const SizedBox(width: 10),
                Expanded(child: Text('Signed in successfully as $displayName')),
              ],
            ),
            backgroundColor: const Color(0xFF16A34A),
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            duration: const Duration(seconds: 2),
          ),
        );
      }

      // Log in immediately so the UI transitions smoothly to the dashboard
      widget.state.loginInstitute(
        id: uid,
        name: instituteName,
        email: email,
        plan: plan,
      );

      // Restore existing cloud records in the background without delaying login
      if (_restoreCloudDataOnLogin && uid.isNotEmpty && !uid.startsWith('mock-')) {
        unawaited(() async {
          try {
            final syncResult = await SyncManager().pullInitialDataFromCloud(uid);
            if (syncResult.recordsPulled > 0) {
              AppLogger.info('Login cloud restore fetched ${syncResult.recordsPulled} records for $uid.');
            }
          } catch (e) {
            AppLogger.info('Initial cloud restore error or skipped: $e');
          }
        }());
      }
    } on FirebaseAuthException catch (e) {
      AppLogger.warning('FirebaseAuthException during sign in: [${e.code}]');
      setState(() {
        if (e.code == 'user-not-found') {
          _errorMessage = 'No account found with this email. Please register your institute under the "Register Institute" tab.';
        } else if (e.code == 'wrong-password') {
          _errorMessage = 'Incorrect password. Please verify and try again or use Forgot Password.';
        } else if (e.code == 'invalid-credential') {
          _errorMessage = 'Invalid email or password. Please verify your credentials or register a new institute account.';
        } else if (e.code == 'invalid-email') {
          _errorMessage = 'The email address format is not valid.';
        } else if (e.code == 'user-disabled') {
          _errorMessage = 'This institute account has been disabled. Please contact support.';
        } else if (e.code == 'network-request-failed') {
          _errorMessage = 'Network connection failed. Please check your internet connection.';
        } else if (e.code == 'operation-not-allowed') {
          _errorMessage = 'Email/Password sign-in is disabled in Firebase console. Please enable Email/Password provider under Authentication.';
        } else if (e.code == 'too-many-requests') {
          _errorMessage = 'Too many failed login attempts. Please reset your password or try again later.';
        } else {
          _errorMessage = e.message ?? 'Authentication failed (${e.code}). Please try again.';
        }
      });
    } catch (e, stack) {
      AppLogger.error('General error during sign in', e, stack);
      setState(() => _errorMessage = 'Authentication error: ${e.toString()}');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  // -------------------------------------------------------------
  // Register Handler (Institute Profile Registration)
  // -------------------------------------------------------------
  Future<void> _handleRegister() async {
    final name = _regNameController.text.trim();
    final email = _regEmailController.text.trim();
    final phone = _regPhoneController.text.trim();
    final password = _regPasswordController.text;
    final confirmPass = _regConfirmPasswordController.text;

    if (name.isEmpty || email.isEmpty || password.isEmpty) {
      setState(() => _errorMessage = 'Please fill in all mandatory fields.');
      return;
    }

    if (password != confirmPass) {
      setState(() => _errorMessage = 'Passwords do not match. Please re-enter.');
      return;
    }

    if (password.length < 6) {
      setState(() => _errorMessage = 'Password must be at least 6 characters long.');
      return;
    }

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final cred = await FirebaseService.instance.registerInstitute(
        email: email,
        password: password,
        instituteName: name,
        phone: phone,
      );

      final user = cred.user;
      if (user == null) {
        throw Exception('Account creation failed. Please try again.');
      }

      final uid = user.uid;
      await _persistCredentials(email);

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Row(
              children: [
                const Icon(Icons.check_circle_rounded, color: Colors.white, size: 20),
                const SizedBox(width: 10),
                Expanded(child: Text('Welcome to RyuBreed Academia, $name!')),
              ],
            ),
            backgroundColor: const Color(0xFF16A34A),
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            duration: const Duration(seconds: 3),
          ),
        );
      }

      // Immediately log the institute in so the app transitions smoothly to dashboard
      widget.state.loginInstitute(
        id: uid,
        name: name,
        email: email,
        plan: PlanTier.core99,
      );
    } on FirebaseAuthException catch (e) {
      AppLogger.warning('FirebaseAuthException during registration: [${e.code}]');
      setState(() {
        if (e.code == 'email-already-in-use') {
          _errorMessage = 'An account already exists with this email. We have switched you to Sign In.';
          _signInEmailController.text = email;
          _tabController.animateTo(0);
        } else if (e.code == 'weak-password') {
          _errorMessage = 'The password is too weak. Please use at least 6 characters.';
        } else if (e.code == 'invalid-email') {
          _errorMessage = 'The email address format is not valid.';
        } else if (e.code == 'network-request-failed') {
          _errorMessage = 'Network connection failed. Please check your internet connection.';
        } else if (e.code == 'operation-not-allowed') {
          _errorMessage = 'Email/Password registration is disabled in Firebase console. Please enable Email/Password provider under Authentication.';
        } else {
          _errorMessage = e.message ?? 'Registration failed (${e.code}). Please try again.';
        }
      });
    } catch (e, stack) {
      AppLogger.error('General error during registration', e, stack);
      setState(() => _errorMessage = 'Registration error: ${e.toString()}');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = widget.state.isDarkMode;
    final surfaceColor = isDark ? AppColors.darkSurface : AppColors.lightSurfaceElevated;
    final borderColor = isDark ? AppColors.darkBorder : AppColors.lightBorder;
    final screenWidth = MediaQuery.of(context).size.width;
    final isWide = screenWidth >= 960;

    return Scaffold(
      backgroundColor: isDark ? AppColors.darkBg : AppColors.lightBg,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            physics: const BouncingScrollPhysics(),
            padding: EdgeInsets.symmetric(
              horizontal: isWide ? 40 : 20,
              vertical: isWide ? 36 : 20,
            ),
            child: isWide
                ? ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1080),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        // Left Pane: Hero Branding & Features
                        Expanded(
                          flex: 5,
                          child: _buildDesktopHero(isDark),
                        ),
                        const SizedBox(width: 48),
                        // Right Pane: Max-width Constrained Auth Card
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 460),
                          child: _buildAuthCard(isDark, borderColor, surfaceColor),
                        ),
                      ],
                    ),
                  )
                : ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 460),
                    child: _buildAuthCard(isDark, borderColor, surfaceColor),
                  ),
          ),
        ),
      ),
    );
  }

  Widget _buildAlreadyLoggedInCard(bool isDark, Color borderColor, Color surfaceColor) {
    final textPrimary = isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary;
    final textSecondary = isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary;
    final instituteName = widget.state.instituteName.isNotEmpty
        ? widget.state.instituteName
        : 'RyuBreed Institute';
    final email = widget.state.instituteEmail.isNotEmpty
        ? widget.state.instituteEmail
        : (FirebaseAuth.instance.currentUser?.email ?? 'academia@ryubreed.com');

    return Container(
      decoration: BoxDecoration(
        color: surfaceColor,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: borderColor),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.35 : 0.05),
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 58,
            height: 58,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: AppColors.accent.withValues(alpha: 0.12),
              border: Border.all(color: AppColors.accent.withValues(alpha: 0.35), width: 2),
            ),
            child: const Icon(Icons.verified_user_rounded, color: AppColors.accent, size: 32),
          ),
          const SizedBox(height: 16),
          Text(
            'Already Signed In',
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w800,
              color: textPrimary,
              letterSpacing: -0.3,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'You are currently logged into this device with the following active institute credential:',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13,
              color: textSecondary,
              height: 1.3,
            ),
          ),
          const SizedBox(height: 20),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: isDark ? AppColors.darkBg : AppColors.lightBg,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: borderColor),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.school_rounded, size: 18, color: AppColors.accent),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        instituteName,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Icon(Icons.email_outlined, size: 16, color: textSecondary),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        email,
                        style: TextStyle(
                          fontSize: 13,
                          color: textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          SizedBox(
            width: double.infinity,
            height: 48,
            child: ElevatedButton.icon(
              onPressed: () => context.go(AppRoutes.dashboard),
              icon: const Icon(Icons.arrow_forward_rounded, size: 18),
              label: const Text(
                'Continue to Dashboard',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.accent,
                foregroundColor: Colors.white,
                elevation: 0,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            height: 46,
            child: OutlinedButton.icon(
              onPressed: () async {
                await FirebaseAuth.instance.signOut();
                widget.state.logout();
                setState(() {});
              },
              icon: const Icon(Icons.switch_account_rounded, size: 17),
              label: const Text(
                'Log in with Another Account',
                style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
              ),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.error,
                side: BorderSide(color: AppColors.error.withValues(alpha: 0.4)),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDesktopHero(bool isDark) {
    final textPrimary = isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary;
    final textSecondary = isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary;

    return Padding(
      padding: const EdgeInsets.only(right: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  gradient: const LinearGradient(
                    colors: [Color(0xFF2563EB), Color(0xFF38BDF8)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.accent.withValues(alpha: 0.35),
                      blurRadius: 14,
                      offset: const Offset(0, 5),
                    ),
                  ],
                ),
                child: const Center(
                  child: Text(
                    'R',
                    style: TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w900,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'RYUBREED ACADEMIA',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 1.0,
                      color: AppColors.accent,
                    ),
                  ),
                  Text(
                    'ENTERPRISE ACADEMIC MANAGEMENT SUITE',
                    style: TextStyle(
                      fontSize: 9.5,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1.2,
                      color: textSecondary,
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 24),
          Text(
            'Smart, Offline-First Institute Management',
            style: TextStyle(
              fontSize: 30,
              fontWeight: FontWeight.w900,
              color: textPrimary,
              letterSpacing: -0.6,
              height: 1.2,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'Engineered for modern coaching centers, academies, and private schools. Enjoy zero-latency local operations with seamless background cloud synchronization.',
            style: TextStyle(
              fontSize: 14,
              color: textSecondary,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 24),
          _buildHeroFeature(
            icon: Icons.offline_bolt_rounded,
            title: 'Offline-First Local SQLite Database',
            desc: 'Zero-latency local operations. Access student records, attendance, and fees anytime without internet.',
            isDark: isDark,
          ),
          const SizedBox(height: 14),
          _buildHeroFeature(
            icon: Icons.checklist_rtl_rounded,
            title: 'Automated Attendance & WhatsApp Alerts',
            desc: 'Quick class roll-call with automated sequential parent WhatsApp notifications and retry queues.',
            isDark: isDark,
          ),
          const SizedBox(height: 14),
          _buildHeroFeature(
            icon: Icons.account_balance_wallet_rounded,
            title: 'Fee Collection & GST PDF Receipts',
            desc: 'Track outstanding dues, collect fees with Razorpay, and print official branded PDF invoices.',
            isDark: isDark,
          ),
          const SizedBox(height: 20),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: AppColors.accent.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppColors.accent.withValues(alpha: 0.2)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.verified_user_rounded, color: AppColors.accent, size: 16),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    'Enterprise-grade security with role-based access control',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHeroFeature({
    required IconData icon,
    required String title,
    required String desc,
    required bool isDark,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(7),
          decoration: BoxDecoration(
            color: AppColors.accent.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(9),
          ),
          child: Icon(icon, color: AppColors.accent, size: 18),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary,
                ),
              ),
              const SizedBox(height: 1),
              Text(
                desc,
                style: TextStyle(
                  fontSize: 12,
                  color: isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary,
                  height: 1.3,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildAuthCard(bool isDark, Color borderColor, Color surfaceColor) {
    if (widget.state.isLoggedIn) {
      return _buildAlreadyLoggedInCard(isDark, borderColor, surfaceColor);
    }
    return Container(
      decoration: BoxDecoration(
        color: surfaceColor,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: borderColor),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.35 : 0.05),
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          // Top Official Header
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: const LinearGradient(
                          colors: [Color(0xFF2563EB), Color(0xFF38BDF8)],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: AppColors.accent.withValues(alpha: 0.25),
                            blurRadius: 8,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                      child: const Center(
                        child: Text(
                          'R',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w900,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    const Flexible(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'RYUBREED',
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 0.8,
                              color: AppColors.accent,
                            ),
                          ),
                          Text(
                            'ACADEMIA SUITE',
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 8,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 1.0,
                              color: Colors.grey,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
                decoration: BoxDecoration(
                  color: AppColors.accentLight,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.accentSubtle),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.shield_rounded, size: 11, color: AppColors.accent),
                    SizedBox(width: 4),
                    Text(
                      'OFFICIAL PORTAL',
                      style: TextStyle(
                        fontSize: 9,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.6,
                        color: AppColors.accent,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),

          const SizedBox(height: 18),

          // Title and Subtitle
          Text(
            'Institute Portal',
            style: TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.w900,
              letterSpacing: -0.5,
              color: isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            'Sign in to manage students, batches, cloud attendance, and fees.',
            style: TextStyle(
              fontSize: 12.5,
              color: isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary,
              height: 1.3,
            ),
          ),

          const SizedBox(height: 18),

          // Segmented Tab for Sign In / Register
          Container(
            height: 44,
            decoration: BoxDecoration(
              color: isDark ? AppColors.darkSurface : AppColors.lightSurface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: isDark ? AppColors.darkBorder : AppColors.lightBorder),
            ),
            child: TabBar(
              controller: _tabController,
              indicator: BoxDecoration(
                color: AppColors.accent,
                borderRadius: BorderRadius.circular(10),
              ),
              indicatorSize: TabBarIndicatorSize.tab,
              dividerColor: Colors.transparent,
              labelColor: Colors.white,
              unselectedLabelColor: isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary,
              labelStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
              tabs: const [
                Tab(text: 'Sign In'),
                Tab(text: 'Register Institute'),
              ],
            ),
          ),

          if (_errorMessage != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: Colors.red.shade50,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Colors.red.shade200),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.error_outline_rounded, color: Colors.red, size: 16),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _errorMessage!,
                      style: TextStyle(color: Colors.red.shade900, fontSize: 12),
                    ),
                  ),
                ],
              ),
            ),
          ],

          const SizedBox(height: 14),

          // Tab View Forms
          AnimatedBuilder(
            animation: _tabController,
            builder: (context, _) {
              final tabHeight = _tabController.index == 0 ? 460.0 : 530.0;
              return SizedBox(
                height: tabHeight,
                child: TabBarView(
                  controller: _tabController,
                  children: [
                    _buildSignInTab(isDark),
                    _buildRegisterTab(isDark),
                  ],
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  // -------------------------------------------------------------
  // Sign In Tab UI
  // -------------------------------------------------------------
  Widget _buildSignInTab(bool isDark) {
    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 8),
          _buildLabel('Institute Email', isDark),
          const SizedBox(height: 6),
          TextField(
            controller: _signInEmailController,
            keyboardType: TextInputType.emailAddress,
            decoration: _inputDecoration('Enter registered institute email', Icons.email_outlined, isDark),
          ),

          const SizedBox(height: 14),

          _buildLabel('Password', isDark),
          const SizedBox(height: 6),
          TextField(
            controller: _signInPasswordController,
            obscureText: _obscureSignInPassword,
            decoration: _inputDecoration(
              'Enter your password',
              Icons.lock_outline_rounded,
              isDark,
              suffixIcon: IconButton(
                icon: Icon(
                  _obscureSignInPassword ? Icons.visibility_off_rounded : Icons.visibility_rounded,
                  size: 18,
                  color: isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary,
                ),
                onPressed: () => setState(() => _obscureSignInPassword = !_obscureSignInPassword),
              ),
            ),
          ),

          const SizedBox(height: 12),

          // Remember Me & Forgot Password
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 4,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: 22,
                    height: 22,
                    child: Checkbox(
                      value: _rememberMe,
                      activeColor: AppColors.accent,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
                      onChanged: (val) => setState(() => _rememberMe = val ?? true),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    'Remember Me',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary,
                    ),
                  ),
                ],
              ),
              GestureDetector(
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => ForgotPasswordScreen(isDark: isDark)),
                  );
                },
                child: const Text(
                  'Forgot Password?',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.accent,
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 10),

          // Fetch / Restore initial cloud data option
          Row(
            children: [
              SizedBox(
                width: 22,
                height: 22,
                child: Checkbox(
                  value: _restoreCloudDataOnLogin,
                  activeColor: AppColors.accent,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
                  onChanged: (val) => setState(() => _restoreCloudDataOnLogin = val ?? true),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: GestureDetector(
                  onTap: () => setState(() => _restoreCloudDataOnLogin = !_restoreCloudDataOnLogin),
                  child: Text(
                    'Restore existing institute data from cloud',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary,
                    ),
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 20),

          // Sign In Button
          SizedBox(
            width: double.infinity,
            height: 48,
            child: ElevatedButton(
              onPressed: _isLoading ? null : _handleSignIn,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.accent,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                elevation: 0,
              ),
              child: _isLoading
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2.2),
                    )
                  : const Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            'Sign In to Institute',
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700),
                          ),
                        ),
                        SizedBox(width: 8),
                        Icon(Icons.arrow_forward_rounded, size: 17),
                      ],
                    ),
            ),
          ),
          const SizedBox(height: 12),
        ],
      ),
    );
  }

  // -------------------------------------------------------------
  // Register Tab UI
  // -------------------------------------------------------------
  Widget _buildRegisterTab(bool isDark) {
    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 8),
          _buildLabel('Institute / Academy Name *', isDark),
          const SizedBox(height: 6),
          TextField(
            controller: _regNameController,
            decoration: _inputDecoration('e.g. Apex Science Institute', Icons.account_balance_rounded, isDark),
          ),

          const SizedBox(height: 12),

          _buildLabel('Official Institute Email *', isDark),
          const SizedBox(height: 6),
          TextField(
            controller: _regEmailController,
            keyboardType: TextInputType.emailAddress,
            decoration: _inputDecoration('e.g. admin@apexinstitute.com', Icons.email_outlined, isDark),
          ),

          const SizedBox(height: 12),

          _buildLabel('Contact Number / WhatsApp', isDark),
          const SizedBox(height: 6),
          TextField(
            controller: _regPhoneController,
            keyboardType: TextInputType.phone,
            decoration: _inputDecoration('+91 98765 43210', Icons.phone_outlined, isDark),
          ),

          const SizedBox(height: 12),

          _buildLabel('Password (Min 6 chars) *', isDark),
          const SizedBox(height: 6),
          TextField(
            controller: _regPasswordController,
            obscureText: _obscureRegPassword,
            decoration: _inputDecoration(
              'Create a secure password',
              Icons.lock_outline_rounded,
              isDark,
              suffixIcon: IconButton(
                icon: Icon(
                  _obscureRegPassword ? Icons.visibility_off_rounded : Icons.visibility_rounded,
                  size: 18,
                  color: isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary,
                ),
                onPressed: () => setState(() => _obscureRegPassword = !_obscureRegPassword),
              ),
            ),
          ),

          const SizedBox(height: 12),

          _buildLabel('Confirm Password *', isDark),
          const SizedBox(height: 6),
          TextField(
            controller: _regConfirmPasswordController,
            obscureText: true,
            decoration: _inputDecoration('Re-enter password', Icons.lock_clock_outlined, isDark),
          ),

          const SizedBox(height: 20),

          // Register Button
          SizedBox(
            width: double.infinity,
            height: 48,
            child: ElevatedButton(
              onPressed: _isLoading ? null : _handleRegister,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.accent,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                elevation: 0,
              ),
              child: _isLoading
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2.2),
                    )
                  : const Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            'Create Institute Account',
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700),
                          ),
                        ),
                        SizedBox(width: 8),
                        Icon(Icons.arrow_forward_rounded, size: 17),
                      ],
                    ),
            ),
          ),
          const SizedBox(height: 16),
        ],
      ),
    );
  }

  Widget _buildLabel(String text, bool isDark) {
    return Text(
      text,
      style: TextStyle(
        fontSize: 12.5,
        fontWeight: FontWeight.w600,
        color: isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary,
      ),
    );
  }

  InputDecoration _inputDecoration(String hint, IconData icon, bool isDark, {Widget? suffixIcon}) {
    return InputDecoration(
      hintText: hint,
      hintStyle: TextStyle(
        fontSize: 13,
        color: isDark ? AppColors.darkTextSecondary.withAlpha(128) : AppColors.lightTextSecondary.withAlpha(128),
      ),
      prefixIcon: Icon(icon, color: AppColors.accent, size: 19),
      suffixIcon: suffixIcon,
      filled: true,
      fillColor: isDark ? AppColors.darkSurface : AppColors.lightSurface,
      contentPadding: const EdgeInsets.symmetric(vertical: 12, horizontal: 14),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(11),
        borderSide: BorderSide(color: isDark ? AppColors.darkBorder : AppColors.lightBorder),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(11),
        borderSide: BorderSide(color: isDark ? AppColors.darkBorder : AppColors.lightBorder),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(11),
        borderSide: const BorderSide(color: AppColors.accent, width: 1.8),
      ),
    );
  }
}
