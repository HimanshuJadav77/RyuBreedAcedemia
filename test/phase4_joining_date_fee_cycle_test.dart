import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ryubreedacedemia/core/fees/fee_accounting.dart';
import 'package:ryubreedacedemia/features/fees/presentation/payment_collection_sheet.dart';
import 'package:ryubreedacedemia/providers/app_state_provider.dart';
import 'package:ryubreedacedemia/providers/batches_provider.dart';
import 'package:ryubreedacedemia/providers/fee_structures_provider.dart';
import 'package:ryubreedacedemia/providers/students_provider.dart';
import 'package:ryubreedacedemia/state/app_state.dart';

class _TestAppState extends AppState {
  @override
  String get instituteId => 'inst-p4';
}

class _FakeStudentsNotifier extends StudentsNotifier {
  final List<StudentModel> _items;
  _FakeStudentsNotifier(this._items);
  @override
  Future<List<StudentModel>> build() async => _items;
}

class _FakeBatchesNotifier extends BatchesNotifier {
  final List<BatchModel> _items;
  _FakeBatchesNotifier(this._items);
  @override
  Future<List<BatchModel>> build() async => _items;
}

class _FakeFeeStructuresNotifier extends FeeStructuresNotifier {
  final List<FeeStructureModel> _items;
  _FakeFeeStructuresNotifier(this._items);
  @override
  Future<List<FeeStructureModel>> build() async => _items;
}

class _FakeFeePaymentsNotifier extends FeePaymentsNotifier {
  final List<FeePaymentModel> _items;
  _FakeFeePaymentsNotifier(this._items);
  @override
  Future<List<FeePaymentModel>> build() async => _items;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  StudentModel makeStudent({required DateTime admissionDate}) => StudentModel(
        id: 's-p4',
        studentId: 'STD-401',
        name: 'Riya Verma',
        rollNo: 'R401',
        batchId: 'b-1',
        batch: 'Physics Evening',
        phone: '9876543210',
        parentName: 'Suresh Verma',
        parentPhone: '9876543212',
        attendancePct: 95.0,
        feeDue: 0.0,
        feePaid: 0.0,
        admissionDate: admissionDate,
        status: 'active',
        avatarUrl: '',
        recentRank: '-',
      );

  final monthlyStructure = FeeStructureModel(
    id: 'fs-p4',
    batchId: 'b-1',
    batchName: 'Physics Evening',
    amount: 1000,
    frequency: 'Monthly',
    dueDay: 10,
    description: 'Monthly tuition',
  );

  group('Phase 4: Joining-date billing cycle & dynamic months', () {
    test('Student joining 26 Feb 2026 has next due date 26 Mar 2026 and cycle increments on 26th', () {
      final student = makeStudent(admissionDate: DateTime(2026, 2, 26));
      final firstPayment = FeePaymentModel(
        id: 'fp-1',
        studentId: 's-p4',
        studentName: 'Riya Verma',
        batch: 'Physics Evening',
        amount: 1000,
        paymentMethod: 'Cash',
        receiptNo: 'RCP-401',
        paymentDate: DateTime(2026, 2, 26),
        status: FeePaymentStatus.success,
        notes: FeePaymentMonths.attachMonths('', ['2026-02']),
      );

      // On 25 Mar 2026: still cycle 1, next due date is 26 Mar 2026
      final beforeCycle = FeeAccounting.calculate(
        student: student,
        feeStructure: monthlyStructure,
        payments: [firstPayment],
        asOfDate: DateTime(2026, 3, 25),
      );
      expect(beforeCycle.totalPayableMonths, 1);
      expect(beforeCycle.outstandingPaise, 0);
      expect(beforeCycle.status, FeeAccountStatus.paidInFull);
      expect(beforeCycle.nextDueDate, DateTime(2026, 3, 26));

      // On 26 Mar 2026: cycle 2 begins, 1000 due, due date is 26 Mar 2026
      final onCycleDay = FeeAccounting.calculate(
        student: student,
        feeStructure: monthlyStructure,
        payments: [firstPayment],
        asOfDate: DateTime(2026, 3, 26),
      );
      expect(onCycleDay.totalPayableMonths, 2);
      expect(onCycleDay.outstandingPaise, 100000);
      expect(onCycleDay.status, FeeAccountStatus.partiallyPaid);
      expect(onCycleDay.nextDueDate, DateTime(2026, 3, 26));
    });

    test('Month-end joining date (31 Jan 2026) clamps cleanly across short months', () {
      expect(FeeAccounting.addMonthsClamped(DateTime(2026, 1, 31), 1), DateTime(2026, 2, 28));
      expect(FeeAccounting.addMonthsClamped(DateTime(2026, 1, 31), 2), DateTime(2026, 3, 31));
      expect(FeeAccounting.addMonthsClamped(DateTime(2026, 1, 31), 3), DateTime(2026, 4, 30));

      expect(
        FeeAccounting.computePayableMonths(DateTime(2026, 1, 31), DateTime(2026, 2, 27)),
        1,
      );
      expect(
        FeeAccounting.computePayableMonths(DateTime(2026, 1, 31), DateTime(2026, 2, 28)),
        2,
      );
    });

    test('generateSelectableMonthsForStudent loads months dynamically starting from joining month', () {
      final student = makeStudent(admissionDate: DateTime(2026, 2, 26));
      final months = FeePaymentMonths.generateSelectableMonthsForStudent(
        student,
        anchor: DateTime(2026, 12, 15),
        futureMonths: 2,
      );
      expect(months.first, '2026-02');
      expect(months.last, '2027-02');
      expect(months.length, 13);
    });

    testWidgets('PaymentCollectionSheet displays dynamic months from joining date and next due date', (tester) async {
      tester.view.physicalSize = const Size(800, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final student = makeStudent(admissionDate: DateTime(2026, 2, 26));
      final batch = BatchModel(
        id: 'b-1',
        name: 'Physics Evening',
        subject: 'Physics',
        time: '17:00 - 18:00',
        room: 'Room 2',
        capacity: 30,
        enrolled: 1,
        teacher: 'Mr. Sen',
        badgeColor: Colors.indigo,
      );
      final firstPayment = FeePaymentModel(
        id: 'fp-1',
        studentId: 's-p4',
        studentName: 'Riya Verma',
        batch: 'Physics Evening',
        amount: 1000,
        paymentMethod: 'Cash',
        receiptNo: 'RCP-401',
        paymentDate: DateTime(2026, 2, 26),
        status: FeePaymentStatus.success,
        notes: FeePaymentMonths.attachMonths('', ['2026-02']),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appStateProvider.overrideWith((ref) => _TestAppState()),
            studentsProvider.overrideWith(() => _FakeStudentsNotifier([student])),
            batchesProvider.overrideWith(() => _FakeBatchesNotifier([batch])),
            feeStructuresProvider.overrideWith(() => _FakeFeeStructuresNotifier([monthlyStructure])),
            feePaymentsProvider.overrideWith(() => _FakeFeePaymentsNotifier([firstPayment])),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: PaymentCollectionSheet(preselectedStudent: student),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('Next Due Date: 26 Mar 2026'), findsOneWidget);
      expect(find.text('Feb 2026 ✓'), findsOneWidget);
      expect(find.text('Mar 2026'), findsOneWidget);
    });
  });
}

