import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:responsive_framework/responsive_framework.dart';
import 'package:ryubreedacedemia/app/navigation/app_shell.dart';
import 'package:ryubreedacedemia/app/navigation/floating_bottom_nav_bar.dart';
import 'package:ryubreedacedemia/core/subscription/subscription_model.dart';
import 'package:ryubreedacedemia/core/subscription/subscription_provider.dart';
import 'package:ryubreedacedemia/core/ui/empty_view.dart';
import 'package:ryubreedacedemia/core/ui/error_view.dart';
import 'package:ryubreedacedemia/core/ui/loading_view.dart';
import 'package:ryubreedacedemia/features/dashboard/presentation/dashboard_screen.dart';
import 'package:ryubreedacedemia/features/profile/presentation/profile_page.dart';
import 'package:ryubreedacedemia/features/students/presentation/students_screen.dart';
import 'package:ryubreedacedemia/features/reports/presentation/reports_screen.dart';
import 'package:ryubreedacedemia/providers/app_providers.dart';
import 'package:ryubreedacedemia/providers/batches_provider.dart';
import 'package:ryubreedacedemia/providers/scheduling_provider.dart';
import 'package:ryubreedacedemia/providers/students_provider.dart';
import 'package:ryubreedacedemia/state/app_state.dart';
import 'package:ryubreedacedemia/theme/app_theme.dart';

class _ActiveTestSubscriptionNotifier extends SubscriptionNotifier {
  _ActiveTestSubscriptionNotifier() : super() {
    state = SubscriptionModel(
      instituteId: 'test_inst',
      planId: 'smart199',
      plan: PlanTier.smart199,
      status: 'active',
      validUntil: DateTime.now().toUtc().add(const Duration(days: 30)),
    );
  }
}

class FakeBatchesNotifier extends BatchesNotifier {
  final List<BatchModel> initialBatches;
  FakeBatchesNotifier([this.initialBatches = const []]);

  @override
  Future<List<BatchModel>> build() async {
    return initialBatches;
  }
}

class FakeStudentsNotifier extends StudentsNotifier {
  final List<StudentModel> initialStudents;
  FakeStudentsNotifier([this.initialStudents = const []]);

  @override
  Future<List<StudentModel>> build() async {
    return initialStudents;
  }
}

class FakeTimetableNotifier extends TimetableNotifier {
  final List<TimetableSlotModel> initialSlots;
  FakeTimetableNotifier([this.initialSlots = const []]);

