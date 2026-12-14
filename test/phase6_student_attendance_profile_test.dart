import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ryubreedacedemia/core/attendance/attendance_summary.dart';
import 'package:ryubreedacedemia/database/sqlite_service.dart';
import 'package:ryubreedacedemia/features/students/presentation/student_details_screen.dart';
import 'package:ryubreedacedemia/models/attendance_model.dart';
import 'package:ryubreedacedemia/models/fee_model.dart';
import 'package:ryubreedacedemia/models/student_model.dart';
import 'package:ryubreedacedemia/providers/app_providers.dart';
import 'package:ryubreedacedemia/providers/fee_structures_provider.dart';
import 'package:ryubreedacedemia/providers/students_provider.dart';
import 'package:ryubreedacedemia/repositories/attendance_repository.dart';
import 'package:ryubreedacedemia/theme/app_theme.dart';

class _TestStudentsNotifier extends StudentsNotifier {
  final List<StudentModel> _items;
  _TestStudentsNotifier(this._items);
  @override
  Future<List<StudentModel>> build() async => _items;
}

class _TestFeeStructuresNotifier extends FeeStructuresNotifier {
  @override
  Future<List<FeeStructureModel>> build() async => const [];
}

class _TestFeePaymentsNotifier extends FeePaymentsNotifier {
  @override
  Future<List<FeePaymentModel>> build() async => const [];
}

StudentModel _stu({
  String id = 'stu_att_1',
  String studentId = 'STD-ATT-1',
  String name = 'Meera Krishnan',
}) {
  return StudentModel(
    id: id,
    studentId: studentId,
    name: name,
    batch: 'Batch A',
    batchId: 'b_a',
    rollNo: '101',
    phone: '9876543210',
    parentName: 'Krishnan',
    parentPhone: '9876543211',
    attendancePct: 0.0,
    feeDue: 0.0,
    feePaid: 0.0,
    status: 'Active',
    admissionDate: DateTime(2026, 1, 1),
    attendanceToday: 'Present',
    avatarUrl: '',
    recentRank: '#1',
  );
}

