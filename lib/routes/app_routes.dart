/// Centralized application route definitions and route mapping.
class AppRoutes {
  static const String splash = '/splash';
  static const String login = '/login';
  static const String portalLogin = '/portal-login';
  static const String portal = '/portal';
  static const String verifyEmail = '/verify-email';
  static const String dashboard = '/';
  static const String students = '/students';
  static const String batches = '/batches';
  static const String attendance = '/attendance';
  static const String fees = '/fees';
  static const String academics = '/academics';
  static const String notices = '/notices';
  static const String reports = '/reports';
  static const String staff = '/staff';
  static const String scheduling = '/scheduling';
  static const String settings = '/settings';
  static const String profile = '/profile';
  static const String subscription = '/subscription';

  /// Maps a named route path to the corresponding [AppShell] navigation index.
  static int routeToIndex(String? route) {
    switch (route) {
      case students:
        return 1;
      case batches:
        return 2;
      case attendance:
        return 3;
      case fees:
        return 4;
      case academics:
        return 5;
      case notices:
        return 6;
      case reports:
        return 7;
      case staff:
        return 8;
      case scheduling:
        return 9;
      case settings:
        return 10;
      case dashboard:
      default:
        return 0;
    }
  }

  /// Maps an [AppShell] navigation index back to its named route path.
  static String indexToRoute(int index) {
    switch (index) {
      case 1:
        return students;
      case 2:
        return batches;
      case 3:
        return attendance;
      case 4:
        return fees;
      case 5:
        return academics;
      case 6:
        return notices;
      case 7:
        return reports;
      case 8:
        return staff;
      case 9:
        return scheduling;
      case 10:
        return settings;
      case 0:
      default:
        return dashboard;
    }
  }
}

