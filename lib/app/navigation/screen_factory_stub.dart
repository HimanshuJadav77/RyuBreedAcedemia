import 'package:flutter/material.dart';
import '../../core/subscription/subscription_feature_guard.dart';
import '../../core/subscription/subscription_model.dart';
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

/// Native & Test Screen Factory: Wraps each route destination with dynamic
/// screen-level entitlement enforcement (`full`, `read_only`, `locked`).
Widget buildScreenContent(int index, void Function(int) onNavigateTab) {
  switch (index) {
    case 0:
      return SubscriptionFeatureGuard.screen(
        screen: AppScreenKey.dashboard,
        child: DashboardScreen(onNavigateTab: onNavigateTab),
      );
    case 1:
      return const SubscriptionFeatureGuard.screen(
        screen: AppScreenKey.students,
        child: StudentsScreen(),
      );
    case 2:
      return const SubscriptionFeatureGuard.screen(
        screen: AppScreenKey.batches,
        child: BatchesScreen(),
      );
    case 3:
      return const SubscriptionFeatureGuard.screen(
        screen: AppScreenKey.attendance,
        child: AttendanceScreen(),
      );
    case 4:
      return const SubscriptionFeatureGuard.screen(
        screen: AppScreenKey.fees,
        child: FeesScreen(),
      );
    case 5:
      return const SubscriptionFeatureGuard.screen(
        screen: AppScreenKey.academics,
        child: AcademicsScreen(),
      );
    case 6:
      return const SubscriptionFeatureGuard.screen(
        screen: AppScreenKey.notices,
        child: NoticesScreen(),
      );
    case 7:
      return const SubscriptionFeatureGuard.screen(
        screen: AppScreenKey.reports,
        child: ReportsScreen(),
      );
    case 8:
      return const SubscriptionFeatureGuard.screen(
        screen: AppScreenKey.staff,
        child: StaffScreen(),
      );
    case 9:
      return const SubscriptionFeatureGuard.screen(
        screen: AppScreenKey.scheduling,
        child: SchedulingScreen(),
      );
    case 10:
      return const SubscriptionFeatureGuard.screen(
        screen: AppScreenKey.settings,
        child: SettingsScreen(showAppBar: false),
      );
    default:
      return SubscriptionFeatureGuard.screen(
        screen: AppScreenKey.dashboard,
        child: DashboardScreen(onNavigateTab: onNavigateTab),
      );
  }
}