  @override
  Future<List<TimetableSlotModel>> build() async => List.from(initialSlots);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Foundation & Reusable UI States Verification', () {
    testWidgets('LoadingView renders circular indicator and custom message', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: LoadingView(message: 'Syncing institute database...'),
          ),
        ),
      );

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('Syncing institute database...'), findsOneWidget);
    });

    testWidgets('EmptyView renders icon, title, subtitle, and action button', (
      tester,
    ) async {
      bool actionTriggered = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: EmptyView(
              icon: Icons.people_outline,
              title: 'No Students Enrolled',
              subtitle: 'Add students to assign batches and track attendance.',
              actionLabel: 'Add Student',
              onAction: () => actionTriggered = true,
            ),
          ),
        ),
      );

      expect(find.byIcon(Icons.people_outline), findsOneWidget);
      expect(find.text('No Students Enrolled'), findsOneWidget);
      expect(
        find.text('Add students to assign batches and track attendance.'),
        findsOneWidget,
      );
      expect(find.text('Add Student'), findsOneWidget);

      await tester.tap(find.text('Add Student'));
      await tester.pump();
      expect(actionTriggered, isTrue);
    });

    testWidgets('ErrorView renders error state, message, and retry button', (
      tester,
    ) async {
      bool retryTriggered = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ErrorView(
              message: 'Database query timed out.',
              onRetry: () => retryTriggered = true,
            ),
          ),
        ),
      );

      expect(find.text('Something went wrong'), findsOneWidget);
      expect(find.text('Database query timed out.'), findsOneWidget);
      expect(find.text('Try Again'), findsOneWidget);

      await tester.tap(find.text('Try Again'));
      await tester.pump();
      expect(retryTriggered, isTrue);
    });
  });

  group('Material 3 DashboardScreen UI & Data Binding Verification', () {
    testWidgets(
      'Dashboard renders 4 compact metric cards with real data bindings',
      (tester) async {
        int? navigatedTab;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              studentsCountProvider.overrideWith((ref) => 42),
              batchesCountProvider.overrideWith((ref) => 5),
              presentStudentsCountProvider.overrideWith((ref) => 38),
              totalFeePaidProvider.overrideWith((ref) => 45000.0),
              totalFeeDueProvider.overrideWith((ref) => 7500.0),
              batchesProvider.overrideWith(() => FakeBatchesNotifier([])),
            ],
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              home: DashboardScreen(onNavigateTab: (tab) => navigatedTab = tab),
            ),
          ),
        );
        await tester.pump();

        // Header verification (Overview only, description removed)
        expect(find.text('Overview'), findsOneWidget);
        expect(find.text('Operational Overview'), findsNothing);
        expect(
          find.text('Real-time classroom activity and institute statistics'),
          findsNothing,
        );

        // 4 Metric cards
        expect(find.text('Students'), findsOneWidget);
        expect(find.text('42'), findsOneWidget);

        expect(find.text('Batches'), findsOneWidget);
        expect(find.text('5'), findsOneWidget);

        expect(find.text('Attendance'), findsOneWidget);
        expect(find.text('90%'), findsOneWidget); // 38 / 42 = 90%
        expect(find.text('38 Present Today'), findsOneWidget);

        expect(find.text('Fees Collected'), findsOneWidget);
        expect(find.text('₹45000'), findsOneWidget);
        expect(find.text('Due: ₹7500'), findsOneWidget);

        // Tap metric card triggers navigation
        await tester.tap(find.text('Students'));
        await tester.pump();
        expect(navigatedTab, equals(1));
      },
    );

    testWidgets(
      'Dashboard omits Actions section and metric cards trigger navigation',
      (tester) async {
        int? navigatedTab;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              studentsCountProvider.overrideWith((ref) => 10),
              batchesCountProvider.overrideWith((ref) => 2),
              presentStudentsCountProvider.overrideWith((ref) => 8),
              totalFeePaidProvider.overrideWith((ref) => 12000.0),
              totalFeeDueProvider.overrideWith((ref) => 2000.0),
              batchesProvider.overrideWith(() => FakeBatchesNotifier([])),
            ],
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              home: DashboardScreen(onNavigateTab: (tab) => navigatedTab = tab),
            ),
          ),
        );
        await tester.pump();

        expect(find.text('Actions'), findsNothing);
        expect(find.text('Quick Actions'), findsNothing);

        await tester.tap(find.text('Students'));
        await tester.pump();
        expect(navigatedTab, equals(1)); // Students tab
      },
    );

    testWidgets(
      'Dashboard renders scheduled batches correctly when available',
      (tester) async {
        final sampleBatch = BatchModel(
          id: 'b1',
          name: 'Grade 12 Physics',
          subject: 'Physics',
          time: '10:00 AM',
          room: 'Lab 2',
          capacity: 30,
          enrolled: 28,
          teacher: 'Dr. Bose',
          badgeColor: const Color(0xFF2563EB),
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              studentsCountProvider.overrideWith((ref) => 28),
              batchesCountProvider.overrideWith((ref) => 1),
              presentStudentsCountProvider.overrideWith((ref) => 26),
              totalFeePaidProvider.overrideWith((ref) => 35000.0),
              totalFeeDueProvider.overrideWith((ref) => 1200.0),
              batchesProvider.overrideWith(
                () => FakeBatchesNotifier([sampleBatch]),
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              home: const DashboardScreen(),
            ),
          ),
        );
        await tester.pump();

        expect(find.text("Today's Batch Schedule"), findsOneWidget);
        expect(find.text('Grade 12 Physics'), findsOneWidget);
        expect(find.text('Physics • 10:00 AM • Lab 2'), findsOneWidget);
        expect(find.text('28/30'), findsOneWidget);
      },
    );

    testWidgets(
      'Dashboard renders fee metrics and empty schedule card',
      (tester) async {
        tester.view.physicalSize = const Size(400, 1000);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              studentsCountProvider.overrideWith((ref) => 0),
              batchesCountProvider.overrideWith((ref) => 0),
              presentStudentsCountProvider.overrideWith((ref) => 0),
              totalFeePaidProvider.overrideWith((ref) => 0.0),
              totalFeeDueProvider.overrideWith((ref) => 3000.0),
              batchesProvider.overrideWith(() => FakeBatchesNotifier([])),
            ],
            child: MaterialApp(
              theme: AppTheme.darkTheme,
              home: const DashboardScreen(),
            ),
          ),
        );
        await tester.pump();

        expect(find.text("Today's Batch Schedule"), findsOneWidget);
        expect(find.text('No Batches Scheduled'), findsOneWidget);
        expect(find.text('Fees Collected'), findsOneWidget);
        expect(find.text('Due: ₹3000'), findsOneWidget);
      },
    );

    testWidgets(
      "Today's Schedule lists today's slots chronologically with class details",
      (tester) async {
        tester.view.physicalSize = const Size(420, 2200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        final today = const [
          'Monday',
          'Tuesday',
          'Wednesday',
          'Thursday',
          'Friday',
          'Saturday',
          'Sunday',
        ][DateTime.now().weekday - 1];
        final otherDay = today == 'Monday' ? 'Tuesday' : 'Monday';

        final slots = [
          TimetableSlotModel(
            id: 'late',
            batchId: 'b2',
            batchName: 'Grade 11',
            dayOfWeek: today,
            startTime: '02:00 PM',
            endTime: '03:00 PM',
            subject: 'Late Maths',
            teacherName: 'Ms. Rao',
            room: 'Room 5',
          ),
          TimetableSlotModel(
            id: 'morning',
            batchId: 'b1',
            batchName: 'Grade 12',
            dayOfWeek: today,
            startTime: '09:00 AM',
            endTime: '10:00 AM',
            subject: 'Morning Physics',
            teacherName: 'Dr. Bose',
            room: 'Lab 2',
          ),
          TimetableSlotModel(
            id: 'other-day',
            batchId: 'b3',
            batchName: 'Grade 10',
            dayOfWeek: otherDay,
            startTime: '11:00 AM',
            endTime: '12:00 PM',
            subject: 'Not Today',
            teacherName: 'Mr. Sen',
            room: 'Room 9',
          ),
        ];

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              studentsCountProvider.overrideWith((ref) => 20),
              batchesCountProvider.overrideWith((ref) => 2),
              presentStudentsCountProvider.overrideWith((ref) => 18),
              totalFeePaidProvider.overrideWith((ref) => 5000.0),
              totalFeeDueProvider.overrideWith((ref) => 1000.0),
              batchesProvider.overrideWith(() => FakeBatchesNotifier([])),
              timetableProvider.overrideWith(
                () => FakeTimetableNotifier(slots),
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              home: const DashboardScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text("Today's Schedule"), findsOneWidget);
        expect(find.text('Morning Physics'), findsOneWidget);
        expect(find.text('Late Maths'), findsOneWidget);
        expect(find.text('Grade 12 • Dr. Bose • Lab 2'), findsOneWidget);
        expect(find.text('Grade 11 • Ms. Rao • Room 5'), findsOneWidget);
        expect(find.text('09:00 AM'), findsOneWidget);
        expect(find.text('10:00 AM'), findsOneWidget);
        expect(find.text('Not Today'), findsNothing);

        // Chronological order: 09:00 AM slot appears above the 02:00 PM slot.
        final morningY = tester.getTopLeft(find.text('Morning Physics')).dy;
        final lateY = tester.getTopLeft(find.text('Late Maths')).dy;
        expect(morningY, lessThan(lateY));
      },
    );

    testWidgets(
      "Today's Schedule shows a clean empty state when nothing is scheduled today",
      (tester) async {
        tester.view.physicalSize = const Size(420, 2200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        final today = const [
          'Monday',
          'Tuesday',
          'Wednesday',
          'Thursday',
          'Friday',
          'Saturday',
          'Sunday',
        ][DateTime.now().weekday - 1];
        final otherDay = today == 'Monday' ? 'Tuesday' : 'Monday';

        final slots = [
          TimetableSlotModel(
            id: 'other-day',
            batchId: 'b3',
            batchName: 'Grade 10',
            dayOfWeek: otherDay,
            startTime: '11:00 AM',
            endTime: '12:00 PM',
            subject: 'Not Today',
            teacherName: 'Mr. Sen',
            room: 'Room 9',
          ),
        ];

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              studentsCountProvider.overrideWith((ref) => 0),
              batchesCountProvider.overrideWith((ref) => 0),
              presentStudentsCountProvider.overrideWith((ref) => 0),
              totalFeePaidProvider.overrideWith((ref) => 0.0),
              totalFeeDueProvider.overrideWith((ref) => 0.0),
              batchesProvider.overrideWith(() => FakeBatchesNotifier([])),
              timetableProvider.overrideWith(
                () => FakeTimetableNotifier(slots),
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.darkTheme,
              home: const DashboardScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text("Today's Schedule"), findsOneWidget);
        expect(find.text('No classes scheduled today'), findsOneWidget);
        expect(find.text('Your timetable is clear for $today.'), findsOneWidget);
        expect(find.text('Not Today'), findsNothing);
      },
    );
  });

  group('Material 3 Navigation Shell (AppShell) Verification', () {
    testWidgets(
      'AppShell renders FloatingBottomNavBar with 5 core single-line tabs and no AppBar theme toggle',
      (tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        final appState = AppState();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              studentsCountProvider.overrideWith((ref) => 20),
              batchesCountProvider.overrideWith((ref) => 3),
              presentStudentsCountProvider.overrideWith((ref) => 18),
              totalFeePaidProvider.overrideWith((ref) => 25000.0),
              totalFeeDueProvider.overrideWith((ref) => 5000.0),
              studentsProvider.overrideWith(() => FakeStudentsNotifier([])),
              batchesProvider.overrideWith(() => FakeBatchesNotifier([])),
            ],
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              builder: (context, child) => ResponsiveBreakpoints.builder(
                child: child!,
                breakpoints: [
                  const Breakpoint(start: 0, end: 480, name: MOBILE),
                  const Breakpoint(start: 481, end: 800, name: TABLET),
                  const Breakpoint(
                    start: 801,
                    end: double.infinity,
                    name: DESKTOP,
                  ),
                ],
              ),
              home: AppShell(state: appState),
            ),
          ),
        );
        await tester.pump();

        // AppBar must NOT have any theme toggle button
        final appBarFinder = find.byType(AppBar);
        expect(
          find.descendant(
            of: appBarFinder,
            matching: find.byIcon(Icons.light_mode_outlined),
          ),
          findsNothing,
        );
        expect(
          find.descendant(
            of: appBarFinder,
            matching: find.byIcon(Icons.dark_mode_outlined),
          ),
          findsNothing,
        );

        // FloatingBottomNavBar with 5 single-line items
        final navBarFinder = find.byType(FloatingBottomNavBar);
        expect(navBarFinder, findsOneWidget);
        for (final label in [
          'Home',
          'Students',
          'Batches',
          'Attendance',
          'Fees',
        ]) {
          final labelFinder = find.descendant(
            of: navBarFinder,
            matching: find.text(label),
          );
          expect(labelFinder, findsOneWidget);
          expect(tester.widget<Text>(labelFinder).maxLines, equals(1));
          expect(tester.widget<Text>(labelFinder).softWrap, isFalse);
        }

        // Verify switching tab to Students works cleanly via tap & settles PageView
        await tester.tap(
          find.descendant(of: navBarFinder, matching: find.text('Students')),
        );
        await tester.pumpAndSettle();

        expect(find.byType(StudentsScreen), findsOneWidget);
        expect(
          tester.widget<FloatingBottomNavBar>(navBarFinder).selectedIndex,
          equals(1),
        );

        // Verify horizontal swipe back to Home synchronizes FloatingBottomNavBar selection
        await tester.fling(find.byType(PageView), const Offset(400, 0), 1000.0);
        await tester.pumpAndSettle();

        expect(find.byType(DashboardScreen), findsOneWidget);
        expect(
          tester.widget<FloatingBottomNavBar>(navBarFinder).selectedIndex,
          equals(0),
        );
      },
    );

    testWidgets(
      'AppShell NavigationDrawer has gradient header -> ProfilePage, Title Case groups, subtle selected highlight, and no Theme toggle',
      (tester) async {
        tester.view.physicalSize = const Size(400, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        final appState = AppState();
        appState.loginInstitute(
          id: 'inst_drawer',
          name: 'Zenith Academy',
          email: 'zenith@edu.org',
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              studentsCountProvider.overrideWith((ref) => 15),
              batchesCountProvider.overrideWith((ref) => 2),
              presentStudentsCountProvider.overrideWith((ref) => 14),
              totalFeePaidProvider.overrideWith((ref) => 18000.0),
              totalFeeDueProvider.overrideWith((ref) => 2000.0),
              studentsProvider.overrideWith(() => FakeStudentsNotifier([])),
              batchesProvider.overrideWith(() => FakeBatchesNotifier([])),
              screenEntitlementProvider(
                AppScreenKey.reports,
              ).overrideWithValue(AccessMode.full),
              subscriptionProvider.overrideWith(
                (ref) => _ActiveTestSubscriptionNotifier(),
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              builder: (context, child) => ResponsiveBreakpoints.builder(
                child: child!,
                breakpoints: [
                  const Breakpoint(start: 0, end: 480, name: MOBILE),
                  const Breakpoint(start: 481, end: 800, name: TABLET),
                  const Breakpoint(
                    start: 801,
                    end: double.infinity,
                    name: DESKTOP,
                  ),
                ],
              ),
              home: AppShell(state: appState),
            ),
          ),
        );
        await tester.pump();

        // Open drawer via menu button
        await tester.tap(find.byIcon(Icons.menu));
        await tester.pumpAndSettle();

        final drawerFinder = find.byType(NavigationDrawer);
        expect(drawerFinder, findsOneWidget);
        expect(find.text('ACADEMIC MODULES'), findsNothing);
        expect(find.text('Operations'), findsOneWidget);
        expect(find.text('Preferences'), findsOneWidget);

        // Theme control must NOT be in NavigationDrawer (moved to Settings)
        expect(
          find.descendant(of: drawerFinder, matching: find.text('Theme')),
          findsNothing,
        );
        expect(
          find.descendant(of: drawerFinder, matching: find.byType(Switch)),
          findsNothing,
        );

        // First letter avatar 'Z', institute name & email in drawer
        expect(find.text('Z'), findsOneWidget);
        expect(find.text('Zenith Academy'), findsWidgets);
        expect(find.text('zenith@edu.org'), findsOneWidget);

        // Select 'Reports'
        await tester.tap(find.text('Reports'));
        await tester.pumpAndSettle();
        expect(find.byType(ReportsScreen), findsOneWidget);
        // Bottom nav clears selection highlight when a drawer module is active
        expect(
          tester
              .widget<FloatingBottomNavBar>(find.byType(FloatingBottomNavBar))
              .selectedIndex,
          isNull,
        );

        // Re-open drawer -> verify Reports shows selected state & tap header -> ProfilePage
        await tester.tap(find.byIcon(Icons.menu));
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<Semantics>(
                find
                    .ancestor(
                      of: find.text('Reports'),
                      matching: find.byWidgetPredicate(
                        (w) => w is Semantics && w.properties.selected == true,
                      ),
                    )
                    .first,
              )
              .properties
              .selected,
          isTrue,
        );
        await tester.tap(find.text('zenith@edu.org'));
        await tester.pumpAndSettle();
        expect(find.byType(ProfilePage), findsOneWidget);
      },
    );

    testWidgets(
      'AppShell preserves bottom navigation tab state and synchronizes FloatingBottomNavBar across clicks and swipes',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        final appState = AppState();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              studentsCountProvider.overrideWith((ref) => 12),
              batchesCountProvider.overrideWith((ref) => 3),
              presentStudentsCountProvider.overrideWith((ref) => 10),
              totalFeePaidProvider.overrideWith((ref) => 15000.0),
              totalFeeDueProvider.overrideWith((ref) => 3000.0),
              studentsProvider.overrideWith(() => FakeStudentsNotifier([])),
              batchesProvider.overrideWith(() => FakeBatchesNotifier([])),
              screenEntitlementProvider(
                AppScreenKey.reports,
              ).overrideWithValue(AccessMode.full),
              subscriptionProvider.overrideWith(
                (ref) => _ActiveTestSubscriptionNotifier(),
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              builder: (context, child) => ResponsiveBreakpoints.builder(
                child: child!,
                breakpoints: [
                  const Breakpoint(start: 0, end: 480, name: MOBILE),
                  const Breakpoint(start: 481, end: 800, name: TABLET),
                  const Breakpoint(
                    start: 801,
                    end: double.infinity,
                    name: DESKTOP,
                  ),
                ],
              ),
              home: AppShell(state: appState),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final navBarFinder = find.byType(FloatingBottomNavBar);

        // Switch to Students tab and enter a search query to verify state preservation
        await tester.tap(
          find.descendant(of: navBarFinder, matching: find.text('Students')),
        );
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField).first, 'Aarav');
        await tester.pump();

        // Navigate to a Drawer screen (Reports)
        await tester.tap(find.byIcon(Icons.menu));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Reports'));
        await tester.pumpAndSettle();
        expect(find.byType(ReportsScreen), findsOneWidget);

        // Return to Students via FloatingBottomNavBar -> search query preserved
        await tester.tap(
          find.descendant(of: navBarFinder, matching: find.text('Students')),
        );
        await tester.pumpAndSettle();
        expect(find.byType(StudentsScreen), findsOneWidget);
        expect(find.text('Aarav'), findsOneWidget);
      },
    );

    testWidgets('AppShell renders NavigationRail on Desktop breakpoint', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final appState = AppState();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            studentsCountProvider.overrideWith((ref) => 50),
            batchesCountProvider.overrideWith((ref) => 6),
            presentStudentsCountProvider.overrideWith((ref) => 48),
            totalFeePaidProvider.overrideWith((ref) => 60000.0),
            totalFeeDueProvider.overrideWith((ref) => 10000.0),
            studentsProvider.overrideWith(() => FakeStudentsNotifier([])),
            batchesProvider.overrideWith(() => FakeBatchesNotifier([])),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            builder: (context, child) => ResponsiveBreakpoints.builder(
              child: child!,
              breakpoints: [
                const Breakpoint(start: 0, end: 480, name: MOBILE),
                const Breakpoint(start: 481, end: 800, name: TABLET),
                const Breakpoint(
                  start: 801,
                  end: double.infinity,
                  name: DESKTOP,
                ),
              ],
            ),
            home: AppShell(state: appState),
          ),
        ),
      );
      await tester.pump();

      // NavigationRail is rendered for Desktop
      expect(find.byType(NavigationRail), findsOneWidget);
      expect(find.byType(FloatingBottomNavBar), findsNothing);
    });
  });
}
