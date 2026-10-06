import 'package:flutter/material.dart';
import 'state/app_state.dart';
import 'theme/app_theme.dart';
import 'widgets/app_header.dart';
import 'widgets/app_dock.dart';
import 'screens/dashboard_view.dart';
import 'screens/batches_students_view.dart';
import 'screens/teaching_tests_view.dart';
import 'screens/reports_view.dart';
import 'screens/pricing_tier_modal.dart';
import 'package:firebase_core/firebase_core.dart';
import 'firebase_options.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'screens/splash_screen.dart';
import 'screens/login_screen.dart';
import 'sync/sync_manager.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(

    options: DefaultFirebaseOptions.currentPlatform,

  );
  runApp(
    const ProviderScope(
      child: RyuBreedAcademiaApp(),
    ),
  );
}

class RyuBreedAcademiaApp extends StatefulWidget {
  const RyuBreedAcademiaApp({super.key});

  @override
  State<RyuBreedAcademiaApp> createState() => _RyuBreedAcademiaAppState();
}

class _RyuBreedAcademiaAppState extends State<RyuBreedAcademiaApp> with WidgetsBindingObserver {
  final AppState _appState = AppState();
  bool _showSplash = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _appState.loadToolkitState();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.detached) {
      if (_appState.isLoggedIn && _appState.instituteId.isNotEmpty) {
        SyncManager().syncLocalToFirebase(_appState.instituteId);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _appState,
      builder: (context, _) {
        return MaterialApp(
          title: 'RyuBreed Academia',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.lightTheme,
          themeMode: ThemeMode.light,
          home: _buildHome(),
        );
      },
    );
  }

  Widget _buildHome() {
    if (_showSplash) {
      return SplashScreen(
        state: _appState,
        onFinished: () {
          setState(() {
            _showSplash = false;
          });
        },
      );
    }

    if (!_appState.isLoggedIn) {
      return LoginScreen(state: _appState);
    }

    return MainScreen(state: _appState);
  }
}

class MainScreen extends StatelessWidget {
  final AppState state;

  const MainScreen({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    final isDark = state.isDarkMode;

    return Scaffold(
      backgroundColor: isDark ? AppColors.darkBg : AppColors.lightBg,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            // Top App Bar with Branding, Theme switcher, Tier Badge & Persona Switcher
            AppHeader(state: state),

            // Tab Views Stack
            Expanded(
              child: IndexedStack(
                index: state.currentTabIndex,
                children: [
                  DashboardView(
                    state: state,
                    onQuickAction: () => _showQuickActionSheet(context),
                  ),
                  BatchesStudentsView(state: state),
                  TeachingTestsView(state: state),
                  ReportsView(state: state),
                ],
              ),
            ),
          ],
        ),
      ),
      // Floating capsule dock matching the mockup
      bottomNavigationBar: AppDock(
        state: state,
        onQuickAction: () => _showQuickActionSheet(context),
      ),
    );
  }

  void _showQuickActionSheet(BuildContext context) {
    final isDark = state.isDarkMode;

    showModalBottomSheet(
      context: context,
      backgroundColor: isDark ? AppColors.darkSurfaceElevated : Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
              const SizedBox(height: 18),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Quick Institute Actions',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary,
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: AppColors.accent.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Text(
                      'SHORTCUTS',
                      style: TextStyle(
                        fontSize: 9,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF84CC16),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // Action Tiles Grid
              Row(
                children: [
                  Expanded(
                    child: _buildActionTile(
                      icon: Icons.checklist_rounded,
                      label: 'Mark Attn.',
                      sub: '1-tap daily log',
                      color: const Color(0xFF22C55E),
                      isDark: isDark,
                      onTap: () {
                        Navigator.pop(ctx);
                        state.setTabIndex(1);
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _buildActionTile(
                      icon: Icons.currency_rupee_rounded,
                      label: 'Collect Fees',
                      sub: 'Record dues',
                      color: AppColors.accent,
                      isDark: isDark,
                      onTap: () {
                        Navigator.pop(ctx);
                        state.setTabIndex(1);
                      },
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 10),

              Row(
                children: [
                  Expanded(
                    child: _buildActionTile(
                      icon: Icons.assignment_add,
                      label: 'Assign HW',
                      sub: 'Share PDFs & tasks',
                      color: const Color(0xFF38BDF8),
                      isDark: isDark,
                      onTap: () {
                        Navigator.pop(ctx);
                        if (!state.hasSmartLicense) {
                          showModalBottomSheet(
                            context: context,
                            isScrollControlled: true,
                            backgroundColor: Colors.transparent,
                            builder: (c) => PricingTierModal(state: state),
                          );
                        } else {
                          state.setTabIndex(2);
                        }
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _buildActionTile(
                      icon: Icons.bar_chart_rounded,
                      label: 'Analytics',
                      sub: 'Fee & att. reports',
                      color: const Color(0xFF2563EB),
                      isDark: isDark,
                      onTap: () {
                        Navigator.pop(ctx);
                        if (!state.hasSmartLicense) {
                          showModalBottomSheet(
                            context: context,
                            isScrollControlled: true,
                            backgroundColor: Colors.transparent,
                            builder: (c) => PricingTierModal(state: state),
                          );
                        } else {
                          state.setTabIndex(3);
                        }
                      },
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 10),

              Row(
                children: [
                  Expanded(
                    child: _buildActionTile(
                      icon: Icons.campaign_rounded,
                      label: 'Broadcast Notice',
                      sub: 'Push to app & SMS',
                      color: Colors.orangeAccent,
                      isDark: isDark,
                      onTap: () {
                        Navigator.pop(ctx);
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Notice broadcast sent to all batches!')),
                        );
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _buildActionTile(
                      icon: Icons.verified_rounded,
                      label: 'Explore Plans',
                      sub: '₹99 / ₹199 Plans',
                      color: AppColors.accent,
                      isDark: isDark,
                      onTap: () {
                        Navigator.pop(ctx);
                        showModalBottomSheet(
                          context: context,
                          isScrollControlled: true,
                          backgroundColor: Colors.transparent,
                          builder: (c) => PricingTierModal(state: state),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildActionTile({
    required IconData icon,
    required String label,
    required String sub,
    required Color color,
    required bool isDark,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: isDark ? AppColors.darkSurface : AppColors.lightSurface,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
          ),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.15),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, color: color, size: 18),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary,
                    ),
                  ),
                  Text(
                    sub,
                    style: TextStyle(
                      fontSize: 10,
                      color: isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
