import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ryubreedacedemia/core/subscription/subscription_model.dart';
import 'package:ryubreedacedemia/core/subscription/subscription_provider.dart';
import 'package:ryubreedacedemia/features/academics/presentation/test_form_sheet.dart';
import 'package:ryubreedacedemia/features/students/presentation/student_form_sheet.dart';
import 'package:ryubreedacedemia/providers/academics_provider.dart';
import 'package:ryubreedacedemia/providers/app_providers.dart';
import 'package:ryubreedacedemia/providers/batches_provider.dart';
import 'package:ryubreedacedemia/providers/students_provider.dart';
import 'package:ryubreedacedemia/state/app_state.dart';

class _TestSubscriptionNotifier extends SubscriptionNotifier {
  _TestSubscriptionNotifier() {
    state = SubscriptionModel(
      instituteId: 'inst_p1',
      planId: 'smart199',
      plan: PlanTier.smart199,
      status: 'active',
      validUntil: DateTime.now().toUtc().add(const Duration(days: 30)),
      serverIsValid: true,
      quotas: const PlanQuotas(maxStudents: 500, maxBatches: 25, maxStaff: 25, dailyBackupRestoreLimit: -1),
      screenPermissions: const {
        AppScreenKey.students: AccessMode.full,
        AppScreenKey.academics: AccessMode.full,
      },
    );
  }
}

class _FakeBatchesNotifier extends BatchesNotifier {
  final List<BatchModel> initial;
  _FakeBatchesNotifier(this.initial);

  @override
  Future<List<BatchModel>> build() async => List.from(initial);

  @override
  Future<void> incrementEnrolled(String id) async {}

  @override
  Future<void> decrementEnrolled(String id) async {}
}

class _FakeStudentsNotifier extends StudentsNotifier {
  final List<StudentModel> initial;
  StudentModel? lastAdded;
  Map<String, dynamic>? lastUpdated;
  _FakeStudentsNotifier(this.initial);

  @override
  Future<List<StudentModel>> build() async => List.from(initial);

  @override
  Future<void> addStudent(StudentModel student) async {
    lastAdded = student;
    state = AsyncValue.data([student, ...(state.value ?? [])]);
  }

  @override
  Future<void> updateStudent(String studentId, Map<String, dynamic> updates) async {
    lastUpdated = updates;
  }
}

class _FakeTestsNotifier extends TestsNotifier {
  final List<TestModel> initial;
  TestModel? lastAdded;
  TestModel? lastUpdated;
  _FakeTestsNotifier(this.initial);

  @override
  Future<List<TestModel>> build() async => List.from(initial);

  @override
  Future<void> addTest(TestModel test) async {
    lastAdded = test;
    state = AsyncValue.data([test, ...(state.value ?? [])]);
  }

  @override
  Future<void> updateTest(TestModel test) async {
    lastUpdated = test;
  }
}

BatchModel _sampleBatch() => BatchModel(
      id: 'b1',
      name: 'Physics A',
      subject: 'Physics',
      time: '09:00 - 10:00',
      startTime: '09:00',
      endTime: '10:00',
      enrolled: 1,
      capacity: 40,
      teacher: 'Prof. Rao',
      room: '101',
      badgeColor: const Color(0xFF2563EB),
    );

void main() {
  testWidgets('Phase 1: StudentFormSheet Create renders and saves cleanly', (tester) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    final studentsNotifier = _FakeStudentsNotifier([]);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          batchesProvider.overrideWith(() => _FakeBatchesNotifier([_sampleBatch()])),
          studentsProvider.overrideWith(() => studentsNotifier),
          subscriptionProvider.overrideWith((_) => _TestSubscriptionNotifier()),
        ],
        child: const MaterialApp(
          home: Scaffold(body: StudentFormSheet()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Enroll Student'), findsOneWidget);
  });

  testWidgets('Phase 1: StudentFormSheet Edit with lowercase active status works without DropdownButton assertion', (tester) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    final studentsNotifier = _FakeStudentsNotifier([]);
    final lowercaseActiveStudent = StudentModel(
      id: 'stu_1',
      studentId: 'STD-001',
      name: 'Rohan Mehta',
      batch: 'Physics A',
      rollNo: '101',
      phone: '9876543210',
      parentName: 'Mr Mehta',
      parentPhone: '9876543211',
      attendancePct: 90,
      feeDue: 0,
      feePaid: 1000,
      status: 'active',
      admissionDate: DateTime.utc(2026, 2, 1),
      attendanceToday: 'Present',
      avatarUrl: '👨‍🎓',
      recentRank: '-',
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          batchesProvider.overrideWith(() => _FakeBatchesNotifier([_sampleBatch()])),
          studentsProvider.overrideWith(() => studentsNotifier),
          subscriptionProvider.overrideWith((_) => _TestSubscriptionNotifier()),
        ],
        child: MaterialApp(
          home: Scaffold(body: StudentFormSheet(studentToEdit: lowercaseActiveStudent)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Active (Attending classes)'), findsOneWidget);

    await tester.tap(find.text('Save Changes'));
    await tester.pump();
    expect(studentsNotifier.lastUpdated?['status'], 'Active');
  });

  testWidgets('Phase 1: TestFormSheet Create renders cleanly', (tester) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          batchesProvider.overrideWith(() => _FakeBatchesNotifier([_sampleBatch()])),
          testsProvider.overrideWith(() => _FakeTestsNotifier([])),
          subscriptionProvider.overrideWith((_) => _TestSubscriptionNotifier()),
        ],
        child: const MaterialApp(
          home: Scaffold(body: TestFormSheet()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Schedule Test'), findsWidgets);
  });

  testWidgets('Phase 1: TestFormSheet Edit with lowercase scheduled status works without DropdownButton assertion', (tester) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    final testsNotifier = _FakeTestsNotifier([]);
    final lowercaseScheduledTest = TestModel(
      id: 'tst_1',
      title: 'Kinematics Quiz',
      batch: 'Physics A',
      subject: 'Physics',
      date: '2026-06-20',
      totalMarks: 100,
      avgScore: 0,
      topPerformer: '',
      status: 'scheduled',
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          batchesProvider.overrideWith(() => _FakeBatchesNotifier([_sampleBatch()])),
          testsProvider.overrideWith(() => testsNotifier),
          subscriptionProvider.overrideWith((_) => _TestSubscriptionNotifier()),
        ],
        child: MaterialApp(
          home: Scaffold(body: TestFormSheet(testToEdit: lowercaseScheduledTest)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Scheduled'), findsOneWidget);

    await tester.tap(find.text('Save Changes'));
    await tester.pump();
    expect(testsNotifier.lastUpdated?.status, 'Scheduled');
  });
}
