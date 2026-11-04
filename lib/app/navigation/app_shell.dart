import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:responsive_framework/responsive_framework.dart';
import '../../state/app_state.dart';
import '../../theme/app_theme.dart';
import '../../features/dashboard/presentation/dashboard_screen.dart';
import '../../features/students/presentation/students_screen.dart';
import '../../features/batches/presentation/batches_screen.dart';
import '../../features/attendance/presentation/attendance_screen.dart';
import '../../features/fees/presentation/fees_screen.dart';
import '../../features/academics/presentation/academics_screen.dart';
import '../../features/notices/presentation/notices_screen.dart';
import '../../features/reports/presentation/reports_screen.dart';
import '../../features/staff/presentation/staff_screen.dart';
import '../../features/scheduling/presentation/scheduling_screen.dart';
import '../../features/settings/presentation/settings_screen.dart';
import '../../providers/app_providers.dart';
import '../../sync/sync_manager.dart';
import '../../routes/app_routes.dart';

/// Clean Material 3 Root Navigation Shell.
/// Features:
/// - Standard Bottom NavigationBar (Home, Students, Batches, Attendance, Fees)
/// - Responsive NavigationRail for Tablet and Desktop
/// - Standard NavigationDrawer for secondary modules (Academics, Notices, Reports, Staff, Scheduling, Settings)
/// - AMOLED pure-black dark theme and pure-white light theme
class AppShell extends ConsumerStatefulWidget {
  final AppState state;
  final int initialIndex;

  const AppShell({
    super.key,
    required this.state,
    this.initialIndex = 0,
  });

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  
  // 0: Home (Dashboard), 1: Students, 2: Batches, 3: Attendance, 4: Fees
  // 5+: Drawer modules (Academics, Notices, Reports, Staff, Scheduling, Settings)
  late int _selectedNavIndex = widget.initialIndex;

