import 'package:flutter/material.dart';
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

/// Native & Test Screen Factory: Returns eagerly loaded screen widgets synchronously.
Widget buildScreenContent(int index, void Function(int) onNavigateTab) {
  switch (index) {
    case 0:
      return DashboardScreen(onNavigateTab: onNavigateTab);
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
      return const SettingsScreen(showAppBar: false);
    default:
      return DashboardScreen(onNavigateTab: onNavigateTab);
  }
}

