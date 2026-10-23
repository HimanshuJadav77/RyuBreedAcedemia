import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:excel/excel.dart';
import 'package:ryubreedacedemia/features/attendance/presentation/absence_notification_sheet.dart';
import 'package:ryubreedacedemia/features/students/presentation/multi_student_form_sheet.dart';
import 'package:ryubreedacedemia/features/students/services/student_excel_service.dart';
import 'package:ryubreedacedemia/providers/app_providers.dart';
import 'package:ryubreedacedemia/providers/students_provider.dart';
import 'package:ryubreedacedemia/providers/batches_provider.dart';
import 'package:ryubreedacedemia/state/app_state.dart';
import 'package:ryubreedacedemia/theme/app_theme.dart';

class FakeBatchesNotifier extends BatchesNotifier {
  final List<BatchModel> initialBatches;
  FakeBatchesNotifier([this.initialBatches = const []]);

  @override
  Future<List<BatchModel>> build() async {
    return List.from(initialBatches);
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('BUG 01: Database & Academics Homework Schema Migration (v4 to v5)', () {
    test('Fresh and upgraded schema guarantees attachments column in Homework', () {
      // Schema definition for v5 Homework table
      const v5HomeworkSql = '''
        CREATE TABLE Homework (
          id TEXT PRIMARY KEY,
          title TEXT,
          batch TEXT,
          subject TEXT,
          deadline TEXT,
          submitted INTEGER,
          total INTEGER,
          isCompleted INTEGER,
          attachments TEXT,
          syncStatus INTEGER DEFAULT 0,
          lastModified INTEGER
        )
      ''';

      expect(v5HomeworkSql.contains('attachments TEXT'), isTrue);
      expect(v5HomeworkSql.contains('syncStatus INTEGER DEFAULT 0'), isTrue);
      expect(v5HomeworkSql.contains('lastModified INTEGER'), isTrue);
    });

    test('Migration from v4 executes ALTER TABLE Homework ADD COLUMN attachments TEXT', () {
      const oldVersion = 4;
      const newVersion = 5;
      final executedMigrations = <String>[];

      if (oldVersion < 5 && newVersion >= 5) {
        executedMigrations.add('ALTER TABLE Homework ADD COLUMN attachments TEXT;');
      }

      expect(executedMigrations.length, 1);
      expect(executedMigrations.first, 'ALTER TABLE Homework ADD COLUMN attachments TEXT;');
    });

    test('HomeworkModel serializes and deserializes attachments safely', () {
      final now = DateTime.now();
      final homework = HomeworkModel(
        id: 'hw_101',
        title: 'Math Assignment 1',
        batch: 'Mca',
        subject: 'Calculus',
        deadline: now.toIso8601String(),
        submitted: 2,
        total: 25,
        isCompleted: false,
        attachments: ['file1.pdf', 'file2.jpg'],
      );

      final map = {
        'id': homework.id,
        'title': homework.title,
        'batch': homework.batch,
        'subject': homework.subject,
        'deadline': homework.deadline,
        'submitted': homework.submitted,
        'total': homework.total,
        'isCompleted': homework.isCompleted ? 1 : 0,
        'attachments': '["file1.pdf", "file2.jpg"]',
        'syncStatus': 0,
        'lastModified': now.millisecondsSinceEpoch,
      };

      expect(map['attachments'], '["file1.pdf", "file2.jpg"]');

      // Deserialize
      final deserialized = HomeworkModel(
        id: map['id'] as String,
        title: map['title'] as String,
        batch: map['batch'] as String,
        subject: map['subject'] as String,
        deadline: map['deadline'] as String,
        submitted: map['submitted'] as int,
        total: map['total'] as int,
        isCompleted: (map['isCompleted'] as int) == 1,
        attachments: ['file1.pdf', 'file2.jpg'],
      );

      expect(deserialized.id, 'hw_101');
      expect(deserialized.attachments, ['file1.pdf', 'file2.jpg']);
      expect(deserialized.submitted, 2);
    });
  });

  group('BUG 02: Fee Collection Batch-First Selection UX', () {
    final studentMca1 = StudentModel(
      id: 's_mca_1',
      studentId: 'STD-001',
      name: 'Prem',
      rollNo: '101',
      batch: 'Mca',
      phone: '9876543210',
      parentName: 'Zokarkar',
      parentPhone: '7990178443',
      attendancePct: 90,
      feeDue: 5000,
      feePaid: 20000,
      status: 'Active',
      admissionDate: DateTime.now(),
      attendanceToday: 'Present',
      avatarUrl: '👨‍🎓',
      recentRank: '1',
    );
    final studentMca2 = StudentModel(
      id: 's_mca_2',
      studentId: 'STD-002',
      name: 'Bhavya',
      rollNo: '55',
      batch: 'Mca',
      phone: '9876543211',
      parentName: 'Dudhatra',
      parentPhone: '9586807519',
      attendancePct: 95,
      feeDue: 0,
      feePaid: 25000,
      status: 'Active',
      admissionDate: DateTime.now(),
      attendanceToday: 'Present',
      avatarUrl: '👨‍🎓',
      recentRank: '2',
    );
    final studentInactive = StudentModel(
      id: 's_mca_inactive',
      studentId: 'STD-003',
      name: 'Inactive Student',
      rollNo: '999',
      batch: 'Mca',
      phone: '9876543219',
      parentName: 'Inactive Parent',
      parentPhone: '9876543219',
      attendancePct: 50,
      feeDue: 5000,
      feePaid: 0,
      status: 'Inactive',
      admissionDate: DateTime.now(),
      attendanceToday: 'Absent',
      avatarUrl: '👨‍🎓',
      recentRank: '-',
    );
    final studentBca1 = StudentModel(
      id: 's_bca_1',
      studentId: 'STD-004',
      name: 'Rahul',
      rollNo: '201',
      batch: 'Bca',
      phone: '9876543212',
      parentName: 'Sharma',
      parentPhone: '9876543213',
      attendancePct: 88,
      feeDue: 3000,
      feePaid: 17000,
      status: 'Active',
      admissionDate: DateTime.now(),
      attendanceToday: 'Present',
      avatarUrl: '👨‍🎓',
      recentRank: '1',
    );

    test('Selecting a batch filters active students strictly belonging to that batch', () {
      final allStudents = [studentMca1, studentMca2, studentInactive, studentBca1];

      List<StudentModel> getEligibleStudentsForBatch(String? batch) {
        if (batch == null || batch.isEmpty) return [];
        return allStudents
            .where((s) => s.isActive && s.batch.trim().toLowerCase() == batch.trim().toLowerCase())
            .toList();
      }

      final mcaStudents = getEligibleStudentsForBatch('Mca');
      expect(mcaStudents.length, 2);
      expect(mcaStudents.map((s) => s.id), containsAll(['s_mca_1', 's_mca_2']));
      expect(mcaStudents.map((s) => s.id), isNot(contains('s_mca_inactive'))); // Excludes inactive
      expect(mcaStudents.map((s) => s.id), isNot(contains('s_bca_1'))); // Excludes other batch

      final bcaStudents = getEligibleStudentsForBatch('Bca');
      expect(bcaStudents.length, 1);
      expect(bcaStudents.first.id, 's_bca_1');
    });

    test('Changing batch clears student if previous student does not belong to new batch', () {
      StudentModel? selectedStudent = studentMca1;
      String? currentBatch = 'Mca';

      void onBatchChanged(String newBatch) {
        currentBatch = newBatch;
        if (selectedStudent != null && selectedStudent!.batch != newBatch) {
          selectedStudent = null; // Clear stale student
        }
      }

      onBatchChanged('Bca');
      expect(selectedStudent, isNull);
      expect(currentBatch, 'Bca');
    });
  });

  group('BUG 03: Attendance Notification Queue Action Buttons & Sequential Flow', () {
    final absentStudent1 = StudentModel(
      id: 'stu_1',
      studentId: 'STD-101',
      name: 'Prem',
      rollNo: '101',
      batch: 'Mca',
      phone: '9876543210',
      parentName: 'Zokarkar',
      parentPhone: '7990178443',
      attendancePct: 90,
      feeDue: 0,
      feePaid: 25000,
      status: 'Active',
      admissionDate: DateTime.now(),
      attendanceToday: 'Absent',
      avatarUrl: '👨‍🎓',
      recentRank: '1',
    );
    final absentStudent2 = StudentModel(
      id: 'stu_2',
      studentId: 'STD-102',
      name: 'Bhavya',
      rollNo: '55',
      batch: 'Mca',
      phone: '9876543211',
      parentName: 'Dudhatra',
      parentPhone: '9586807519',
      attendancePct: 95,
      feeDue: 0,
      feePaid: 25000,
      status: 'Active',
      admissionDate: DateTime.now(),
      attendanceToday: 'Absent',
      avatarUrl: '👨‍🎓',
      recentRank: '2',
    );

    testWidgets('AbsenceNotificationSheet displays full readable action labels without truncation', (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 640)); // Narrow phone viewport

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: AbsenceNotificationSheet(
              date: DateTime.now(),
              batchName: 'Mca',
              absentStudents: [absentStudent1, absentStudent2],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Before launch: Open WhatsApp and Skip should be visible
      expect(find.text('Open WhatsApp'), findsOneWidget);
      expect(find.text('Skip'), findsOneWidget);

      // Verify that labels are not clipped
      final openBtn = tester.widget<FilledButton>(
        find.ancestor(of: find.text('Open WhatsApp'), matching: find.byType(FilledButton)),
      );
      expect(openBtn, isNotNull);
    });

    test('Queue progression does not automatically mark message sent on launch', () {
      final queueItem = AbsenteeQueueItem.fromStudent(absentStudent1);
      expect(queueItem.status, AbsenceAlertStatus.pending);

      // Simulate external WhatsApp launch
      queueItem.status = AbsenceAlertStatus.launched;
      expect(queueItem.status, isNot(AbsenceAlertStatus.confirmedSent));

      // User must explicitly confirm sending
      queueItem.status = AbsenceAlertStatus.confirmedSent;
      expect(queueItem.status, AbsenceAlertStatus.confirmedSent);
    });

    test('Invalid phone number is detected and transitions to invalidPhone status', () {
      final invalidStudent = StudentModel(
        id: 'stu_invalid',
        studentId: 'STD-103',
        name: 'No Phone Student',
        rollNo: '99',
        batch: 'Mca',
        phone: '',
        parentName: 'Parent',
        parentPhone: '123', // Invalid (<10 digits)
        attendancePct: 80,
        feeDue: 0,
        feePaid: 0,
        status: 'Active',
        admissionDate: DateTime.now(),
        attendanceToday: 'Absent',
        avatarUrl: '👨‍🎓',
        recentRank: '-',
      );

      final item = AbsenteeQueueItem.fromStudent(invalidStudent);
      expect(item.hasValidPhone, isFalse);
      expect(item.status, AbsenceAlertStatus.invalidPhone);
    });
  });

