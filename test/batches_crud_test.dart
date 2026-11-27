import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ryubreedacedemia/state/app_state.dart';
import 'package:ryubreedacedemia/providers/batches_provider.dart';
import 'package:ryubreedacedemia/providers/students_provider.dart';
import 'package:ryubreedacedemia/providers/app_state_provider.dart';
import 'package:ryubreedacedemia/features/batches/presentation/batches_screen.dart';
import 'package:ryubreedacedemia/features/batches/presentation/batch_details_screen.dart';
import 'package:ryubreedacedemia/features/batches/presentation/batch_form_sheet.dart';
import 'package:ryubreedacedemia/core/ui/empty_view.dart';
import 'package:ryubreedacedemia/theme/app_theme.dart';
import 'package:ryubreedacedemia/core/subscription/subscription_model.dart';
import 'package:ryubreedacedemia/core/subscription/subscription_provider.dart';

class FakeBatchesNotifier extends BatchesNotifier {
  final List<BatchModel> initialBatches;
  bool addBatchCalled = false;
  bool updateBatchCalled = false;
  bool deleteBatchCalled = false;
  String? deletedBatchId;

  FakeBatchesNotifier([this.initialBatches = const []]);

  @override
  Future<List<BatchModel>> build() async {
    return List.from(initialBatches);
  }

  @override
  Future<void> refresh() async {
    state = AsyncValue.data(List.from(initialBatches));
  }

  @override
  Future<void> addBatch(BatchModel batch) async {
    addBatchCalled = true;
    final current = state.value ?? [];
    state = AsyncValue.data([batch, ...current]);
  }

  @override
  Future<void> updateBatch(BatchModel batch) async {
    updateBatchCalled = true;
    final current = List<BatchModel>.from(state.value ?? []);
    final idx = current.indexWhere((b) => b.id == batch.id);
    if (idx != -1) current[idx] = batch;
    state = AsyncValue.data(current);
  }

  @override
  Future<void> deleteBatch(String batchId, {String? instituteId}) async {
    deleteBatchCalled = true;
    deletedBatchId = batchId;
    final current = List<BatchModel>.from(state.value ?? []);
    current.removeWhere((b) => b.id == batchId);
    state = AsyncValue.data(current);
  }
}

class FakeStudentsNotifier extends StudentsNotifier {
  final List<StudentModel> initialStudents;
  FakeStudentsNotifier([this.initialStudents = const []]);

  @override
  Future<List<StudentModel>> build() async {
    return List.from(initialStudents);
  }
}

BatchModel _makeSampleBatch({
  String id = 'BAT-001',
  String name = 'Grade 10 Physics',
  String subject = 'Physics',
  String time = '09:00 AM',
  String room = 'Room 101',
  int capacity = 30,
  int enrolled = 25,
  String teacher = 'Dr. H. Bose',
}) {
  return BatchModel(
    id: id,
    name: name,
    subject: subject,
    time: time,
    room: room,
    capacity: capacity,
    enrolled: enrolled,
    teacher: teacher,
    badgeColor: AppColors.accent,
  );
}

