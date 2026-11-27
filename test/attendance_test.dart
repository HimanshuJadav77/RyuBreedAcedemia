import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:ryubreedacedemia/state/app_state.dart';
import 'package:ryubreedacedemia/providers/app_providers.dart';
import 'package:ryubreedacedemia/providers/batches_provider.dart';
import 'package:ryubreedacedemia/providers/students_provider.dart';
import 'package:ryubreedacedemia/providers/attendance_provider.dart';
import 'package:ryubreedacedemia/features/attendance/presentation/attendance_screen.dart';
import 'package:ryubreedacedemia/core/ui/empty_view.dart';
import 'package:ryubreedacedemia/theme/app_theme.dart';
import 'package:ryubreedacedemia/core/subscription/subscription_model.dart';
import 'package:ryubreedacedemia/core/subscription/subscription_provider.dart';

class FakeAttendanceNotifier extends AttendanceRecordsNotifier {
  final List<AttendanceRecordModel> initialRecords;
  final List<AttendanceRecordModel> savedRecords = [];
  bool saveBatchAttendanceCalled = false;

  FakeAttendanceNotifier([this.initialRecords = const []]);

  @override
  Future<List<AttendanceRecordModel>> build() async {
    return List.from(initialRecords);
  }

  @override
  Future<void> refresh() async {
    state = AsyncValue.data(List.from(initialRecords + savedRecords));
  }

