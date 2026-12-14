import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:ryubreedacedemia/features/dashboard/presentation/dashboard_screen.dart';
import 'package:ryubreedacedemia/features/subscription/presentation/subscription_page.dart';
import 'package:ryubreedacedemia/providers/app_providers.dart';
import 'package:ryubreedacedemia/providers/app_state_provider.dart';
import 'package:ryubreedacedemia/providers/batches_provider.dart';
import 'package:ryubreedacedemia/providers/scheduling_provider.dart';
import 'package:ryubreedacedemia/routes/app_routes.dart';
import 'package:ryubreedacedemia/state/app_state.dart';
import 'package:ryubreedacedemia/theme/app_theme.dart';

class _TestAppState extends AppState {
  final bool loggedIn;
  _TestAppState({required this.loggedIn});
  @override
  bool get isLoggedIn => loggedIn;
}

class _TestBatchesNotifier extends BatchesNotifier {
  @override
  Future<List<BatchModel>> build() async => [
        BatchModel(
          id: 'b1',
          name: 'Hidden Batch',
          subject: 'Math',
          time: '09:00 - 10:00',
          startTime: '09:00',
          endTime: '10:00',
          room: '101',
          capacity: 30,
          enrolled: 10,
          teacher: 'Mr. A',
          badgeColor: Colors.blue,
        ),
      ];
}

class _TestTimetableNotifier extends TimetableNotifier {
  @override
  Future<List<TimetableSlotModel>> build() async => const [];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Phase 7: SubscriptionPage back navigation', () {
    testWidgets('1. Pops when pushed onto a previous route', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appStateProvider.overrideWith((ref) => _TestAppState(loggedIn: true)),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: Builder(
              builder: (ctx) => Scaffold(
                body: ElevatedButton(
                  onPressed: () => Navigator.of(ctx).push(
                    MaterialPageRoute(builder: (_) => const SubscriptionPage()),
                  ),
                  child: const Text('Open Sub'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Sub'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byTooltip('Back'), findsOneWidget);
      await tester.tap(find.byTooltip('Back'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Open Sub'), findsOneWidget);
    });

    testWidgets('2. Direct /subscription entry falls back to dashboard when authenticated', (tester) async {
      final router = GoRouter(
        initialLocation: AppRoutes.subscription,
        routes: [
          GoRoute(
            path: AppRoutes.dashboard,
            builder: (_, _) => const Scaffold(body: Text('Dashboard Fallback')),
          ),
          GoRoute(
            path: AppRoutes.login,
            builder: (_, _) => const Scaffold(body: Text('Login Fallback')),
          ),
          GoRoute(
            path: AppRoutes.subscription,
            builder: (_, _) => const SubscriptionPage(),
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appStateProvider.overrideWith((ref) => _TestAppState(loggedIn: true)),
          ],
          child: MaterialApp.router(
            theme: AppTheme.lightTheme,
            routerConfig: router,
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byTooltip('Back'), findsOneWidget);
      await tester.tap(find.byTooltip('Back'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Dashboard Fallback'), findsOneWidget);
    });

    testWidgets('3. System back (PopScope) on direct /subscription falls back to /login when unauthenticated', (tester) async {
      final router = GoRouter(
        initialLocation: AppRoutes.subscription,
        routes: [
          GoRoute(
            path: AppRoutes.dashboard,
            builder: (_, _) => const Scaffold(body: Text('Dashboard Fallback')),
          ),
          GoRoute(
            path: AppRoutes.login,
            builder: (_, _) => const Scaffold(body: Text('Login Fallback')),
          ),
          GoRoute(
            path: AppRoutes.subscription,
            builder: (_, _) => const SubscriptionPage(),
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appStateProvider.overrideWith((ref) => _TestAppState(loggedIn: false)),
          ],
          child: MaterialApp.router(
            theme: AppTheme.lightTheme,
            routerConfig: router,
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Login Fallback'), findsOneWidget);
    });
  });

  group('Phase 7: Dashboard cleanup', () {
    testWidgets('4. Removes Today\'s Batch Schedule while keeping Overview metrics & Today\'s Schedule', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            studentsCountProvider.overrideWithValue(12),
            batchesCountProvider.overrideWithValue(2),
            presentStudentsCountProvider.overrideWithValue(9),
            totalFeePaidProvider.overrideWithValue(15000.0),
            totalFeeDueProvider.overrideWithValue(3000.0),
            batchesProvider.overrideWith(() => _TestBatchesNotifier()),
            timetableProvider.overrideWith(() => _TestTimetableNotifier()),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const DashboardScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text("Today's Batch Schedule"), findsNothing);
      expect(find.text('View All Batches'), findsNothing);
      expect(find.text('No Batches Scheduled'), findsNothing);
      expect(find.text('Hidden Batch'), findsNothing);

      expect(find.text('Overview'), findsOneWidget);
      expect(find.text('Students'), findsOneWidget);
      expect(find.text('Batches'), findsOneWidget);
      expect(find.text("Today's Schedule"), findsOneWidget);
    });
  });
}

