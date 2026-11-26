import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ryubreedacedemia/core/security/data_cipher.dart';
import 'package:ryubreedacedemia/database/sqlite_service.dart';
import 'package:ryubreedacedemia/providers/academics_provider.dart';
import 'package:ryubreedacedemia/providers/app_providers.dart';
import 'package:ryubreedacedemia/providers/attendance_provider.dart';
import 'package:ryubreedacedemia/providers/fee_structures_provider.dart';
import 'package:ryubreedacedemia/providers/students_provider.dart';
import 'package:ryubreedacedemia/repositories/attendance_repository.dart';
import 'package:ryubreedacedemia/repositories/fee_repository.dart';
import 'package:ryubreedacedemia/repositories/scheduling_repository.dart';
import 'package:ryubreedacedemia/repositories/staff_repository.dart';
import 'package:ryubreedacedemia/repositories/student_repository.dart';
import 'package:ryubreedacedemia/screens/parent_student_portal.dart';
import 'package:ryubreedacedemia/screens/portal_login_screen.dart';
import 'package:ryubreedacedemia/services/backup_service.dart';
import 'package:ryubreedacedemia/state/app_state.dart';

class _FakeStudentsNotifier extends StudentsNotifier {
  final List<StudentModel> items;
  _FakeStudentsNotifier(this.items);
  @override
  Future<List<StudentModel>> build() async => items;
}

class _FakeAttendanceNotifier extends AttendanceRecordsNotifier {
  final List<AttendanceRecordModel> items;
  _FakeAttendanceNotifier(this.items);
  @override
  Future<List<AttendanceRecordModel>> build() async => items;
}

class _FakeFeePaymentsNotifier extends FeePaymentsNotifier {
  final List<FeePaymentModel> items;
  _FakeFeePaymentsNotifier(this.items);
  @override
  Future<List<FeePaymentModel>> build() async => items;
}

class _FakeHomeworksNotifier extends HomeworksNotifier {
  @override
  Future<List<HomeworkModel>> build() async => [];
}

class _FakeTestsNotifier extends TestsNotifier {
  @override
  Future<List<TestModel>> build() async => [];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Database db;
  late SQLiteService dbService;

  setUp(() async {
    DataCipher.configureInstituteKey(null);
    db = await openDatabase(
      inMemoryDatabasePath,
      version: 6,
      onCreate: (d, version) async {
        await d.execute('PRAGMA foreign_keys = ON;');
        await SQLiteService().createAllTablesForTesting(d);
      },
    );
    dbService = SQLiteService();
    dbService.setDatabaseForTesting(db);
    dbService.activeInstituteId = 'inst_A';
    await dbService.ensureInstituteExists('inst_A', name: 'Institute A', email: 'a@test.com');
    await dbService.ensureInstituteExists('inst_B', name: 'Institute B', email: 'b@test.com');
  });

  tearDown(() async {
    DataCipher.configureInstituteKey(null);
    dbService.activeInstituteId = null;
    dbService.setDatabaseForTesting(null);
    await db.close();
  });

