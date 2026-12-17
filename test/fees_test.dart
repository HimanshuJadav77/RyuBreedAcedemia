import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ryubreedacedemia/state/app_state.dart';
import 'package:ryubreedacedemia/providers/app_providers.dart';
import 'package:ryubreedacedemia/providers/students_provider.dart';
import 'package:ryubreedacedemia/providers/fee_structures_provider.dart';
import 'package:ryubreedacedemia/core/subscription/subscription_model.dart';
import 'package:ryubreedacedemia/core/subscription/subscription_provider.dart';
import 'package:ryubreedacedemia/core/fees/fee_accounting.dart';
import 'package:ryubreedacedemia/features/fees/presentation/fees_screen.dart';
import 'package:ryubreedacedemia/features/fees/presentation/payment_collection_sheet.dart';
import 'package:ryubreedacedemia/services/pdf_service.dart';
import 'package:ryubreedacedemia/theme/app_theme.dart';

class FakeFeePaymentsNotifier extends FeePaymentsNotifier {
  final List<FeePaymentModel> initialPayments;
  final List<FeePaymentModel> recordedPayments = [];
  bool recordPaymentCalled = false;

  FakeFeePaymentsNotifier([this.initialPayments = const []]);

  @override
  Future<List<FeePaymentModel>> build() async {
    return List.from(initialPayments);
  }

  @override
  Future<void> refresh() async {
    state = AsyncValue.data(List.from(initialPayments + recordedPayments));
  }

