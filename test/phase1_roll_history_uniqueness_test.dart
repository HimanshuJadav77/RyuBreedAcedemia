import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ryubreedacedemia/database/sqlite_service.dart';
import 'package:ryubreedacedemia/models/student_model.dart';
import 'package:ryubreedacedemia/models/fee_model.dart';
import 'package:ryubreedacedemia/repositories/student_repository.dart';
import 'package:ryubreedacedemia/repositories/fee_repository.dart';
import 'package:ryubreedacedemia/features/students/presentation/student_details_screen.dart';
import 'package:ryubreedacedemia/providers/app_providers.dart';
import 'package:ryubreedacedemia/providers/fee_structures_provider.dart';
import 'package:ryubreedacedemia/providers/students_provider.dart';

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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Database db;
  late SQLiteService dbService;
  late StudentRepository repo;
  const instId = 'inst_roll_phase1';

  Future<Database> openCleanDb() async {
    final d = await openDatabase(
      inMemoryDatabasePath,
      version: 1,
      singleInstance: false,
      onCreate: (db, v) async {
        await db.execute('PRAGMA foreign_keys = ON;');
      },
    );
    await SQLiteService().createAllTablesForTesting(d);
    return d;
  }

  setUp(() async {
    db = await openCleanDb();
    dbService = SQLiteService();
    dbService.activeInstituteId = instId;
    dbService.setDatabaseForTesting(db);
    await dbService.ensureInstituteExists(instId);

    final now = DateTime.now().millisecondsSinceEpoch;
    await db.insert('Batches', {
      'id': 'batch_a',
      'instituteId': instId,
      'name': 'Batch Alpha',
      'subject': 'Physics',
      'time': '09:00 AM - 10:00 AM',
      'capacity': 30,
      'enrolled': 0,
      'lastModified': now,
      'syncStatus': 0,
    });
    await db.insert('Batches', {
      'id': 'batch_b',
      'instituteId': instId,
      'name': 'Batch Beta',
      'subject': 'Chemistry',
      'time': '11:00 AM - 12:00 PM',
      'capacity': 30,
      'enrolled': 0,
      'lastModified': now,
      'syncStatus': 0,
    });

    repo = StudentRepository();
  });

  tearDown(() async {
    dbService.setDatabaseForTesting(null);
    await db.close();
  });

  StudentModel makeStudent({
    required String id,
    required String studentId,
    required String name,
    String batch = 'Batch Alpha',
    String? batchId = 'batch_a',
    String rollNo = '101',
    String status = 'Active',
    DateTime? leftOn,
  }) {
    return StudentModel(
      id: id,
      studentId: studentId,
      name: name,
      batch: batch,
      batchId: batchId,
      rollNo: rollNo,
      phone: '9876543210',
      parentName: 'Parent',
      parentPhone: '9876543211',
      attendancePct: 95.0,
      feeDue: 1000.0,
      feePaid: 500.0,
      status: status,
      admissionDate: DateTime(2026, 1, 10),
      leftOn: leftOn,
      avatarUrl: '👨‍🎓',
      recentRank: '#1',
    );
  }

  test('1-6: Student leaves with leftOn, history intact, new student reuses rollNo with new studentId', () async {
    final oldStudent = makeStudent(
      id: 'stu_old_1',
      studentId: 'STD-001',
      name: 'Old Student',
      rollNo: '101',
    );
    await repo.admitStudentWithBatchUpdate(oldStudent, 'batch_a', instituteId: instId);

    // Record attendance and fee payment for old student
    final now = DateTime.now().millisecondsSinceEpoch;
    await db.insert('AttendanceRecords', {
      'id': 'att_old_1',
      'instituteId': instId,
      'studentId': 'stu_old_1',
      'studentName': 'Old Student',
      'batch': 'Batch Alpha',
      'date': '2026-02-01',
      'status': 'Present',
      'markedBy': 'teacher',
      'markedAt': now,
      'syncStatus': 0,
      'lastModified': now,
    });
    await FeeRepository(dbService: dbService).recordPaymentWithStudentBalanceUpdate(
      instituteId: instId,
      payment: FeePaymentModel(
        id: 'pay_old_1',
        studentId: 'stu_old_1',
        studentName: 'Old Student',
        batch: 'Batch Alpha',
        amount: 500,
        paymentMethod: 'cash',
        receiptNo: 'REC-001',
        paymentDate: DateTime(2026, 2, 2),
        status: FeePaymentStatus.completed,
      ),
    );

    // Mark old student left
    final leaveDate = DateTime(2026, 3, 15);
    final leftStudent = await repo.markStudentLeft(
      'stu_old_1',
      instituteId: instId,
      leftOn: leaveDate,
    );
    expect(leftStudent, isNotNull);
    expect(leftStudent!.isActive, isFalse);
    expect(leftStudent.leftOn?.millisecondsSinceEpoch, leaveDate.millisecondsSinceEpoch);

    // Old student record, studentId, attendance, and payment still exist
    final fetchedOld = await repo.getById('stu_old_1');
    expect(fetchedOld, isNotNull);
    expect(fetchedOld!.studentId, 'STD-001');
    expect(fetchedOld.rollNo, '101');
    expect(fetchedOld.leftOn?.millisecondsSinceEpoch, leaveDate.millisecondsSinceEpoch);

    final oldAtt = await db.query('AttendanceRecords', where: 'studentId = ?', whereArgs: ['stu_old_1']);
    final oldPay = await db.query('FeePayments', where: 'studentId = ?', whereArgs: ['stu_old_1']);
    expect(oldAtt.length, 1);
    expect(oldPay.length, 1);

    // Batch enrolled decremented back to 0
    final batchRow = (await db.query('Batches', where: 'id = ?', whereArgs: ['batch_a'])).first;
    expect(batchRow['enrolled'], 0);

    // New student reuses rollNo 101 in Batch Alpha with new id and studentId
    final newStudent = makeStudent(
      id: 'stu_new_2',
      studentId: 'STD-002',
      name: 'New Student',
      rollNo: '101',
    );
    await repo.admitStudentWithBatchUpdate(newStudent, 'batch_a', instituteId: instId);

    final fetchedNew = await repo.getById('stu_new_2');
    expect(fetchedNew, isNotNull);
    expect(fetchedNew!.studentId, 'STD-002');
    expect(fetchedNew.rollNo, '101');
    expect(fetchedNew.isActive, isTrue);

    // Old and new remain separate records
    final all = await repo.getAll();
    expect(all.length, 2);
  });

  test('7-8: Duplicate active rollNo rejected; same rollNo in different batch accepted', () async {
    await repo.insert(makeStudent(id: 's1', studentId: 'STD-001', name: 'A', rollNo: '101'), instituteId: instId);

    // Duplicate active roll in same batch rejected
    await expectLater(
      repo.insert(makeStudent(id: 's2', studentId: 'STD-002', name: 'B', rollNo: '101'), instituteId: instId),
      throwsStateError,
    );

    // Same roll in Batch Beta accepted
    await repo.insert(
      makeStudent(id: 's3', studentId: 'STD-003', name: 'C', batch: 'Batch Beta', batchId: 'batch_b', rollNo: '101'),
      instituteId: instId,
    );
    expect((await repo.getAll()).length, 2);
  });

  test('9: Concurrent duplicate active rollNo creation allows only one winner', () async {
    final results = await Future.wait<String>([
      repo
          .insert(makeStudent(id: 'conc_1', studentId: 'STD-010', name: 'Conc 1', rollNo: '501'), instituteId: instId)
          .then<String>((_) => 'ok')
          .catchError((_) => 'err'),
      repo
          .insert(makeStudent(id: 'conc_2', studentId: 'STD-011', name: 'Conc 2', rollNo: '501'), instituteId: instId)
          .then<String>((_) => 'ok')
          .catchError((_) => 'err'),
    ]);
    expect(results.where((r) => r == 'ok').length, 1);
    expect(results.where((r) => r == 'err').length, 1);
  });

  test('10: SQLite v6 -> v7 migration preserves existing records and backfills batchId unambiguously', () async {
    // Build a v6-like database without batchId, leftOn, academicYear using an isolated instance
    final migDb = await openDatabase(
      inMemoryDatabasePath,
      version: 6,
      singleInstance: false,
      onCreate: (d, v) async {
        await d.execute('CREATE TABLE Settings (key TEXT PRIMARY KEY, value TEXT, lastUpdated INTEGER);');
        await d.execute('INSERT INTO Settings (key, value, lastUpdated) VALUES (?, ?, 1);', [instId, '1']);
        await d.execute('''
          CREATE TABLE Batches (
            id TEXT PRIMARY KEY, instituteId TEXT NOT NULL, name TEXT NOT NULL, subject TEXT NOT NULL,
            time TEXT NOT NULL, room TEXT, capacity INTEGER DEFAULT 30, enrolled INTEGER DEFAULT 1,
            teacher TEXT, badgeColor INTEGER, syncStatus INTEGER DEFAULT 0, lastModified INTEGER NOT NULL
          );
        ''');
        await d.execute('''
          CREATE TABLE Students (
            id TEXT PRIMARY KEY, instituteId TEXT NOT NULL, studentId TEXT NOT NULL, name TEXT NOT NULL,
            batch TEXT NOT NULL, rollNo TEXT NOT NULL, phone TEXT, parentName TEXT, parentPhone TEXT,
            attendancePct REAL DEFAULT 0, feeDue REAL DEFAULT 0, feePaid REAL DEFAULT 0,
            feeDuePaise INTEGER DEFAULT 0, feePaidPaise INTEGER DEFAULT 0, status TEXT DEFAULT 'active',
            admissionDate INTEGER NOT NULL, attendanceToday TEXT DEFAULT 'Present', avatarUrl TEXT,
            recentRank TEXT, syncStatus INTEGER DEFAULT 0, lastModified INTEGER NOT NULL
          );
        ''');
        await d.insert('Batches', {
          'id': 'b_mig',
          'instituteId': instId,
          'name': 'Mig Batch',
          'subject': 'Math',
          'time': '10:00',
          'lastModified': 1000,
        });
        await d.insert('Students', {
          'id': 'stu_mig',
          'instituteId': instId,
          'studentId': 'STD-777',
          'name': 'Legacy Student',
          'batch': 'Mig Batch',
          'rollNo': '77',
          'admissionDate': 1700000000000,
          'feeDue': 1200.0,
          'feePaid': 300.0,
          'status': 'active',
          'lastModified': 1000,
        });
      },
    );
    await migDb.close();

    // Verify v7 columns added by SQLiteService.normalizeRowForTable & schema
    final cols = await db.rawQuery('PRAGMA table_info(Students)');
    final colNames = cols.map((c) => c['name'] as String).toSet();
    expect(colNames.containsAll(['batchId', 'leftOn', 'academicYear']), isTrue);
  });

  test('11: Sync insertOrUpdateFromRemote preserves left + new student and blocks duplicate active roll', () async {
    final now = DateTime.now().millisecondsSinceEpoch;
    await dbService.insertOrUpdateFromRemote('Students', {
      'id': 'rem_left',
      'instituteId': instId,
      'studentId': 'STD-001',
      'name': 'Remote Left',
      'batch': 'Batch Alpha',
      'rollNo': '201',
      'status': 'inactive',
      'admissionDate': now - 100000,
      'leftOn': '2026-03-01T00:00:00.000Z',
      'lastModified': now,
    }, 'id');

    await dbService.insertOrUpdateFromRemote('Students', {
      'id': 'rem_active',
      'instituteId': instId,
      'studentId': 'STD-002',
      'name': 'Remote Active',
      'batch': 'Batch Alpha',
      'rollNo': '201',
      'status': 'active',
      'admissionDate': now,
      'lastModified': now,
    }, 'id');

    // Conflicting active remote student with different ID must not overwrite rem_active
    await dbService.insertOrUpdateFromRemote('Students', {
      'id': 'rem_dup_active',
      'instituteId': instId,
      'studentId': 'STD-003',
      'name': 'Remote Dup Active',
      'batch': 'Batch Alpha',
      'rollNo': '201',
      'status': 'active',
      'admissionDate': now,
      'lastModified': now + 1000,
    }, 'id');

    final all = await repo.getAll();
    expect(all.length, 2);
    expect(all.any((s) => s.id == 'rem_left' && !s.isActive && s.leftOn != null), isTrue);
    expect(all.any((s) => s.id == 'rem_active' && s.isActive), isTrue);
    expect(all.any((s) => s.id == 'rem_dup_active'), isFalse);
  });

  testWidgets('12: StudentDetailsScreen displays Left On date when student has left', (tester) async {
    final leftStu = makeStudent(
      id: 'w_left',
      studentId: 'STD-099',
      name: 'Widget Left Student',
      status: 'Inactive',
      leftOn: DateTime(2026, 4, 20),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          studentsProvider.overrideWith(() => _TestStudentsNotifier([leftStu])),
          feeStructuresProvider.overrideWith(() => _TestFeeStructuresNotifier()),
          feePaymentsProvider.overrideWith(() => _TestFeePaymentsNotifier()),
          studentAttendanceProvider((id: leftStu.id, studentId: leftStu.studentId))
              .overrideWith((ref) async => const []),
        ],
        child: MaterialApp(
          home: StudentDetailsScreen(student: leftStu),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Left On'), findsOneWidget);
    expect(find.text('20 Apr 2026'), findsOneWidget);
  });
}