  group('Multi-tenant isolation & backup/restore fixes', () {
    test('Staff, Timetable & Holidays are isolated per institute and included in full backups', () async {
      final staffRepo = StaffRepository(dbService: dbService);
      final schedRepo = SchedulingRepository(dbService: dbService);

      dbService.activeInstituteId = 'inst_A';
      await staffRepo.addStaff(StaffModel(
        id: 'st_a1',
        name: 'Prof. Alpha',
        email: 'alpha@a.edu',
        phone: '9990001111',
        role: 'teacher',
        batchIds: const ['b1'],
        isActive: true,
        createdAt: DateTime(2026, 1, 1),
      ));
      await schedRepo.addTimetableSlot(const TimetableSlotModel(
        id: 'tt_a1',
        batchId: 'b1',
        batchName: 'Batch A',
        dayOfWeek: 'Monday',
        startTime: '09:00 AM',
        endTime: '10:00 AM',
        subject: 'Physics',
        teacherName: 'Prof. Alpha',
        room: 'R101',
      ));
      await schedRepo.addHoliday(HolidayModel(
        id: 'hol_a1',
        name: 'Republic Day',
        date: '2026-01-26',
        type: 'National',
        description: 'Holiday',
      ));

      // Switch to Institute B: must NOT see Institute A's settings
      dbService.activeInstituteId = 'inst_B';
      expect(await staffRepo.getAllStaff(), isEmpty);
      expect(await schedRepo.getTimetableSlots(), isEmpty);
      expect(await schedRepo.getHolidays(), isEmpty);

      // Export backup for Institute A and verify canonical settings keys are preserved
      dbService.activeInstituteId = 'inst_A';
      final backup = await BackupService.instance.exportFullBackup(
        instituteId: 'inst_A',
        instituteName: 'Institute A',
      );
      final exportedSettings = backup['settings'] as Map<String, dynamic>;
      expect(exportedSettings.containsKey('staff_directory'), isTrue);
      expect(exportedSettings.containsKey('institute_timetable'), isTrue);
      expect(exportedSettings.containsKey('institute_holidays'), isTrue);

      // Restore into clean database under Institute C
      final cleanDb = await openDatabase(
        inMemoryDatabasePath,
        version: 6,
        onCreate: (d, version) async {
          await d.execute('PRAGMA foreign_keys = ON;');
          await SQLiteService().createAllTablesForTesting(d);
        },
      );
      addTearDown(cleanDb.close);
      dbService.setDatabaseForTesting(cleanDb);
      dbService.activeInstituteId = 'inst_C';

      final importRes = await BackupService.instance.importFullBackup(
        backup,
        instituteId: 'inst_C',
        mode: BackupRestoreMode.replace,
      );
      expect(importRes.success, isTrue);

      final restoredStaff = await StaffRepository(dbService: dbService).getAllStaff();
      final restoredSlots = await SchedulingRepository(dbService: dbService).getTimetableSlots();
      final restoredHolidays = await SchedulingRepository(dbService: dbService).getHolidays();
      expect(restoredStaff.map((s) => s.name), ['Prof. Alpha']);
      expect(restoredSlots.map((s) => s.subject), ['Physics']);
      expect(restoredHolidays.map((h) => h.name), ['Republic Day']);

      // Rebind to original db for tearDown
      dbService.setDatabaseForTesting(db);
    });
  });

