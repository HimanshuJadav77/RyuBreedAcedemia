import 'dart:math' as math;
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:responsive_framework/responsive_framework.dart';
import '../../core/ui/gradient_button.dart';
import '../../core/ui/swipe_conflict_blocker.dart';
import '../../features/profile/presentation/edit_institute_dialog.dart';
import '../../features/profile/presentation/profile_page.dart';
import '../../state/app_state.dart';
import '../../theme/app_theme.dart';
import 'screen_factory.dart';
import 'floating_bottom_nav_bar.dart';
import '../../providers/app_providers.dart';
import '../../sync/sync_manager.dart';
import '../../routes/app_routes.dart';

/// Clean Material 3 Root Navigation Shell.
/// Features:
/// - Floating frosted-glass Material 3 Bottom Navigation Bar with subtle transparent
///   gradient & transparent outer area so underlying widgets stay visible
/// - Synchronized horizontal swipe & button-tap transitions preserving page state
///   across bottom-navigation tabs while avoiding gesture conflicts
/// - Responsive NavigationRail for Tablet and Desktop
/// - Standard NavigationDrawer with clickable gradient Institute Header, Title Case
///   groups, and subtle translucent blue selected-item indicator matching Bottom Nav
class AppShell extends ConsumerStatefulWidget {
  final AppState state;
  final int initialIndex;

  const AppShell({super.key, required this.state, this.initialIndex = 0});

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
  int _programmaticTransitionToken = 0;
  bool _pointerHorizontalLock = false;
  int _activeHorizontalChildren = 0;

  bool get _isHorizontalSwipeLocked =>
      _pointerHorizontalLock || _activeHorizontalChildren > 0;

  late final _LockablePageScrollPhysics _pagePhysics =
      _LockablePageScrollPhysics(isLocked: () => _isHorizontalSwipeLocked);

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
    if (_selectedNavIndex == index) return;

    final wasInBottomTabs = _selectedNavIndex < 5;
    final currentPage = _pageController?.hasClients == true
        ? (_pageController!.page?.round() ?? _selectedNavIndex)
        : _selectedNavIndex;

    setState(() {
      _selectedNavIndex = index;
      _pointerHorizontalLock = false;
      _activeHorizontalChildren = 0;
    });

    if (index < 5) {
      if (wasInBottomTabs &&
          _pageController != null &&
          _pageController!.hasClients) {
        final distance = (index - currentPage).abs().clamp(1, 4);
        final duration = Duration(milliseconds: 200 + (distance * 45));
        final token = ++_programmaticTransitionToken;
        _isProgrammaticPageChange = true;
        _pageController!
            .animateToPage(
              index,
              duration: duration,
              curve: Curves.easeOutCubic,
            )
            .whenComplete(() {
              if (mounted && _programmaticTransitionToken == token) {
                _isProgrammaticPageChange = false;
              }
            });
      } else {
        _programmaticTransitionToken++;
        _isProgrammaticPageChange = false;
        _jumpOrRecreatePageController(index);
      }
    } else {
      _programmaticTransitionToken++;
      _isProgrammaticPageChange = false;
    }

