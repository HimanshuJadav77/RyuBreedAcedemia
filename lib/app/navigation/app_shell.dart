import 'dart:async';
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
import '../../core/subscription/subscription_provider.dart';
import '../../core/subscription/subscription_service.dart';
import '../../core/subscription/subscription_model.dart';
import '../../core/subscription/subscription_guard_modal.dart';
import '../../core/config/app_config_provider.dart';
import '../../core/config/app_config_service.dart';
import '../../core/config/app_config_widgets.dart';
import '../../core/ui/app_dialogs.dart';
import '../../database/sqlite_service.dart';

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

class _AppShellState extends ConsumerState<AppShell>
    with WidgetsBindingObserver {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  StreamSubscription<String>? _entitlementSub;
  int _lastResumeSubRefreshMs = 0;
  static String? _lastStartupSyncedInstituteId;
  static const bool _noticesEnabled = false;

  // 0: Home (Dashboard), 1: Students, 2: Batches, 3: Attendance, 4: Fees
  // 5+: Drawer modules (Academics, Notices, Reports, Staff, Scheduling, Settings)
  late int _selectedNavIndex =
      (!_noticesEnabled && widget.initialIndex == 6) ? 0 : widget.initialIndex;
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
      final nextIndex =
          (!_noticesEnabled && widget.initialIndex == 6) ? 0 : widget.initialIndex;
      _selectedNavIndex = nextIndex;
      if (_selectedNavIndex < 5) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            _jumpOrRecreatePageController(_selectedNavIndex);
          }
        });
      }
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _pageController = PageController(
      initialPage: _selectedNavIndex < 5 ? _selectedNavIndex : 0,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _syncInitialSubscriptionWithPopup();
      _triggerDailyAutoSync();
      final instId = widget.state.instituteId;
      if (instId.isNotEmpty && !instId.startsWith('mock-') && Firebase.apps.isNotEmpty) {
        SyncManager().startRealtimeListeners(instId);
      }
      _entitlementSub = SyncManager().onEntitlementChanged.listen((changedInstId) {
        if (!mounted || changedInstId != widget.state.instituteId) return;
        ref
            .read(subscriptionProvider.notifier)
            .loadSubscription(changedInstId, forceRefresh: true)
            .then((_) {
              if (!mounted) return;
              final sub = ref.read(subscriptionProvider);
              widget.state.setPlan(sub.isValid ? sub.plan : PlanTier.free);
              if (sub.isValid && sub.licenseKey != null && sub.licenseKey!.isNotEmpty) {
                widget.state.activateSmartLicense(sub.effectivePlanId, sub.licenseKey!);
              }
            })
            .catchError((_) {});
      });
      ref.read(appConfigProvider.notifier).loadCached(instituteId: instId).then((_) {
        if (mounted) {
          ref.read(appConfigProvider.notifier).refresh(instituteId: instId);
        }
      });
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      final instituteId = widget.state.instituteId;
      if (instituteId.isEmpty || instituteId.startsWith('mock-')) return;
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      if (nowMs - _lastResumeSubRefreshMs < 15000) return;
      _lastResumeSubRefreshMs = nowMs;
      ref
          .read(appConfigProvider.notifier)
          .refresh(instituteId: instituteId)
          .catchError((_) {});
      ref
          .read(notificationsProvider.notifier)
          .refresh()
          .catchError((_) {});
      ref
          .read(subscriptionProvider.notifier)
          .loadSubscription(instituteId, forceRefresh: true)
          .then((_) {
            if (!mounted) return;
            final sub = ref.read(subscriptionProvider);
            widget.state.setPlan(sub.isValid ? sub.plan : PlanTier.free);
            if (sub.isValid &&
                sub.licenseKey != null &&
                sub.licenseKey!.isNotEmpty) {
              widget.state.activateSmartLicense(
                sub.effectivePlanId,
                sub.licenseKey!,
              );
            }
          })
          .catchError((_) {});
    }
  }

  @override
  void dispose() {
    _entitlementSub?.cancel();
    if (widget.state.instituteId.isEmpty) {
      _lastStartupSyncedInstituteId = null;
    }
    WidgetsBinding.instance.removeObserver(this);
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

  Future<void> _syncInitialSubscriptionWithPopup() async {
    final instituteId = widget.state.instituteId;
    if (instituteId.isEmpty ||
        instituteId.startsWith('mock-') ||
        Firebase.apps.isEmpty) {
      return;
    }
    if (_lastStartupSyncedInstituteId == instituteId) return;
    _lastStartupSyncedInstituteId = instituteId;

    // If a valid, non-expired local license cache exists (before its original
    // validUntil expiry), apply it immediately so Home renders without blocking,
    // then refresh silently in the background so admin screen/feature restrictions
    // take effect right away.
    try {
      final cached = await SubscriptionService.instance.loadCachedSubscription(
        instituteId,
      );
      if (!mounted) return;
      if (cached.isValid && !cached.clockTampered) {
        widget.state.setPlan(cached.plan);
        if (cached.licenseKey != null && cached.licenseKey!.isNotEmpty) {
          widget.state.activateSmartLicense(
            cached.effectivePlanId,
            cached.licenseKey!,
          );
        }
        ref.read(subscriptionProvider.notifier).refresh();
        ref
            .read(subscriptionProvider.notifier)
            .loadSubscription(instituteId, forceRefresh: true)
            .then((_) {
              if (!mounted) return;
              final sub = ref.read(subscriptionProvider);
              widget.state.setPlan(sub.isValid ? sub.plan : PlanTier.free);
              if (sub.isValid &&
                  sub.licenseKey != null &&
                  sub.licenseKey!.isNotEmpty) {
                widget.state.activateSmartLicense(
                  sub.effectivePlanId,
                  sub.licenseKey!,
                );
              }
            })
            .catchError((_) {});
        return;
      }
    } catch (_) {}

    bool dialogOpen = false;
    if (mounted) {
      dialogOpen = true;
      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) {
          final isDark = Theme.of(ctx).brightness == Brightness.dark;
          return PopScope(
            canPop: false,
            child: AlertDialog(
              backgroundColor:
                  isDark ? AppColors.darkSurface : AppColors.lightSurfaceElevated,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
              ),
              content: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  children: [
                    const SizedBox(
                      width: 28,
                      height: 28,
                      child: CircularProgressIndicator(
                        strokeWidth: 3,
                        color: AppColors.accent,
                      ),
                    ),
                    const SizedBox(width: 18),
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Loading Subscription & Data',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: isDark
                                  ? AppColors.darkTextPrimary
                                  : AppColors.lightTextPrimary,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Fetching your latest plan from cloud...',
                            style: TextStyle(
                              fontSize: 12.5,
                              color: isDark
                                  ? AppColors.darkTextSecondary
                                  : AppColors.lightTextSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      );
    }

    try {
      await ref
          .read(subscriptionProvider.notifier)
          .loadSubscription(instituteId, forceRefresh: true);
      if (!mounted) return;
      final sub = ref.read(subscriptionProvider);
      widget.state.setPlan(sub.isValid ? sub.plan : PlanTier.free);
      if (sub.isValid &&
          sub.licenseKey != null &&
          sub.licenseKey!.isNotEmpty) {
        widget.state.activateSmartLicense(
          sub.effectivePlanId,
          sub.licenseKey!,
        );
      }
      ref.invalidate(subscriptionPlansProvider);
    } catch (_) {
    } finally {
      if (dialogOpen && mounted) {
        Navigator.of(context, rootNavigator: true).pop();
      }
    }
  }

  Future<void> _triggerDailyAutoSync() async {
    final instituteId = widget.state.instituteId;
    if (instituteId.isEmpty) return;

    try {
      // Only contact Firebase when SQLite actually has unsynced local changes.
      final unsyncedCount = await SQLiteService().getUnsyncedCountAllTables(
        SyncManager.allSyncableTables,
        instituteId: instituteId,
      );
      if (unsyncedCount == 0) return;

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
    } catch (_) {}
  }

  void _syncRouterToIndex(int index) {
    try {
      GoRouter.maybeOf(context)?.go(AppRoutes.indexToRoute(index));
    } catch (_) {}
  }

  AppScreenKey? _screenKeyForNavIndex(int index) {
    switch (index) {
      case 0:
        return AppScreenKey.dashboard;
      case 1:
        return AppScreenKey.students;
      case 2:
        return AppScreenKey.batches;
      case 3:
        return AppScreenKey.attendance;
      case 4:
        return AppScreenKey.fees;
      case 5:
        return AppScreenKey.academics;
      case 6:
        return AppScreenKey.notices;
      case 7:
        return AppScreenKey.reports;
      case 8:
        return AppScreenKey.staff;
      case 9:
        return AppScreenKey.scheduling;
      case 10:
        return AppScreenKey.settings;
      default:
        return null;
    }
  }

  bool _isNavIndexLocked(int index, SubscriptionModel sub) {
    final screenKey = _screenKeyForNavIndex(index);
    if (screenKey == null) return false;
    if (sub.instituteId.isNotEmpty &&
        widget.state.instituteId.isNotEmpty &&
        sub.instituteId != widget.state.instituteId) {
      return false;
    }
    return sub.screenAccess(screenKey) == AccessMode.locked;
  }

  void _navigateToIndex(int index) {
    final targetIndex = (!_noticesEnabled && index == 6) ? 0 : index;
    final sub = ref.read(subscriptionProvider);
    if (_isNavIndexLocked(targetIndex, sub)) {
      final screenKey = _screenKeyForNavIndex(targetIndex);
      if (screenKey != null && mounted) {
        SubscriptionGuardModal.showForScreen(context, screenKey);
      }
      return;
    }
    if (_selectedNavIndex == targetIndex) return;
    index = targetIndex;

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
            final sub = ref.read(subscriptionProvider);
            if (_isNavIndexLocked(page, sub)) {
              final screenKey = _screenKeyForNavIndex(page);
              _jumpOrRecreatePageController(_selectedNavIndex);
              if (screenKey != null && mounted) {
                SubscriptionGuardModal.showForScreen(context, screenKey);
              }
              return;
            }
            if (_selectedNavIndex < 5 && _selectedNavIndex != page) {
              setState(() => _selectedNavIndex = page);
              _syncRouterToIndex(page);
            }
          },
          itemBuilder: (context, index) {
            final sub = ref.watch(subscriptionProvider);
            final child = _isNavIndexLocked(index, sub)
                ? _buildLockedScreenGate(_screenKeyForNavIndex(index)!)
                : buildScreenContent(index, _navigateToIndex);
            return _KeepAlivePage(
              key: ValueKey<String>('bottom_nav_page_$index'),
              child: child,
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
                  child: Column(
                    children: [
                      _TrialStatusBanner(state: state),
                      Expanded(child: _buildGatedBodyContent()),
                    ],
                  ),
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
            child: Column(
              children: [
                _TrialStatusBanner(state: state),
                Expanded(child: _buildGatedBodyContent()),
              ],
            ),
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
        Padding(
          padding: const EdgeInsets.only(right: 8),
          child: Consumer(
            builder: (context, ref, _) {
              final runtimeCfg = ref.watch(appConfigProvider);
              final localNotifications =
                  ref.watch(notificationsProvider).valueOrNull ?? const [];
              final instId = state.instituteId.isNotEmpty ? state.instituteId : null;
              final unreadAnnouncements = runtimeCfg.unreadAnnouncementCount(instId);
              final unreadLocal = localNotifications.where((n) => !n.isRead).length;
              final unreadCount = unreadAnnouncements + unreadLocal;
              return IconButton(
                icon: Badge(
                  isLabelVisible: unreadCount > 0,
                  label: Text(
                    unreadCount > 99 ? '99+' : '$unreadCount',
                    style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700),
                  ),
                  child: const Icon(
                    Icons.notifications_outlined,
                    size: 20,
                    color: AppColors.lightTextSecondary,
                  ),
                ),
                tooltip: 'Notifications',
                onPressed: () => context.go(AppRoutes.notifications),
              );
            },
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

    // Determine which bottom-nav index (0-4) corresponds to the current drawer route
    // Drawer indices 5-10 map to bottom-nav context: 5,6,7,8,9 -> no direct bottom nav, but we highlight related
    int getParentBottomNavIndex(int drawerIndex) {
      switch (drawerIndex) {
        case 5: // Academics
        case 6: // Notices
        case 7: // Reports
          return 0; // Home/Dashboard
        case 8: // Staff
          return 1; // Students
        case 9: // Scheduling
          return 3; // Attendance
        case 10: // Settings
          return 0; // Home/Dashboard
        default:
          return 0;
      }
    }

    return Drawer(
      backgroundColor: isDark ? AppColors.darkSurface : AppColors.lightBg,
      surfaceTintColor: Colors.transparent,
      child: Column(
        children: [
          Expanded(
            child: NavigationDrawer(
              elevation: 0,
              backgroundColor: Colors.transparent,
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
          isLocked: _isNavIndexLocked(5, ref.watch(subscriptionProvider)),
          parentBottomNavIndex: getParentBottomNavIndex(5),
          currentBottomNavIndex: _selectedNavIndex < 5 ? _selectedNavIndex : null,
          onTap: () => selectDrawerTab(5),
        ),
        if (_noticesEnabled)
          _DrawerNavTile(
            label: 'Notices',
            icon: Icons.campaign_outlined,
            selectedIcon: Icons.campaign,
            isSelected: _selectedNavIndex == 6,
            isDark: isDark,
            isLocked: _isNavIndexLocked(6, ref.watch(subscriptionProvider)),
            parentBottomNavIndex: getParentBottomNavIndex(6),
            currentBottomNavIndex: _selectedNavIndex < 5 ? _selectedNavIndex : null,
            onTap: () => selectDrawerTab(6),
          ),
        _DrawerNavTile(
          label: 'Reports',
          icon: Icons.bar_chart_outlined,
          selectedIcon: Icons.bar_chart,
          isSelected: _selectedNavIndex == 7,
          isDark: isDark,
          isLocked: _isNavIndexLocked(7, ref.watch(subscriptionProvider)),
          parentBottomNavIndex: getParentBottomNavIndex(7),
          currentBottomNavIndex: _selectedNavIndex < 5 ? _selectedNavIndex : null,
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
          isLocked: _isNavIndexLocked(8, ref.watch(subscriptionProvider)),
          parentBottomNavIndex: getParentBottomNavIndex(8),
          currentBottomNavIndex: _selectedNavIndex < 5 ? _selectedNavIndex : null,
          onTap: () => selectDrawerTab(8),
        ),
        _DrawerNavTile(
          label: 'Scheduling',
          icon: Icons.calendar_month_outlined,
          selectedIcon: Icons.calendar_month,
          isSelected: _selectedNavIndex == 9,
          isDark: isDark,
          isLocked: _isNavIndexLocked(9, ref.watch(subscriptionProvider)),
          parentBottomNavIndex: getParentBottomNavIndex(9),
          currentBottomNavIndex: _selectedNavIndex < 5 ? _selectedNavIndex : null,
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
          isLocked: _isNavIndexLocked(10, ref.watch(subscriptionProvider)),
          parentBottomNavIndex: getParentBottomNavIndex(10),
          currentBottomNavIndex: _selectedNavIndex < 5 ? _selectedNavIndex : null,
          onTap: () => selectDrawerTab(10),
        ),
        const SizedBox(height: 12),
              ],
            ),
          ),
          SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Divider(height: 1),
                Material(
                  color: Colors.transparent,
                  child: InkWell(
                    onTap: () {
                      Navigator.pop(context);
                      context.push(AppRoutes.about);
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                      child: Row(
                        children: [
                          Container(
                            width: 24,
                            height: 24,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(6),
                              color: Colors.transparent,
                            ),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(6),
                              child: Image.asset(
                                'assets/images/app_logo.png',
                                width: 24,
                                height: 24,
                                fit: BoxFit.contain,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'RyuBreed Academia',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: isDark ? const Color(0xFFE2E8F0) : AppColors.lightTextPrimary,
                                  ),
                                ),
                                Text(
                                  'v${AppConfigService.installedAppVersion}',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: isDark ? const Color(0xFF94A3B8) : AppColors.lightTextSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Icon(
                            Icons.chevron_right_rounded,
                            size: 18,
                            color: isDark ? const Color(0xFF94A3B8) : AppColors.lightTextSecondary,
                          ),
                        ],
                      ),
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

  Widget _buildGatedBodyContent() {
    final runtimeCfg = ref.watch(appConfigProvider);
    final cfg = runtimeCfg.config;
    if (cfg.isUpdateRequired(AppConfigService.installedAppVersion)) {
      return ForceUpdateGateScreen(
        config: cfg,
        installedVersion: AppConfigService.installedAppVersion,
        onOpenAccountOrSubscription: () => context.push(AppRoutes.subscription),
      );
    }
    if (cfg.maintenanceMode && _selectedNavIndex != 10) {
      return MaintenanceGateScreen(
        config: cfg,
        onRetry: () => ref
            .read(appConfigProvider.notifier)
            .refresh(instituteId: widget.state.instituteId, forceRefresh: true),
        onOpenAccountOrSubscription: () => context.push(AppRoutes.subscription),
      );
    }
    return _buildAnimatedBodyContent();
  }

  Widget _buildLockedScreenGate(AppScreenKey screenKey) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textSecondary =
        isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary;
    final sub = ref.watch(subscriptionProvider);
    final ent = sub.effectiveEntitlements[screenKey.name];
    final isAdminRestricted =
        ent != null && (!ent.globallyEnabled || ent.instituteRestricted);
    final adminReason = ent?.restrictionReason?.trim() ?? '';
    final gateMessage = isAdminRestricted
        ? (adminReason.isNotEmpty &&
                adminReason != 'globally_disabled' &&
                adminReason != 'restricted_by_admin'
            ? '${screenKey.label} is currently unavailable ($adminReason).'
            : '${screenKey.label} is currently unavailable. Please try again later or contact support.')
        : 'Access to ${screenKey.label} is currently restricted by your subscription plan.';

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Card(
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(
                color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    isAdminRestricted
                        ? Icons.block_outlined
                        : Icons.lock_outline_rounded,
                    size: 44,
                    color: AppColors.warning,
                  ),
                  const SizedBox(height: 14),
                  Text(
                    isAdminRestricted
                        ? '${screenKey.label} Unavailable'
                        : '${screenKey.label} Restricted',
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    gateMessage,
                    style: TextStyle(fontSize: 13, color: textSecondary),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 18),
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    alignment: WrapAlignment.center,
                    children: [
                      if (_selectedNavIndex != 0 &&
                          !_isNavIndexLocked(0, sub))
                        OutlinedButton(
                          onPressed: () => _navigateToIndex(0),
                          child: const Text('Dashboard'),
                        ),
                      if (!isAdminRestricted)
                        ElevatedButton(
                          onPressed: () =>
                              SubscriptionGuardModal.showForScreen(context, screenKey),
                          child: const Text('Upgrade Plan'),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBodyContent() {
    final sub = ref.watch(subscriptionProvider);
    if (_isNavIndexLocked(_selectedNavIndex, sub)) {
      return _buildLockedScreenGate(_screenKeyForNavIndex(_selectedNavIndex)!);
    }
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
  final int? parentBottomNavIndex; // Related bottom-nav index (0-4) for context highlighting
  final int? currentBottomNavIndex; // Current bottom-nav index (0-4) if applicable
  final bool isLocked;

  const _DrawerNavTile({
    required this.label,
    required this.icon,
    required this.selectedIcon,
    required this.isSelected,
    required this.isDark,
    required this.onTap,
    this.parentBottomNavIndex,
    this.currentBottomNavIndex,
    this.isLocked = false,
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

    // Highlight parent bottom-nav context when this drawer item is active
    final bool isParentContextActive = isSelected &&
        parentBottomNavIndex != null &&
        currentBottomNavIndex != null &&
        parentBottomNavIndex == currentBottomNavIndex;

    final Decoration decoration = isSelected
        ? AppTheme.subtleBlueSelectionDecoration(isDark, borderRadius: 14)
        : (isParentContextActive
            ? BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: isDark ? AppColors.accent : AppColors.accent,
                  width: 1.5,
                ),
                color: isDark
                    ? AppColors.accent.withValues(alpha: 0.08)
                    : AppColors.accent.withValues(alpha: 0.05),
              )
            : BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: Colors.transparent, width: 1.0),
              ));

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
                          color: isSelected
                              ? selectedFg
                              : (isParentContextActive
                                  ? selectedFg
                                  : unselectedIconColor),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Text(
                            label,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: isSelected || isParentContextActive
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                              color: isSelected || isParentContextActive
                                  ? selectedFg
                                  : unselectedLabelColor,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (isLocked)
                          const Padding(
                            padding: EdgeInsets.only(left: 8),
                            child: Icon(
                              Icons.lock_outline_rounded,
                              size: 16,
                              color: AppColors.warning,
                            ),
                          )
                        else if (isParentContextActive)
                          Padding(
                            padding: const EdgeInsets.only(left: 8),
                            child: Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: selectedFg.withValues(alpha: 0.7),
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

/// Dedicated Trial Status Banner Section displayed immediately below the AppBar.
class _TrialStatusBanner extends ConsumerWidget {
  final AppState state;
  const _TrialStatusBanner({required this.state});

  Widget _buildBannerLayout({
    required BuildContext context,
    required Color backgroundColor,
    required Widget leading,
    required Widget trailing,
    Decoration? decoration,
  }) {
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    return Container(
      width: double.infinity,
      decoration: decoration ?? BoxDecoration(color: backgroundColor),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isNarrow = constraints.maxWidth < 460 ||
              (constraints.maxWidth < 600 && textScale > 1.25);
          return Flex(
            direction: isNarrow ? Axis.vertical : Axis.horizontal,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment:
                isNarrow ? CrossAxisAlignment.start : CrossAxisAlignment.center,
            children: [
              if (isNarrow) leading else Flexible(child: leading),
              if (isNarrow)
                const SizedBox(height: 6)
              else
                const SizedBox(width: 12),
              trailing,
            ],
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sub = ref.watch(subscriptionProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textAccent =
        isDark ? const Color(0xFF93C5FD) : const Color(0xFF1E3A8A);
    final textError =
        isDark ? const Color(0xFFFCA5A5) : const Color(0xFF991B1B);

    // Do not show banner for valid paid active non-trial subscriptions
    if (sub.status == 'active' &&
        !sub.isTrial &&
        sub.isValid &&
        !sub.clockTampered) {
      return const SizedBox.shrink();
    }

    // 0. CLOCK TAMPERED STATE
    if (sub.clockTampered) {
      return _buildBannerLayout(
        context: context,
        backgroundColor: AppColors.error.withValues(alpha: 0.12),
        leading: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.schedule_outlined, size: 18, color: textError),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                'Device Clock Error • Enable automatic network time to verify subscription',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: textError,
                ),
              ),
            ),
          ],
        ),
        trailing: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () => GoRouter.of(context).push(AppRoutes.subscription),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            child: Text(
              'Verify Now',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w800,
                color: textError,
                decoration: TextDecoration.underline,
              ),
            ),
          ),
        ),
      );
    }

    // 0b. REVOKED STATE
    if (sub.status == 'revoked') {
      return _buildBannerLayout(
        context: context,
        backgroundColor: AppColors.error.withValues(alpha: 0.12),
        leading: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.block_outlined, size: 18, color: textError),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                'Subscription Revoked • Please renew a plan or contact support',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: textError,
                ),
              ),
            ),
          ],
        ),
        trailing: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () => GoRouter.of(context).push(AppRoutes.subscription),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            child: Text(
              'View Plans',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w800,
                color: textError,
                decoration: TextDecoration.underline,
              ),
            ),
          ),
        ),
      );
    }

    // 1. ACTIVE TRIAL STATE
    if (sub.isTrial && sub.isValid) {
      final days = sub.daysRemaining;
      final timeText =
          days > 0 ? '$days ${days == 1 ? "day" : "days"} remaining' : 'Expires today';

      return _buildBannerLayout(
        context: context,
        backgroundColor: isDark
            ? AppColors.accent.withValues(alpha: 0.20)
            : AppColors.accent.withValues(alpha: 0.12),
        leading: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.timer_outlined, size: 18, color: textAccent),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                '7-Day Free Trial Active • $timeText',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: textAccent,
                ),
              ),
            ),
          ],
        ),
        trailing: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () => GoRouter.of(context).push(AppRoutes.subscription),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            child: Text(
              'Upgrade Plan',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w800,
                color: textAccent,
                decoration: TextDecoration.underline,
              ),
            ),
          ),
        ),
      );
    }

    // 2. UN-ACTIVATED TRIAL STATE (Eligible for trial)
    if (sub.trialEligible && !sub.trialUsed && !sub.isValid) {
      return _buildBannerLayout(
        context: context,
        backgroundColor: Colors.transparent,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: isDark
                ? [
                    AppColors.accent.withValues(alpha: 0.22),
                    AppColors.gradientIndigo.withValues(alpha: 0.16),
                  ]
                : [
                    AppColors.accent.withValues(alpha: 0.12),
                    AppColors.gradientIndigo.withValues(alpha: 0.08),
                  ],
          ),
        ),
        leading: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.auto_awesome, size: 18, color: textAccent),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                'Unlock all features with a 7-Day Free Trial',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: textAccent,
                ),
              ),
            ),
          ],
        ),
        trailing: ElevatedButton(
          onPressed: () async {
            final confirm = await AppDialogs.showConfirm(
              context,
              title: 'Start 7-Day Free Trial',
              message:
                  'Start your 100% free 7-day trial of RyuBreed Academia? No credit card required.',
              confirmLabel: 'Start Trial',
            );
            if (confirm == true) {
              final success = await ref
                  .read(subscriptionProvider.notifier)
                  .startTrial(state.instituteId);
              if (success) {
                final verified = ref.read(subscriptionProvider);
                state.activateSmartLicense(
                  verified.effectivePlanId,
                  verified.licenseKey ?? 'LIC-TRIAL',
                );
              }
              if (context.mounted) {
                if (success) {
                  await AppDialogs.showSuccess(
                    context,
                    'Your 7-day free trial is now active! All premium features are unlocked.',
                    title: 'Trial Activated',
                  );
                } else {
                  await AppDialogs.showError(
                    context,
                    'Failed to activate trial. Please check your network connection and try again.',
                  );
                }
              }
            }
          },
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.accent,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            minimumSize: const Size(44, 34),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
            ),
            elevation: 0,
          ),
          child: const Text(
            'Start Trial',
            style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800),
          ),
        ),
      );
    }

    // 3. EXPIRED TRIAL / EXPIRED SUBSCRIPTION STATE
    // Removed duplicate top banner; SubscriptionPage & SubscriptionGuardModal handle expired state.
    if (sub.status == 'expired' ||
        (sub.isTrial && !sub.isValid) ||
        (sub.trialUsed && !sub.isValid)) {
      return const SizedBox.shrink();
    }

    return const SizedBox.shrink();
  }
}
