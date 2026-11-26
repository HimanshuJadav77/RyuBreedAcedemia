import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ryubreedacedemia/core/ui/gradient_button.dart';
import 'package:ryubreedacedemia/features/profile/presentation/profile_page.dart';
import 'package:ryubreedacedemia/features/settings/presentation/settings_screen.dart';
import 'package:ryubreedacedemia/features/subscription/presentation/subscription_page.dart';
import 'package:ryubreedacedemia/providers/batches_provider.dart';
import 'package:ryubreedacedemia/providers/students_provider.dart';
import 'package:ryubreedacedemia/providers/app_state_provider.dart';
import 'package:ryubreedacedemia/state/app_state.dart';
import 'package:ryubreedacedemia/theme/app_theme.dart';

class FakeBatchesNotifier extends BatchesNotifier {
  final List<BatchModel> initialBatches;
  FakeBatchesNotifier([this.initialBatches = const []]);

  @override
  Future<List<BatchModel>> build() async => initialBatches;
}

class FakeStudentsNotifier extends StudentsNotifier {
  final List<StudentModel> initialStudents;
  FakeStudentsNotifier([this.initialStudents = const []]);

  @override
  Future<List<StudentModel>> build() async => initialStudents;
}

void main() {
  final sampleBatches = [
    BatchModel(
      id: 'b1',
      name: 'Class 10 Science',
      subject: 'Physics',
      teacher: 'Dr. Vikram',
      time: '10:00 AM',
      room: 'Room 101',
      capacity: 30,
      enrolled: 15,
      badgeColor: AppColors.accent,
    ),
  ];

  final sampleStudents = [
    StudentModel(
      id: 's1',
      studentId: 'STD-101',
      name: 'Aarav Patel',
      rollNo: '101',
      batch: 'Class 10 Science',
      phone: '9876543210',
      parentName: 'Sanjay Patel',
      parentPhone: '9876543211',
      attendancePct: 95.0,
      feeDue: 0.0,
      feePaid: 15000.0,
      status: 'active',
      admissionDate: DateTime(2025, 1, 1),
      avatarUrl: '',
      recentRank: '1',
    ),
  ];

  Widget buildTestWidget({AppState? appState}) {
    final state = appState ?? AppState();
    return ProviderScope(
      overrides: [
        appStateProvider.overrideWith((ref) => state),
        batchesProvider.overrideWith(() => FakeBatchesNotifier(sampleBatches)),
        studentsProvider.overrideWith(() => FakeStudentsNotifier(sampleStudents)),
      ],
      child: MaterialApp(
        theme: AppTheme.lightTheme,
        home: const SettingsScreen(),
      ),
    );
  }

  testWidgets('SettingsScreen renders AppBar Edit button, institute summary, and links to ProfilePage', (tester) async {
    final state = AppState();
    state.loginInstitute(
      id: 'inst_123',
      name: 'Apex Academy',
      email: 'contact@apex.edu',
    );

    await tester.pumpWidget(buildTestWidget(appState: state));
    await tester.pumpAndSettle();

    expect(find.text('Edit'), findsOneWidget);
    expect(find.text('Apex Academy'), findsOneWidget);
    expect(find.text('contact@apex.edu'), findsOneWidget);
    expect(find.text('1 Batches'), findsOneWidget);
    expect(find.text('1 Students'), findsOneWidget);

    await tester.tap(find.text('Apex Academy'));
    await tester.pumpAndSettle();
    expect(find.byType(ProfilePage), findsOneWidget);
  });

  testWidgets('SettingsScreen renders Subscription card with Title Case plan name and Manage button only', (tester) async {
    final state = AppState();
    state.setPlan(PlanTier.free);

    await tester.pumpWidget(buildTestWidget(appState: state));
    await tester.pumpAndSettle();

    expect(find.text('Subscription'), findsOneWidget);
    expect(find.text('Local Only'), findsOneWidget);
    expect(find.text('Manage'), findsOneWidget);

    // Ensure quotas, pricing, history, or renewal details are not shown in Settings Subscription container
    expect(find.text('₹0/month'), findsNothing);
    expect(find.textContaining('Valid until'), findsNothing);
    expect(find.textContaining('Unlimited'), findsNothing);

    await tester.tap(find.text('Manage'));
    await tester.pumpAndSettle();
    expect(find.byType(SubscriptionPage), findsOneWidget);
  });

  testWidgets('SettingsScreen excludes gradient buttons and renders Appearance Theme toggle', (tester) async {
    final state = AppState();
    await tester.pumpWidget(buildTestWidget(appState: state));
    await tester.pumpAndSettle();

    // Manage and Backup & Sync share OutlinedButton styling with Restore, Export, Import
    expect(find.byType(AppGradientButton), findsNothing);
    expect(find.widgetWithText(OutlinedButton, 'Manage'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Appearance'), 200);
    expect(find.text('Appearance'), findsOneWidget);
    expect(find.text('Theme'), findsOneWidget);
    expect(find.text('Light mode enabled'), findsOneWidget);

    expect(state.isDarkMode, isFalse);
    await tester.tap(find.bySemanticsLabel('Toggle Light or Dark Theme'));
    await tester.pumpAndSettle();
    expect(state.isDarkMode, isTrue);

    await tester.scrollUntilVisible(find.text('Backup & Sync'), 200);
    expect(
      find.widgetWithText(OutlinedButton, 'Backup & Sync'),
      findsOneWidget,
    );
  });

  testWidgets('SettingsScreen renders four separated Data & Backup cards with exact labels', (tester) async {
    await tester.pumpWidget(buildTestWidget());
    await tester.pumpAndSettle();

    expect(find.text('Data & Backup'), findsOneWidget);

    expect(find.text('Cloud Sync'), findsOneWidget);
    expect(find.text('Save Local Data to Cloud'), findsOneWidget);
    expect(find.text('Backup & Sync'), findsOneWidget);

    await tester.scrollUntilVisible(find.text('Restore Data From File'), 200);

    expect(find.text('Restore Data'), findsOneWidget);
    expect(find.text('Download Data From Cloud'), findsOneWidget);
    expect(find.text('Restore'), findsOneWidget);

    expect(find.text('Export Backup File'), findsOneWidget);
    expect(find.text('Export JSON File for Backup'), findsOneWidget);
    expect(find.text('Export'), findsOneWidget);

    expect(find.text('Restore Data From File'), findsOneWidget);
    expect(
      find.text('Import Data from JSON File or Paste JSON to Restore Data'),
      findsOneWidget,
    );
    expect(find.text('Import'), findsOneWidget);
  });

  testWidgets('SettingsScreen displays Sign Out only in Account section without Email Verification tile', (tester) async {
    await tester.pumpWidget(buildTestWidget());
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(find.text('RyuBreed Academia v1.0.0'), 200);

    expect(find.text('Account'), findsOneWidget);
    expect(find.text('Sign Out'), findsOneWidget);
    expect(find.text('Email Verification'), findsNothing);
    expect(find.text('RyuBreed Academia v1.0.0'), findsOneWidget);

    await tester.tap(find.text('Sign Out'));
    await tester.pumpAndSettle();
    expect(find.text('Sign Out?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
  });
}
