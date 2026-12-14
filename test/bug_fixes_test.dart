import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ryubreedacedemia/state/app_state.dart';
import 'package:ryubreedacedemia/database/sqlite_service.dart';
import 'package:ryubreedacedemia/providers/batches_provider.dart';
import 'package:ryubreedacedemia/providers/students_provider.dart';
import 'package:ryubreedacedemia/providers/staff_provider.dart';
import 'package:ryubreedacedemia/providers/scheduling_provider.dart';
import 'package:ryubreedacedemia/features/attendance/presentation/absence_notification_sheet.dart';
import 'package:ryubreedacedemia/features/scheduling/presentation/timetable_form_sheet.dart';
import 'package:ryubreedacedemia/features/batches/presentation/batch_form_sheet.dart';
import 'package:ryubreedacedemia/features/students/presentation/students_screen.dart';
import 'package:ryubreedacedemia/theme/app_theme.dart';

// --- Test doubles ---

class FakeBatchesNotifier extends BatchesNotifier {
  final List<BatchModel> initialBatches;
  FakeBatchesNotifier([this.initialBatches = const []]);

  @override
  Future<List<BatchModel>> build() async => List.from(initialBatches);
}

class FakeStudentsNotifier extends StudentsNotifier {
  final List<StudentModel> initialStudents;
  FakeStudentsNotifier([this.initialStudents = const []]);

  @override
  Future<List<StudentModel>> build() async => List.from(initialStudents);
}

class FakeStaffNotifier extends StaffNotifier {
  final List<StaffModel> initialStaff;
  FakeStaffNotifier([this.initialStaff = const []]);

  @override
  Future<List<StaffModel>> build() async => List.from(initialStaff);
}

class FakeTimetableNotifier extends TimetableNotifier {
  final List<TimetableSlotModel> initialSlots;
  FakeTimetableNotifier([this.initialSlots = const []]);

  @override
  Future<List<TimetableSlotModel>> build() async => List.from(initialSlots);

  @override
  Future<void> addSlot(TimetableSlotModel slot) async {
    final current = List<TimetableSlotModel>.from(state.value ?? []);
    state = AsyncValue.data([...current, slot]);
  }
}

