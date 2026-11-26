import 'dart:ui' show PointerDeviceKind, PlatformDispatcher;
import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:responsive_framework/responsive_framework.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'state/app_state.dart';
import 'theme/app_theme.dart';
import 'package:firebase_core/firebase_core.dart' show Firebase;
import 'package:firebase_auth/firebase_auth.dart';
import 'firebase_options.dart';
import 'providers/app_state_provider.dart';
import 'services/firebase_service.dart';
import 'screens/splash_screen.dart';
import 'screens/login_screen.dart';
import 'screens/portal_login_screen.dart';
import 'screens/parent_student_portal.dart';
import 'screens/email_verification_screen.dart';
import 'core/subscription/subscription_service.dart';
import 'core/subscription/subscription_provider.dart';
import 'app/navigation/app_shell.dart';
import 'features/profile/presentation/profile_page.dart';
import 'features/subscription/presentation/subscription_page.dart';
import 'database/sqlite_service.dart';
import 'routes/app_routes.dart';
import 'core/security/app_logger.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SQLiteService.ensureFactoryInitialized();

  // Automated database integrity check on startup (HI-DB-002, HI-FLUT-003)
  try {
    final isDbHealthy = await SQLiteService().checkIntegrity();
    if (!isDbHealthy) {
      AppLogger.error('ALERT: SQLite database integrity check failed on startup. Corruption detected.');
    } else {
      AppLogger.info('SQLite database integrity check passed on startup.');
    }
  } catch (e) {
    AppLogger.error('SQLite integrity check notice on startup: $e');
  }

  try {
    await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  } catch (e) {
    AppLogger.error('Firebase initialization error on startup: $e');
  }

  // On native platforms (Android, iOS, Desktop), enable native offline persistence.
  // On Web, SQLite WASM is our offline database; avoiding Firestore IndexedDB persistence
  // prevents multi-tab lock freezes and hot-restart stalls.
  if (!kIsWeb && Firebase.apps.isNotEmpty) {
    try {
      FirebaseFirestore.instance.settings = const Settings(
        persistenceEnabled: true,
      );
    } catch (e) {
      AppLogger.info('Firestore config notice: $e');
    }
  }

  // Global error handling
  _setupErrorHandling();

  runApp(const ProviderScope(child: RyuBreedAcademiaApp()));
}

void _setupErrorHandling() {
  // Capture Flutter framework errors
  FlutterError.onError = (FlutterErrorDetails details) {
    if (kReleaseMode) {
      // In production, send to error reporting service
      _reportError(details.exception, details.stack);
    } else {
      // In debug, use default behavior
      FlutterError.presentError(details);
    }
  };

  // Capture platform errors (e.g., native crashes, unhandled promise rejections)
  PlatformDispatcher.instance.onError = (error, stack) {
    _reportError(error, stack);
    return true; // Prevent default handling
  };

  // Capture Zone errors (async errors)
  runZonedGuarded(
    () {
      // App runs inside this zone
    },
    (error, stack) {
      _reportError(error, stack);
    },
  );
}

void _reportError(Object error, StackTrace? stack) {
  // In production, integrate with Sentry, Crashlytics, or custom endpoint
  // For now, log to console with structured format
  final timestamp = DateTime.now().toIso8601String();
  final errorReport = {
    'timestamp': timestamp,
    'error': error.toString(),
    'stack': stack?.toString() ?? 'No stack trace',
    'releaseMode': kReleaseMode,
  };

  if (kDebugMode) {
    AppLogger.error('ERROR REPORT: $errorReport');
  }
}

class SmoothScrollBehavior extends MaterialScrollBehavior {
  const SmoothScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => {
    PointerDeviceKind.touch,
    PointerDeviceKind.mouse,
    PointerDeviceKind.stylus,
    PointerDeviceKind.trackpad,
  };

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) {
    return const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics());
  }
}

class RyuBreedAcademiaApp extends ConsumerStatefulWidget {
  const RyuBreedAcademiaApp({super.key});

  @override
  ConsumerState<RyuBreedAcademiaApp> createState() =>
      _RyuBreedAcademiaAppState();
}

class _RyuBreedAcademiaAppState extends ConsumerState<RyuBreedAcademiaApp> {
  late final AppState appState;
  late final GoRouter _router;

