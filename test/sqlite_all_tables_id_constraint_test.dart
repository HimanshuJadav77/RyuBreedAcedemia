import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ryubreedacedemia/database/sqlite_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  group('SQLite All-Tables Creation & Unique ID Constraint Tests', () {
    late Database db;
    const now = 1797000000000;
    const instId = 'inst_test_1';

    setUp(() async {
      db = await openDatabase(
        inMemoryDatabasePath,
        version: 6,
        onConfigure: (database) async {
          await database.execute('PRAGMA foreign_keys = ON;');
        },
        onCreate: (database, version) async {
          await SQLiteService().createAllTablesForTesting(database);
        },
      );
      await db.insert('Settings', {
        'key': instId,
        'value': 'Test Institute',
        'lastUpdated': now,
      });
    });

    tearDown(() async {
      await db.close();
    });

    test('All 16 SQLite tables are created cleanly', () async {
      final rows = await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%'",
      );
      final tableNames = rows.map((r) => r['name'] as String).toSet();

      const expectedTables = {
        'Settings',
        'Students',
        'Batches',
        'Homework',
        'Tests',
        'Notices',
        'FeeStructures',
        'FeePayments',
        'AttendanceRecords',
        'HomeworkSubmissions',
        'StudyMaterials',
        'Chapters',
        'LessonPlans',
        'Notifications',
        'SyncLogs',
        'DeletedRecords',
      };

      expect(tableNames, containsAll(expectedTables));
      expect(tableNames.length, expectedTables.length);
    });

    Future<void> expectAcceptsDifferentIdAndRejectsSameId({
      required String table,
      required Map<String, Object?> firstRow,
      required Map<String, Object?> differentIdRow,
      required Map<String, Object?> duplicateIdRow,
    }) async {
      await db.insert(table, firstRow, conflictAlgorithm: ConflictAlgorithm.abort);
      await db.insert(table, differentIdRow, conflictAlgorithm: ConflictAlgorithm.abort);
      await expectLater(
        () => db.insert(table, duplicateIdRow, conflictAlgorithm: ConflictAlgorithm.abort),
        throwsA(isA<DatabaseException>()),
        reason: '$table must reject duplicate primary key ID',
      );
    }

    test('Settings accepts different keys and rejects duplicate key', () async {
      await expectAcceptsDifferentIdAndRejectsSameId(
        table: 'Settings',
        firstRow: {'key': 'cfg_1', 'value': 'a', 'lastUpdated': now},
        differentIdRow: {'key': 'cfg_2', 'value': 'b', 'lastUpdated': now},
        duplicateIdRow: {'key': 'cfg_1', 'value': 'c', 'lastUpdated': now},
      );
    });

    test('Students accepts different IDs and rejects duplicate ID', () async {
      await expectAcceptsDifferentIdAndRejectsSameId(
        table: 'Students',
        firstRow: {
          'id': 'stu_1',
          'instituteId': instId,
          'studentId': 'STD-001',
          'name': 'Alice Sharma',
          'batch': 'Batch A',
          'rollNo': '1',
          'admissionDate': now,
          'lastModified': now,
        },
        differentIdRow: {
          'id': 'stu_2',
          'instituteId': instId,
          'studentId': 'STD-002',
          'name': 'Bob Verma',
          'batch': 'Batch A',
          'rollNo': '2',
          'admissionDate': now,
          'lastModified': now,
        },
        duplicateIdRow: {
          'id': 'stu_1',
          'instituteId': instId,
          'studentId': 'STD-003',
          'name': 'Duplicate ID',
          'batch': 'Batch A',
          'rollNo': '3',
          'admissionDate': now,
          'lastModified': now,
        },
      );
    });

    test('Batches accepts different IDs and rejects duplicate ID', () async {
      await expectAcceptsDifferentIdAndRejectsSameId(
        table: 'Batches',
        firstRow: {
          'id': 'bat_1',
          'instituteId': instId,
          'name': 'Morning Batch',
          'subject': 'Math',
          'time': '09:00 AM',
          'lastModified': now,
        },
        differentIdRow: {
          'id': 'bat_2',
          'instituteId': instId,
          'name': 'Evening Batch',
          'subject': 'Physics',
          'time': '05:00 PM',
          'lastModified': now,
        },
        duplicateIdRow: {
          'id': 'bat_1',
          'instituteId': instId,
          'name': 'Night Batch',
          'subject': 'Chemistry',
          'time': '08:00 PM',
          'lastModified': now,
        },
      );
    });

    test('Homework accepts different IDs and rejects duplicate ID', () async {
      await expectAcceptsDifferentIdAndRejectsSameId(
        table: 'Homework',
        firstRow: {
          'id': 'hw_1',
          'instituteId': instId,
          'title': 'HW 1',
          'batch': 'Batch A',
          'subject': 'Math',
          'deadline': '2026-12-20',
          'lastModified': now,
        },
        differentIdRow: {
          'id': 'hw_2',
          'instituteId': instId,
          'title': 'HW 2',
          'batch': 'Batch A',
          'subject': 'Science',
          'deadline': '2026-12-21',
          'lastModified': now,
        },
        duplicateIdRow: {
          'id': 'hw_1',
          'instituteId': instId,
          'title': 'HW Dup',
          'batch': 'Batch A',
          'subject': 'Math',
          'deadline': '2026-12-22',
          'lastModified': now,
        },
      );
    });

    test('Tests accepts different IDs and rejects duplicate ID', () async {
      await expectAcceptsDifferentIdAndRejectsSameId(
        table: 'Tests',
        firstRow: {
          'id': 'tst_1',
          'instituteId': instId,
          'title': 'Unit Test 1',
          'subject': 'Math',
          'batch': 'Batch A',
          'date': '2026-12-20',
          'lastModified': now,
        },
        differentIdRow: {
          'id': 'tst_2',
          'instituteId': instId,
          'title': 'Unit Test 2',
          'subject': 'Physics',
          'batch': 'Batch A',
          'date': '2026-12-21',
          'lastModified': now,
        },
        duplicateIdRow: {
          'id': 'tst_1',
          'instituteId': instId,
          'title': 'Dup Test',
          'subject': 'Math',
          'batch': 'Batch A',
          'date': '2026-12-22',
          'lastModified': now,
        },
      );
    });

    test('Notices accepts different IDs and rejects duplicate ID', () async {
      await expectAcceptsDifferentIdAndRejectsSameId(
        table: 'Notices',
        firstRow: {
          'id': 'ntc_1',
          'instituteId': instId,
          'title': 'Holiday',
          'message': 'Closed tomorrow',
          'date': '2026-12-20',
          'target': 'all',
          'lastModified': now,
        },
        differentIdRow: {
          'id': 'ntc_2',
          'instituteId': instId,
          'title': 'Exam',
          'message': 'Exam next week',
          'date': '2026-12-21',
          'target': 'all',
          'lastModified': now,
        },
        duplicateIdRow: {
          'id': 'ntc_1',
          'instituteId': instId,
          'title': 'Dup Notice',
          'message': 'Dup',
          'date': '2026-12-22',
          'target': 'all',
          'lastModified': now,
        },
      );
    });

    test('FeeStructures accepts different IDs and rejects duplicate ID', () async {
      await expectAcceptsDifferentIdAndRejectsSameId(
        table: 'FeeStructures',
        firstRow: {
          'id': 'fs_1',
          'instituteId': instId,
          'batchId': 'bat_1',
          'batchName': 'Batch A',
          'amount': 1500.0,
          'frequency': 'monthly',
          'dueDay': 5,
          'lastModified': now,
        },
        differentIdRow: {
          'id': 'fs_2',
          'instituteId': instId,
          'batchId': 'bat_2',
          'batchName': 'Batch B',
          'amount': 2000.0,
          'frequency': 'monthly',
          'dueDay': 10,
          'lastModified': now,
        },
        duplicateIdRow: {
          'id': 'fs_1',
          'instituteId': instId,
          'batchId': 'bat_3',
          'batchName': 'Batch C',
          'amount': 2500.0,
          'frequency': 'monthly',
          'dueDay': 15,
          'lastModified': now,
        },
      );
    });

    test('FeePayments accepts different IDs and rejects duplicate ID', () async {
      await db.insert('Students', {
        'id': 'stu_fee_1',
        'instituteId': instId,
        'studentId': 'STD-FEE-1',
        'name': 'Fee Student',
        'batch': 'Batch A',
        'rollNo': '10',
        'admissionDate': now,
        'lastModified': now,
      });

      await expectAcceptsDifferentIdAndRejectsSameId(
        table: 'FeePayments',
        firstRow: {
          'id': 'pay_1',
          'instituteId': instId,
          'studentId': 'stu_fee_1',
          'studentName': 'Fee Student',
          'batch': 'Batch A',
          'amount': 1000.0,
          'paymentMethod': 'cash',
          'receiptNo': 'RCP-001',
          'paymentDate': now,
          'lastModified': now,
        },
        differentIdRow: {
          'id': 'pay_2',
          'instituteId': instId,
          'studentId': 'stu_fee_1',
          'studentName': 'Fee Student',
          'batch': 'Batch A',
          'amount': 500.0,
          'paymentMethod': 'upi',
          'receiptNo': 'RCP-002',
          'paymentDate': now,
          'lastModified': now,
        },
        duplicateIdRow: {
          'id': 'pay_1',
          'instituteId': instId,
          'studentId': 'stu_fee_1',
          'studentName': 'Fee Student',
          'batch': 'Batch A',
          'amount': 300.0,
          'paymentMethod': 'cash',
          'receiptNo': 'RCP-003',
          'paymentDate': now,
          'lastModified': now,
        },
      );
    });

    test('AttendanceRecords accepts different IDs and rejects duplicate ID', () async {
      await db.insert('Students', {
        'id': 'stu_att_1',
        'instituteId': instId,
        'studentId': 'STD-ATT-1',
        'name': 'Att Student',
        'batch': 'Batch A',
        'rollNo': '11',
        'admissionDate': now,
        'lastModified': now,
      });

      await expectAcceptsDifferentIdAndRejectsSameId(
        table: 'AttendanceRecords',
        firstRow: {
          'id': 'att_1',
          'instituteId': instId,
          'studentId': 'stu_att_1',
          'studentName': 'Att Student',
          'batch': 'Batch A',
          'date': '2026-12-12',
          'status': 'Present',
          'markedBy': 'Teacher 1',
          'markedAt': now,
          'lastModified': now,
        },
        differentIdRow: {
          'id': 'att_2',
          'instituteId': instId,
          'studentId': 'stu_att_1',
          'studentName': 'Att Student',
          'batch': 'Batch A',
          'date': '2026-12-13',
          'status': 'Absent',
          'markedBy': 'Teacher 1',
          'markedAt': now,
          'lastModified': now,
        },
        duplicateIdRow: {
          'id': 'att_1',
          'instituteId': instId,
          'studentId': 'stu_att_1',
          'studentName': 'Att Student',
          'batch': 'Batch A',
          'date': '2026-12-14',
          'status': 'Late',
          'markedBy': 'Teacher 1',
          'markedAt': now,
          'lastModified': now,
        },
      );
    });

    test('HomeworkSubmissions accepts different IDs and rejects duplicate ID', () async {
      await db.insert('Students', {
        'id': 'stu_sub_1',
        'instituteId': instId,
        'studentId': 'STD-SUB-1',
        'name': 'Sub Student 1',
        'batch': 'Batch A',
        'rollNo': '12',
        'admissionDate': now,
        'lastModified': now,
      });
      await db.insert('Students', {
        'id': 'stu_sub_2',
        'instituteId': instId,
        'studentId': 'STD-SUB-2',
        'name': 'Sub Student 2',
        'batch': 'Batch A',
        'rollNo': '13',
        'admissionDate': now,
        'lastModified': now,
      });
      await db.insert('Homework', {
        'id': 'hw_sub_1',
        'instituteId': instId,
        'title': 'HW Sub',
        'batch': 'Batch A',
        'subject': 'Math',
        'deadline': '2026-12-20',
        'lastModified': now,
      });

      await expectAcceptsDifferentIdAndRejectsSameId(
        table: 'HomeworkSubmissions',
        firstRow: {
          'id': 'sub_1',
          'instituteId': instId,
          'homeworkId': 'hw_sub_1',
          'studentId': 'stu_sub_1',
          'studentName': 'Sub Student 1',
          'batch': 'Batch A',
          'submittedAt': now,
          'lastModified': now,
        },
        differentIdRow: {
          'id': 'sub_2',
          'instituteId': instId,
          'homeworkId': 'hw_sub_1',
          'studentId': 'stu_sub_2',
          'studentName': 'Sub Student 2',
          'batch': 'Batch A',
          'submittedAt': now,
          'lastModified': now,
        },
        duplicateIdRow: {
          'id': 'sub_1',
          'instituteId': instId,
          'homeworkId': 'hw_sub_1',
          'studentId': 'stu_sub_2',
          'studentName': 'Dup Sub',
          'batch': 'Batch A',
          'submittedAt': now,
          'lastModified': now,
        },
      );
    });

    test('StudyMaterials accepts different IDs and rejects duplicate ID', () async {
      await expectAcceptsDifferentIdAndRejectsSameId(
        table: 'StudyMaterials',
        firstRow: {
          'id': 'mat_1',
          'instituteId': instId,
          'title': 'Notes 1',
          'batch': 'Batch A',
          'subject': 'Math',
          'createdAt': now,
          'createdBy': 'Admin',
          'lastModified': now,
        },
        differentIdRow: {
          'id': 'mat_2',
          'instituteId': instId,
          'title': 'Notes 2',
          'batch': 'Batch A',
          'subject': 'Physics',
          'createdAt': now,
          'createdBy': 'Admin',
          'lastModified': now,
        },
        duplicateIdRow: {
          'id': 'mat_1',
          'instituteId': instId,
          'title': 'Dup Notes',
          'batch': 'Batch A',
          'subject': 'Math',
          'createdAt': now,
          'createdBy': 'Admin',
          'lastModified': now,
        },
      );
    });

    test('Chapters accepts different IDs and rejects duplicate ID', () async {
      await expectAcceptsDifferentIdAndRejectsSameId(
        table: 'Chapters',
        firstRow: {
          'id': 'ch_1',
          'instituteId': instId,
          'batch': 'Batch A',
          'subject': 'Math',
          'name': 'Algebra',
          'lastModified': now,
        },
        differentIdRow: {
          'id': 'ch_2',
          'instituteId': instId,
          'batch': 'Batch A',
          'subject': 'Math',
          'name': 'Geometry',
          'lastModified': now,
        },
        duplicateIdRow: {
          'id': 'ch_1',
          'instituteId': instId,
          'batch': 'Batch A',
          'subject': 'Math',
          'name': 'Dup Chapter',
          'lastModified': now,
        },
      );
    });

    test('LessonPlans accepts different IDs and rejects duplicate ID', () async {
      await expectAcceptsDifferentIdAndRejectsSameId(
        table: 'LessonPlans',
        firstRow: {
          'id': 'lp_1',
          'instituteId': instId,
          'batch': 'Batch A',
          'subject': 'Math',
          'chapter': 'Algebra',
          'topic': 'Linear Equations',
          'title': 'Lesson 1',
          'plannedDate': now,
          'createdBy': 'Admin',
          'createdAt': now,
          'lastModified': now,
        },
        differentIdRow: {
          'id': 'lp_2',
          'instituteId': instId,
          'batch': 'Batch A',
          'subject': 'Math',
          'chapter': 'Algebra',
          'topic': 'Quadratics',
          'title': 'Lesson 2',
          'plannedDate': now,
          'createdBy': 'Admin',
          'createdAt': now,
          'lastModified': now,
        },
        duplicateIdRow: {
          'id': 'lp_1',
          'instituteId': instId,
          'batch': 'Batch A',
          'subject': 'Math',
          'chapter': 'Algebra',
          'topic': 'Dup',
          'title': 'Dup Lesson',
          'plannedDate': now,
          'createdBy': 'Admin',
          'createdAt': now,
          'lastModified': now,
        },
      );
    });

    test('Notifications accepts different IDs and rejects duplicate ID', () async {
      await expectAcceptsDifferentIdAndRejectsSameId(
        table: 'Notifications',
        firstRow: {
          'id': 'not_1',
          'instituteId': instId,
          'title': 'Notif 1',
          'message': 'Body 1',
          'type': 'info',
          'target': 'all',
          'scheduledAt': now,
          'createdAt': now,
          'lastModified': now,
        },
        differentIdRow: {
          'id': 'not_2',
          'instituteId': instId,
          'title': 'Notif 2',
          'message': 'Body 2',
          'type': 'info',
          'target': 'all',
          'scheduledAt': now,
          'createdAt': now,
          'lastModified': now,
        },
        duplicateIdRow: {
          'id': 'not_1',
          'instituteId': instId,
          'title': 'Dup Notif',
          'message': 'Dup',
          'type': 'info',
          'target': 'all',
          'scheduledAt': now,
          'createdAt': now,
          'lastModified': now,
        },
      );
    });

    test('SyncLogs accepts different IDs and rejects duplicate ID', () async {
      await expectAcceptsDifferentIdAndRejectsSameId(
        table: 'SyncLogs',
        firstRow: {
          'id': 1,
          'syncTime': now,
          'status': 'SUCCESS',
          'details': 'First sync',
        },
        differentIdRow: {
          'id': 2,
          'syncTime': now,
          'status': 'SUCCESS',
          'details': 'Second sync',
        },
        duplicateIdRow: {
          'id': 1,
          'syncTime': now,
          'status': 'ERROR',
          'details': 'Dup ID sync',
        },
      );
    });

    test('DeletedRecords accepts different IDs and rejects duplicate ID', () async {
      await expectAcceptsDifferentIdAndRejectsSameId(
        table: 'DeletedRecords',
        firstRow: {
          'id': 1,
          'tableName': 'Students',
          'recordId': 'stu_1',
          'instituteId': instId,
          'deletedAt': now,
        },
        differentIdRow: {
          'id': 2,
          'tableName': 'Students',
          'recordId': 'stu_2',
          'instituteId': instId,
          'deletedAt': now,
        },
        duplicateIdRow: {
          'id': 1,
          'tableName': 'Students',
          'recordId': 'stu_3',
          'instituteId': instId,
          'deletedAt': now,
        },
      );
    });
  });
}

