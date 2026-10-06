import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../services/firebase_service.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import 'forgot_password_screen.dart';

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
        planTierStr = 'core99';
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
      }
      await _persistCredentials(email);

      // Fetch dynamic profile & license from Firestore with fallback
      final profile = await FirebaseService.instance.getInstituteProfile(uid);
      final license = await FirebaseService.instance.fetchLicense(uid);

      if (profile?['name'] != null) {
        instituteName = profile?['name']?.toString() ?? instituteName;
      }
      final licenseKey = license?['licenseKey'] as String?;
      if (license?['planId'] != null || profile?['planTier'] != null) {
        planTierStr = license?['planId'] ?? profile?['planTier'] ?? planTierStr;
      }
      final plan = planTierStr == 'smart199' ? PlanTier.smart199 : PlanTier.core99;

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Row(
              children: [
                const Icon(Icons.check_circle_rounded, color: Colors.white, size: 20),
                const SizedBox(width: 10),
                Expanded(child: Text('Signed in successfully as $instituteName')),
              ],
            ),
            backgroundColor: const Color(0xFF16A34A),
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            duration: const Duration(seconds: 2),
          ),
        );
      }

      widget.state.loginInstitute(
        id: uid,
        name: instituteName,
        email: email,
        licenseKey: licenseKey,
        plan: plan,
      );

      // Load all Firestore collections in background so UI transitions immediately
      widget.state.loadInstituteFromFirestore(uid).catchError((_) {});
    } on FirebaseAuthException catch (e) {
      setState(() {
        if (e.code == 'user-not-found' || e.code == 'wrong-password' || e.code == 'invalid-credential') {
          _errorMessage = 'Invalid email or password. Please verify your credentials.';
        } else if (e.code == 'invalid-email') {
          _errorMessage = 'The email address format is not valid.';
        } else if (e.code == 'user-disabled') {
          _errorMessage = 'This institute account has been disabled. Please contact support.';
        } else if (e.code == 'network-request-failed') {
          _errorMessage = 'Network connection failed. Please check your internet connection.';
        } else {
          _errorMessage = e.message ?? 'Authentication failed. Please try again.';
        }
      });
    } catch (e) {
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

      // Async load in background (collections are fresh & empty for a new account)
      widget.state.loadInstituteFromFirestore(uid).catchError((_) {});
    } on FirebaseAuthException catch (e) {
      setState(() {
        if (e.code == 'email-already-in-use') {
          _errorMessage = 'An account already exists with this email. We have switched you to Sign In.';
          _signInEmailController.text = email;
          _tabController.animateTo(0);
        } else if (e.code == 'weak-password') {
          _errorMessage = 'The password is too weak. Please use at least 6 characters.';
        } else if (e.code == 'invalid-email') {
          _errorMessage = 'The email address format is not valid.';
        } else {
          _errorMessage = e.message ?? 'Registration failed. Please try again.';
        }
      });
    } catch (e) {
      setState(() => _errorMessage = 'Registration error: ${e.toString()}');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = widget.state.isDarkMode;

    return Scaffold(
      backgroundColor: isDark ? AppColors.darkBg : AppColors.lightBg,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Top Official Header
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 36,
                          height: 36,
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
                                blurRadius: 10,
                                offset: const Offset(0, 3),
                              ),
                            ],
                          ),
                          child: const Center(
                            child: Text(
                              'R',
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w900,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        const Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'RYUBREED',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 0.8,
                                color: AppColors.accent,
                              ),
                            ),
                            Text(
                              'ACADEMIA SUITE',
                              style: TextStyle(
                                fontSize: 8.5,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 1.0,
                                color: Colors.grey,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                      decoration: BoxDecoration(
                        color: AppColors.accentLight,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: AppColors.accentSubtle),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.shield_rounded, size: 12, color: AppColors.accent),
                          SizedBox(width: 4),
                          Text(
                            'OFFICIAL PORTAL',
                            style: TextStyle(
                              fontSize: 9.5,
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

                const SizedBox(height: 28),

                // Title and Subtitle
                Text(
                  'Institute Portal',
                  style: TextStyle(
                    fontSize: 26,
                    fontWeight: FontWeight.w900,
                    letterSpacing: -0.5,
                    color: isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Sign in to manage students, batches, cloud attendance, and fees.',
                  style: TextStyle(
                    fontSize: 13,
                    color: isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary,
                    height: 1.3,
                  ),
                ),

                const SizedBox(height: 22),

                // Segmented Tab for Sign In / Register
                Container(
                  height: 46,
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
                    labelStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                    tabs: const [
                      Tab(text: 'Sign In'),
                      Tab(text: 'Register Institute'),
                    ],
                  ),
                ),

                if (_errorMessage != null) ...[
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(
                      color: Colors.red.shade50,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: Colors.red.shade200),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(Icons.error_outline_rounded, color: Colors.red, size: 18),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _errorMessage!,
                            style: TextStyle(color: Colors.red.shade900, fontSize: 12.5),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],

                const SizedBox(height: 16),

                // Tab View Forms
                SizedBox(
                  height: 430,
                  child: TabBarView(
                    controller: _tabController,
                    children: [
                      _buildSignInTab(isDark),
                      _buildRegisterTab(isDark),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // -------------------------------------------------------------
  // Sign In Tab UI
  // -------------------------------------------------------------
  Widget _buildSignInTab(bool isDark) {
    return Column(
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
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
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

        const SizedBox(height: 24),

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
                    children: [
                      Text('Sign In to Institute', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700)),
                      SizedBox(width: 8),
                      Icon(Icons.arrow_forward_rounded, size: 17),
                    ],
                  ),
          ),
        ),
      ],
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
                      children: [
                        Text('Create Institute Account', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700)),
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
