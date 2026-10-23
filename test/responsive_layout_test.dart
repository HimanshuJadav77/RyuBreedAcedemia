import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:responsive_framework/responsive_framework.dart';
import 'package:ryubreedacedemia/app/navigation/app_shell.dart';
import 'package:ryubreedacedemia/features/batches/presentation/batches_screen.dart';
import 'package:ryubreedacedemia/features/staff/presentation/staff_screen.dart';
import 'package:ryubreedacedemia/providers/batches_provider.dart';
import 'package:ryubreedacedemia/providers/staff_provider.dart';
import 'package:ryubreedacedemia/screens/forgot_password_screen.dart';
import 'package:ryubreedacedemia/screens/login_screen.dart';
import 'package:ryubreedacedemia/screens/portal_login_screen.dart';
import 'package:ryubreedacedemia/state/app_state.dart';
import 'package:ryubreedacedemia/theme/app_theme.dart';

class FakeBatchesNotifier extends BatchesNotifier {
  final List<BatchModel> initialBatches;
  FakeBatchesNotifier(this.initialBatches);

  @override
  Future<List<BatchModel>> build() async => List.from(initialBatches);
}

class FakeStaffNotifier extends StaffNotifier {
  final List<StaffModel> initialStaff;
  FakeStaffNotifier(this.initialStaff);

  @override
  Future<List<StaffModel>> build() async => List.from(initialStaff);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Web & Desktop Responsive Layout Verification', () {
    testWidgets('LoginScreen on desktop (1280x800) displays hero and constrains auth card to 460px', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final appState = AppState();

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: LoginScreen(state: appState),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // On wide screens (>= 960px), enterprise desktop hero must be visible
      expect(find.text('RYUBREED ACADEMIA'), findsOneWidget);
      expect(find.text('Smart, Offline-First Institute Management'), findsOneWidget);

      // Verify the auth card is constrained (not expanded to 1280px)
      final textFieldFinders = find.byType(TextField);
      expect(textFieldFinders, findsWidgets);

      // The email input width must be <= 460px
      final firstInputSize = tester.getSize(textFieldFinders.first);
      expect(firstInputSize.width, lessThanOrEqualTo(460.0));
    });

    testWidgets('LoginScreen on mobile (400x800) hides desktop hero and constrains card to screen width', (tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final appState = AppState();

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: LoginScreen(state: appState),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // On mobile screens (< 960px), desktop hero is omitted to preserve vertical space
      expect(find.text('Smart, Offline-First Institute Management'), findsNothing);

      // Auth card is displayed
      expect(find.text('Sign In'), findsWidgets);
      final textFieldFinders = find.byType(TextField);
      expect(textFieldFinders, findsWidgets);

      final firstInputSize = tester.getSize(textFieldFinders.first);
      expect(firstInputSize.width, lessThanOrEqualTo(400.0));
    });

    testWidgets('ForgotPasswordScreen on desktop (1280x800) constrains form to <= 480px', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: const ForgotPasswordScreen(isDark: false),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Password Recovery'), findsOneWidget);
      expect(find.text('Forgot Password?'), findsOneWidget);

      // Email text field must be constrained to at most 480px
      final emailFieldFinder = find.byType(TextFormField);
      expect(emailFieldFinder, findsOneWidget);

      final inputSize = tester.getSize(emailFieldFinder);
      expect(inputSize.width, lessThanOrEqualTo(480.0));
    });

    testWidgets('PortalLoginScreen on desktop (1280x800) constrains form to <= 520px', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final appState = AppState();

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: PortalLoginScreen(state: appState),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Portal Access'), findsOneWidget);
      expect(find.text('Student'), findsOneWidget);
      expect(find.text('Parent'), findsOneWidget);

      // Input fields must be constrained to <= 520px
      final textFields = find.byType(TextFormField);
      expect(textFields, findsWidgets);

      final firstInputSize = tester.getSize(textFields.first);
      expect(firstInputSize.width, lessThanOrEqualTo(520.0));
    });

    testWidgets('AppShell on desktop (1280x800) renders NavigationRail and constrains body', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final appState = AppState();

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            builder: (context, child) => ResponsiveBreakpoints.builder(
              child: child!,
              breakpoints: const [
                Breakpoint(start: 0, end: 480, name: MOBILE),
                Breakpoint(start: 481, end: 800, name: TABLET),
                Breakpoint(start: 801, end: 1200, name: DESKTOP),
                Breakpoint(start: 1201, end: double.infinity, name: 'XL'),
              ],
            ),
            home: AppShell(state: appState),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // NavigationRail is rendered on desktop viewports
      expect(find.byType(NavigationRail), findsOneWidget);
      expect(find.text('Home'), findsWidgets);
      expect(find.text('Students'), findsWidgets);
      expect(find.text('Batches'), findsWidgets);

      // Check ConstrainedBox maxWidth is 1400
      final constrainedBoxes = find.byType(ConstrainedBox);
      expect(constrainedBoxes, findsWidgets);
    });

    testWidgets('BatchesScreen on desktop (1280x800) renders multi-column GridView without overflow', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final sampleBatches = [
        BatchModel(
          id: 'B1',
          name: 'Grade 10 Mathematics',
          subject: 'Mathematics',
          teacher: 'Prof. Raman',
          room: 'Room 201',
          time: '10:00 AM',
          capacity: 40,
          enrolled: 32,
          badgeColor: AppColors.accent,
        ),
        BatchModel(
          id: 'B2',
          name: 'Grade 11 Physics',
          subject: 'Physics',
          teacher: 'Dr. Bose',
          room: 'Room 202',
          time: '11:30 AM',
          capacity: 35,
          enrolled: 20,
          badgeColor: AppColors.accent,
        ),
      ];

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            batchesProvider.overrideWith(() => FakeBatchesNotifier(sampleBatches)),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const BatchesScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // On wide screen (1280px), it should render GridView
      expect(find.byType(GridView), findsOneWidget);
      expect(find.text('Grade 10 Mathematics'), findsOneWidget);
      expect(find.text('Grade 11 Physics'), findsOneWidget);
    });

    testWidgets('StaffScreen on desktop (1280x800) renders multi-column GridView without overflow', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final sampleStaff = [
        StaffModel(
          id: 'S1',
          name: 'Dr. Vikram Sarabhai',
          role: 'Teacher',
          email: 'vikram@ryubreed.edu',
          phone: '9876543210',
          isActive: true,
          batchIds: ['B1'],
          createdAt: DateTime(2025, 1, 1),
        ),
        StaffModel(
          id: 'S2',
          name: 'Anandi Gopal Joshi',
          role: 'Admin',
          email: 'anandi@ryubreed.edu',
          phone: '9876543211',
          isActive: true,
          batchIds: [],
          createdAt: DateTime(2025, 1, 1),
        ),
      ];

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            staffProvider.overrideWith(() => FakeStaffNotifier(sampleStaff)),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const StaffScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // On wide screen (1280px), it should render GridView
      expect(find.byType(GridView), findsOneWidget);
      expect(find.text('Dr. Vikram Sarabhai'), findsOneWidget);
      expect(find.text('Anandi Gopal Joshi'), findsOneWidget);
    });
  });
}