  bool _isInitializing = true;
  final bool _showSplash = !kIsWeb;
  bool _splashDone = false;

  @override
  void initState() {
    super.initState();
    appState = ref.read(appStateProvider);

    _router = GoRouter(
      refreshListenable: appState,
      initialLocation: _showSplash ? AppRoutes.splash : AppRoutes.dashboard,
      redirect: _guardRedirect,
      routes: [
        GoRoute(
          path: AppRoutes.splash,
          builder: (context, state) => SplashScreen(
            state: appState,
            onFinished: () {
              _splashDone = true;
              _router.go(
                appState.isLoggedIn ? AppRoutes.dashboard : AppRoutes.login,
              );
            },
          ),
        ),
        GoRoute(
          path: AppRoutes.login,
          builder: (context, state) => LoginScreen(state: appState),
        ),
        GoRoute(
          path: AppRoutes.portalLogin,
          builder: (context, state) => PortalLoginScreen(state: appState),
        ),
        GoRoute(
          path: AppRoutes.portal,
          builder: (context, state) => ParentStudentPortal(state: appState),
        ),
        GoRoute(
          path: AppRoutes.verifyEmail,
          builder: (context, state) => EmailVerificationScreen(state: appState),
        ),
        // All authenticated routes go through AppShell with NoTransitionPage for seamless URL switching
        GoRoute(
          path: AppRoutes.dashboard,
          pageBuilder: (context, state) => NoTransitionPage(
            key: state.pageKey,
            child: AppShell(state: appState, initialIndex: 0),
          ),
        ),
        GoRoute(
          path: AppRoutes.students,
          pageBuilder: (context, state) => NoTransitionPage(
            key: state.pageKey,
            child: AppShell(state: appState, initialIndex: 1),
          ),
        ),
        GoRoute(
          path: AppRoutes.batches,
          pageBuilder: (context, state) => NoTransitionPage(
            key: state.pageKey,
            child: AppShell(state: appState, initialIndex: 2),
          ),
        ),
        GoRoute(
          path: AppRoutes.attendance,
          pageBuilder: (context, state) => NoTransitionPage(
            key: state.pageKey,
            child: AppShell(state: appState, initialIndex: 3),
          ),
        ),
        GoRoute(
          path: AppRoutes.fees,
          pageBuilder: (context, state) => NoTransitionPage(
            key: state.pageKey,
            child: AppShell(state: appState, initialIndex: 4),
          ),
        ),
        GoRoute(
          path: AppRoutes.academics,
          pageBuilder: (context, state) => NoTransitionPage(
            key: state.pageKey,
            child: AppShell(state: appState, initialIndex: 5),
          ),
        ),
        GoRoute(
          path: AppRoutes.notices,
          pageBuilder: (context, state) => NoTransitionPage(
            key: state.pageKey,
            child: AppShell(state: appState, initialIndex: 6),
          ),
        ),
        GoRoute(
          path: AppRoutes.reports,
          pageBuilder: (context, state) => NoTransitionPage(
            key: state.pageKey,
            child: AppShell(state: appState, initialIndex: 7),
          ),
        ),
        GoRoute(
          path: AppRoutes.staff,
          pageBuilder: (context, state) => NoTransitionPage(
            key: state.pageKey,
            child: AppShell(state: appState, initialIndex: 8),
          ),
        ),
        GoRoute(
          path: AppRoutes.scheduling,
          pageBuilder: (context, state) => NoTransitionPage(
            key: state.pageKey,
            child: AppShell(state: appState, initialIndex: 9),
          ),
        ),
        GoRoute(
          path: AppRoutes.settings,
          pageBuilder: (context, state) => NoTransitionPage(
            key: state.pageKey,
            child: AppShell(state: appState, initialIndex: 10),
          ),
        ),
        GoRoute(
          path: AppRoutes.profile,
          builder: (context, state) => const ProfilePage(),
        ),
        GoRoute(
          path: AppRoutes.subscription,
          builder: (context, state) => const SubscriptionPage(),
        ),
      ],
    );

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      appState.loadToolkitState();
      _restoreActiveSession();
    });
  }

  Future<void> _restoreActiveSession() async {
    try {
      if (Firebase.apps.isNotEmpty) {
        User? user = FirebaseAuth.instance.currentUser;
        if (user == null && kIsWeb) {
          user = await FirebaseAuth.instance.authStateChanges().first.timeout(
            const Duration(milliseconds: 900),
            onTimeout: () => null,
          );
        }
        if (user != null) {
          String name =
              (user.displayName != null && user.displayName!.isNotEmpty)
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

          PlanTier userPlan = PlanTier.free;
          String? licenseKey;
          try {
            final sub = await SubscriptionService.instance
                .fetchAndVerifyLicense(user.uid)
                .timeout(const Duration(seconds: 4));
            userPlan = sub.plan;
            licenseKey = sub.licenseKey;
          } catch (e) {
            AppLogger.info('Startup subscription check notice: $e');
          }

          appState.loginInstitute(
            id: user.uid,
            name: name,
            email: email,
            plan: userPlan,
            licenseKey: licenseKey,
          );
          ref.read(subscriptionProvider.notifier).refresh();
        }
      }
    } catch (e) {
      AppLogger.info('Startup auth check notice: $e');
    } finally {
      if (mounted) {
        setState(() {
          _isInitializing = false;
        });
      }
    }
  }

  /// Central auth guard — runs on every navigation.
  String? _guardRedirect(BuildContext context, GoRouterState state) {
    if (_isInitializing) return null;

    final isLoggedIn = appState.isLoggedIn;
    final location = state.uri.path;

    // 1. Mobile splash: show once, then never again.
    if (!kIsWeb && !_splashDone && location != AppRoutes.splash) {
      return AppRoutes.splash;
    }

    // 2. Portal session (Student/Parent) stays confined to Portal screen
    if (appState.isPortalLoggedIn) {
      if (location != AppRoutes.portal) {
        return AppRoutes.portal;
      }
      return null;
    }

    // 3. Not logged in → force login (except splash and portal login).
    if (!isLoggedIn &&
        location != AppRoutes.login &&
        location != AppRoutes.portalLogin &&
        location != AppRoutes.splash) {
      return AppRoutes.login;
    }

    // 3. User is logged in: Check email verification status and route transitions
    if (isLoggedIn) {
      User? user;
      try {
        if (Firebase.apps.isNotEmpty) {
          user = FirebaseAuth.instance.currentUser;
        }
      } catch (_) {}
      final isMockUser = appState.instituteId.startsWith('mock-');
      final isVerified = user == null || user.emailVerified || isMockUser;

      // If verified and currently on verifyEmail, advance to dashboard
      if (isVerified && location == AppRoutes.verifyEmail) {
        return AppRoutes.dashboard;
      }

      // User is logged in → redirect away from login or splash directly to dashboard.
      if (location == AppRoutes.login ||
          (location == AppRoutes.splash && (kIsWeb || _splashDone))) {
        return AppRoutes.dashboard;
      }
    }

    return null;
  }

  @override
  void dispose() {
    _router.dispose();
    super.dispose();
  }

  Widget _buildLoadingIndicator(bool isDark) {
    return Scaffold(
      backgroundColor: isDark ? AppColors.darkBg : AppColors.lightBg,
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(
              width: 38,
              height: 38,
              child: CircularProgressIndicator(
                strokeWidth: 3,
                valueColor: AlwaysStoppedAnimation<Color>(AppColors.accent),
              ),
            ),
            const SizedBox(height: 18),
            Text(
              'Loading RyuBreed Academia...',
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.2,
                color: isDark
                    ? AppColors.darkTextSecondary
                    : AppColors.lightTextSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: appState,
      builder: (context, _) {
        return MaterialApp.router(
          routerConfig: _router,
          title: 'RyuBreed Academia',
          debugShowCheckedModeBanner: false,
          scrollBehavior: const SmoothScrollBehavior(),
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: appState.themeMode,
          themeAnimationDuration: Duration.zero,
          builder: (context, child) {
            if (_isInitializing) {
              return _buildLoadingIndicator(appState.isDarkMode);
            }
            return ResponsiveBreakpoints.builder(
              child: child!,
              breakpoints: [
                const Breakpoint(start: 0, end: 480, name: MOBILE),
                const Breakpoint(start: 481, end: 800, name: TABLET),
                const Breakpoint(start: 801, end: 1200, name: DESKTOP),
                const Breakpoint(start: 1201, end: double.infinity, name: 'XL'),
              ],
            );
          },
        );
      },
    );
  }
}
