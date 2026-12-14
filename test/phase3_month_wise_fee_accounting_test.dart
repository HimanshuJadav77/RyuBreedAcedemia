import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ryubreedacedemia/core/fees/fee_accounting.dart';
import 'package:ryubreedacedemia/database/sqlite_service.dart';
import 'package:ryubreedacedemia/features/fees/presentation/fees_screen.dart';
import 'package:ryubreedacedemia/models/fee_model.dart';
import 'package:ryubreedacedemia/models/student_model.dart';
import 'package:ryubreedacedemia/providers/app_providers.dart';
import 'package:ryubreedacedemia/providers/fee_structures_provider.dart';
import 'package:ryubreedacedemia/providers/students_provider.dart';
import 'package:ryubreedacedemia/repositories/fee_repository.dart';
import 'package:ryubreedacedemia/theme/app_theme.dart';

class _TestStudentsNotifier extends StudentsNotifier {
  final List<StudentModel> _items;
  _TestStudentsNotifier(this._items);

  @override
  Future<List<StudentModel>> build() async => _items;
}

class _TestFeeStructuresNotifier extends FeeStructuresNotifier {
  final List<FeeStructureModel> _items;
  _TestFeeStructuresNotifier(this._items);

  @override
  Future<List<FeeStructureModel>> build() async => _items;
}

class _TestFeePaymentsNotifier extends FeePaymentsNotifier {
  final List<FeePaymentModel> _items;
  _TestFeePaymentsNotifier(this._items);

  @override
  Future<List<FeePaymentModel>> build() async => _items;
}

StudentModel _student({
  String id = 'stu_1',
  String studentId = 'STD-101',
  String name = 'Rohan Sharma',
  String batch = 'Batch Alpha',
  String? batchId = 'b_alpha',
  double feeDue = 0.0,
  double feePaid = 0.0,
  DateTime? admissionDate,
}) {
  return StudentModel(
    id: id,
    studentId: studentId,
    name: name,
    batch: batch,
    batchId: batchId,
    rollNo: '101',
    phone: '9876543210',
    parentName: 'Parent Sharma',
    parentPhone: '9876543211',
    attendancePct: 95.0,
    feeDue: feeDue,
    feePaid: feePaid,
    status: 'Active',
    admissionDate: admissionDate ?? DateTime(2026, 1, 1),
    attendanceToday: 'Present',
    avatarUrl: '',
    recentRank: '#1',
  );
}

FeeStructureModel _monthlyStructure({
  String id = 'fs_1',
  String batchId = 'b_alpha',
  String batchName = 'Batch Alpha',
  double amount = 1000.0,
  String frequency = 'monthly',
}) {
  return FeeStructureModel(
    id: id,
    batchId: batchId,
    batchName: batchName,
    amount: amount,
    frequency: frequency,
    dueDay: 5,
    description: 'Monthly tuition',
    isActive: true,
  );
}