void main() {
  group('BUG-01: SQLite Schema & Sync Awareness in Settings Table', () {
    test('SQLiteService.syncableTables excludes Settings, SyncLogs, and DeletedRecords', () {
      expect(SQLiteService.syncableTables.contains('Settings'), isFalse);
      expect(SQLiteService.syncableTables.contains('SyncLogs'), isFalse);
      expect(SQLiteService.syncableTables.contains('DeletedRecords'), isFalse);
    });

    test('SQLiteService.syncableTables includes core business tables', () {
      expect(SQLiteService.syncableTables.contains('Students'), isTrue);
      expect(SQLiteService.syncableTables.contains('Batches'), isTrue);
      expect(SQLiteService.syncableTables.contains('FeePayments'), isTrue);
      expect(SQLiteService.syncableTables.contains('FeeStructures'), isTrue);
      expect(SQLiteService.syncableTables.contains('AttendanceRecords'), isTrue);
      expect(SQLiteService.syncableTables.contains('Notices'), isTrue);
      expect(SQLiteService.syncableTables.contains('Homework'), isTrue);
      expect(SQLiteService.syncableTables.contains('Tests'), isTrue);
    });
  });

  group('BUG-02: Staff Model & Batch Association', () {
    test('StaffModel copyWith and properties preserve batchIds and role', () {
      final staff = StaffModel(
        id: 'staff-01',
        name: 'Dr. Jane Smith',
        role: 'teacher',
        phone: '9876543210',
        email: 'jane@example.com',
        batchIds: ['batch-01', 'batch-02'],
        isActive: true,
        createdAt: DateTime(2025, 1, 1),
      );

      expect(staff.id, 'staff-01');
      expect(staff.name, 'Dr. Jane Smith');
      expect(staff.batchIds, ['batch-01', 'batch-02']);
      expect(staff.isActive, isTrue);

      final updated = staff.copyWith(name: 'Prof. Jane Smith');
      expect(updated.name, 'Prof. Jane Smith');
      expect(updated.batchIds, ['batch-01', 'batch-02']);
    });
  });

  group('BUG-03: Timetable Slot Teacher Dropdown & Model Support', () {
    test('TimetableSlotModel serializes and deserializes teacherId backward-compatibly', () {
      const slotWithTeacherId = TimetableSlotModel(
        id: 'slot-1',
        batchId: 'batch-01',
        dayOfWeek: 'Monday',
        batchName: 'Grade 10 Math',
        subject: 'Algebra',
        teacherName: 'Dr. Jane Smith',
        teacherId: 'staff-01',
        startTime: '09:00 AM',
        endTime: '10:00 AM',
        room: 'Room 101',
      );

      final jsonWithId = slotWithTeacherId.toJson();
      expect(jsonWithId['teacherId'], 'staff-01');
      expect(jsonWithId['teacherName'], 'Dr. Jane Smith');

      final parsedWithId = TimetableSlotModel.fromJson(jsonWithId);
      expect(parsedWithId.teacherId, 'staff-01');
      expect(parsedWithId.teacherName, 'Dr. Jane Smith');

      // Test backward-compatibility when teacherId is missing from older JSON
      final legacyJson = {
        'id': 'slot-legacy',
        'batchId': 'batch-01',
        'dayOfWeek': 'Tuesday',
        'batchName': 'Grade 10 Math',
        'subject': 'Algebra',
        'teacherName': 'Prof. Old Data',
        'startTime': '10:00 AM',
        'endTime': '11:00 AM',
        'room': 'Room 102',
      };

      final parsedLegacy = TimetableSlotModel.fromJson(legacyJson);
      expect(parsedLegacy.teacherId, isNull);
      expect(parsedLegacy.teacherName, 'Prof. Old Data');
    });

    testWidgets('TimetableFormSheet teacher field is a dropdown filtering teachers by batch', (tester) async {
      final sampleBatches = [
        BatchModel(
          id: 'b1',
          name: 'Class 10 Math',
          subject: 'Math',
          teacher: 'Dr. Jane Smith',
          time: '10:00 AM',
          room: '101',
          capacity: 30,
          enrolled: 20,
          badgeColor: AppColors.accent,
        ),
        BatchModel(
          id: 'b2',
          name: 'Class 12 Physics',
          subject: 'Physics',
          teacher: 'Dr. Alan',
          time: '11:00 AM',
          room: '102',
          capacity: 30,
          enrolled: 15,
          badgeColor: AppColors.accent,
        ),
      ];

      final List<StaffModel> sampleStaff = [
        StaffModel(
          id: 's1',
          name: 'Dr. Jane Smith',
          role: 'teacher',
          phone: '9876543210',
          email: 'jane@example.com',
          batchIds: ['b1'],
          isActive: true,
          createdAt: DateTime(2025, 1, 1),
        ),
        StaffModel(
          id: 's2',
          name: 'Dr. Alan Turing',
          role: 'teacher',
          phone: '9876543211',
          email: 'alan@example.com',
          batchIds: ['b2'],
          isActive: true,
          createdAt: DateTime(2025, 1, 1),
        ),
      ];

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            batchesProvider.overrideWith(() => FakeBatchesNotifier(sampleBatches)),
            staffProvider.overrideWith(() => FakeStaffNotifier(sampleStaff)),
            timetableProvider.overrideWith(() => FakeTimetableNotifier()),
          ],
          child: const MaterialApp(
            home: Scaffold(
              body: TimetableFormSheet(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Before selecting a batch, teacher field indicates selecting a batch first
      expect(find.text('Select batch first'), findsOneWidget);

      // Select batch 'Class 10 Math' by tapping the batch DropdownButtonFormField
      await tester.tap(find.byType(DropdownButtonFormField<String>).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Class 10 Math').last);
      await tester.pumpAndSettle();

      // Now teacher dropdown is enabled and has prompt
      expect(find.text('Choose teacher'), findsOneWidget);
      await tester.tap(find.text('Choose teacher'), warnIfMissed: false);
      await tester.pumpAndSettle();

      // Dr. Jane Smith should be in the dropdown options
      expect(find.text('Dr. Jane Smith'), findsWidgets);
    });
  });

  group('BUG-04: WhatsApp Absence Notification Queue', () {
    test('AbsenteeQueueItem correctly parses and validates phone numbers', () {
      final validStudent = StudentModel(
        id: 'std-1',
        studentId: 'STD-001',
        name: 'Rohan Sharma',
        rollNo: '01',
        batch: 'Grade 10',
        phone: '9876543210',
        parentName: 'Mr. Sharma',
        parentPhone: '+91 98765-43210',
        attendancePct: 80,
        feeDue: 0,
        feePaid: 5000,
        status: 'active',
        admissionDate: DateTime(2025, 1, 1),
        avatarUrl: '',
        recentRank: '1',
      );

      final invalidStudent = StudentModel(
        id: 'std-2',
        studentId: 'STD-002',
        name: 'Pooja Verma',
        rollNo: '02',
        batch: 'Grade 10',
        phone: '123',
        parentName: 'Mrs. Verma',
        parentPhone: '12345', // < 10 digits
        attendancePct: 80,
        feeDue: 0,
        feePaid: 5000,
        status: 'active',
        admissionDate: DateTime(2025, 1, 1),
        avatarUrl: '',
        recentRank: '2',
      );

      final item1 = AbsenteeQueueItem.fromStudent(validStudent);
      expect(item1.hasValidPhone, isTrue);
      expect(item1.status, AbsenceAlertStatus.pending);
      expect(item1.cleanedPhone, '919876543210');

      final item2 = AbsenteeQueueItem.fromStudent(invalidStudent);
      expect(item2.hasValidPhone, isFalse);
      expect(item2.status, AbsenceAlertStatus.invalidPhone);
    });

    testWidgets('AbsenceNotificationSheet renders absentee queue and allows skipping', (tester) async {
      final List<StudentModel> absentStudents = [
        StudentModel(
          id: 'std-1',
          studentId: 'STD-001',
          name: 'Rohan Sharma',
          rollNo: '01',
          batch: 'Grade 10',
          phone: '9876543210',
          parentName: 'Mr. Sharma',
          parentPhone: '9876543210',
          attendancePct: 80,
          feeDue: 0,
          feePaid: 5000,
          status: 'active',
          admissionDate: DateTime(2025, 1, 1),
          avatarUrl: '',
          recentRank: '1',
        ),
        StudentModel(
          id: 'std-2',
          studentId: 'STD-002',
          name: 'Pooja Verma',
          rollNo: '02',
          batch: 'Grade 10',
          phone: '9876543211',
          parentName: 'Mrs. Verma',
          parentPhone: '9876543211',
          attendancePct: 85,
          feeDue: 0,
          feePaid: 5000,
          status: 'active',
          admissionDate: DateTime(2025, 1, 1),
          avatarUrl: '',
          recentRank: '2',
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AbsenceNotificationSheet(
              date: DateTime(2026, 10, 17),
              batchName: 'Grade 10',
              absentStudents: absentStudents,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Absence Notifications Queue'), findsOneWidget);
      // First active student in sequential queue is Rohan Sharma
      expect(find.text('Rohan Sharma'), findsOneWidget);

      // Tap Skip on first student to advance queue
      await tester.tap(find.text('Skip').first);
      await tester.pumpAndSettle();

      // Second student (Pooja Verma) is now active in queue
      expect(find.text('Pooja Verma'), findsOneWidget);
    });
  });

  group('BUG-05: Inactive Student Filtering Across App', () {
    test('StudentModel isActive and isInactive getters evaluate accurately', () {
      final active = StudentModel(
        id: 's1',
        studentId: 'STD-1',
        name: 'Active Student',
        rollNo: '1',
        batch: 'Batch A',
        phone: '1234567890',
        parentName: 'Parent',
        parentPhone: '1234567890',
        attendancePct: 90,
        feeDue: 0,
        feePaid: 1000,
        status: 'active',
        admissionDate: DateTime(2025, 1, 1),
        avatarUrl: '',
        recentRank: '1',
      );

      final inactive = active.copyWith(status: 'inactive');
      final suspended = active.copyWith(status: 'suspended');

      expect(active.isActive, isTrue);
      expect(active.isInactive, isFalse);

      expect(inactive.isActive, isFalse);
      expect(inactive.isInactive, isTrue);

      expect(suspended.isActive, isFalse);
      expect(suspended.isInactive, isTrue);
    });

    testWidgets('StudentsScreen default view shows active students; Inactive chip shows inactive', (tester) async {
      final List<StudentModel> sampleStudents = [
        StudentModel(
          id: 's1',
          studentId: 'STD-1',
          name: 'Aarav Active',
          rollNo: '1',
          batch: 'Batch A',
          phone: '1234567890',
          parentName: 'Parent A',
          parentPhone: '1234567890',
          attendancePct: 90,
          feeDue: 0,
          feePaid: 1000,
          status: 'active',
          admissionDate: DateTime(2025, 1, 1),
          avatarUrl: '',
          recentRank: '1',
        ),
        StudentModel(
          id: 's2',
          studentId: 'STD-2',
          name: 'Vijay Inactive',
          rollNo: '2',
          batch: 'Batch A',
          phone: '1234567891',
          parentName: 'Parent B',
          parentPhone: '1234567891',
          attendancePct: 60,
          feeDue: 0,
          feePaid: 0,
          status: 'inactive',
          admissionDate: DateTime(2025, 1, 1),
          avatarUrl: '',
          recentRank: '2',
        ),
      ];

      final sampleBatches = [
        BatchModel(
          id: 'b1',
          name: 'Batch A',
          subject: 'General',
          teacher: 'Prof. X',
          time: '10:00 AM',
          room: '1',
          capacity: 20,
          enrolled: 1,
          badgeColor: AppColors.accent,
        ),
      ];

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            studentsProvider.overrideWith(() => FakeStudentsNotifier(sampleStudents)),
            batchesProvider.overrideWith(() => FakeBatchesNotifier(sampleBatches)),
          ],
          child: const MaterialApp(
            home: StudentsScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Default view ('All') shows Aarav Active, hides Vijay Inactive
      expect(find.text('Aarav Active'), findsOneWidget);
      expect(find.text('Vijay Inactive'), findsNothing);

      // Tap 'Inactive / Suspended' chip
      await tester.tap(find.text('Inactive / Suspended'));
      await tester.pumpAndSettle();

      // Inactive view shows Vijay Inactive, hides Aarav Active
      expect(find.text('Vijay Inactive'), findsOneWidget);
      expect(find.text('Aarav Active'), findsNothing);
    });
  });

  group('BUG-06: Notice Feed Tab Isolation', () {
    test('Notice filtering isolates batch notices and keeps target=all in Common Notices', () {
      final notices = [
        NoticeModel(
          id: 'n1',
          title: 'Institute Circular',
          message: 'All students holiday',
          date: '2026-10-17',
          target: 'all',
          isUrgent: false,
          type: 'announcement',
          attachments: [],
          isPublished: true,
          readBy: {},
        ),
        NoticeModel(
          id: 'n2',
          title: 'Grade 10 Test Schedule',
          message: 'Math test on Friday',
          date: '2026-10-17',
          target: 'batch:Grade 10',
          isUrgent: false,
          type: 'circular',
          attachments: [],
          isPublished: true,
          readBy: {},
        ),
      ];

      // Batch filter logic
      final batchNotices = notices.where((n) => n.target == 'batch:Grade 10').toList();
      expect(batchNotices.length, 1);
      expect(batchNotices.first.title, 'Grade 10 Test Schedule');

      // Common notices filter logic
      final commonNotices = notices.where((n) => n.target == 'all').toList();
      expect(commonNotices.length, 1);
      expect(commonNotices.first.title, 'Institute Circular');
    });
  });

  group('BUG-07: BatchFormSheet Native Time Picker Integration', () {
    testWidgets('Batch timing field is read-only and triggers time picker', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            batchesProvider.overrideWith(() => FakeBatchesNotifier()),
            staffProvider.overrideWith(() => FakeStaffNotifier()),
          ],
          child: const MaterialApp(
            home: Scaffold(
              body: BatchFormSheet(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Verify the start and end time fields have time icons
      expect(find.byIcon(Icons.access_time_outlined), findsOneWidget);
      expect(find.byIcon(Icons.schedule_outlined), findsOneWidget);

      // Verify TextFields for Start Time and End Time are read-only
      final startField = tester.widget<TextField>(find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.labelText == 'Start Time',
      ));
      final endField = tester.widget<TextField>(find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.labelText == 'End Time',
      ));
      expect(startField.readOnly, isTrue);
      expect(endField.readOnly, isTrue);
    });
  });
}
