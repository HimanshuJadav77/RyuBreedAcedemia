import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ryubreedacedemia/models/fee_model.dart';
import 'package:ryubreedacedemia/core/security/data_cipher.dart';
import 'package:ryubreedacedemia/repositories/fee_repository.dart';
import 'package:ryubreedacedemia/database/sqlite_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  group('Phase 1 — Critical Security, Currency Precision & Idempotency Tests', () {
    setUp(() async {
      final db = await openDatabase(
        inMemoryDatabasePath,
        version: 6,
        onCreate: (db, version) async {
          await db.execute('PRAGMA foreign_keys = OFF;');
          await db.execute('''
            CREATE TABLE Settings (
              key TEXT PRIMARY KEY,
              value TEXT,
              lastUpdated INTEGER
            );
          ''');
          await db.execute('''
            CREATE TABLE Students (
              id TEXT PRIMARY KEY,
              instituteId TEXT NOT NULL,
              studentId TEXT NOT NULL,
              name TEXT NOT NULL,
              batch TEXT NOT NULL,
              rollNo TEXT NOT NULL,
              feeDue REAL DEFAULT 0,
              feePaid REAL DEFAULT 0,
              feeDuePaise INTEGER DEFAULT 0,
              feePaidPaise INTEGER DEFAULT 0,
              syncStatus INTEGER DEFAULT 0,
              lastModified INTEGER NOT NULL
            );
          ''');
          await db.execute('''
            CREATE TABLE FeePayments (
              id TEXT PRIMARY KEY,
              instituteId TEXT NOT NULL,
              studentId TEXT NOT NULL,
              studentName TEXT NOT NULL,
              batch TEXT NOT NULL,
              amount REAL NOT NULL,
              amountPaise INTEGER DEFAULT 0,
              paymentMethod TEXT NOT NULL,
              receiptNo TEXT NOT NULL,
              paymentDate INTEGER NOT NULL,
              notes TEXT,
              receiptUrl TEXT,
              status TEXT DEFAULT 'pending',
              gatewayTxnId TEXT,
              razorpayOrderId TEXT,
              razorpayPaymentId TEXT,
              syncStatus INTEGER DEFAULT 0,
              lastModified INTEGER NOT NULL,
              UNIQUE (instituteId, receiptNo)
            );
          ''');
          await db.execute('''
            CREATE TABLE FeeStructures (
              id TEXT PRIMARY KEY,
              instituteId TEXT NOT NULL,
              batchId TEXT NOT NULL,
              batchName TEXT NOT NULL,
              amount REAL NOT NULL,
              amountPaise INTEGER DEFAULT 0,
              frequency TEXT NOT NULL,
              dueDay INTEGER NOT NULL,
              description TEXT,
              isActive INTEGER DEFAULT 1,
              syncStatus INTEGER DEFAULT 0,
              lastModified INTEGER NOT NULL
            );
          ''');
        },
      );

      // Seed student record with initial fee dues
      await db.insert('Students', {
        'id': 'stud_001',
        'instituteId': 'inst_test',
        'studentId': 'STU001',
        'name': 'Rahul Sharma',
        'batch': 'Batch A',
        'rollNo': '101',
        'feeDue': 1500.50,
        'feePaid': 0.0,
        'feeDuePaise': 150050,
        'feePaidPaise': 0,
        'syncStatus': 0,
        'lastModified': DateTime.now().millisecondsSinceEpoch,
      });
    });

    test('Currency precision: floating-point calculations maintain exact two-decimal precision without drift', () async {
      final db = await openDatabase(inMemoryDatabasePath);
      // Simulate multiple fractional payments
      const initialDue = 1000.0;
      const payment1 = 333.33;
      const payment2 = 333.33;
      const payment3 = 333.34;

      final step1 = double.parse(((initialDue - payment1) * 100).roundToDouble().toString()) / 100;
      final step2 = double.parse(((step1 - payment2) * 100).roundToDouble().toString()) / 100;
      final step3 = double.parse(((step2 - payment3) * 100).roundToDouble().toString()) / 100;

      expect(step3, equals(0.0), reason: 'Two-decimal rounding must not accumulate 0.0000000000000001 drift');
      await db.close();
    });

    test('Fee transaction idempotency: duplicate payment submission does not double-deduct student balance', () async {
      final db = await openDatabase(inMemoryDatabasePath);

      final payment = FeePaymentModel(
        id: 'PAY_IDEMPOTENT_001',
        studentId: 'stud_001',
        studentName: 'Rahul Sharma',
        batch: 'Batch A',
        amount: 500.25,
        paymentMethod: 'UPI',
        receiptNo: 'RCP_IDEM_1001',
        paymentDate: DateTime.now(),
        notes: 'Monthly tuition installment',
        status: FeePaymentStatus.success,
      );

      // First execution
      await db.transaction((txn) async {
        final existing = await txn.query(
          'FeePayments',
          columns: ['id'],
          where: 'id = ? OR (instituteId = ? AND receiptNo = ?)',
          whereArgs: [payment.id, 'inst_test', payment.receiptNo],
        );
        if (existing.isEmpty) {
          final roundedAmount = ((payment.amount * 100).round()) / 100.0;
          await txn.insert('FeePayments', {
            'id': payment.id,
            'instituteId': 'inst_test',
            'studentId': payment.studentId,
            'studentName': payment.studentName,
            'batch': payment.batch,
            'amount': roundedAmount,
            'amountPaise': (roundedAmount * 100).round(),
            'paymentMethod': payment.paymentMethod,
            'receiptNo': payment.receiptNo,
            'paymentDate': payment.paymentDate.millisecondsSinceEpoch,
            'notes': DataCipher.encrypt(payment.notes),
            'status': payment.status.name,
            'syncStatus': 0,
            'lastModified': DateTime.now().millisecondsSinceEpoch,
          });

          await txn.rawUpdate('''
            UPDATE Students 
            SET feeDue = ROUND(CASE WHEN (feeDue - ?) < 0 THEN 0.0 ELSE (feeDue - ?) END, 2),
                feePaid = ROUND(feePaid + ?, 2),
                feeDuePaise = CAST(ROUND(CASE WHEN (feeDue - ?) < 0 THEN 0.0 ELSE (feeDue - ?) END * 100) AS INTEGER),
                feePaidPaise = CAST(ROUND((feePaid + ?) * 100) AS INTEGER),
                syncStatus = 0,
                lastModified = ?
            WHERE id = ?
          ''', [
            roundedAmount, roundedAmount,
            roundedAmount,
            roundedAmount, roundedAmount,
            roundedAmount,
            DateTime.now().millisecondsSinceEpoch,
            payment.studentId,
          ]);
        }
      });

      // Verify balance after first submission: 1500.50 - 500.25 = 1000.25
      var studentRow = (await db.query('Students', where: 'id = ?', whereArgs: ['stud_001'])).first;
      expect(studentRow['feeDue'], equals(1000.25));
      expect(studentRow['feePaid'], equals(500.25));
      expect(studentRow['feeDuePaise'], equals(100025));

      // Second execution: Replay the EXACT same payment submission (simulating duplicate network tap)
      await db.transaction((txn) async {
        final existing = await txn.query(
          'FeePayments',
          columns: ['id'],
          where: 'id = ? OR (instituteId = ? AND receiptNo = ?)',
          whereArgs: [payment.id, 'inst_test', payment.receiptNo],
        );
        if (existing.isEmpty) {
          fail('Idempotency check should have detected existing payment');
        }
        // Exits without updating Students table
      });

      // Verify balance did NOT change
      studentRow = (await db.query('Students', where: 'id = ?', whereArgs: ['stud_001'])).first;
      expect(studentRow['feeDue'], equals(1000.25), reason: 'Duplicate payment must not re-deduct feeDue');
      expect(studentRow['feePaid'], equals(500.25), reason: 'Duplicate payment must not increment feePaid');
      expect(studentRow['feeDuePaise'], equals(100025));

      await db.close();
    });

    test('DataCipher at rest: sensitive notes are stored encrypted with HMAC and decrypted cleanly', () async {
      final db = await openDatabase(inMemoryDatabasePath);
      const confidentialNote = 'Parent requested payment receipt sent to private WhatsApp 9876543210';
      final encrypted = DataCipher.encrypt(confidentialNote);

      expect(encrypted, isNotNull);
      expect(encrypted!.startsWith('ENC:AES256CTR_HMAC:'), isTrue);

      await db.insert('FeePayments', {
        'id': 'PAY_NOTE_TEST',
        'instituteId': 'inst_test',
        'studentId': 'stud_001',
        'studentName': 'Rahul Sharma',
        'batch': 'Batch A',
        'amount': 250.0,
        'amountPaise': 25000,
        'paymentMethod': 'Cash',
        'receiptNo': 'RCP_NOTE_001',
        'paymentDate': DateTime.now().millisecondsSinceEpoch,
        'notes': encrypted,
        'status': 'success',
        'syncStatus': 0,
        'lastModified': DateTime.now().millisecondsSinceEpoch,
      });

      final rows = await db.query('FeePayments', where: 'id = ?', whereArgs: ['PAY_NOTE_TEST']);
      expect(rows.length, equals(1));
      final rawNotes = rows.first['notes'] as String;
      expect(rawNotes.startsWith('ENC:AES256CTR_HMAC:'), isTrue, reason: 'Stored notes must be encrypted in SQLite');

      final decrypted = DataCipher.decrypt(rawNotes);
      expect(decrypted, equals(confidentialNote), reason: 'Decryption must restore exact note');

      await db.close();
    });

    test('Fee payment concurrency: 10 parallel submissions of identical payment deduct balance exactly once', () async {
      final db = await openDatabase(inMemoryDatabasePath);
      SQLiteService().setDatabaseForTesting(db);
      final feeRepo = FeeRepository();

      // Seed a fresh student with 2000.00 dues
      await db.insert('Students', {
        'id': 'stud_concurrent_001',
        'instituteId': 'inst_test',
        'studentId': 'STU_CONC_001',
        'name': 'Priya Patel',
        'batch': 'Batch B',
        'rollNo': '201',
        'feeDue': 2000.0,
        'feePaid': 0.0,
        'feeDuePaise': 200000,
        'feePaidPaise': 0,
        'syncStatus': 0,
        'lastModified': DateTime.now().millisecondsSinceEpoch,
      });

      final payment = FeePaymentModel(
        id: 'PAY_CONCURRENT_001',
        studentId: 'stud_concurrent_001',
        studentName: 'Priya Patel',
        batch: 'Batch B',
        amount: 500.0,
        paymentMethod: 'UPI',
        receiptNo: 'RCP_CONC_9999',
        paymentDate: DateTime.now(),
        notes: 'Tuition payment subject to high concurrency',
        status: FeePaymentStatus.success,
      );

      // Fire 10 parallel asynchronous calls simultaneously
      final results = await Future.wait(
        List.generate(
          10,
          (_) => feeRepo.recordPaymentWithStudentBalanceUpdate(
            payment: payment,
            instituteId: 'inst_test',
          ),
        ),
      );

      // Exactly one submission must succeed, and 9 must be deduplicated safely
      final successes = results.where((r) => r == true).length;
      final deduplicated = results.where((r) => r == false).length;

      expect(successes, equals(1), reason: 'Exactly one concurrent payment should succeed');
      expect(deduplicated, equals(9), reason: 'Remaining 9 concurrent attempts must be safely deduplicated');

      // Verify Student balance was deducted exactly ONCE
      final studentRows = await db.query('Students', where: 'id = ?', whereArgs: ['stud_concurrent_001']);
      expect(studentRows.length, equals(1));
      final student = studentRows.first;
      expect(student['feeDue'], equals(1500.0));
      expect(student['feePaid'], equals(500.0));
      expect(student['feeDuePaise'], equals(150000));
      expect(student['feePaidPaise'], equals(50000));

      // Verify only 1 payment row exists in FeePayments table
      final paymentRows = await db.query('FeePayments', where: 'id = ?', whereArgs: ['PAY_CONCURRENT_001']);
      expect(paymentRows.length, equals(1));

      await db.close();
      SQLiteService().setDatabaseForTesting(null);
    });
  });
}