FeePaymentModel _payment({
  required String id,
  required double amount,
  required String receiptNo,
  String studentId = 'stu_1',
  FeePaymentStatus status = FeePaymentStatus.completed,
}) {
  return FeePaymentModel(
    id: id,
    studentId: studentId,
    studentName: 'Rohan Sharma',
    batch: 'Batch Alpha',
    amount: amount,
    paymentMethod: 'UPI',
    receiptNo: receiptNo,
    paymentDate: DateTime(2026, 5, 10),
    status: status,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  group('Phase 3: FeeAccounting deterministic month-wise rules', () {
    test('1. Student with no payments across 12 months is Unpaid with full outstanding', () {
      final s = _student(admissionDate: DateTime(2026, 1, 1));
      final fs = _monthlyStructure(amount: 1000.0);
      final summary = FeeAccounting.calculate(
        student: s,
        feeStructure: fs,
        payments: const [],
        asOfDate: DateTime(2026, 12, 15),
      );

      expect(summary.totalPayableMonths, 12);
      expect(summary.totalPayablePaise, 1200000);
      expect(summary.fullyPaidMonths, 0);
      expect(summary.partiallyPaidMonths, 0);
      expect(summary.unpaidMonths, 12);
      expect(summary.remainingPayableMonths, 12);
      expect(summary.totalReceivedPaise, 0);
      expect(summary.outstandingPaise, 1200000);
      expect(summary.status, FeeAccountStatus.unpaid);
      expect(summary.statusLabel, 'Unpaid');
    });

    test('2. One fully paid month returns Paid in Full', () {
      final s = _student(admissionDate: DateTime(2026, 1, 10));
      final fs = _monthlyStructure(amount: 1000.0);
      final summary = FeeAccounting.calculate(
        student: s,
        feeStructure: fs,
        payments: [_payment(id: 'p1', amount: 1000.0, receiptNo: 'RCP-1')],
        asOfDate: DateTime(2026, 1, 25),
      );

      expect(summary.totalPayableMonths, 1);
      expect(summary.fullyPaidMonths, 1);
      expect(summary.unpaidMonths, 0);
      expect(summary.outstandingPaise, 0);
      expect(summary.status, FeeAccountStatus.paidInFull);
      expect(summary.statusLabel, 'Paid in Full');
    });

    test('3. Multiple fully paid months (12 mo @ 1000, 5000 paid -> 5 paid, 7 unpaid, 7000 due)', () {
      final s = _student(admissionDate: DateTime(2026, 1, 1));
      final fs = _monthlyStructure(amount: 1000.0);
      final summary = FeeAccounting.calculate(
        student: s,
        feeStructure: fs,
        payments: [
          _payment(id: 'p1', amount: 2000.0, receiptNo: 'RCP-1'),
          _payment(id: 'p2', amount: 3000.0, receiptNo: 'RCP-2'),
        ],
        asOfDate: DateTime(2026, 12, 1),
      );

      expect(summary.totalPayableMonths, 12);
      expect(summary.fullyPaidMonths, 5);
      expect(summary.partiallyPaidMonths, 0);
      expect(summary.unpaidMonths, 7);
      expect(summary.remainingPayableMonths, 7);
      expect(summary.totalReceivedPaise, 500000);
      expect(summary.outstandingPaise, 700000);
      expect(summary.status, FeeAccountStatus.partiallyPaid);
    });

    test('4. Partial payment (500 on 1000) is NOT counted as fully paid', () {
      final s = _student(admissionDate: DateTime(2026, 1, 1));
      final fs = _monthlyStructure(amount: 1000.0);
      final summary = FeeAccounting.calculate(
        student: s,
        feeStructure: fs,
        payments: [_payment(id: 'p1', amount: 500.0, receiptNo: 'RCP-1')],
        asOfDate: DateTime(2026, 1, 20),
      );

      expect(summary.fullyPaidMonths, 0);
      expect(summary.partiallyPaidMonths, 1);
      expect(summary.unpaidMonths, 0);
      expect(summary.partialMonthPaidPaise, 50000);
      expect(summary.partialMonthRemainingPaise, 50000);
      expect(summary.outstandingPaise, 50000);
      expect(summary.status, FeeAccountStatus.partiallyPaid);
    });

    test('5. Single payment covering multiple months allocates across 3 months', () {
      final s = _student(admissionDate: DateTime(2026, 1, 1));
      final fs = _monthlyStructure(amount: 1000.0);
      final summary = FeeAccounting.calculate(
        student: s,
        feeStructure: fs,
        payments: [_payment(id: 'p1', amount: 3000.0, receiptNo: 'RCP-1')],
        asOfDate: DateTime(2026, 4, 15),
      );

      expect(summary.totalPayableMonths, 4);
      expect(summary.fullyPaidMonths, 3);
      expect(summary.unpaidMonths, 1);
      expect(summary.outstandingPaise, 100000);
      expect(summary.status, FeeAccountStatus.partiallyPaid);
    });

    test('6. Advance payment (15000 on 12000 payable) records 3 advance months', () {
      final s = _student(admissionDate: DateTime(2026, 1, 1));
      final fs = _monthlyStructure(amount: 1000.0);
      final summary = FeeAccounting.calculate(
        student: s,
        feeStructure: fs,
        payments: [_payment(id: 'p1', amount: 15000.0, receiptNo: 'RCP-ADV')],
        asOfDate: DateTime(2026, 12, 10),
      );

      expect(summary.totalPayableMonths, 12);
      expect(summary.fullyPaidMonths, 12);
      expect(summary.unpaidMonths, 0);
      expect(summary.advancePaidMonths, 3);
      expect(summary.advancePartialPaise, 0);
      expect(summary.advanceCreditPaise, 300000);
      expect(summary.outstandingPaise, 0);
      expect(summary.status, FeeAccountStatus.advancePaid);
      expect(summary.statusLabel, 'Advance Paid');
    });

    test('7. Fractional overpayment (12500 on 12000) preserves 500 advance partial credit', () {
      final s = _student(admissionDate: DateTime(2026, 1, 1));
      final fs = _monthlyStructure(amount: 1000.0);
      final summary = FeeAccounting.calculate(
        student: s,
        feeStructure: fs,
        payments: [_payment(id: 'p1', amount: 12500.0, receiptNo: 'RCP-OVR')],
        asOfDate: DateTime(2026, 12, 10),
      );

      expect(summary.fullyPaidMonths, 12);
      expect(summary.advancePaidMonths, 0);
      expect(summary.advancePartialPaise, 50000);
      expect(summary.advanceCreditPaise, 50000);
      expect(summary.outstandingPaise, 0);
      expect(summary.status, FeeAccountStatus.advancePaid);
    });

    test('8. Duplicate payment by id or receiptNo is deduplicated in calculation', () {
      final s = _student(admissionDate: DateTime(2026, 1, 1));
      final fs = _monthlyStructure(amount: 1000.0);
      final summary = FeeAccounting.calculate(
        student: s,
        feeStructure: fs,
        payments: [
          _payment(id: 'p1', amount: 1000.0, receiptNo: 'RCP-DUP'),
          _payment(id: 'p1', amount: 1000.0, receiptNo: 'RCP-DUP-2'),
          _payment(id: 'p2', amount: 1000.0, receiptNo: 'RCP-DUP'),
        ],
        asOfDate: DateTime(2026, 3, 1),
      );

      expect(summary.totalReceivedPaise, 100000);
      expect(summary.fullyPaidMonths, 1);
      expect(summary.unpaidMonths, 2);
    });

    test('9. Historical unitemized student.feePaid is preserved via max()', () {
      final s = _student(admissionDate: DateTime(2026, 1, 1), feePaid: 4000.0);
      final fs = _monthlyStructure(amount: 1000.0);
      final summary = FeeAccounting.calculate(
        student: s,
        feeStructure: fs,
        payments: const [],
        asOfDate: DateTime(2026, 6, 1),
      );

      expect(summary.totalReceivedPaise, 400000);
      expect(summary.fullyPaidMonths, 4);
      expect(summary.unpaidMonths, 2);
      expect(summary.outstandingPaise, 200000);
    });

    test('10. Unconfigured fee with feeDue == 0 NEVER reports Paid in Full', () {
      final s = _student(feeDue: 0.0, feePaid: 0.0);
      final summary = FeeAccounting.calculate(
        student: s,
        feeStructure: null,
        payments: const [],
        asOfDate: DateTime(2026, 6, 1),
      );

      expect(summary.status, FeeAccountStatus.unconfigured);
      expect(summary.statusLabel, 'No Fee Set');
      expect(summary.statusLabel, isNot('Paid in Full'));
    });
  });

  group('Phase 3: FeeRepository SQLite advance & idempotency', () {
    late Database db;
    late SQLiteService dbService;
    late FeeRepository repo;
    const instId = 'inst_phase3_fee';

    setUp(() async {
      db = await openDatabase(
        inMemoryDatabasePath,
        version: 1,
        singleInstance: false,
        onCreate: (d, v) async => d.execute('PRAGMA foreign_keys = ON;'),
      );
      dbService = SQLiteService();
      dbService.activeInstituteId = instId;
      dbService.setDatabaseForTesting(db);
      await dbService.createAllTablesForTesting(db);
      await dbService.ensureInstituteExists(instId);

      final now = DateTime.now().millisecondsSinceEpoch;
      await db.insert('Students', {
        'id': 'stu_adv',
        'instituteId': instId,
        'studentId': 'STD-ADV-1',
        'name': 'Kavya Nair',
        'batch': 'Batch Alpha',
        'batchId': 'b_alpha',
        'rollNo': '102',
        'phone': '9876543210',
        'parentName': 'Nair',
        'parentPhone': '9876543211',
        'attendancePct': 100.0,
        'feeDue': 1000.0,
        'feePaid': 0.0,
        'status': 'Active',
        'admissionDate': DateTime.utc(2026, 1, 1).millisecondsSinceEpoch,
        'attendanceToday': 'Present',
        'avatarUrl': '',
        'recentRank': '#1',
        'syncStatus': 0,
        'lastModified': now,
      });

      repo = FeeRepository();
    });

    tearDown(() async {
      dbService.setDatabaseForTesting(null);
      await db.close();
    });

    test('11. Record payment exceeding current due (advance) & reject duplicate retry', () async {
      final p = FeePaymentModel(
        id: 'pay_adv_1',
        studentId: 'stu_adv',
        studentName: 'Kavya Nair',
        batch: 'Batch Alpha',
        amount: 3500.0,
        paymentMethod: 'UPI',
        receiptNo: 'RCP-ADV-001',
        paymentDate: DateTime(2026, 2, 1),
        status: FeePaymentStatus.completed,
      );

      final first = await repo.recordPaymentWithStudentBalanceUpdate(
        payment: p,
        instituteId: instId,
      );
      expect(first, isTrue);

      final row = (await db.query('Students', where: 'id = ?', whereArgs: ['stu_adv'])).first;
      expect(row['feeDue'], 0.0);
      expect(row['feePaid'], 3500.0);

      // Duplicate retry with same ID
      final dupId = await repo.recordPaymentWithStudentBalanceUpdate(
        payment: p,
        instituteId: instId,
      );
      expect(dupId, isFalse);

      // Duplicate retry with same receiptNo & different ID
      final dupReceipt = await repo.recordPaymentWithStudentBalanceUpdate(
        payment: p.copyWith(id: 'pay_adv_2'),
        instituteId: instId,
      );
      expect(dupReceipt, isFalse);

      final rowAfter = (await db.query('Students', where: 'id = ?', whereArgs: ['stu_adv'])).first;
      expect(rowAfter['feePaid'], 3500.0);
    });
  });

  group('Phase 3: FeesScreen widget regression', () {
    testWidgets('12. Unpaid student with feeDue == 0 shows Unpaid instead of Paid in Full', (tester) async {
      final student = _student(
        id: 'stu_w1',
        name: 'Vikram Joshi',
        feeDue: 0.0,
        feePaid: 0.0,
        admissionDate: DateTime(DateTime.now().year, 1, 1),
      );
      final structure = _monthlyStructure(amount: 1000.0);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            studentsProvider.overrideWith(() => _TestStudentsNotifier([student])),
            feeStructuresProvider.overrideWith(() => _TestFeeStructuresNotifier([structure])),
            feePaymentsProvider.overrideWith(() => _TestFeePaymentsNotifier(const [])),
          ],
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: const FeesScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Vikram Joshi'), findsOneWidget);
      expect(find.text('Paid in Full'), findsNothing);
      expect(find.textContaining('Unpaid:'), findsOneWidget);
    });
  });
}