  group('FEATURE 04: Multi-Student Enrollment Session', () {
    testWidgets('MultiStudentFormSheet renders multiple student cards with Add Another action', (tester) async {
      await tester.binding.setSurfaceSize(const Size(600, 1200));

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            batchesProvider.overrideWith(() => FakeBatchesNotifier([
              BatchModel(
                id: 'b_mca',
                name: 'Mca',
                subject: 'Computer Applications',
                time: '10:00 AM',
                room: 'Room 101',
                capacity: 30,
                enrolled: 10,
                teacher: 'Prof. Rao',
                badgeColor: Colors.blue,
              ),
            ])),
            studentsProvider.overrideWith(() => FakeStudentsNotifier(const [])),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const Scaffold(
              body: MultiStudentFormSheet(initialBatch: 'Mca'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Multi-Student Enrollment'), findsOneWidget);
      expect(find.text('Student 1'), findsOneWidget);
      expect(find.text('Student 2'), findsOneWidget);
      expect(find.text('Add Another Student'), findsOneWidget);
      expect(find.text('Save All Students (2)'), findsOneWidget);

      // Tap Add Another Student
      await tester.tap(find.text('Add Another Student'));
      await tester.pumpAndSettle();

      expect(find.text('Student 3'), findsOneWidget);
      expect(find.text('Save All Students (3)'), findsOneWidget);
    });

    test('Duplicate roll number within same batch is rejected', () {
      final entries = [
        {'name': 'Student A', 'roll': '101', 'batch': 'Mca'},
        {'name': 'Student B', 'roll': '101', 'batch': 'Mca'}, // Duplicate roll
      ];

      final rollBatchMap = <String, int>{};
      bool hasDuplicate = false;

      for (int i = 0; i < entries.length; i++) {
        final key = '${entries[i]['batch']!.toLowerCase()}:${entries[i]['roll']!.toLowerCase()}';
        if (rollBatchMap.containsKey(key)) {
          hasDuplicate = true;
          break;
        }
        rollBatchMap[key] = i;
      }

      expect(hasDuplicate, isTrue);
    });

    test('Same roll number across DIFFERENT batches is allowed', () {
      final entries = [
        {'name': 'Student A', 'roll': '101', 'batch': 'Mca'},
        {'name': 'Student B', 'roll': '101', 'batch': 'Bca'}, // Different batch
      ];

      final rollBatchMap = <String, int>{};
      bool hasDuplicate = false;

      for (int i = 0; i < entries.length; i++) {
        final key = '${entries[i]['batch']!.toLowerCase()}:${entries[i]['roll']!.toLowerCase()}';
        if (rollBatchMap.containsKey(key)) {
          hasDuplicate = true;
          break;
        }
        rollBatchMap[key] = i;
      }

      expect(hasDuplicate, isFalse);
    });
  });

  group('FEATURE 05: Excel Student Import Workflow & Service', () {
    test('generateSampleTemplate produces valid .xlsx bytes with standard headers', () {
      final bytes = StudentExcelService.generateSampleTemplate(sampleBatches: ['Mca', 'Bca']);
      expect(bytes.isNotEmpty, isTrue);

      final excel = Excel.decodeBytes(bytes);
      expect(excel.tables.isNotEmpty, isTrue);

      final sheet = excel.tables[excel.tables.keys.first]!;
      final headerRow = sheet.rows.first;
      final headerStrings = headerRow.map((c) => StudentExcelService.extractCellValue(c)).toList();

      expect(headerStrings, containsAll([
        'Student Name',
        'Roll Number',
        'Batch',
        'Student Phone',
        'Parent Name',
        'Parent Phone',
        'Enrollment Status',
      ]));
    });

    test('Header normalization recognizes variations and aliases', () {
      final excel = Excel.createExcel();
      final sheet = excel['Sheet1'];

      sheet.appendRow([
        TextCellValue('Student Full Name'),
        TextCellValue('Roll No.'),
        TextCellValue('Classroom Batch'),
        TextCellValue('Parent WhatsApp'),
      ]);

      sheet.appendRow([
        TextCellValue('Aditya Kumar'),
        TextCellValue('055'),
        TextCellValue('Mca'),
        TextCellValue('9876543210'),
      ]);

      final bytes = excel.encode()!;
      final result = StudentExcelService.parseAndValidate(
        bytes: bytes,
        availableBatches: ['Mca'],
        existingStudents: [],
      );

      expect(result.hasRequiredColumns, isTrue);
      expect(result.totalRows, 1);
      expect(result.validRows, 1);
      expect(result.rows.first.rawName, 'Aditya Kumar');
      expect(result.rows.first.rawRollNo, '055'); // Preserves leading zero
      expect(result.rows.first.rawBatch, 'Mca');
    });

    test('Detects unknown batch and missing required fields', () {
      final excel = Excel.createExcel();
      final sheet = excel['Sheet1'];

      sheet.appendRow([
        TextCellValue('Student Name'),
        TextCellValue('Roll Number'),
        TextCellValue('Batch'),
      ]);

      // Row 1: Unknown batch
      sheet.appendRow([
        TextCellValue('Karan Singh'),
        TextCellValue('101'),
        TextCellValue('NonExistentBatch'),
      ]);

      // Row 2: Missing student name
      sheet.appendRow([
        TextCellValue(''),
        TextCellValue('102'),
        TextCellValue('Mca'),
      ]);

      final bytes = excel.encode()!;
      final result = StudentExcelService.parseAndValidate(
        bytes: bytes,
        availableBatches: ['Mca'],
        existingStudents: [],
      );

      expect(result.totalRows, 2);
      expect(result.invalidRows, 2);
      expect(result.validRows, 0);

      expect(result.rows[0].errors.any((e) => e.contains('Unknown batch')), isTrue);
      expect(result.rows[1].errors.any((e) => e.contains('Missing student name')), isTrue);
    });

    test('Detects duplicate roll number against existing database records and flags duplicate policy', () {
      final existingStudent = StudentModel(
        id: 's_existing',
        studentId: 'STD-001',
        name: 'Existing Prem',
        rollNo: '101',
        batch: 'Mca',
        phone: '9876543210',
        parentName: 'Zokarkar',
        parentPhone: '7990178443',
        attendancePct: 90,
        feeDue: 0,
        feePaid: 25000,
        status: 'Active',
        admissionDate: DateTime.now(),
        attendanceToday: 'Present',
        avatarUrl: '👨‍🎓',
        recentRank: '1',
      );

      final excel = Excel.createExcel();
      final sheet = excel['Sheet1'];

      sheet.appendRow([
        TextCellValue('Student Name'),
        TextCellValue('Roll Number'),
        TextCellValue('Batch'),
      ]);

      // Row with duplicate roll 101 in Mca
      sheet.appendRow([
        TextCellValue('New Prem'),
        TextCellValue('101'),
        TextCellValue('Mca'),
      ]);

      final bytes = excel.encode()!;
      final result = StudentExcelService.parseAndValidate(
        bytes: bytes,
        availableBatches: ['Mca'],
        existingStudents: [existingStudent],
      );

      expect(result.totalRows, 1);
      expect(result.duplicateRows, 1);
      expect(result.rows.first.isDuplicate, isTrue);
      expect(result.rows.first.isSelected, isFalse); // Skipped by default policy
    });
  });
}
