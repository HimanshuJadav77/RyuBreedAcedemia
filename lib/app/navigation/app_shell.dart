import 'dart:math' as math;
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:responsive_framework/responsive_framework.dart';
import '../../core/ui/swipe_conflict_blocker.dart';
import '../../features/profile/presentation/edit_institute_dialog.dart';
import '../../features/profile/presentation/profile_page.dart';
import '../../state/app_state.dart';
import '../../theme/app_theme.dart';
import 'screen_factory.dart';
import '../../providers/app_providers.dart';
import '../../sync/sync_manager.dart';
import '../../routes/app_routes.dart';

/// Clean Material 3 Root Navigation Shell.
/// Features:
/// - Floating Material 3 Bottom NavigationBar (Home, Students, Batches, Attendance, Fees)
/// - Synchronized horizontal swipe navigation preserving page state and avoiding gesture conflicts
/// - Responsive NavigationRail for Tablet and Desktop
/// - Standard NavigationDrawer with clickable gradient Institute Header, Title Case groups, and Theme switch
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
  PageController? _pageController;
  bool _isProgrammaticPageChange = false;
  bool _pointerHorizontalLock = false;
  int _activeHorizontalChildren = 0;

  bool get _isHorizontalSwipeLocked =>
      _pointerHorizontalLock || _activeHorizontalChildren > 0;

  @override
  void didUpdateWidget(covariant AppShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialIndex != widget.initialIndex &&
        _selectedNavIndex != widget.initialIndex) {
      setState(() {
        _selectedNavIndex = widget.initialIndex;
      });
      if (_selectedNavIndex < 5) {
        _jumpOrRecreatePageController(_selectedNavIndex);
      }
    }
  }

  @override
  void initState() {
    super.initState();
    _pageController = PageController(
      initialPage: _selectedNavIndex < 5 ? _selectedNavIndex : 0,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _triggerDailyAutoSync();
    });
  }

  @override
  void dispose() {
    _pageController?.dispose();
    super.dispose();
  }

  void _jumpOrRecreatePageController(int page) {
    if (_pageController != null && _pageController!.hasClients) {
      _pageController!.jumpToPage(page);
    } else {
      _pageController?.dispose();
      _pageController = PageController(initialPage: page);
    }
  }

  Future<void> _triggerDailyAutoSync() async {
    final instituteId = widget.state.instituteId;
    if (instituteId.isEmpty) return;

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

  void _syncRouterToIndex(int index) {
    try {
      GoRouter.maybeOf(context)?.go(AppRoutes.indexToRoute(index));
    } catch (_) {}
  }

  void _navigateToIndex(int index) {
    final wasInBottomTabs = _selectedNavIndex < 5;
    setState(() {
      _selectedNavIndex = index;
      _pointerHorizontalLock = false;
      _activeHorizontalChildren = 0;
    });

    if (index < 5) {
      if (wasInBottomTabs &&
          _pageController != null &&
          _pageController!.hasClients) {
        _isProgrammaticPageChange = true;
        _pageController!
            .animateToPage(
              index,
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
            )
            .whenComplete(() {
              _isProgrammaticPageChange = false;
            });
      } else {
        _jumpOrRecreatePageController(index);
      }
    }

    _syncRouterToIndex(index);
  }

  void _openProfilePage() {
    final router = GoRouter.maybeOf(context);
    if (router != null) {
      router.push(AppRoutes.profile);
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const ProfilePage()),
    );
  }

  Widget _buildAnimatedBodyContent() {
    if (_selectedNavIndex < 5) {
      return NotificationListener<HorizontalScrollLockNotification>(
        onNotification: (notification) {
          if (_pointerHorizontalLock != notification.locked && mounted) {
            setState(() => _pointerHorizontalLock = notification.locked);
          }
          return true;
        },
        child: NotificationListener<ScrollNotification>(
          onNotification: (notification) {
            if (notification.depth > 0 &&
                notification.metrics.axis == Axis.horizontal) {
              if (notification is ScrollStartNotification) {
                final nextCount = _activeHorizontalChildren + 1;
                final changedLock = _activeHorizontalChildren == 0;
                _activeHorizontalChildren = nextCount;
                if (changedLock && mounted) {
                  setState(() {});
                }
              } else if (notification is ScrollEndNotification) {
                final nextCount = math.max(0, _activeHorizontalChildren - 1);
                final changedLock = nextCount == 0 && _activeHorizontalChildren > 0;
                _activeHorizontalChildren = nextCount;
                if (changedLock && mounted) {
                  setState(() {});
                }
              }
            }
            return false;
          },
          child: PageView.builder(
            controller: _pageController,
            itemCount: 5,
            physics: _isHorizontalSwipeLocked
                ? const NeverScrollableScrollPhysics()
                : const PageScrollPhysics(),
            onPageChanged: (page) {
              if (_isProgrammaticPageChange) return;
              if (_selectedNavIndex != page) {
                setState(() => _selectedNavIndex = page);
                _syncRouterToIndex(page);
              }
            },
            itemBuilder: (context, index) {
              return _KeepAlivePage(
                key: ValueKey<String>('bottom_nav_page_$index'),
                child: buildScreenContent(index, _navigateToIndex),
              );
            },
          ),
        ),
      );
    }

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

    // Mobile Layout with Floating Rounded Material 3 NavigationBar
    return Scaffold(
      key: _scaffoldKey,
      backgroundColor: isDark ? AppColors.darkBg : AppColors.lightBg,
      drawer: _buildNavigationDrawer(context, state, isDark),
      appBar: _buildAppBar(context, screenTitle, state, isDark),
      body: _buildAnimatedBodyContent(),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
          child: Material(
            elevation: isDark ? 8 : 6,
            shadowColor:
                Colors.black.withValues(alpha: isDark ? 0.55 : 0.14),
            color: surfaceColor,
            surfaceTintColor: Colors.transparent,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(24),
              side: BorderSide(color: borderColor),
            ),
            clipBehavior: Clip.antiAlias,
            child: NavigationBar(
              height: 68,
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
                  selectedIcon:
                      Icon(Icons.event_available, color: AppColors.accent),
                  label: 'Attendance',
                ),
                NavigationDestination(
                  icon: Icon(Icons.account_balance_wallet_outlined),
                  selectedIcon: Icon(Icons.account_balance_wallet,
                      color: AppColors.accent),
                  label: 'Fees',
                ),
              ],
            ),
          ),
        ),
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
                color: isDark
                    ? AppColors.darkTextSecondary
                    : AppColors.lightTextSecondary,
              ),
            ),
        ],
      ),
      actions: [
        if (_selectedNavIndex == 10)
          Padding(
            padding: const EdgeInsets.only(right: 4),
            child: TextButton.icon(
              onPressed: () => showEditInstituteProfileDialog(context, state),
              icon: const Icon(Icons.edit_outlined, size: 18),
              label: const Text('Edit'),
            ),
          ),
        IconButton(
          icon: Icon(
            state.isDarkMode
                ? Icons.light_mode_outlined
                : Icons.dark_mode_outlined,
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
    final textPrimary =
        isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary;
    final borderColor = isDark ? AppColors.darkBorder : AppColors.lightBorder;
    final selectedIconColor = isDark ? Colors.white : AppColors.accent;
    final unselectedIconColor =
        isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary;
    final groupTitleStyle = TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w700,
      color: isDark ? const Color(0xFF93C5FD) : AppColors.accent,
    );

    final instituteName = state.instituteName.isNotEmpty
        ? state.instituteName
        : 'RyuBreed Academia';
    final initialLetter = instituteName.trim().isNotEmpty
        ? instituteName.trim()[0].toUpperCase()
        : 'R';

    User? currentUser;
    try {
      if (Firebase.apps.isNotEmpty) {
        currentUser = FirebaseAuth.instance.currentUser;
      }
    } catch (_) {}
    final isMockUser = state.instituteId.startsWith('mock-');
    final isEmailVerified =
        currentUser == null || currentUser.emailVerified || isMockUser;
    final displayEmail = state.instituteEmail.isNotEmpty
        ? state.instituteEmail
        : (currentUser?.email ?? 'academia@ryubreed.com');

    return NavigationDrawer(
      backgroundColor: isDark ? AppColors.darkSurface : AppColors.lightBg,
      indicatorColor: isDark ? const Color(0xFF1E3A8A) : AppColors.accentLight,
      selectedIndex: _selectedNavIndex >= 5 ? (_selectedNavIndex - 5) : null,
      onDestinationSelected: (index) {
        Navigator.pop(context); // Close drawer
        _navigateToIndex(index + 5);
      },
      children: [
        // Clickable Blue-Purple Gradient Institute Header -> Profile Page
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 12),
          child: Semantics(
            button: true,
            label: 'Open Institute Profile for $instituteName',
            child: Material(
              color: Colors.transparent,
              borderRadius: BorderRadius.circular(16),
              child: InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: () {
                  Navigator.pop(context);
                  _openProfilePage();
                },
                child: Ink(
                  decoration: AppTheme.primaryGradientDecoration(
                    borderRadius: 16,
                  ),
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.2),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.35),
                          ),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          initialLetter,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              instituteName,
                              style: const TextStyle(
                                fontSize: 15.5,
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 3),
                            Row(
                              children: [
                                if (isEmailVerified) ...[
                                  const Icon(
                                    Icons.verified_rounded,
                                    size: 13,
                                    color: Colors.white,
                                  ),
                                  const SizedBox(width: 4),
                                ],
                                Flexible(
                                  child: Text(
                                    displayEmail,
                                    style: TextStyle(
                                      fontSize: 12,
                                      color:
                                          Colors.white.withValues(alpha: 0.9),
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      Icon(
                        Icons.chevron_right_rounded,
                        color: Colors.white.withValues(alpha: 0.85),
                        size: 20,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),

        // Academics group
        Padding(
          padding: const EdgeInsets.fromLTRB(28, 12, 16, 6),
          child: Text('Academics', style: groupTitleStyle),
        ),
        NavigationDrawerDestination(
          icon: Icon(Icons.school_outlined, color: unselectedIconColor),
          selectedIcon: Icon(Icons.school, color: selectedIconColor),
          label: const Text('Academics'),
        ),
        NavigationDrawerDestination(
          icon: Icon(Icons.campaign_outlined, color: unselectedIconColor),
          selectedIcon: Icon(Icons.campaign, color: selectedIconColor),
          label: const Text('Notices'),
        ),
        NavigationDrawerDestination(
          icon: Icon(Icons.bar_chart_outlined, color: unselectedIconColor),
          selectedIcon: Icon(Icons.bar_chart, color: selectedIconColor),
          label: const Text('Reports'),
        ),

        const Divider(indent: 16, endIndent: 16, height: 18),

        // Operations group
        Padding(
          padding: const EdgeInsets.fromLTRB(28, 6, 16, 6),
          child: Text('Operations', style: groupTitleStyle),
        ),
        NavigationDrawerDestination(
          icon: Icon(Icons.badge_outlined, color: unselectedIconColor),
          selectedIcon: Icon(Icons.badge, color: selectedIconColor),
          label: const Text('Staff'),
        ),
        NavigationDrawerDestination(
          icon: Icon(Icons.calendar_month_outlined, color: unselectedIconColor),
          selectedIcon: Icon(Icons.calendar_month, color: selectedIconColor),
          label: const Text('Scheduling'),
        ),

        const Divider(indent: 16, endIndent: 16, height: 18),

        // Preferences group
        Padding(
          padding: const EdgeInsets.fromLTRB(28, 6, 16, 6),
          child: Text('Preferences', style: groupTitleStyle),
        ),
        NavigationDrawerDestination(
          icon: Icon(Icons.settings_outlined, color: unselectedIconColor),
          selectedIcon: Icon(Icons.settings, color: selectedIconColor),
          label: const Text('Settings'),
        ),

        // Bordered Theme switch with Light/Dark icons and Theme title
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            decoration: BoxDecoration(
              color: isDark
                  ? AppColors.darkSurfaceElevated
                  : AppColors.lightSurface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: borderColor, width: 1.2),
            ),
            child: Row(
              children: [
                Icon(
                  state.isDarkMode
                      ? Icons.dark_mode_outlined
                      : Icons.light_mode_outlined,
                  size: 20,
                  color: AppColors.accent,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Theme',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: textPrimary,
                    ),
                  ),
                ),
                Icon(
                  Icons.light_mode_outlined,
                  size: 16,
                  color: !state.isDarkMode
                      ? AppColors.accent
                      : unselectedIconColor,
                ),
                const SizedBox(width: 4),
                Switch.adaptive(
                  value: state.isDarkMode,
                  onChanged: (_) => state.toggleTheme(),
                ),
                const SizedBox(width: 4),
                Icon(
                  Icons.dark_mode_outlined,
                  size: 16,
                  color:
                      state.isDarkMode ? AppColors.accent : unselectedIconColor,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildBodyContent() {
    return buildScreenContent(_selectedNavIndex, _navigateToIndex);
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

/// Preserves scroll position and state for visited bottom-navigation pages inside [PageView].
class _KeepAlivePage extends StatefulWidget {
  final Widget child;

  const _KeepAlivePage({super.key, required this.child});

  @override
  State<_KeepAlivePage> createState() => _KeepAlivePageState();
}

class _KeepAlivePageState extends State<_KeepAlivePage>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}