  @override
  Future<void> saveBatchAttendance({
    required List<AttendanceRecordModel> records,
    required String instituteId,
  }) async {
    saveBatchAttendanceCalled = true;
    savedRecords.addAll(records);
    // Replace existing records matching studentId, batch, date to guarantee no duplicates
    final current = List<AttendanceRecordModel>.from(state.value ?? []);
    for (final r in records) {
      current.removeWhere((existing) =>
          existing.studentId == r.studentId &&
          existing.batch == r.batch &&
          existing.date == r.date);
      current.add(r);
    }
    state = AsyncValue.data(current);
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

BatchModel _makeSampleBatch({
  String id = 'b1',
  String name = 'Grade 10 Physics',
  String subject = 'Physics',
}) {
  return BatchModel(
    id: id,
    name: name,
    subject: subject,
    time: '09:00 AM',
    room: 'Room 101',
    capacity: 30,
    enrolled: 25,
    teacher: 'Dr. H. Bose',
    badgeColor: AppColors.accent,
  );
}

StudentModel _makeSampleStudent({
  String id = 's1',
  String name = 'Aarav Patel',
  String batch = 'Grade 10 Physics',
  String rollNo = '101',
  double attendancePct = 90.0,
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
    feeDue: 0.0,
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

  testWidgets('AttendanceScreen renders batch dropdown, date selector, student rows, and stats', (tester) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    final batch = _makeSampleBatch();
    final student1 = _makeSampleStudent(id: 's1', name: 'Aarav Patel', rollNo: '101');
    final student2 = _makeSampleStudent(id: 's2', name: 'Diya Sharma', rollNo: '102');

    final testDate = DateTime(2026, 10, 12);
    final dateKey = DateFormat('yyyy-MM-dd').format(testDate);

    final initialRecord = AttendanceRecordModel(
      id: 'att-1',
      studentId: 's1',
      studentName: 'Aarav Patel',
      batch: 'Grade 10 Physics',
      date: dateKey,
      status: 'Present',
      markedBy: 'Admin',
      markedAt: testDate,
    );

    final fakeAttendance = FakeAttendanceNotifier([initialRecord]);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          batchesProvider.overrideWith(() => FakeBatchesNotifier([batch])),
          studentsProvider.overrideWith(() => FakeStudentsNotifier([student1, student2])),
          attendanceRecordsProvider.overrideWith(() => fakeAttendance),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: AttendanceScreen(
            initialBatch: 'Grade 10 Physics',
            initialDate: testDate,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Verify batch dropdown and date
    expect(find.text('Grade 10 Physics'), findsWidgets);
    expect(find.text(DateFormat('EEE, dd MMM yyyy').format(testDate)), findsOneWidget);

    // Verify stats chips
    expect(find.text('Total'), findsOneWidget);
    expect(find.text('Present'), findsWidgets);
    expect(find.text('Absent'), findsWidgets);
    expect(find.text('Late'), findsWidgets);

    // Verify students in list
    expect(find.text('Aarav Patel'), findsOneWidget);
    expect(find.text('Diya Sharma'), findsOneWidget);
    expect(find.text('Roll: #101 • Attn: 90%'), findsOneWidget);

    // Verify Mark All Present button
    expect(find.text('Mark All Present'), findsOneWidget);
  });

  testWidgets('Toggling student status updates attendance record and state', (tester) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    final batch = _makeSampleBatch();
    final student = _makeSampleStudent(id: 's1', name: 'Aarav Patel');
    final fakeAttendance = FakeAttendanceNotifier([]);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          batchesProvider.overrideWith(() => FakeBatchesNotifier([batch])),
          studentsProvider.overrideWith(() => FakeStudentsNotifier([student])),
          attendanceRecordsProvider.overrideWith(() => fakeAttendance),
          screenEntitlementProvider(AppScreenKey.attendance).overrideWithValue(AccessMode.full),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: AttendanceScreen(initialBatch: 'Grade 10 Physics'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Tap 'A' (Absent) button
    await tester.tap(find.widgetWithText(InkWell, 'A').first);
    await tester.pumpAndSettle();

    expect(fakeAttendance.saveBatchAttendanceCalled, isTrue);
    expect(fakeAttendance.savedRecords.last.status, 'Absent');
  });

  testWidgets('Mark All Present bulk action updates all students', (tester) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    final batch = _makeSampleBatch();
    final s1 = _makeSampleStudent(id: 's1', name: 'Aarav Patel');
    final s2 = _makeSampleStudent(id: 's2', name: 'Diya Sharma');
    final fakeAttendance = FakeAttendanceNotifier([]);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          batchesProvider.overrideWith(() => FakeBatchesNotifier([batch])),
          studentsProvider.overrideWith(() => FakeStudentsNotifier([s1, s2])),
          attendanceRecordsProvider.overrideWith(() => fakeAttendance),
          screenEntitlementProvider(AppScreenKey.attendance).overrideWithValue(AccessMode.full),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: AttendanceScreen(initialBatch: 'Grade 10 Physics'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Mark All Present'));
    await tester.pumpAndSettle();

    expect(fakeAttendance.saveBatchAttendanceCalled, isTrue);
    expect(fakeAttendance.savedRecords.length, 2);
    expect(fakeAttendance.savedRecords.every((r) => r.status == 'Present'), isTrue);
  });

  testWidgets('Empty state shown when batch has no students', (tester) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    final batch = _makeSampleBatch();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          batchesProvider.overrideWith(() => FakeBatchesNotifier([batch])),
          studentsProvider.overrideWith(() => FakeStudentsNotifier([])),
          attendanceRecordsProvider.overrideWith(() => FakeAttendanceNotifier([])),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: AttendanceScreen(initialBatch: 'Grade 10 Physics'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(EmptyView), findsOneWidget);
    expect(find.text('No Students in this Batch'), findsOneWidget);
    expect(find.text('Enroll Student'), findsOneWidget);
  });

  testWidgets('AttendanceScreen renders properly in AMOLED dark theme', (tester) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    final batch = _makeSampleBatch();
    final student = _makeSampleStudent();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          batchesProvider.overrideWith(() => FakeBatchesNotifier([batch])),
          studentsProvider.overrideWith(() => FakeStudentsNotifier([student])),
          attendanceRecordsProvider.overrideWith(() => FakeAttendanceNotifier([])),
        ],
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          themeMode: ThemeMode.dark,
          home: AttendanceScreen(initialBatch: 'Grade 10 Physics'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Grade 10 Physics'), findsWidgets);
    expect(find.text('Aarav Patel'), findsOneWidget);
    expect(find.byType(Card), findsWidgets);
  });
}
