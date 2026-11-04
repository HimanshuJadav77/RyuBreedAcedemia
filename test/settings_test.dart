import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ryubreedacedemia/state/app_state.dart';
import 'package:ryubreedacedemia/providers/app_providers.dart';
import 'package:ryubreedacedemia/providers/app_state_provider.dart';
import 'package:ryubreedacedemia/providers/batches_provider.dart';
import 'package:ryubreedacedemia/providers/students_provider.dart';
import 'package:ryubreedacedemia/features/settings/presentation/settings_screen.dart';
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

  testWidgets('SettingsScreen renders institute profile and counter summary', (tester) async {
    final state = AppState();
    state.loginInstitute(
      id: 'inst_123',
      name: 'Apex Academy',
      email: 'contact@apex.edu',
    );

    await tester.pumpWidget(buildTestWidget(appState: state));
    await tester.pumpAndSettle();

    expect(find.text('Apex Academy'), findsOneWidget);
    expect(find.text('contact@apex.edu'), findsOneWidget);
    expect(find.textContaining('1 Batches • 1 Students'), findsOneWidget);
  });

  testWidgets('SettingsScreen renders subscription tier and plan upgrade button', (tester) async {
    final state = AppState();
    state.setPlan(PlanTier.free);

    await tester.pumpWidget(buildTestWidget(appState: state));
    await tester.pumpAndSettle();

    expect(find.text('Subscription & License'), findsOneWidget);
    expect(find.text('LOCAL ONLY'), findsOneWidget);
    expect(find.text('₹0/month'), findsOneWidget);
    expect(find.text('Upgrade'), findsOneWidget);
  });

  testWidgets('SettingsScreen renders data synchronization and backup options', (tester) async {
    await tester.pumpWidget(buildTestWidget());
    await tester.pumpAndSettle();

    expect(find.text('Data & Backup'), findsOneWidget);
    expect(find.text('Cloud Synchronization'), findsOneWidget);
    expect(find.text('Sync Now'), findsOneWidget);
    expect(find.text('Export Database Backup'), findsOneWidget);
    expect(find.text('Export JSON'), findsOneWidget);
  });

  testWidgets('SettingsScreen displays sign out option and app version footer', (tester) async {
    await tester.pumpWidget(buildTestWidget());
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(find.text('RyuBreed Academia v1.0.0'), 200);

    expect(find.text('Sign Out'), findsOneWidget);
    expect(find.text('RyuBreed Academia v1.0.0'), findsOneWidget);
  });
}
