import 'package:flutter/material.dart';

/// Primary bottom navigation bar destinations (5 core tabs).
enum AppBottomDestination {
  home,
  students,
  batches,
  attendance,
  fees,
}

/// Navigation drawer destinations (6 secondary modules).
enum AppDrawerDestination {
  academics,
  notices,
  reports,
  staff,
  scheduling,
  settings,
}

/// Destination configuration metadata for UI rendering.
class DestinationConfig {
  final String label;
  final IconData icon;
  final IconData selectedIcon;

  const DestinationConfig({
    required this.label,
    required this.icon,
    IconData? selectedIcon,
  }) : selectedIcon = selectedIcon ?? icon;
}

class AppDestinations {
  static const Map<AppBottomDestination, DestinationConfig> bottomDestinations = {
    AppBottomDestination.home: DestinationConfig(
      label: 'Home',
      icon: Icons.home_outlined,
      selectedIcon: Icons.home,
    ),
    AppBottomDestination.students: DestinationConfig(
      label: 'Students',
      icon: Icons.people_outline,
      selectedIcon: Icons.people,
    ),
    AppBottomDestination.batches: DestinationConfig(
      label: 'Batches',
      icon: Icons.menu_book_outlined,
      selectedIcon: Icons.menu_book,
    ),
    AppBottomDestination.attendance: DestinationConfig(
      label: 'Attendance',
      icon: Icons.event_available_outlined,
      selectedIcon: Icons.event_available,
    ),
    AppBottomDestination.fees: DestinationConfig(
      label: 'Fees',
      icon: Icons.account_balance_wallet_outlined,
      selectedIcon: Icons.account_balance_wallet,
    ),
  };

  static const Map<AppDrawerDestination, DestinationConfig> drawerDestinations = {
    AppDrawerDestination.academics: DestinationConfig(
      label: 'Academics',
      icon: Icons.school_outlined,
    ),
    AppDrawerDestination.notices: DestinationConfig(
      label: 'Notices',
      icon: Icons.campaign_outlined,
    ),
    AppDrawerDestination.reports: DestinationConfig(
      label: 'Reports',
      icon: Icons.bar_chart_outlined,
    ),
    AppDrawerDestination.staff: DestinationConfig(
      label: 'Staff',
      icon: Icons.badge_outlined,
    ),
    AppDrawerDestination.scheduling: DestinationConfig(
      label: 'Scheduling',
      icon: Icons.calendar_month_outlined,
    ),
    AppDrawerDestination.settings: DestinationConfig(
      label: 'Settings',
      icon: Icons.settings_outlined,
    ),
  };
}