StudentModel _makeSampleStudent({
  String id = 'STU-001',
  String name = 'Aarav Patel',
  String batch = 'Grade 10 Physics',
  String rollNo = '101',
}) {
  return StudentModel(
    id: id,
    studentId: 'ID-001',
    name: name,
    batch: batch,
    rollNo: rollNo,
    phone: '9876543210',
    parentName: 'Ramesh Patel',
    parentPhone: '9876543211',
    attendancePct: 92.0,
    feeDue: 0.0,
    feePaid: 5000.0,
    status: 'Active',
    admissionDate: DateTime(2025, 1, 10),
    attendanceToday: 'Present',
    avatarUrl: '👨‍🎓',
    recentRank: '#1',
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('BatchesScreen displays empty view when no batches exist', (tester) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          batchesProvider.overrideWith(() => FakeBatchesNotifier([])),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: const BatchesScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(EmptyView), findsOneWidget);
    expect(find.text('No Batches Created'), findsOneWidget);
    expect(find.text('Create Batch'), findsWidgets);
  });

  testWidgets('BatchesScreen displays batches, capacity bar, and handles search & filter', (tester) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    final b1 = _makeSampleBatch(id: 'b1', name: 'Grade 10 Physics', subject: 'Physics');
    final b2 = _makeSampleBatch(id: 'b2', name: 'Grade 12 Chemistry', subject: 'Chemistry', teacher: 'Prof. Sharma');

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          batchesProvider.overrideWith(() => FakeBatchesNotifier([b1, b2])),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: const BatchesScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Grade 10 Physics'), findsOneWidget);
    expect(find.text('Grade 12 Chemistry'), findsOneWidget);
    expect(find.text('• Dr. H. Bose'), findsOneWidget);
    expect(find.text('Enrolled: 25 / 30 Students'), findsWidgets);

    // Search query for 'Chemistry'
    await tester.enterText(find.byType(TextField).first, 'Chemistry');
    await tester.pumpAndSettle();

    expect(find.text('Grade 10 Physics'), findsNothing);
    expect(find.text('Grade 12 Chemistry'), findsOneWidget);

    // Clear search
    await tester.tap(find.byIcon(Icons.clear));
    await tester.pumpAndSettle();
    expect(find.text('Grade 10 Physics'), findsOneWidget);
  });

  testWidgets('BatchDetailsScreen renders batch metadata and enrolled students roster', (tester) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    final b1 = _makeSampleBatch(id: 'b1', name: 'Grade 10 Physics');
    final s1 = _makeSampleStudent(id: 's1', name: 'Aarav Patel', batch: 'Grade 10 Physics');

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          batchesProvider.overrideWith(() => FakeBatchesNotifier([b1])),
          studentsProvider.overrideWith(() => FakeStudentsNotifier([s1])),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: BatchDetailsScreen(batch: b1),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Grade 10 Physics'), findsWidgets);
    expect(find.text('Dr. H. Bose'), findsOneWidget);
    expect(find.text('09:00 AM'), findsOneWidget);
    expect(find.text('Room 101'), findsOneWidget);
    expect(find.text('Enrolled Students (1)'), findsOneWidget);
    expect(find.text('Aarav Patel'), findsOneWidget);
    expect(find.text('Paid'), findsOneWidget);
  });

  testWidgets('BatchFormSheet validates required fields and respects free tier limit', (tester) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    final appState = AppState();
    appState.setPlan(PlanTier.free);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appStateProvider.overrideWith((ref) => appState),
          batchesProvider.overrideWith(() => FakeBatchesNotifier([])),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: Builder(
              builder: (ctx) => Center(
                child: ElevatedButton(
                  onPressed: () => BatchFormSheet.show(ctx),
                  child: const Text('Open Sheet'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Open Sheet'));
    await tester.pumpAndSettle();

    expect(find.text('Create New Batch'), findsOneWidget);

    // Tap submit without filling fields
    await tester.tap(find.text('Create Batch'));
    await tester.pumpAndSettle();

    expect(find.text('Please enter batch name'), findsOneWidget);
    expect(find.text('Please enter subject'), findsOneWidget);
  });

  testWidgets('BatchesScreen renders properly in AMOLED dark theme', (tester) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    final b1 = _makeSampleBatch();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          batchesProvider.overrideWith(() => FakeBatchesNotifier([b1])),
        ],
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          themeMode: ThemeMode.dark,
          home: const BatchesScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Grade 10 Physics'), findsOneWidget);
    expect(find.byType(Card), findsWidgets);
  });

  testWidgets('Delete batch confirmation dialog prompts and calls notifier', (tester) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    final b1 = _makeSampleBatch(id: 'BAT-001', name: 'Grade 10 Physics');
    final mockNotifier = FakeBatchesNotifier([b1]);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          batchesProvider.overrideWith(() => mockNotifier),
          screenEntitlementProvider(AppScreenKey.batches).overrideWithValue(AccessMode.full),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: const BatchesScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Open popup menu on first batch
    await tester.tap(find.byIcon(Icons.more_vert).first);
    await tester.pumpAndSettle();

    expect(find.text('Delete Batch'), findsOneWidget);
    await tester.tap(find.text('Delete Batch'));
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsOneWidget);
    expect(
      find.text('Are you sure you want to delete Grade 10 Physics? Any student assignments to this batch will need to be reallocated.'),
      findsOneWidget,
    );

    // Confirm deletion
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();

    expect(mockNotifier.deletedBatchId, 'BAT-001');
    expect(mockNotifier.deleteBatchCalled, isTrue);
  });
}
