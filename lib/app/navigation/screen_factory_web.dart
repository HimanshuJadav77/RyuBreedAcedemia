import 'package:flutter/material.dart';
import '../../core/subscription/subscription_feature_guard.dart';
import '../../core/subscription/subscription_model.dart';
import '../../theme/app_theme.dart';
import '../../features/dashboard/presentation/dashboard_screen.dart';
import '../../features/students/presentation/students_screen.dart' deferred as students_screen;
import '../../features/batches/presentation/batches_screen.dart' deferred as batches_screen;
import '../../features/attendance/presentation/attendance_screen.dart' deferred as attendance_screen;
import '../../features/fees/presentation/fees_screen.dart' deferred as fees_screen;
import '../../features/academics/presentation/academics_screen.dart' deferred as academics_screen;
import '../../features/notices/presentation/notices_screen.dart' deferred as notices_screen;
import '../../features/reports/presentation/reports_screen.dart' deferred as reports_screen;
import '../../features/staff/presentation/staff_screen.dart' deferred as staff_screen;
import '../../features/scheduling/presentation/scheduling_screen.dart' deferred as scheduling_screen;
import '../../features/settings/presentation/settings_screen.dart' deferred as settings_screen;

/// Web Screen Factory: Dynamically loads screen modules via deferred imports on-demand
/// and enforces dynamic screen-level entitlements (`full`, `read_only`, `locked`).
Widget buildScreenContent(int index, void Function(int) onNavigateTab) {
  switch (index) {
    case 0:
      return SubscriptionFeatureGuard.screen(
        screen: AppScreenKey.dashboard,
        child: DashboardScreen(onNavigateTab: onNavigateTab),
      );
    case 1:
      return SubscriptionFeatureGuard.screen(
        screen: AppScreenKey.students,
        child: DeferredScreenLoader(
          screenName: 'Students',
          loader: students_screen.loadLibrary,
          builder: () => students_screen.StudentsScreen(),
        ),
      );
    case 2:
      return SubscriptionFeatureGuard.screen(
        screen: AppScreenKey.batches,
        child: DeferredScreenLoader(
          screenName: 'Batches',
          loader: batches_screen.loadLibrary,
          builder: () => batches_screen.BatchesScreen(),
        ),
      );
    case 3:
      return SubscriptionFeatureGuard.screen(
        screen: AppScreenKey.attendance,
        child: DeferredScreenLoader(
          screenName: 'Attendance',
          loader: attendance_screen.loadLibrary,
          builder: () => attendance_screen.AttendanceScreen(),
        ),
      );
    case 4:
      return SubscriptionFeatureGuard.screen(
        screen: AppScreenKey.fees,
        child: DeferredScreenLoader(
          screenName: 'Fees',
          loader: fees_screen.loadLibrary,
          builder: () => fees_screen.FeesScreen(),
        ),
      );
    case 5:
      return SubscriptionFeatureGuard.screen(
        screen: AppScreenKey.academics,
        child: DeferredScreenLoader(
          screenName: 'Academics',
          loader: academics_screen.loadLibrary,
          builder: () => academics_screen.AcademicsScreen(),
        ),
      );
    case 6:
      return SubscriptionFeatureGuard.screen(
        screen: AppScreenKey.notices,
        child: DeferredScreenLoader(
          screenName: 'Notices',
          loader: notices_screen.loadLibrary,
          builder: () => notices_screen.NoticesScreen(),
        ),
      );
    case 7:
      return SubscriptionFeatureGuard.screen(
        screen: AppScreenKey.reports,
        child: DeferredScreenLoader(
          screenName: 'Reports',
          loader: reports_screen.loadLibrary,
          builder: () => reports_screen.ReportsScreen(),
        ),
      );
    case 8:
      return SubscriptionFeatureGuard.screen(
        screen: AppScreenKey.staff,
        child: DeferredScreenLoader(
          screenName: 'Staff',
          loader: staff_screen.loadLibrary,
          builder: () => staff_screen.StaffScreen(),
        ),
      );
    case 9:
      return SubscriptionFeatureGuard.screen(
        screen: AppScreenKey.scheduling,
        child: DeferredScreenLoader(
          screenName: 'Scheduling',
          loader: scheduling_screen.loadLibrary,
          builder: () => scheduling_screen.SchedulingScreen(),
        ),
      );
    case 10:
      return SubscriptionFeatureGuard.screen(
        screen: AppScreenKey.settings,
        child: DeferredScreenLoader(
          screenName: 'Settings',
          loader: settings_screen.loadLibrary,
          builder: () => settings_screen.SettingsScreen(showAppBar: false),
        ),
      );
    default:
      return SubscriptionFeatureGuard.screen(
        screen: AppScreenKey.dashboard,
        child: DashboardScreen(onNavigateTab: onNavigateTab),
      );
  }
}

/// Asynchronously loads and renders a deferred screen bundle with error handling and retry support.
class DeferredScreenLoader extends StatefulWidget {
  final Future<void> Function() loader;
  final Widget Function() builder;
  final String screenName;

  const DeferredScreenLoader({
    super.key,
    required this.loader,
    required this.builder,
    required this.screenName,
  });

  static final Set<String> _loadedModules = <String>{};

  @override
  State<DeferredScreenLoader> createState() => _DeferredScreenLoaderState();
}

class _DeferredScreenLoaderState extends State<DeferredScreenLoader> {
  Future<void>? _loadFuture;

  @override
  void initState() {
    super.initState();
    if (!DeferredScreenLoader._loadedModules.contains(widget.screenName)) {
      _loadFuture = widget.loader().then((_) {
        DeferredScreenLoader._loadedModules.add(widget.screenName);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (DeferredScreenLoader._loadedModules.contains(widget.screenName)) {
      return widget.builder();
    }

    return FutureBuilder<void>(
      future: _loadFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.done) {
          if (snapshot.hasError) {
            final isDark = Theme.of(context).brightness == Brightness.dark;
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24.0),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.cloud_off_outlined, size: 48, color: AppColors.error),
                    const SizedBox(height: 16),
                    Text(
                      'Failed to load ${widget.screenName}',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Network error while loading module chunk. Please check your connection.',
                      style: TextStyle(
                        fontSize: 13,
                        color: isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary,
                      ),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 16),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.accent,
                        foregroundColor: Colors.white,
                      ),
                      onPressed: () {
                        setState(() {
                          _loadFuture = widget.loader().then((_) {
                            DeferredScreenLoader._loadedModules.add(widget.screenName);
                          });
                        });
                      },
                      icon: const Icon(Icons.refresh, size: 18),
                      label: const Text('Retry'),
                    ),
                  ],
                ),
              ),
            );
          }
          return widget.builder();
        }

        final isDark = Theme.of(context).brightness == Brightness.dark;
        return Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(
                width: 32,
                height: 32,
                child: CircularProgressIndicator(
                  strokeWidth: 2.5,
                  valueColor: AlwaysStoppedAnimation<Color>(AppColors.accent),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'Loading ${widget.screenName}...',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

