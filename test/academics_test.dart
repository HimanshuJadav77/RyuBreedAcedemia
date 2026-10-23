import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ryubreedacedemia/state/app_state.dart';
import 'package:ryubreedacedemia/providers/app_providers.dart';
import 'package:ryubreedacedemia/providers/batches_provider.dart';
import 'package:ryubreedacedemia/providers/academics_provider.dart';
import 'package:ryubreedacedemia/features/academics/presentation/academics_screen.dart';
import 'package:ryubreedacedemia/core/ui/empty_view.dart';
import 'package:ryubreedacedemia/theme/app_theme.dart';

class FakeHomeworksNotifier extends HomeworksNotifier {
  final List<HomeworkModel> initialList;
  FakeHomeworksNotifier([this.initialList = const []]);

  @override
  Future<List<HomeworkModel>> build() async => List.from(initialList);

  @override
  Future<void> refresh() async {
    state = AsyncValue.data(List.from(initialList));
  }

  @override
  Future<void> toggleHomeworkStatus(String id) async {
    final current = List<HomeworkModel>.from(state.value ?? []);
    final index = current.indexWhere((h) => h.id == id);
    if (index != -1) {
      final hw = current[index];
      current[index] = HomeworkModel(
        id: hw.id,
        title: hw.title,
        batch: hw.batch,
        subject: hw.subject,
        deadline: hw.deadline,
        submitted: hw.submitted,
        total: hw.total,
        attachments: hw.attachments,
        isCompleted: !hw.isCompleted,
      );
      state = AsyncValue.data(current);
    }
  }

  @override
  Future<void> deleteHomework(String id) async {
    final current = List<HomeworkModel>.from(state.value ?? []);
    current.removeWhere((h) => h.id == id);
    state = AsyncValue.data(current);
  }
}

class FakeTestsNotifier extends TestsNotifier {
  final List<TestModel> initialList;
  FakeTestsNotifier([this.initialList = const []]);

  @override
  Future<List<TestModel>> build() async => List.from(initialList);

  @override
  Future<void> refresh() async {
    state = AsyncValue.data(List.from(initialList));
  }

  @override
  Future<void> deleteTest(String id) async {
    final current = List<TestModel>.from(state.value ?? []);
    current.removeWhere((t) => t.id == id);
    state = AsyncValue.data(current);
  }
}

class FakeStudyMaterialsNotifier extends StudyMaterialsNotifier {
  final List<StudyMaterialModel> initialList;
  FakeStudyMaterialsNotifier([this.initialList = const []]);

  @override
  Future<List<StudyMaterialModel>> build() async => List.from(initialList);

  @override
  Future<void> refresh() async {
    state = AsyncValue.data(List.from(initialList));
  }

  @override
  Future<void> deleteMaterial(String id) async {
    final current = List<StudyMaterialModel>.from(state.value ?? []);
    current.removeWhere((m) => m.id == id);
    state = AsyncValue.data(current);
  }
}

class FakeBatchesNotifier extends BatchesNotifier {
  final List<BatchModel> initialBatches;
  FakeBatchesNotifier([this.initialBatches = const []]);

  @override
  Future<List<BatchModel>> build() async => initialBatches;
}

