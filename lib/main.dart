import 'dart:ui' show PointerDeviceKind;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:responsive_framework/responsive_framework.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'state/app_state.dart';
import 'theme/app_theme.dart';
import 'package:firebase_core/firebase_core.dart';
import 'firebase_options.dart';
import 'providers/app_state_provider.dart';
import 'screens/splash_screen.dart';
import 'screens/login_screen.dart';
import 'app/navigation/app_shell.dart';
import 'database/sqlite_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SQLiteService.ensureFactoryInitialized();

  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);

  // On native platforms (Android, iOS, Desktop), enable native offline persistence.
  // On Web, SQLite WASM is our offline database; avoiding Firestore IndexedDB persistence
  // prevents multi-tab lock freezes and hot-restart stalls.
  if (!kIsWeb) {
    try {
      FirebaseFirestore.instance.settings = const Settings(
        persistenceEnabled: true,
      );
    } catch (e) {
      debugPrint('Firestore config notice: $e');
    }
  }

  runApp(const ProviderScope(child: RyuBreedAcademiaApp()));
}

class SmoothScrollBehavior extends MaterialScrollBehavior {
  const SmoothScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => {
    PointerDeviceKind.touch,
    PointerDeviceKind.mouse,
    PointerDeviceKind.stylus,
    PointerDeviceKind.trackpad,
  };

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) {
    return const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics());
  }
}

class RyuBreedAcademiaApp extends ConsumerStatefulWidget {
  const RyuBreedAcademiaApp({super.key});

  @override
  ConsumerState<RyuBreedAcademiaApp> createState() =>
      _RyuBreedAcademiaAppState();
}

class _RyuBreedAcademiaAppState extends ConsumerState<RyuBreedAcademiaApp> {
  late final AppState appState;

  bool _showSplash = true;

  @override
  void initState() {
    super.initState();
    appState = ref.read(appStateProvider);
    appState.loadToolkitState();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: appState,
      builder: (context, _) {
        return MaterialApp(
          title: 'RyuBreed Academia',
          debugShowCheckedModeBanner: false,
          scrollBehavior: const SmoothScrollBehavior(),
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: appState.themeMode,
          builder: (context, child) => ResponsiveBreakpoints.builder(
            child: child!,
            breakpoints: [
              const Breakpoint(start: 0, end: 480, name: MOBILE),
              const Breakpoint(start: 481, end: 800, name: TABLET),
              const Breakpoint(start: 801, end: 1200, name: DESKTOP),
              const Breakpoint(start: 1201, end: double.infinity, name: 'XL'),
            ],
          ),
          home: _buildHome(),
        );
      },
    );
  }

  Widget _buildHome() {
    if (_showSplash) {
      return SplashScreen(
        state: appState,
        onFinished: () {
          setState(() {
            _showSplash = false;
          });
        },
      );
    }

    if (!appState.isLoggedIn) {
      return LoginScreen(state: appState);
    }

    return AppShell(state: appState);
  }
}