    _syncRouterToIndex(index);
  }

  void _openProfilePage() {
    final router = GoRouter.maybeOf(context);
    if (router != null) {
      router.push(AppRoutes.profile);
      return;
    }
    Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => const ProfilePage()));
  }

  Widget _buildAnimatedBodyContent() {
    final isBottomTab = _selectedNavIndex < 5;

    final bottomPager = NotificationListener<HorizontalScrollLockNotification>(
      onNotification: (notification) {
        _pointerHorizontalLock = notification.locked;
        return true;
      },
      child: NotificationListener<ScrollNotification>(
        onNotification: (notification) {
          if (notification.depth > 0 &&
              notification.metrics.axis == Axis.horizontal) {
            if (notification is ScrollStartNotification) {
              _activeHorizontalChildren += 1;
            } else if (notification is ScrollEndNotification) {
              _activeHorizontalChildren = math.max(
                0,
                _activeHorizontalChildren - 1,
              );
            }
          }
          return false;
        },
        child: PageView.builder(
          controller: _pageController,
          itemCount: 5,
          physics: _pagePhysics,
          onPageChanged: (page) {
            if (_isProgrammaticPageChange) return;
            if (_selectedNavIndex < 5 && _selectedNavIndex != page) {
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

    // Keep the 5 bottom-nav pages mounted inside Offstage + TickerMode when a
    // drawer screen is active so user scroll positions, search filters, and
    // controller states remain intact without unnecessary rebuilds.
    return Stack(
      fit: StackFit.expand,
      children: [
        Offstage(
          offstage: !isBottomTab,
          child: TickerMode(enabled: isBottomTab, child: bottomPager),
        ),
        if (!isBottomTab)
          Positioned.fill(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 220),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              transitionBuilder: (child, animation) {
                return FadeTransition(opacity: animation, child: child);
              },
              child: KeyedSubtree(
                key: ValueKey<int>(_selectedNavIndex),
                child: _buildBodyContent(),
              ),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isDesktop = ResponsiveBreakpoints.of(
      context,
    ).largerOrEqualTo(DESKTOP);
    final isTablet = ResponsiveBreakpoints.of(context).largerOrEqualTo(TABLET);
    final borderColor = isDark ? AppColors.darkBorder : AppColors.lightBorder;
    final railAccentColor = AppTheme.selectedNavForeground(isDark);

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
                  ? AppColors.accent.withValues(alpha: 0.24)
                  : AppColors.accent.withValues(alpha: 0.14),
              indicatorShape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              selectedIconTheme: IconThemeData(
                color: railAccentColor,
                size: 22,
              ),
              unselectedIconTheme: IconThemeData(
                color: isDark
                    ? const Color(0xFFCBD5E1)
                    : AppColors.lightTextSecondary,
                size: 22,
              ),
              selectedLabelTextStyle: TextStyle(
                color: railAccentColor,
                fontWeight: FontWeight.w700,
                fontSize: 13,
                letterSpacing: 0.2,
              ),
              unselectedLabelTextStyle: TextStyle(
                color: isDark
                    ? const Color(0xFFCBD5E1)
                    : AppColors.lightTextSecondary,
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
            VerticalDivider(thickness: 1, width: 1, color: borderColor),
            Expanded(
              child: Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1400),
                  child: SizedBox.expand(child: _buildAnimatedBodyContent()),
                ),
              ),
            ),
          ],
        ),
      );
    }

    // Mobile Layout with Floating Rounded Transparent Bottom Navigation Bar
    return Scaffold(
      key: _scaffoldKey,
      backgroundColor: isDark ? AppColors.darkBg : AppColors.lightBg,
      extendBody: true,
      drawer: _buildNavigationDrawer(context, state, isDark),
      appBar: _buildAppBar(context, screenTitle, state, isDark),
      body: Builder(
        builder: (bodyContext) {
          final mq = MediaQuery.of(bodyContext);
          final bottomNavOverlay =
              (mq.padding.bottom - mq.viewPadding.bottom).clamp(0.0, 200.0);
          return FloatingNavClearanceScope(
            bottomClearance: bottomNavOverlay,
            child: _buildAnimatedBodyContent(),
          );
        },
      ),
      bottomNavigationBar: FloatingBottomNavBar(
        selectedIndex: _selectedNavIndex < 5 ? _selectedNavIndex : null,
        pageController: _selectedNavIndex < 5 ? _pageController : null,
        onDestinationSelected: _navigateToIndex,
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
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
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
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
        ],
      ),
      actions: [
        if (_selectedNavIndex == 10)
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: TextButton.icon(
              onPressed: () => showEditInstituteProfileDialog(context, state),
              icon: const Icon(Icons.edit_outlined, size: 18),
              label: const Text('Edit'),
            ),
          ),
      ],
    );
  }

  Widget _buildNavigationDrawer(
    BuildContext context,
    AppState state,
    bool isDark,
  ) {
    final groupTitleStyle = TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w700,
      color: isDark ? const Color(0xFF93C5FD) : AppColors.accentHover,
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

    void selectDrawerTab(int navIndex) {
      Navigator.pop(context);
      _navigateToIndex(navIndex);
    }

    return NavigationDrawer(
      backgroundColor: isDark ? AppColors.darkSurface : AppColors.lightBg,
      surfaceTintColor: Colors.transparent,
      children: [
        // Clickable Blue-Purple Gradient Institute Header -> Profile Page
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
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
                                      color: Colors.white.withValues(
                                        alpha: 0.9,
                                      ),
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
        _DrawerNavTile(
          label: 'Academics',
          icon: Icons.school_outlined,
          selectedIcon: Icons.school,
          isSelected: _selectedNavIndex == 5,
          isDark: isDark,
          onTap: () => selectDrawerTab(5),
        ),
        _DrawerNavTile(
          label: 'Notices',
          icon: Icons.campaign_outlined,
          selectedIcon: Icons.campaign,
          isSelected: _selectedNavIndex == 6,
          isDark: isDark,
          onTap: () => selectDrawerTab(6),
        ),
        _DrawerNavTile(
          label: 'Reports',
          icon: Icons.bar_chart_outlined,
          selectedIcon: Icons.bar_chart,
          isSelected: _selectedNavIndex == 7,
          isDark: isDark,
          onTap: () => selectDrawerTab(7),
        ),

        const Divider(indent: 16, endIndent: 16, height: 18),

        // Operations group
        Padding(
          padding: const EdgeInsets.fromLTRB(28, 6, 16, 6),
          child: Text('Operations', style: groupTitleStyle),
        ),
        _DrawerNavTile(
          label: 'Staff',
          icon: Icons.badge_outlined,
          selectedIcon: Icons.badge,
          isSelected: _selectedNavIndex == 8,
          isDark: isDark,
          onTap: () => selectDrawerTab(8),
        ),
        _DrawerNavTile(
          label: 'Scheduling',
          icon: Icons.calendar_month_outlined,
          selectedIcon: Icons.calendar_month,
          isSelected: _selectedNavIndex == 9,
          isDark: isDark,
          onTap: () => selectDrawerTab(9),
        ),

        const Divider(indent: 16, endIndent: 16, height: 18),

        // Preferences group
        Padding(
          padding: const EdgeInsets.fromLTRB(28, 6, 16, 6),
          child: Text('Preferences', style: groupTitleStyle),
        ),
        _DrawerNavTile(
          label: 'Settings',
          icon: Icons.settings_outlined,
          selectedIcon: Icons.settings,
          isSelected: _selectedNavIndex == 10,
          isDark: isDark,
          onTap: () => selectDrawerTab(10),
        ),
        const SizedBox(height: 16),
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

/// Drawer navigation destination styled consistently with [FloatingBottomNavBar]'s
/// subtle transparent blue gradient active state.
class _DrawerNavTile extends StatelessWidget {
  final String label;
  final IconData icon;
  final IconData selectedIcon;
  final bool isSelected;
  final bool isDark;
  final VoidCallback onTap;

  const _DrawerNavTile({
    required this.label,
    required this.icon,
    required this.selectedIcon,
    required this.isSelected,
    required this.isDark,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final selectedFg = AppTheme.selectedNavForeground(isDark);
    final unselectedIconColor = isDark
        ? const Color(0xFFCBD5E1)
        : AppColors.lightTextSecondary;
    final unselectedLabelColor = isDark
        ? const Color(0xFFE2E8F0)
        : AppColors.lightTextSecondary;

    final Decoration decoration = isSelected
        ? AppTheme.subtleBlueSelectionDecoration(isDark, borderRadius: 14)
        : BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: Colors.transparent, width: 1.0),
          );

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
      child: Semantics(
        container: true,
        button: true,
        selected: isSelected,
        child: MergeSemantics(
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            decoration: decoration,
            child: Material(
              color: Colors.transparent,
              borderRadius: BorderRadius.circular(14),
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                splashColor: AppColors.accent.withValues(alpha: 0.12),
                onTap: onTap,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 50),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    child: Row(
                      children: [
                        Icon(
                          isSelected ? selectedIcon : icon,
                          size: 22,
                          color: isSelected ? selectedFg : unselectedIconColor,
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Text(
                            label,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: isSelected
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                              color: isSelected
                                  ? selectedFg
                                  : unselectedLabelColor,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Keeps visited bottom-navigation pages alive inside [PageView].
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

/// Custom [PageScrollPhysics] that checks horizontal conflict state without
/// calling [State.setState] during scroll/layout notifications.
class _LockablePageScrollPhysics extends PageScrollPhysics {
  final bool Function() isLocked;

  const _LockablePageScrollPhysics({required this.isLocked, super.parent});

  @override
  _LockablePageScrollPhysics applyTo(ScrollPhysics? ancestor) {
    return _LockablePageScrollPhysics(
      isLocked: isLocked,
      parent: buildParent(ancestor),
    );
  }

  @override
  bool shouldAcceptUserOffset(ScrollMetrics position) {
    if (isLocked()) return false;
    return super.shouldAcceptUserOffset(position);
  }

  @override
  double applyPhysicsToUserOffset(ScrollMetrics position, double offset) {
    if (isLocked()) return 0.0;
    return super.applyPhysicsToUserOffset(position, offset);
  }
}
