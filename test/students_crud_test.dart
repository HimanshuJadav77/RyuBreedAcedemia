import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ryubreedacedemia/features/students/presentation/students_screen.dart';
import 'package:ryubreedacedemia/features/students/presentation/student_details_screen.dart';
import 'package:ryubreedacedemia/features/students/presentation/student_form_sheet.dart';
import 'package:ryubreedacedemia/core/subscription/subscription_model.dart';
import 'package:ryubreedacedemia/core/subscription/subscription_provider.dart';
import 'package:ryubreedacedemia/providers/app_providers.dart';
import 'package:ryubreedacedemia/providers/students_provider.dart';
import 'package:ryubreedacedemia/providers/batches_provider.dart';
import 'package:ryubreedacedemia/state/app_state.dart';
import 'package:ryubreedacedemia/theme/app_theme.dart';

class _ActiveTestSubscriptionNotifier extends SubscriptionNotifier {
  @override
  set state(SubscriptionModel value) => super.state = value;

  _ActiveTestSubscriptionNotifier() {
    state = SubscriptionModel(
      instituteId: 'inst-test-1',
      planId: 'smart199',
      plan: PlanTier.smart199,
      status: 'active',
      validUntil: DateTime.now().toUtc().add(const Duration(days: 30)),
      serverIsValid: true,
      quotas: const PlanQuotas(
        maxStudents: 250,
        maxBatches: 25,
        maxStaff: 25,
        dailyBackupRestoreLimit: 3,
      ),
      screenPermissions: const {
        AppScreenKey.students: AccessMode.full,
      },
    );
  }
}

class FakeStudentsNotifier extends StudentsNotifier {
  final List<StudentModel> initialStudents;
  bool addStudentCalled = false;
  bool updateStudentCalled = false;
  bool deleteStudentCalled = false;
  bool markLeftCalled = false;

  @override
  Future<void> markStudentLeft(
    String studentId, {
    String? instituteId,
    DateTime? leftOn,
    String leftStatus = 'Inactive',
  }) async {
    markLeftCalled = true;
    final current = state.valueOrNull ?? [];
    final idx = current.indexWhere((s) => s.id == studentId);
    if (idx != -1) {
      current[idx] = current[idx].copyWith(
        status: leftStatus,
        leftOn: leftOn ?? DateTime.now(),
      );
      state = AsyncValue.data(List.from(current));
    }
  }

  FakeStudentsNotifier([this.initialStudents = const []]);

  @override
  Future<List<StudentModel>> build() async {
    return List.from(initialStudents);
  }

  @override
  Future<void> addStudent(StudentModel student) async {
    addStudentCalled = true;
    final current = state.value ?? [];
    state = AsyncValue.data([student, ...current]);
  }

  @override
  Future<void> updateStudent(String studentId, Map<String, dynamic> updates) async {
    updateStudentCalled = true;
    final current = state.value ?? [];
    final index = current.indexWhere((s) => s.id == studentId);
    if (index != -1) {
      final s = current[index];
      current[index] = StudentModel(
        id: s.id,
        studentId: s.studentId,
        name: updates['name'] ?? s.name,
        batch: updates['batch'] ?? s.batch,
        rollNo: updates['rollNo'] ?? s.rollNo,
        phone: updates['phone'] ?? s.phone,
        parentName: updates['parentName'] ?? s.parentName,
        parentPhone: updates['parentPhone'] ?? s.parentPhone,
        attendancePct: updates['attendancePct'] ?? s.attendancePct,
        feeDue: updates['feeDue'] ?? s.feeDue,
        feePaid: updates['feePaid'] ?? s.feePaid,
        status: updates['status'] ?? s.status,
        admissionDate: s.admissionDate,
        attendanceToday: updates['attendanceToday'] ?? s.attendanceToday,
        avatarUrl: s.avatarUrl,
        recentRank: s.recentRank,
      );
      state = AsyncValue.data(List.from(current));
    }
  }

  @override
  Future<void> deleteStudent(String studentId, {String? instituteId}) async {
    deleteStudentCalled = true;
    final current = state.value ?? [];
    current.removeWhere((s) => s.id == studentId);
    state = AsyncValue.data(List.from(current));
  }
}

class FakeBatchesNotifier extends BatchesNotifier {
  final List<BatchModel> initialBatches;
  FakeBatchesNotifier([this.initialBatches = const []]);

  @override
  Future<List<BatchModel>> build() async {
    return List.from(initialBatches);
  }

  @override
  Future<void> incrementEnrolled(String batchId) async {
    final current = List<BatchModel>.from(state.value ?? []);
    final index = current.indexWhere((b) => b.id == batchId);
    if (index != -1) {
      final b = current[index];
      current[index] = BatchModel(
        id: b.id,
        name: b.name,
        subject: b.subject,
        time: b.time,
        room: b.room,
        capacity: b.capacity,
        enrolled: b.enrolled + 1,
        teacher: b.teacher,
        badgeColor: b.badgeColor,
      );
      state = AsyncValue.data(current);
    }
  }