  @override
  Future<void> recordPayment({
    required FeePaymentModel payment,
    required String instituteId,
  }) async {
    recordPaymentCalled = true;
    recordedPayments.add(payment);
    final current = state.value ?? [];
    state = AsyncValue.data([payment, ...current]);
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

class FakeFeeStructuresNotifier extends FeeStructuresNotifier {
  final List<FeeStructureModel> initialStructures;
  FakeFeeStructuresNotifier([this.initialStructures = const []]);

  @override
  Future<List<FeeStructureModel>> build() async {
    return List.from(initialStructures);
  }
}

StudentModel _makeSampleStudent({
  String id = 's1',
  String name = 'Aarav Patel',
  String rollNo = '101',
  String batch = 'Grade 10 Physics',
  double feeDue = 5000.0,
  double feePaid = 20000.0,
}) {
  return StudentModel(
    id: id,
    studentId: 'STD-001',
    name: name,
    rollNo: rollNo,
    batch: batch,
    phone: '9876543210',
    parentName: 'Mr Patel',
    parentPhone: '9876543211',
    attendancePct: 95.0,
    feeDue: feeDue,
    feePaid: feePaid,
    status: 'Active',
    admissionDate: DateTime(2026, 2, 1),
    attendanceToday: 'Present',
    avatarUrl: '👨‍🎓',
    recentRank: '1',
  );
}

FeePaymentModel _makeSamplePayment({
  String id = 'p1',
  String receiptNo = 'RCP-11111',
  String studentName = 'Aarav Patel',
  double amount = 5000.0,
  String batch = 'Grade 10 Physics',
}) {
  return FeePaymentModel(
    id: id,
    studentId: 's1',
    studentName: studentName,
    batch: batch,
    amount: amount,
    paymentMethod: 'Cash',
    receiptNo: receiptNo,
    paymentDate: DateTime(2026, 12, 15, 10),
    notes: '',
    status: FeePaymentStatus.success,
  );
}

void main() {
  testWidgets('FeesScreen renders financial metrics, dues list, and collect CTA', (tester) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    final s1 = _makeSampleStudent(id: 's1', name: 'Aarav Patel', feeDue: 5000.0, feePaid: 20000.0);
    final s2 = _makeSampleStudent(id: 's2', name: 'Diya Sharma', feeDue: 0.0, feePaid: 25000.0);

    final payment = _makeSamplePayment();

    final structure = FeeStructureModel(
      id: 'fs_g10',
      batchId: 'b_g10',
      batchName: 'Grade 10 Physics',
      amount: 25000.0,
      frequency: 'one-time',
      dueDay: 5,
      description: 'Course fee',
      isActive: true,
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          studentsProvider.overrideWith(() => FakeStudentsNotifier([s1, s2])),
          feeStructuresProvider.overrideWith(() => FakeFeeStructuresNotifier([structure])),
          feePaymentsProvider.overrideWith(() => FakeFeePaymentsNotifier([payment])),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: const FeesScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Verify top financial overview cards (compact)
    expect(find.text('Total Collected'), findsOneWidget);
    expect(find.text('Outstanding'), findsOneWidget);
    expect(find.text('Students Due'), findsOneWidget);
    expect(find.text('Collect Fee'), findsOneWidget);

    // Verify student list shows both students and their Collect CTAs
    expect(find.text('Aarav Patel'), findsOneWidget);
    expect(find.text('Diya Sharma'), findsOneWidget);
    expect(find.textContaining('Due:'), findsOneWidget);
    expect(find.text('Collect'), findsNWidgets(2));

    // Filter by search query
    await tester.enterText(find.byType(TextField), 'Aarav');
    await tester.pumpAndSettle();

    expect(find.text('Aarav Patel'), findsOneWidget);
    expect(find.text('Diya Sharma'), findsNothing);

    // Closed batch filter does not show batch name label on bar
    expect(find.text('All Batches'), findsNothing);
    // Open batch filter menu to verify selection options
    await tester.tap(find.byIcon(Icons.filter_list_outlined));
    await tester.pumpAndSettle();
    expect(find.text('All Batches'), findsOneWidget);
    await tester.tap(find.text('All Batches'));
    await tester.pumpAndSettle();
  });

  testWidgets('Payment History opens full page with search, filters, PDF share, and WhatsApp', (tester) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    final s1 = _makeSampleStudent();
    final p1 = _makeSamplePayment(id: 'p1', receiptNo: 'RCP-11111', studentName: 'Aarav Patel', amount: 5000.0);
    final p2 = _makeSamplePayment(id: 'p2', receiptNo: 'RCP-22222', studentName: 'Diya Sharma', amount: 8000.0);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          studentsProvider.overrideWith(() => FakeStudentsNotifier([s1])),
          feePaymentsProvider.overrideWith(() => FakeFeePaymentsNotifier([p1, p2])),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: const FeesScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Open Payment History via the receipt icon button
    await tester.tap(find.byIcon(Icons.receipt_long_outlined));
    await tester.pumpAndSettle();

    // Verify full-page screen is open with PDF Share & WhatsApp buttons
    expect(find.text('Payment History'), findsOneWidget);
    expect(find.text('RCP-11111 • Grade 10 Physics'), findsOneWidget);
    expect(find.text('RCP-22222 • Grade 10 Physics'), findsOneWidget);
    expect(find.text('₹5000'), findsWidgets);
    expect(find.text('₹8000'), findsOneWidget);
    expect(find.byIcon(Icons.share_outlined), findsNWidgets(2));
    expect(find.byIcon(Icons.chat_outlined), findsNWidgets(2));

    // Search for RCP-11111 in the full-page search field
    await tester.enterText(find.byType(TextField).last, '11111');
    await tester.pumpAndSettle();

    expect(find.text('RCP-11111 • Grade 10 Physics'), findsOneWidget);
    expect(find.text('RCP-22222 • Grade 10 Physics'), findsNothing);

    // Close the full-page modal
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();

    expect(find.text('Payment History'), findsNothing);
  });

  test('Receipt PDF and WhatsApp URI include accurate paid, dues, and unpaid breakdown', () async {
    final s1 = _makeSampleStudent(feeDue: 0.0, feePaid: 0.0).copyWith(
      admissionDate: DateTime(2026, 9, 1),
    );
    final struct = FeeStructureModel(
      id: 'fs_m',
      batchId: 'b_g10',
      batchName: 'Grade 10 Physics',
      amount: 1000.0,
      frequency: 'monthly',
      dueDay: 5,
      description: 'Monthly tuition',
      isActive: true,
    );
    final p1 = _makeSamplePayment(amount: 2000.0);
    final summary = FeeAccounting.calculate(
      student: s1,
      feeStructure: struct,
      payments: [p1],
      asOfDate: DateTime(2026, 12, 15),
    );

    final bytes = await PdfService.instance.generateFeeReceiptBytes(
      instituteName: 'RyuBreed Academia',
      receiptNo: p1.receiptNo,
      student: s1,
      amountPaidNow: p1.amount,
      paymentMode: p1.paymentMethod,
      feeSummary: summary,
      paidMonths: const ['2026-09', '2026-10'],
      paymentDate: p1.paymentDate,
    );
    expect(bytes, isNotEmpty);

    final waUri = PaymentCollectionSheet.buildParentWhatsAppUri(
      student: s1,
      amount: p1.amount,
      paidMonths: const ['2026-09', '2026-10'],
      paymentMethod: p1.paymentMethod,
      receiptNo: p1.receiptNo,
      paymentDate: p1.paymentDate,
      instituteName: 'RyuBreed Academia',
      feeSummary: summary,
    );
    expect(waUri, isNotNull);
    final decodedText = waUri!.queryParameters['text'] ?? '';
    expect(decodedText, contains('Total Paid: ₹2000'));
    expect(decodedText, contains('Remaining Dues: ₹2000'));
    expect(decodedText, contains('unpaid mo'));
  });

  testWidgets('PaymentCollectionSheet validates fields and records payment', (tester) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    final s1 = _makeSampleStudent(feeDue: 3500.0);
    final fakePayments = FakeFeePaymentsNotifier([]);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          studentsProvider.overrideWith(() => FakeStudentsNotifier([s1])),
          feePaymentsProvider.overrideWith(() => fakePayments),
          screenEntitlementProvider(AppScreenKey.fees).overrideWithValue(AccessMode.full),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: Builder(
              builder: (ctx) => Center(
                child: ElevatedButton(
                  onPressed: () => PaymentCollectionSheet.show(ctx, preselectedStudent: s1),
                  child: const Text('Open Collect Sheet'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Open Collect Sheet'));
    await tester.pumpAndSettle();

    expect(find.text('Collect Fee Payment'), findsOneWidget);
    // The outstanding due info pill shows "Outstanding Due: ₹3500"
    expect(find.textContaining('Outstanding Due'), findsOneWidget);

    // Confirm Payment
    await tester.tap(find.text('Confirm Payment'));
    await tester.pumpAndSettle();

    // Handle the success dialog - tap OK to close
    if (find.text('OK').evaluate().isNotEmpty) {
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
    }

    // Wait for bottom sheet to close
    await tester.pumpAndSettle();

    expect(fakePayments.recordPaymentCalled, isTrue);
    expect(fakePayments.recordedPayments.last.amount, 3500.0);
    expect(fakePayments.recordedPayments.last.studentName, 'Aarav Patel');
  });

  testWidgets('FeesScreen renders properly in AMOLED dark theme', (tester) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    final s1 = _makeSampleStudent();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          studentsProvider.overrideWith(() => FakeStudentsNotifier([s1])),
          feePaymentsProvider.overrideWith(() => FakeFeePaymentsNotifier([])),
        ],
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          themeMode: ThemeMode.dark,
          home: const FeesScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Total Collected'), findsOneWidget);
    expect(find.byType(Card), findsWidgets);
  });
}