  group('Tombstones, transactions & field decoding fixes', () {
    test('Notifier delete methods automatically record tombstones for active institute', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      await container.read(batchesProvider.notifier).addBatch(BatchModel(
        id: 'bat_t1',
        name: 'Batch 1',
        subject: 'Math',
        time: '10:00 AM',
        room: 'R1',
        capacity: 30,
        enrolled: 0,
        teacher: 'Admin',
        badgeColor: const Color(0xFF10B981),
      ));
      await container.read(homeworksProvider.notifier).addHomework(HomeworkModel(
        id: 'hw_t1',
        title: 'HW 1',
        batch: 'Batch 1',
        subject: 'Math',
        deadline: '2026-12-01',
        submitted: 0,
        total: 10,
        attachments: const [],
      ));
      await container.read(testsProvider.notifier).addTest(TestModel(
        id: 'tst_t1',
        title: 'Test 1',
        subject: 'Math',
        batch: 'Batch 1',
        date: '2026-12-02',
        totalMarks: 50,
        avgScore: 0,
        topPerformer: '-',
        status: 'scheduled',
      ));
      await container.read(noticesProvider.notifier).addNotice(NoticeModel(
        id: 'not_t1',
        title: 'Notice',
        message: 'Body',
        date: '2026-11-26',
        target: 'all',
      ));
      await container.read(feeStructuresProvider.notifier).addFeeStructure(FeeStructureModel(
        id: 'fs_t1',
        batchId: 'bat_t1',
        batchName: 'Batch 1',
        amount: 500,
        frequency: 'monthly',
        dueDay: 5,
        description: 'Monthly tuition',
      ));

      await container.read(homeworksProvider.notifier).deleteHomework('hw_t1');
      await container.read(testsProvider.notifier).deleteTest('tst_t1');
      await container.read(noticesProvider.notifier).deleteNotice('not_t1');
      await container.read(feeStructuresProvider.notifier).deleteFeeStructure('fs_t1');
      await container.read(batchesProvider.notifier).deleteBatch('bat_t1');

      final tombstones = await db.query('DeletedRecords', where: 'instituteId = ?', whereArgs: ['inst_A']);
      final deletedTables = tombstones.map((r) => '${r['tableName']}:${r['recordId']}').toSet();
      expect(deletedTables, containsAll([
        'Homework:hw_t1',
        'Tests:tst_t1',
        'Notices:not_t1',
        'FeeStructures:fs_t1',
        'Batches:bat_t1',
      ]));
    });

    test('NotificationsNotifier decodes JSON string readBy without TypeError and records deletion tombstone', () async {
      await db.insert('Notifications', {
        'id': 'notif_str_1',
        'instituteId': 'inst_A',
        'title': 'Alert',
        'message': 'Test',
        'type': 'general',
        'target': 'all',
        'scheduledAt': 1000,
        'isRead': 0,
        'createdAt': 1000,
        'readBy': jsonEncode({'s1': 1700000000000}),
        'syncStatus': 0,
        'lastModified': 1000,
      });

      final container = ProviderContainer();
      addTearDown(container.dispose);

      final items = await container.read(notificationsProvider.future);
      expect(items.length, 1);
      expect(items.first.readBy.containsKey('s1'), isTrue);

      await container.read(notificationsProvider.notifier).deleteNotification('notif_str_1');
      final tombstones = await db.query('DeletedRecords', where: 'recordId = ?', whereArgs: ['notif_str_1']);
      expect(tombstones.length, 1);
    });

    test('FeeRepository & FeePaymentsNotifier map completed to success and encrypt updateFeePayment', () async {
      await db.insert('FeePayments', {
        'id': 'pay_completed_1',
        'instituteId': 'inst_A',
        'studentId': 's1',
        'studentName': 'Aarav',
        'batch': 'Batch 1',
        'amount': 1200.0,
        'paymentMethod': 'upi',
        'receiptNo': 'REC-001',
        'paymentDate': 1700000000000,
        'notes': DataCipher.encrypt('Paid in full'),
        'status': 'completed',
        'syncStatus': 0,
        'lastModified': 1000,
      });

      final repoPayments = await FeeRepository(dbService: dbService).getAllPayments();
      expect(repoPayments.single.status, FeePaymentStatus.success);

      final container = ProviderContainer();
      addTearDown(container.dispose);
      final providerPayments = await container.read(feePaymentsProvider.future);
      expect(providerPayments.single.status, FeePaymentStatus.success);

      final updated = FeePaymentModel(
        id: 'pay_completed_1',
        studentId: 's1',
        studentName: 'Aarav',
        batch: 'Batch 1',
        amount: 1200.0,
        paymentDate: DateTime.fromMillisecondsSinceEpoch(1700000000000),
        paymentMethod: 'upi',
        receiptNo: 'REC-001',
        notes: 'Sensitive bank ref XYZ',
        status: FeePaymentStatus.success,
        gatewayTxnId: 'txn_secret_99',
        razorpayPaymentId: 'pay_rzp_88',
      );
      await container.read(feePaymentsProvider.notifier).updateFeePayment(updated);

      final rawRow = (await db.query('FeePayments', where: 'id = ?', whereArgs: ['pay_completed_1'])).single;
      expect((rawRow['notes'] as String).startsWith('ENC:'), isTrue);
      expect((rawRow['gatewayTxnId'] as String).startsWith('ENC:'), isTrue);
      expect((rawRow['razorpayPaymentId'] as String).startsWith('ENC:'), isTrue);
      expect(DataCipher.decrypt(rawRow['notes'] as String), 'Sensitive bank ref XYZ');

      await container.read(feePaymentsProvider.notifier).deleteFeePayment('pay_completed_1');
      final tombstones = await db.query('DeletedRecords', where: 'recordId = ?', whereArgs: ['pay_completed_1']);
      expect(tombstones.length, 1);
    });

    test('StudentRepository atomic admission persists instituteId & updates batch enrollment', () async {
      await db.insert('Batches', {
        'id': 'bat_admit_1',
        'instituteId': 'inst_A',
        'name': 'Science X',
        'subject': 'Science',
        'time': '9:00 AM',
        'room': 'R1',
        'capacity': 30,
        'enrolled': 0,
        'teacher': 'Dr. Rao',
        'syncStatus': 0,
        'lastModified': 1000,
      });

      final repo = StudentRepository();
      await repo.admitStudentWithBatchUpdate(
        StudentModel(
          id: 'stu_a1',
          studentId: 'STD-001',
          name: 'Rohan',
          batch: 'Science X',
          rollNo: '1',
          phone: '9876543210',
          parentName: 'Parent R',
          parentPhone: '9876543211',
          attendancePct: 100,
          feeDue: 0,
          feePaid: 0,
          status: 'Active',
          admissionDate: DateTime(2026, 1, 1),
          avatarUrl: 'S',
          recentRank: '-',
        ),
        'bat_admit_1',
      );

      final batchRow = (await db.query('Batches', where: 'id = ?', whereArgs: ['bat_admit_1'])).single;
      final stuRow = (await db.query('Students', where: 'id = ?', whereArgs: ['stu_a1'])).single;
      expect(stuRow['instituteId'], 'inst_A');
      expect(batchRow['enrolled'], 1);
    });

    test('AttendanceRepository records tombstone when replacing record ID for same student and date', () async {
      final attRepo = AttendanceRepository();
      final oldRec = AttendanceRecordModel(
        id: 'ATT_LEGACY_RANDOM',
        studentId: 'stu_1',
        studentName: 'Aarav',
        batch: 'Batch 1',
        date: '2026-11-26',
        status: 'Present',
        markedBy: 'Admin',
        markedAt: DateTime(2026, 11, 26),
      );
      await attRepo.saveBatchAttendance(records: [oldRec], instituteId: 'inst_A');

      final replacement = AttendanceRecordModel(
        id: 'ATT_stu_1_2026-11-26',
        studentId: 'stu_1',
        studentName: 'Aarav',
        batch: 'Batch 1',
        date: '2026-11-26',
        status: 'Absent',
        markedBy: 'Admin',
        markedAt: DateTime(2026, 11, 26),
      );
      await attRepo.saveBatchAttendance(records: [replacement], instituteId: 'inst_A');

      final rows = await db.query('AttendanceRecords', where: 'instituteId = ?', whereArgs: ['inst_A']);
      expect(rows.length, 1);
      expect(rows.single['id'], 'ATT_stu_1_2026-11-26');
      expect(rows.single['status'], 'Absent');

      final tombstones = await db.query('DeletedRecords', where: 'recordId = ?', whereArgs: ['ATT_LEGACY_RANDOM']);
      expect(tombstones.length, 1);
    });
  });

  group('Security & Portal fixes', () {
    test('DataCipher derives institute-scoped keys and preserves legacy decryption compatibility', () {
      DataCipher.configureInstituteKey(null);
      final legacyCipher = DataCipher.encrypt('Legacy Secret');

      DataCipher.configureInstituteKey('inst_A');
      final instACipher = DataCipher.encrypt('Institute A Secret');
      expect(DataCipher.decrypt(instACipher), 'Institute A Secret');
      expect(DataCipher.decrypt(legacyCipher), 'Legacy Secret');

      DataCipher.configureInstituteKey('inst_B');
      expect(DataCipher.decrypt(instACipher), isNull);
    });

    testWidgets('ParentStudentPortal rejects unmatched Student ID without leaking another student', (tester) async {
      final state = AppState();
      final realStudent = StudentModel(
        id: 'STU-REAL-1',
        studentId: 'STD-101',
        name: 'Priya',
        batch: 'Batch 1',
        rollNo: '101',
        phone: '9999999999',
        parentName: 'Meena',
        parentPhone: '8888888888',
        attendancePct: 90,
        feeDue: 500,
        feePaid: 1000,
        status: 'Active',
        admissionDate: DateTime(2026, 1, 1),
        avatarUrl: 'P',
        recentRank: '1',
      );
      state.loginPortalUser(PortalUser(
        id: 'portal_wrong',
        name: 'Stranger',
        role: UserRole.parent,
        studentId: 'STD-999-NONEXISTENT',
      ));

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            studentsProvider.overrideWith(() => _FakeStudentsNotifier([realStudent])),
            attendanceRecordsProvider.overrideWith(() => _FakeAttendanceNotifier([
              AttendanceRecordModel(
                id: 'ATT_1',
                studentId: 'STU-REAL-1',
                studentName: 'Priya',
                batch: 'Batch 1',
                date: '2026-11-26',
                status: 'Present',
                markedBy: 'Admin',
                markedAt: DateTime(2026, 11, 26),
              ),
            ])),
            feePaymentsProvider.overrideWith(() => _FakeFeePaymentsNotifier([])),
            homeworksProvider.overrideWith(() => _FakeHomeworksNotifier()),
            testsProvider.overrideWith(() => _FakeTestsNotifier()),
          ],
          child: MaterialApp(home: ParentStudentPortal(state: state)),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('No Student Linked'), findsOneWidget);
      expect(find.text('Priya'), findsNothing);
    });

    testWidgets('ParentStudentPortal matches attendance stored under student.id', (tester) async {
      final state = AppState();
      final realStudent = StudentModel(
        id: 'STU-REAL-1',
        studentId: 'STD-101',
        name: 'Priya',
        batch: 'Batch 1',
        rollNo: '101',
        phone: '9999999999',
        parentName: 'Meena',
        parentPhone: '8888888888',
        attendancePct: 100,
        feeDue: 500,
        feePaid: 1000,
        status: 'Active',
        admissionDate: DateTime(2026, 1, 1),
        avatarUrl: 'P',
        recentRank: '1',
      );
      state.loginPortalUser(PortalUser(
        id: 'portal_stu_1',
        name: 'Priya',
        role: UserRole.student,
        studentId: 'STD-101',
      ));

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            studentsProvider.overrideWith(() => _FakeStudentsNotifier([realStudent])),
            attendanceRecordsProvider.overrideWith(() => _FakeAttendanceNotifier([
              AttendanceRecordModel(
                id: 'ATT_1',
                studentId: 'STU-REAL-1',
                studentName: 'Priya',
                batch: 'Batch 1',
                date: '2026-11-26',
                status: 'Present',
                markedBy: 'Admin',
                markedAt: DateTime(2026, 11, 26),
              ),
            ])),
            feePaymentsProvider.overrideWith(() => _FakeFeePaymentsNotifier([
              FeePaymentModel(
                id: 'PAY_1',
                studentId: 'STU-REAL-1',
                studentName: 'Priya',
                batch: 'Batch 1',
                amount: 1000,
                paymentDate: DateTime(2026, 11, 26),
                paymentMethod: 'Cash',
                receiptNo: 'RCP-1',
                status: FeePaymentStatus.success,
              ),
            ])),
            homeworksProvider.overrideWith(() => _FakeHomeworksNotifier()),
            testsProvider.overrideWith(() => _FakeTestsNotifier()),
          ],
          child: MaterialApp(home: ParentStudentPortal(state: state)),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('100.0%'), findsOneWidget);
      expect(find.text('₹1000'), findsOneWidget);
    });

    testWidgets('PortalLoginScreen rejects invalid Student ID against local database', (tester) async {
      final state = AppState();
      final realStudent = StudentModel(
        id: 'STU-REAL-1',
        studentId: 'STD-101',
        name: 'Priya',
        batch: 'Batch 1',
        rollNo: '101',
        phone: '9999999999',
        parentName: 'Meena',
        parentPhone: '8888888888',
        attendancePct: 90.0,
        feeDue: 500.0,
        feePaid: 1000.0,
        status: 'Active',
        admissionDate: DateTime(2026, 1, 1),
        attendanceToday: 'Present',
        avatarUrl: 'P',
        recentRank: '1',
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            studentsProvider.overrideWith(() => _FakeStudentsNotifier([realStudent])),
          ],
          child: MaterialApp(home: PortalLoginScreen(state: state)),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.widgetWithText(TextFormField, 'Full Name'), 'Fake User');
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Your Student ID or Roll No (e.g., STD-001)'),
        'WRONG-ID',
      );
      await tester.ensureVisible(find.text('Enter Portal'));
      await tester.tap(find.text('Enter Portal'));
      await tester.pumpAndSettle();

      expect(state.isPortalLoggedIn, isFalse);
      expect(find.textContaining('Could not verify Student ID'), findsOneWidget);
    });
  });
}