  @override
  Future<void> decrementEnrolled(String batchId) async {
    final current = List<BatchModel>.from(state.value ?? []);
    final index = current.indexWhere((b) => b.id == batchId);
    if (index != -1) {
      final b = current[index];
      current[index] = BatchModel(
        id: b.id,
        name: b.name,
        subject: b.subject,
        time: b.time,
        room: b.room,
        capacity: b.capacity,
        enrolled: (b.enrolled - 1).clamp(0, b.capacity),
        teacher: b.teacher,
        badgeColor: b.badgeColor,
      );
      state = AsyncValue.data(current);
    }
  }
}

StudentModel _makeSampleStudent({
  String id = 's1',
  String name = 'Aarav Patel',
  String batch = 'Grade 12 Physics',
  String rollNo = '101',
  double feeDue = 0.0,
  double attendancePct = 92.0,
}) {
  return StudentModel(
    id: id,
    studentId: 'STD-001',
    name: name,
    batch: batch,
    rollNo: rollNo,
    phone: '9876543210',
    parentName: 'Ramesh Patel',
    parentPhone: '9876543211',
    attendancePct: attendancePct,
    feeDue: feeDue,
    feePaid: 25000.0,
    status: 'Active',
    admissionDate: DateTime(2026, 1, 10),
    attendanceToday: 'Present',
    avatarUrl: '👨‍🎓',
    recentRank: '#1',
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('StudentsScreen UI & Search Verification', () {
    testWidgets('StudentsScreen displays student list with details and FAB', (tester) async {
      final s1 = _makeSampleStudent(id: 's1', name: 'Aarav Patel', rollNo: '101');
      final s2 = _makeSampleStudent(id: 's2', name: 'Diya Sharma', rollNo: '102', feeDue: 5000.0, attendancePct: 68.0);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            studentsProvider.overrideWith(() => FakeStudentsNotifier([s1, s2])),
            batchesProvider.overrideWith(() => FakeBatchesNotifier([])),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const StudentsScreen(),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Aarav Patel'), findsOneWidget);
      expect(find.text('#101'), findsOneWidget);
      expect(find.text('• 92% Attn'), findsOneWidget);
      expect(find.text('• Paid'), findsOneWidget);

      expect(find.text('Diya Sharma'), findsOneWidget);
      expect(find.text('#102'), findsOneWidget);
      expect(find.text('• Due: ₹5000'), findsOneWidget);

      expect(find.text('Add Student'), findsOneWidget);
      expect(find.byType(FloatingActionButton), findsOneWidget);
    });

    testWidgets('StudentsScreen filters students by search query', (tester) async {
      final s1 = _makeSampleStudent(id: 's1', name: 'Aarav Patel', rollNo: '101');
      final s2 = _makeSampleStudent(id: 's2', name: 'Diya Sharma', rollNo: '102');

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            studentsProvider.overrideWith(() => FakeStudentsNotifier([s1, s2])),
            batchesProvider.overrideWith(() => FakeBatchesNotifier([])),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const StudentsScreen(),
          ),
        ),
      );
      await tester.pump();

      // Enter search text "Diya"
      await tester.enterText(find.byType(TextField).first, 'Diya');
      await tester.pump();

      expect(find.text('Diya Sharma'), findsOneWidget);
      expect(find.text('Aarav Patel'), findsNothing);

      // Clear search
      await tester.tap(find.byIcon(Icons.clear));
      await tester.pump();

      expect(find.text('Aarav Patel'), findsOneWidget);
      expect(find.text('Diya Sharma'), findsOneWidget);
    });

    testWidgets('StudentsScreen shows empty state when no students exist', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            studentsProvider.overrideWith(() => FakeStudentsNotifier([])),
            batchesProvider.overrideWith(() => FakeBatchesNotifier([])),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const StudentsScreen(),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('No Students Enrolled'), findsOneWidget);
      expect(find.text('Enroll your first student into a classroom batch using + Add Student.'), findsOneWidget);
      expect(find.text('Add Student'), findsOneWidget);
    });
  });

  group('StudentDetailsScreen Verification', () {
    testWidgets('StudentDetailsScreen displays profile cards and triggers delete dialog', (tester) async {
      tester.view.physicalSize = const Size(800, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final student = _makeSampleStudent(id: 's1', name: 'Aarav Patel', rollNo: '101');
      final fakeNotifier = FakeStudentsNotifier([student]);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            studentsProvider.overrideWith(() => fakeNotifier),
            batchesProvider.overrideWith(() => FakeBatchesNotifier([])),
            subscriptionProvider.overrideWith((_) => _ActiveTestSubscriptionNotifier()),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: StudentDetailsScreen(student: student),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Aarav Patel'), findsWidgets);
      expect(find.text('Roll No: 101 • Batch: Grade 12 Physics'), findsOneWidget);
      expect(find.text('ACTIVE'), findsOneWidget);

      expect(find.text('Academic Details'), findsOneWidget);
      expect(find.text('Attendance Overview'), findsOneWidget);
      expect(find.text('Fee Summary'), findsOneWidget);
      expect(find.text('Contact & Guardian'), findsOneWidget);

      expect(find.text('Ramesh Patel'), findsOneWidget);
      expect(find.text('9876543210'), findsOneWidget);

      // Tap Delete icon button in AppBar
      await tester.tap(find.byIcon(Icons.delete_outline).first);
      await tester.pumpAndSettle();

      expect(find.descendant(of: find.byType(AlertDialog), matching: find.text('Mark Student as Left')), findsOneWidget);
      expect(find.text('Cancel'), findsOneWidget);
      expect(find.descendant(of: find.byType(AlertDialog), matching: find.text('Mark Left')), findsOneWidget);

      // Confirm marking student as left
      await tester.tap(find.text('Mark Left'));
      await tester.pumpAndSettle();

      expect(fakeNotifier.markLeftCalled, isTrue);
    });
  });

  group('StudentFormSheet Validation & Mutation Verification', () {
    testWidgets('StudentFormSheet validates required fields when submitting empty form', (tester) async {
      tester.view.physicalSize = const Size(800, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            studentsProvider.overrideWith(() => FakeStudentsNotifier([])),
            batchesProvider.overrideWith(() => FakeBatchesNotifier([])),
          ],
          child: const MaterialApp(
            home: Scaffold(
              body: StudentFormSheet(),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Enroll New Student'), findsOneWidget);

      // Tap 'Enroll Student' without filling required fields
      await tester.tap(find.text('Enroll Student'));
      await tester.pump();

      expect(find.text('Student name is required'), findsOneWidget);
      expect(find.text('Roll number is required'), findsOneWidget);
      expect(find.text('No classroom batches found. Please create a batch before enrolling students.'), findsOneWidget);
    });

    testWidgets('StudentFormSheet pre-populates fields for editing student', (tester) async {
      tester.view.physicalSize = const Size(800, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());
      final student = _makeSampleStudent(id: 's1', name: 'Aarav Patel', rollNo: '101');
      final fakeNotifier = FakeStudentsNotifier([student]);
      // Provide the student's batch in the batches provider so batch validation passes
      final batch = BatchModel(
        id: 'b1',
        name: student.batch,
        subject: 'Test',
        time: '10:00 AM',
        room: 'Room 1',
        capacity: 30,
        enrolled: 10,
        teacher: 'Teacher',
        badgeColor: AppColors.accent,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            studentsProvider.overrideWith(() => fakeNotifier),
            batchesProvider.overrideWith(() => FakeBatchesNotifier([batch])),
            subscriptionProvider.overrideWith((_) => _ActiveTestSubscriptionNotifier()),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: StudentFormSheet(studentToEdit: student),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Edit Student Details'), findsOneWidget);
      expect(find.text('Aarav Patel'), findsOneWidget);
      expect(find.text('101'), findsOneWidget);
      expect(find.text('Save Changes'), findsOneWidget);

      // Tap Save Changes
      await tester.tap(find.text('Save Changes'));
      await tester.pump();

      expect(fakeNotifier.updateStudentCalled, isTrue);
    });

    testWidgets('StudentFormSheet displays batch dropdown when batches exist and saves student', (tester) async {
      tester.view.physicalSize = const Size(800, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final b1 = BatchModel(
        id: 'b1',
        name: 'Grade 10 Science',
        subject: 'Science',
        time: '10:00 AM',
        room: 'Room 1',
        capacity: 30,
        enrolled: 10,
        teacher: 'Dr. Sen',
        badgeColor: AppColors.accent,
      );
      final fakeStudents = FakeStudentsNotifier([]);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            studentsProvider.overrideWith(() => fakeStudents),
            batchesProvider.overrideWith(() => FakeBatchesNotifier([b1])),
            subscriptionProvider.overrideWith((_) => _ActiveTestSubscriptionNotifier()),
          ],
          child: const MaterialApp(
            home: Scaffold(
              body: StudentFormSheet(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(DropdownButtonFormField<String>), findsNWidgets(2)); // Batch and Status

      // Fill in Name and Roll
      await tester.enterText(find.widgetWithText(TextFormField, 'Student Full Name *'), 'Kavita Roy');
      await tester.enterText(find.widgetWithText(TextFormField, 'Roll Number *'), '105');

      // Select batch from dropdown
      await tester.tap(find.widgetWithText(DropdownButtonFormField<String>, 'Classroom Batch *'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Grade 10 Science').last);
      await tester.pumpAndSettle();

      // Submit
      await tester.tap(find.text('Enroll Student'));
      await tester.pumpAndSettle();

      expect(fakeStudents.addStudentCalled, isTrue);
    });
  });
}