void main() {
  final sampleBatches = [
    BatchModel(
      id: 'b1',
      name: 'Grade 10 Physics',
      subject: 'Physics',
      time: '04:00 PM',
      room: 'Room 101',
      capacity: 30,
      enrolled: 25,
      teacher: 'Dr. Bose',
      badgeColor: AppColors.accent,
    ),
    BatchModel(
      id: 'b2',
      name: 'Grade 10 Chemistry',
      subject: 'Chemistry',
      time: '05:00 PM',
      room: 'Lab 2',
      capacity: 25,
      enrolled: 20,
      teacher: 'Prof. Roy',
      badgeColor: AppColors.accent,
    ),
  ];

  final sampleHomeworks = [
    HomeworkModel(
      id: 'hw1',
      title: 'Chapter 2 Newton Laws Problem Set',
      batch: 'Grade 10 Physics',
      subject: 'Physics',
      deadline: '2026-10-20',
      submitted: 18,
      total: 25,
      attachments: [],
      isCompleted: false,
    ),
    HomeworkModel(
      id: 'hw2',
      title: 'Periodic Table Trends Worksheet',
      batch: 'Grade 10 Chemistry',
      subject: 'Chemistry',
      deadline: '2026-10-22',
      submitted: 20,
      total: 20,
      attachments: [],
      isCompleted: true,
    ),
  ];

  final sampleTests = [
    TestModel(
      id: 't1',
      title: 'Midterm Mechanics Evaluation',
      subject: 'Physics',
      batch: 'Grade 10 Physics',
      date: '2026-10-25',
      totalMarks: 50,
      avgScore: 38.5,
      topPerformer: 'Aarav Patel',
      status: 'Scheduled',
    ),
  ];

  final sampleMaterials = [
    StudyMaterialModel(
      id: 'm1',
      title: 'Optics Formula Sheet & Diagrams',
      batch: 'Grade 10 Physics',
      subject: 'Physics',
      chapter: 'Unit 3: Wave Optics',
      topic: 'Lenses',
      attachmentPaths: [],
      description: 'Comprehensive formula summary for ray tracing and mirror formula.',
      createdAt: DateTime.now(),
      createdBy: 'Dr. Bose',
    ),
  ];

  Widget buildTestableWidget({
    List<BatchModel> batches = const [],
    List<HomeworkModel> homeworks = const [],
    List<TestModel> tests = const [],
    List<StudyMaterialModel> materials = const [],
  }) {
    return ProviderScope(
      overrides: [
        batchesProvider.overrideWith(() => FakeBatchesNotifier(batches)),
        homeworksProvider.overrideWith(() => FakeHomeworksNotifier(homeworks)),
        testsProvider.overrideWith(() => FakeTestsNotifier(tests)),
        studyMaterialsProvider.overrideWith(() => FakeStudyMaterialsNotifier(materials)),
      ],
      child: const MaterialApp(
        home: AcademicsScreen(),
      ),
    );
  }

  testWidgets('AcademicsScreen renders 3 tabs, filter bar, and create FAB', (tester) async {
    await tester.pumpWidget(buildTestableWidget(
      batches: sampleBatches,
      homeworks: sampleHomeworks,
      tests: sampleTests,
      materials: sampleMaterials,
    ));
    await tester.pumpAndSettle();

    expect(find.text('Homework'), findsOneWidget);
    expect(find.text('Tests'), findsOneWidget);
    expect(find.text('Materials'), findsOneWidget);
    expect(find.text('All Batches'), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);
    expect(find.text('Create'), findsOneWidget);
  });

  testWidgets('Homework tab lists assignments and shows details', (tester) async {
    await tester.pumpWidget(buildTestableWidget(
      batches: sampleBatches,
      homeworks: sampleHomeworks,
      tests: sampleTests,
      materials: sampleMaterials,
    ));
    await tester.pumpAndSettle();

    expect(find.text('Chapter 2 Newton Laws Problem Set'), findsOneWidget);
    expect(find.text('Periodic Table Trends Worksheet'), findsOneWidget);
    expect(find.text('• 18/25 submitted'), findsOneWidget);
  });

  testWidgets('Homework status toggling marks assignment completed', (tester) async {
    await tester.pumpWidget(buildTestableWidget(
      batches: sampleBatches,
      homeworks: sampleHomeworks,
      tests: sampleTests,
      materials: sampleMaterials,
    ));
    await tester.pumpAndSettle();

    // hw1 starts active with check_box_outline_blank
    final blankBoxes = find.byIcon(Icons.check_box_outline_blank);
    expect(blankBoxes, findsOneWidget);

    await tester.tap(blankBoxes);
    await tester.pumpAndSettle();

    // hw1 is now toggled to completed
    expect(find.byIcon(Icons.check_box), findsNWidgets(2));
  });

  testWidgets('Switching to Tests tab displays test records', (tester) async {
    await tester.pumpWidget(buildTestableWidget(
      batches: sampleBatches,
      homeworks: sampleHomeworks,
      tests: sampleTests,
      materials: sampleMaterials,
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Tests'));
    await tester.pumpAndSettle();

    expect(find.text('Midterm Mechanics Evaluation'), findsOneWidget);
    expect(find.text('• Total: 50 Marks'), findsOneWidget);
    expect(find.text('Avg: 38.5/50'), findsOneWidget);
    expect(find.text('Top: Aarav Patel'), findsOneWidget);
  });

  testWidgets('Switching to Materials tab displays study materials', (tester) async {
    await tester.pumpWidget(buildTestableWidget(
      batches: sampleBatches,
      homeworks: sampleHomeworks,
      tests: sampleTests,
      materials: sampleMaterials,
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Materials'));
    await tester.pumpAndSettle();

    expect(find.text('Optics Formula Sheet & Diagrams'), findsOneWidget);
    expect(find.text('• Unit 3: Wave Optics'), findsOneWidget);
    expect(find.text('Comprehensive formula summary for ray tracing and mirror formula.'), findsOneWidget);
  });

  testWidgets('Search query filters items accurately', (tester) async {
    await tester.pumpWidget(buildTestableWidget(
      batches: sampleBatches,
      homeworks: sampleHomeworks,
      tests: sampleTests,
      materials: sampleMaterials,
    ));
    await tester.pumpAndSettle();

    // Type "Periodic" into search
    await tester.enterText(find.byType(TextField), 'Periodic');
    await tester.pumpAndSettle();

    expect(find.text('Periodic Table Trends Worksheet'), findsOneWidget);
    expect(find.text('Chapter 2 Newton Laws Problem Set'), findsNothing);
  });

  testWidgets('Empty state displays clean EmptyView with CTA when no items exist', (tester) async {
    await tester.pumpWidget(buildTestableWidget(
      batches: sampleBatches,
      homeworks: [],
      tests: [],
      materials: [],
    ));
    await tester.pumpAndSettle();

    expect(find.byType(EmptyView), findsOneWidget);
    expect(find.text('No Homework Assignments'), findsOneWidget);
    expect(find.text('Create Assignment'), findsOneWidget);
  });
}
