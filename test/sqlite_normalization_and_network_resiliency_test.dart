import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ryubreedacedemia/database/sqlite_service.dart';
import 'package:ryubreedacedemia/core/subscription/subscription_api_client.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  group('SQLite Data Normalization & CHECK Constraint Resilience', () {
    test('Students table: normalize status casing, attendance bounds, and fee fields', () {
      final normalizedActive = SQLiteService.normalizeRowForTable('Students', {
        'status': 'Active',
        'attendancePct': 105.0,
        'feeDue': -50.0,
        'feePaid': 200.0,
        'syncStatus': 1,
      });
      expect(normalizedActive['status'], 'active');
      expect(normalizedActive['attendancePct'], 100.0);
      expect(normalizedActive['feeDue'], 0.0);
      expect(normalizedActive['feePaid'], 200.0);
      expect(normalizedActive['syncStatus'], 1);

      final normalizedInactive = SQLiteService.normalizeRowForTable('Students', {
        'status': 'INACTIVE',
        'attendancePct': -10.0,
      });
      expect(normalizedInactive['status'], 'inactive');
      expect(normalizedInactive['attendancePct'], 0.0);

      final normalizedInvalid = SQLiteService.normalizeRowForTable('Students', {
        'status': 'unknown_status',
      });
      expect(normalizedInvalid['status'], 'active');
    });

    test('AttendanceRecords table: normalize status to Title Case (Present, Absent, Late, Excused)', () {
      expect(SQLiteService.normalizeRowForTable('AttendanceRecords', {'status': 'present'})['status'], 'Present');
      expect(SQLiteService.normalizeRowForTable('AttendanceRecords', {'status': 'ABSENT'})['status'], 'Absent');
      expect(SQLiteService.normalizeRowForTable('AttendanceRecords', {'status': 'late'})['status'], 'Late');
      expect(SQLiteService.normalizeRowForTable('AttendanceRecords', {'status': 'excused'})['status'], 'Excused');
      expect(SQLiteService.normalizeRowForTable('AttendanceRecords', {'status': 'invalid'})['status'], 'Present');
    });

    test('Tests, Batches, Fees, and Curriculum tables normalization', () {
      // Batches
      final batch = SQLiteService.normalizeRowForTable('Batches', {'capacity': 0, 'enrolled': -5});
      expect(batch['capacity'], 30);
      expect(batch['enrolled'], 0);

      // Tests
      final testRow = SQLiteService.normalizeRowForTable('Tests', {
        'status': 'SCHEDULED',
        'totalMarks': -10,
        'avgScore': 150.0,
      });
      expect(testRow['status'], 'scheduled');
      expect(testRow['totalMarks'], 100);
      expect(testRow['avgScore'], 100.0);

      // FeeStructures
      final feeStruct = SQLiteService.normalizeRowForTable('FeeStructures', {
        'frequency': 'MONTHLY',
        'amount': -10.0,
        'dueDay': 45,
        'isActive': true,
      });
      expect(feeStruct['frequency'], 'monthly');
      expect(feeStruct['amount'], 0.0);
      expect(feeStruct['dueDay'], 31);
      expect(feeStruct['isActive'], 1);

      // FeePayments
      final payment = SQLiteService.normalizeRowForTable('FeePayments', {
        'paymentMethod': 'CASH',
        'status': 'COMPLETED',
        'amount': -5.0,
      });
      expect(payment['paymentMethod'], 'cash');
      expect(payment['status'], 'completed');
      expect(payment['amount'], 0.01);

      // Homework
      final hw = SQLiteService.normalizeRowForTable('Homework', {'isCompleted': true, 'submitted': -1});
      expect(hw['isCompleted'], 1);
      expect(hw['submitted'], 0);

      // HomeworkSubmissions
      final sub = SQLiteService.normalizeRowForTable('HomeworkSubmissions', {'status': 'GRADED', 'marks': -5.0});
      expect(sub['status'], 'graded');
      expect(sub['marks'], 0.0);

      // LessonPlans
      final lp = SQLiteService.normalizeRowForTable('LessonPlans', {'status': 'PLANNED', 'durationMinutes': -10});
      expect(lp['status'], 'planned');
      expect(lp['durationMinutes'], 60);
    });

    test('SQLite integration: insertOrUpdateFromRemote handles doc with status: Active without failing CHECK constraint', () async {
      final db = await openDatabase(
        inMemoryDatabasePath,
        version: 1,
        onCreate: (d, v) async {
          await d.execute('''
            CREATE TABLE Settings (
              key TEXT PRIMARY KEY,
              value TEXT,
              lastUpdated INTEGER
            );
          ''');
          await d.execute('''
            CREATE TABLE Students (
              id TEXT PRIMARY KEY,
              instituteId TEXT NOT NULL,
              studentId TEXT NOT NULL,
              name TEXT NOT NULL,
              batch TEXT NOT NULL,
              rollNo TEXT NOT NULL,
              phone TEXT,
              parentName TEXT,
              parentPhone TEXT,
              attendancePct REAL DEFAULT 0 CHECK (attendancePct >= 0 AND attendancePct <= 100),
              feeDue REAL DEFAULT 0 CHECK (feeDue >= 0),
              feePaid REAL DEFAULT 0 CHECK (feePaid >= 0),
              feeDuePaise INTEGER DEFAULT 0 CHECK (feeDuePaise >= 0),
              feePaidPaise INTEGER DEFAULT 0 CHECK (feePaidPaise >= 0),
              status TEXT DEFAULT 'active' CHECK (status IN ('active', 'inactive', 'graduated', 'transferred')),
              admissionDate INTEGER NOT NULL,
              attendanceToday TEXT DEFAULT 'Present',
              avatarUrl TEXT,
              recentRank TEXT,
              syncStatus INTEGER DEFAULT 0 CHECK (syncStatus IN (0, 1)),
              lastModified INTEGER NOT NULL
            );
          ''');
        },
      );

      final service = SQLiteService();
      service.setDatabaseForTesting(db);

      // Exact document payload from terminal log
      final remoteDoc = {
        'id': 'STU-1791926679750',
        'studentId': 'STD-002',
        'instituteId': 'r8gGkQN9nbWcLjIdSJV7zuYYEFC2',
        'name': 'Prem',
        'batch': 'Mca',
        'rollNo': '101',
        'phone': '9876543210',
        'parentName': 'Zokarkar',
        'parentPhone': '9876543210',
        'attendancePct': 33.33333333333333,
        'feeDue': 0.0,
        'feePaid': 0.0,
        'status': 'Active', // Title Case from remote Firestore!
        'admissionDate': 1791926679750,
        'attendanceToday': 'Prresent',
        'avatarUrl': '👨‍🎓',
        'recentRank': '-',
        'lastModified': 1792758198683,
      };

      // Must not throw CHECK constraint failed
      await service.insertOrUpdateFromRemote('Students', remoteDoc, 'id');

      final rows = await db.query('Students', where: 'id = ?', whereArgs: ['STU-1791926679750']);
      expect(rows.length, 1);
      expect(rows.first['status'], 'active');
      expect(rows.first['syncStatus'], 1);
      expect(rows.first['name'], 'Prem');

      await db.close();
    });

    test('SQLite integration: foreign key constraints succeed with PRAGMA foreign_keys = ON on unseeded institute', () async {
      final db = await openDatabase(
        inMemoryDatabasePath,
        version: 1,
        onCreate: (d, v) async {
          await d.execute('PRAGMA foreign_keys = ON;');
          await d.execute('''
            CREATE TABLE Settings (
              key TEXT PRIMARY KEY,
              value TEXT,
              lastUpdated INTEGER NOT NULL
            );
          ''');
          await d.execute('''
            CREATE TABLE Batches (
              id TEXT PRIMARY KEY,
              instituteId TEXT NOT NULL,
              name TEXT NOT NULL,
              subject TEXT NOT NULL,
              time TEXT NOT NULL,
              room TEXT,
              capacity INTEGER DEFAULT 30 CHECK (capacity > 0),
              enrolled INTEGER DEFAULT 0 CHECK (enrolled >= 0),
              teacher TEXT,
              badgeColor INTEGER,
              syncStatus INTEGER DEFAULT 0 CHECK (syncStatus IN (0, 1)),
              lastModified INTEGER NOT NULL,
              FOREIGN KEY (instituteId) REFERENCES Settings(key) ON DELETE CASCADE
            );
          ''');
          await d.execute('''
            CREATE TABLE Students (
              id TEXT PRIMARY KEY,
              instituteId TEXT NOT NULL,
              studentId TEXT NOT NULL,
              name TEXT NOT NULL,
              batch TEXT NOT NULL,
              rollNo TEXT NOT NULL,
              phone TEXT,
              parentName TEXT,
              parentPhone TEXT,
              attendancePct REAL DEFAULT 0,
              feeDue REAL DEFAULT 0,
              feePaid REAL DEFAULT 0,
              status TEXT DEFAULT 'active',
              admissionDate INTEGER NOT NULL,
              attendanceToday TEXT DEFAULT 'Present',
              avatarUrl TEXT,
              recentRank TEXT,
              syncStatus INTEGER DEFAULT 0,
              lastModified INTEGER NOT NULL,
              FOREIGN KEY (instituteId) REFERENCES Settings(key) ON DELETE CASCADE
            );
          ''');
          await d.execute('''
            CREATE TABLE FeePayments (
              id TEXT PRIMARY KEY,
              instituteId TEXT NOT NULL,
              studentId TEXT NOT NULL,
              studentName TEXT NOT NULL,
              batch TEXT NOT NULL,
              amount REAL NOT NULL CHECK (amount > 0),
              paymentMethod TEXT NOT NULL,
              receiptNo TEXT NOT NULL,
              paymentDate INTEGER NOT NULL,
              status TEXT DEFAULT 'pending',
              syncStatus INTEGER DEFAULT 0,
              lastModified INTEGER NOT NULL,
              FOREIGN KEY (instituteId) REFERENCES Settings(key) ON DELETE CASCADE,
              FOREIGN KEY (studentId) REFERENCES Students(id) ON DELETE CASCADE
            );
          ''');
        },
      );

      final service = SQLiteService();
      service.setDatabaseForTesting(db);

      const instId = 'r8gGkQN9nbWcLjIdSJV7zuYYEFC2';

      // 1. Insert Batch with no pre-existing Settings row - ensureInstituteExists auto-satisfies FK
      await service.insertOrUpdateFromRemote('Batches', {
        'id': 'BAT-1791926552252',
        'instituteId': instId,
        'name': 'Mca',
        'subject': 'AI',
        'time': '10 PM',
        'room': '111',
        'capacity': 78,
        'enrolled': 0,
        'teacher': 'Oza',
        'lastModified': 1791926552253,
      }, 'id');

      final batchRows = await db.query('Batches', where: 'id = ?', whereArgs: ['BAT-1791926552252']);
      expect(batchRows.length, 1);

      // Verify Settings row was auto-created
      final settingsRows = await db.query('Settings', where: 'key = ?', whereArgs: [instId]);
      expect(settingsRows.length, 1);

      // 2. Insert FeePayment referencing a student not yet in DB - auto-creates student stub to satisfy FK
      await service.insertOrUpdateFromRemote('FeePayments', {
        'id': 'PAY-1791926844607',
        'instituteId': instId,
        'studentId': 'STU-1791926590600',
        'studentName': 'Bhavya',
        'batch': 'Mca',
        'amount': 10000.0,
        'paymentMethod': 'cash',
        'receiptNo': 'RCP-6844607',
        'paymentDate': 1791926844607,
        'status': 'success',
        'lastModified': 1791926844629,
      }, 'id');

      final payRows = await db.query('FeePayments', where: 'id = ?', whereArgs: ['PAY-1791926844607']);
      expect(payRows.length, 1);

      await db.close();
    });
  });

  group('SubscriptionApiClient Offline & DNS Resiliency', () {
    test('createOrder formats DNS/SocketException cleanly without exposing raw exception', () async {
      final mockClient = MockClient((request) async {
        throw http.ClientException(
          'Failed host lookup: \'ryubreed-subscription-api.workers.dev\' (OS Error: No address associated with hostname, errno = 7)',
        );
      });

      final client = SubscriptionApiClient(
        baseUrl: 'https://ryubreed-subscription-api.workers.dev',
        client: mockClient,
      );

      final res = await client.createOrder('inst_001', 'core99');
      expect(res['success'], false);
      expect(res['isNetworkError'], true);
      expect(res['error']['message'], contains('offline or unreachable'));
      expect(res['error']['message'], isNot(contains('ClientException')));
    });

    test('startTrial formats DNS/SocketException cleanly', () async {
      final mockClient = MockClient((request) async {
        throw http.ClientException(
          'Failed host lookup: \'ryubreed-subscription-api.workers.dev\'',
        );
      });

      final client = SubscriptionApiClient(
        baseUrl: 'https://ryubreed-subscription-api.workers.dev',
        client: mockClient,
      );

      final res = await client.startTrial('inst_001');
      expect(res['success'], false);
      expect(res['isNetworkError'], true);
      expect(res['error']['message'], contains('offline or unreachable'));
    });

    test('verifyPayment formats network timeout cleanly', () async {
      final mockClient = MockClient((request) async {
        throw http.ClientException('Connection refused');
      });

      final client = SubscriptionApiClient(
        baseUrl: 'https://ryubreed-subscription-api.workers.dev',
        client: mockClient,
      );

      final res = await client.verifyPayment(
        instituteId: 'inst_001',
        planId: 'core99',
        paymentId: 'pay_001',
        orderId: 'order_001',
        signature: 'sig_001',
      );
      expect(res['success'], false);
      expect(res['isNetworkError'], true);
      expect(res['error']['message'], contains('offline or unreachable'));
    });
  });
}