AttendanceRecordModel _att({
  required String id,
  String studentId = 'stu_att_1',
  String batch = 'Batch A',
  String date = '2026-05-01',
  String status = 'Present',
  int markedAtMs = 1000,
}) {
  return AttendanceRecordModel(
    id: id,
    studentId: studentId,
    studentName: 'Meera Krishnan',
    batch: batch,
    date: date,
    status: status,
    markedBy: 'Admin',
    markedAt: DateTime.fromMillisecondsSinceEpoch(markedAtMs),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  group('Phase 6: AttendanceAccounting deterministic rules', () {
    test('1. Empty attendance returns null percentage and No attendance recorded (not 0%)', () {
      final s = _stu();
      final summary = AttendanceAccounting.calculate(student: s, records: const []);
      expect(summary.hasData, isFalse);
      expect(summary.totalSessions, 0);
      expect(summary.attendancePct, isNull);
      expect(summary.formattedPercentage, 'No attendance recorded');
      expect(summary.recentHistory, isEmpty);
    });

    test('2. Present, Absent, Late, and Excused calculations match parity spec', () {
      final s = _stu();
      final summary = AttendanceAccounting.calculate(
        student: s,
        records: [
          _att(id: 'a1', date: '2026-05-01', status: 'Present'),
          _att(id: 'a2', date: '2026-05-02', status: 'Late'),
          _att(id: 'a3', date: '2026-05-03', status: 'Absent'),
          _att(id: 'a4', date: '2026-05-04', status: 'Excused'),
        ],
      );

      expect(summary.hasData, isTrue);
      expect(summary.presentCount, 1);
      expect(summary.lateCount, 1);
      expect(summary.absentCount, 1);
      expect(summary.excusedCount, 1);
      expect(summary.totalSessions, 3);
      expect(summary.attendancePct, 66.7);
      expect(summary.formattedPercentage, '66.7%');
      expect(summary.latestDate, '2026-05-04');
      expect(summary.latestStatus, 'Excused');
    });

    test('3. Duplicate (date, batch) records keep latest markedAt; multi-batch same date stays distinct', () {
      final s = _stu();
      final summary = AttendanceAccounting.calculate(
        student: s,
        records: [
          _att(id: 'a_old', date: '2026-05-10', batch: 'Batch A', status: 'Absent', markedAtMs: 1000),
          _att(id: 'a_new', date: '2026-05-10', batch: 'Batch A', status: 'Present', markedAtMs: 5000),
          _att(id: 'a_b2', date: '2026-05-10', batch: 'Batch B', status: 'Late', markedAtMs: 2000),
        ],
      );

      expect(summary.totalSessions, 2);
      expect(summary.presentCount, 1);
      expect(summary.lateCount, 1);
      expect(summary.absentCount, 0);
      expect(summary.attendancePct, 100.0);
    });

    test('4. Excludes malformed dates/statuses and other students, matches studentId code', () {
      final s = _stu(id: 'doc_1', studentId: 'STD-99');
      final summary = AttendanceAccounting.calculate(
        student: s,
        records: [
          _att(id: 'a1', studentId: 'STD-99', date: '2026-06-30T23:55:00Z', status: 'present'),
          _att(id: 'a_bad_date', studentId: 'doc_1', date: 'not-a-date', status: 'Present'),
          _att(id: 'a_bad_status', studentId: 'doc_1', date: '2026-07-01', status: 'Unknown'),
          _att(id: 'a_other', studentId: 'other_stu', date: '2026-07-01', status: 'Absent'),
        ],
      );

      expect(summary.totalSessions, 1);
      expect(summary.presentCount, 1);
      expect(summary.recentHistory.first.date, '2026-06-30');
    });
  });

  group('Phase 6: AttendanceRepository.getByStudent SQLite isolation & index query', () {
    late Database db;
    late SQLiteService dbService;
    late AttendanceRepository repo;
    const instA = 'inst_p6_a';
    const instB = 'inst_p6_b';

    setUp(() async {
      db = await openDatabase(
        inMemoryDatabasePath,
        version: 1,
        singleInstance: false,
        onCreate: (d, v) async => d.execute('PRAGMA foreign_keys = ON;'),
      );
      dbService = SQLiteService();
      dbService.activeInstituteId = instA;
      dbService.setDatabaseForTesting(db);
      await dbService.createAllTablesForTesting(db);
      await dbService.ensureInstituteExists(instA);
      await dbService.ensureInstituteExists(instB);

      final now = DateTime.now().millisecondsSinceEpoch;
      await db.insert('AttendanceRecords', {
        'id': 'att_a1',
        'instituteId': instA,
        'studentId': 'stu_1',
        'studentName': 'Student 1',
        'batch': 'Batch A',
        'date': '2026-05-01',
        'status': 'Present',
        'markedBy': 'Admin',
        'markedAt': now,
        'syncStatus': 1,
        'lastModified': now,
      });
      await db.insert('AttendanceRecords', {
        'id': 'att_b1',
        'instituteId': instB,
        'studentId': 'stu_1',
        'studentName': 'Other Inst Student',
        'batch': 'Batch A',
        'date': '2026-05-02',
        'status': 'Absent',
        'markedBy': 'Admin',
        'markedAt': now,
        'syncStatus': 1,
        'lastModified': now,
      });

      repo = AttendanceRepository();
    });

    tearDown(() async {
      dbService.setDatabaseForTesting(null);
      await db.close();
    });

    test('5. getByStudent returns only active institute records for student', () async {
      final res = await repo.getByStudent('stu_1');
      expect(res.length, 1);
      expect(res.first.id, 'att_a1');
      expect(res.first.status, 'Present');
    });
  });

  group('Phase 6: StudentDetailsScreen attendance widget', () {
    testWidgets('6. Displays Attendance Overview and Recent Attendance History', (tester) async {
      final student = _stu();
      final att = [
        _att(id: 'a1', date: '2026-05-10', status: 'Present', markedAtMs: 2000),
        _att(id: 'a2', date: '2026-05-09', status: 'Absent', markedAtMs: 1000),
      ];

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            studentsProvider.overrideWith(() => _TestStudentsNotifier([student])),
            feeStructuresProvider.overrideWith(() => _TestFeeStructuresNotifier()),
            feePaymentsProvider.overrideWith(() => _TestFeePaymentsNotifier()),
            studentAttendanceProvider((id: student.id, studentId: student.studentId))
                .overrideWith((ref) async => att),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: StudentDetailsScreen(student: student),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Attendance Overview'), findsOneWidget);
      expect(find.text('50.0%'), findsOneWidget);
      expect(find.text('Recent Attendance History'), findsOneWidget);
      expect(find.text('2026-05-10 • Batch A'), findsOneWidget);
    });
  });
}