  @override
  void didUpdateWidget(covariant AppShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialIndex != widget.initialIndex && _selectedNavIndex != widget.initialIndex) {
      setState(() {
        _selectedNavIndex = widget.initialIndex;
      });
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _triggerDailyAutoSync();
    });
  }

  Future<void> _triggerDailyAutoSync() async {
    final instituteId = widget.state.instituteId;
    if (instituteId.isEmpty) return;

    // Daily auto-sync runs once a day. If already synced today and 0 changes pending,
    // shouldSkipDailySync() skips with 0 network calls.
    final result = await SyncManager().performSync(instituteId, force: false);
    if (result.recordsPulled > 0 && mounted) {
      ref.invalidate(studentsProvider);
      ref.invalidate(batchesProvider);
      ref.invalidate(attendanceRecordsProvider);
      ref.invalidate(feePaymentsProvider);
      ref.invalidate(feeStructuresProvider);
      ref.invalidate(homeworksProvider);
      ref.invalidate(testsProvider);
      ref.invalidate(noticesProvider);
    }
  }

  void _navigateToIndex(int index) {
    setState(() => _selectedNavIndex = index);
    try {
      GoRouter.maybeOf(context)?.go(AppRoutes.indexToRoute(index));
    } catch (_) {}
  }

  Widget _buildAnimatedBodyContent() {
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 220),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      transitionBuilder: (child, animation) {
        return FadeTransition(
          opacity: animation,
          child: child,
        );
      },
      child: KeyedSubtree(
        key: ValueKey<int>(_selectedNavIndex),
        child: _buildBodyContent(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isDesktop = ResponsiveBreakpoints.of(context).largerOrEqualTo(DESKTOP);
    final isTablet = ResponsiveBreakpoints.of(context).largerOrEqualTo(TABLET);
    final surfaceColor = isDark ? AppColors.darkSurface : AppColors.lightSurfaceElevated;
    final borderColor = isDark ? AppColors.darkBorder : AppColors.lightBorder;

    final String screenTitle = _getScreenTitle(_selectedNavIndex);

    // Responsive Desktop / Tablet Layout with NavigationRail
    if (isDesktop || isTablet) {
      return Scaffold(
        key: _scaffoldKey,
        backgroundColor: isDark ? AppColors.darkBg : AppColors.lightBg,
        drawer: _buildNavigationDrawer(context, state, isDark),
        appBar: _buildAppBar(context, screenTitle, state, isDark),
        body: Row(
          children: [
            NavigationRail(
              extended: isDesktop,
              minExtendedWidth: 200,
              minWidth: 72,
              backgroundColor: isDark ? AppColors.darkBg : AppColors.lightBg,
              selectedIndex: _selectedNavIndex < 5 ? _selectedNavIndex : null,
              onDestinationSelected: _navigateToIndex,
              useIndicator: true,
              indicatorColor: isDark
                  ? AppColors.accent.withValues(alpha: 0.22)
                  : AppColors.accent.withValues(alpha: 0.12),
              indicatorShape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
              selectedIconTheme: const IconThemeData(
                color: AppColors.accent,
                size: 22,
              ),
              unselectedIconTheme: IconThemeData(
                color: isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary,
                size: 22,
              ),
              selectedLabelTextStyle: const TextStyle(
                color: AppColors.accent,
                fontWeight: FontWeight.w700,
                fontSize: 13,
                letterSpacing: 0.2,
              ),
              unselectedLabelTextStyle: TextStyle(
                color: isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary,
                fontWeight: FontWeight.w500,
                fontSize: 12.5,
              ),
              leading: const SizedBox(height: 8),
              destinations: const [
                NavigationRailDestination(
                  icon: Icon(Icons.home_outlined),
                  selectedIcon: Icon(Icons.home),
                  label: Text('Home'),
                ),
                NavigationRailDestination(
                  icon: Icon(Icons.people_outline),
                  selectedIcon: Icon(Icons.people),
                  label: Text('Students'),
                ),
                NavigationRailDestination(
                  icon: Icon(Icons.menu_book_outlined),
                  selectedIcon: Icon(Icons.menu_book),
                  label: Text('Batches'),
                ),
                NavigationRailDestination(
                  icon: Icon(Icons.event_available_outlined),
                  selectedIcon: Icon(Icons.event_available),
                  label: Text('Attendance'),
                ),
                NavigationRailDestination(
                  icon: Icon(Icons.account_balance_wallet_outlined),
                  selectedIcon: Icon(Icons.account_balance_wallet),
                  label: Text('Fees'),
                ),
              ],
            ),
            VerticalDivider(
              thickness: 1,
              width: 1,
              color: borderColor,
            ),
            Expanded(
              child: Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1400),
                  child: SizedBox.expand(
                    child: _buildAnimatedBodyContent(),
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }

    // Mobile Layout with Standard Material 3 NavigationBar
    return Scaffold(
      key: _scaffoldKey,
      backgroundColor: isDark ? AppColors.darkBg : AppColors.lightBg,
      drawer: _buildNavigationDrawer(context, state, isDark),
      appBar: _buildAppBar(context, screenTitle, state, isDark),
      body: _buildAnimatedBodyContent(),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selectedNavIndex < 5 ? _selectedNavIndex : 0,
        onDestinationSelected: _navigateToIndex,
        backgroundColor: surfaceColor,
        indicatorColor: AppColors.accent.withValues(alpha: 0.15),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home, color: AppColors.accent),
            label: 'Home',
          ),
          NavigationDestination(
            icon: Icon(Icons.people_outline),
            selectedIcon: Icon(Icons.people, color: AppColors.accent),
            label: 'Students',
          ),
          NavigationDestination(
            icon: Icon(Icons.menu_book_outlined),
            selectedIcon: Icon(Icons.menu_book, color: AppColors.accent),
            label: 'Batches',
          ),
          NavigationDestination(
            icon: Icon(Icons.event_available_outlined),
            selectedIcon: Icon(Icons.event_available, color: AppColors.accent),
            label: 'Attendance',
          ),
          NavigationDestination(
            icon: Icon(Icons.account_balance_wallet_outlined),
            selectedIcon: Icon(Icons.account_balance_wallet, color: AppColors.accent),
            label: 'Fees',
          ),
        ],
      ),
    );
  }

  PreferredSizeWidget _buildAppBar(
    BuildContext context,
    String title,
    AppState state,
    bool isDark,
  ) {
    return AppBar(
      leading: IconButton(
        icon: const Icon(Icons.menu),
        tooltip: 'Navigation Menu',
        onPressed: () => _scaffoldKey.currentState?.openDrawer(),
      ),
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w700,
            ),
          ),
          if (state.instituteName.isNotEmpty)
            Text(
              state.instituteName,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w400,
                color: isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary,
              ),
            ),
        ],
      ),
      actions: [
        IconButton(
          icon: Icon(
            state.isDarkMode ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
          ),
          tooltip: state.isDarkMode ? 'Light Mode' : 'Dark Mode',
          onPressed: () => state.toggleTheme(),
        ),
        const SizedBox(width: 8),
      ],
    );
  }

  Widget _buildNavigationDrawer(
    BuildContext context,
    AppState state,
    bool isDark,
  ) {
    final textPrimary = isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary;
    final textSecondary = isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary;

    return NavigationDrawer(
      selectedIndex: _selectedNavIndex >= 5 ? (_selectedNavIndex - 5) : null,
      onDestinationSelected: (index) {
        Navigator.pop(context); // Close drawer
        _navigateToIndex(index + 5);
      },
      children: [
        // Drawer Header with Institute Info
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 28, 24, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: AppColors.accent,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Center(
                  child: Text(
                    'R',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                state.instituteName.isNotEmpty ? state.instituteName : 'RyuBreed Academia',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: textPrimary,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                state.instituteEmail.isNotEmpty ? state.instituteEmail : 'academia@ryubreed.com',
                style: TextStyle(
                  fontSize: 12,
                  color: textSecondary,
                ),
              ),
            ],
          ),
        ),
        const Divider(indent: 16, endIndent: 16),

        // Academic modules drawer section
        const Padding(
          padding: EdgeInsets.fromLTRB(28, 16, 16, 8),
          child: Text(
            'ACADEMIC MODULES',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.8,
              color: AppColors.accent,
            ),
          ),
        ),
        const NavigationDrawerDestination(
          icon: Icon(Icons.school_outlined),
          selectedIcon: Icon(Icons.school, color: AppColors.accent),
          label: Text('Academics'),
        ),
        const NavigationDrawerDestination(
          icon: Icon(Icons.campaign_outlined),
          selectedIcon: Icon(Icons.campaign, color: AppColors.accent),
          label: Text('Notices'),
        ),
        const NavigationDrawerDestination(
          icon: Icon(Icons.bar_chart_outlined),
          selectedIcon: Icon(Icons.bar_chart, color: AppColors.accent),
          label: Text('Reports'),
        ),
        const NavigationDrawerDestination(
          icon: Icon(Icons.badge_outlined),
          selectedIcon: Icon(Icons.badge, color: AppColors.accent),
          label: Text('Staff'),
        ),
        const NavigationDrawerDestination(
          icon: Icon(Icons.calendar_month_outlined),
          selectedIcon: Icon(Icons.calendar_month, color: AppColors.accent),
          label: Text('Scheduling'),
        ),
        const NavigationDrawerDestination(
          icon: Icon(Icons.settings_outlined),
          selectedIcon: Icon(Icons.settings, color: AppColors.accent),
          label: Text('Settings'),
        ),
      ],
    );
  }

  Widget _buildBodyContent() {
    switch (_selectedNavIndex) {
      case 0:
        return DashboardScreen(
          onNavigateTab: _navigateToIndex,
        );
      case 1:
        return const StudentsScreen();
      case 2:
        return const BatchesScreen();
      case 3:
        return const AttendanceScreen();
      case 4:
        return const FeesScreen();
      case 5:
        return const AcademicsScreen();
      case 6:
        return const NoticesScreen();
      case 7:
        return const ReportsScreen();
      case 8:
        return const StaffScreen();
      case 9:
        return const SchedulingScreen();
      case 10:
        return const SettingsScreen();
      default:
        return DashboardScreen(
          onNavigateTab: _navigateToIndex,
        );
    }
  }


  String _getScreenTitle(int index) {
    switch (index) {
      case 0:
        return 'Ryubreed Academia';
      case 1:
        return 'Students';
      case 2:
        return 'Batches';
      case 3:
        return 'Attendance';
      case 4:
        return 'Fees';
      case 5:
        return 'Academics';
      case 6:
        return 'Notices';
      case 7:
        return 'Reports';
      case 8:
        return 'Staff';
      case 9:
        return 'Scheduling';
      case 10:
        return 'Settings';
      default:
        return 'Ryubreed Academia';
    }
  }
}
