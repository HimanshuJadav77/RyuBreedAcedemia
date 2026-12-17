import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:ryubreedacedemia/core/fees/fee_accounting.dart';
import 'package:ryubreedacedemia/features/fees/presentation/payment_collection_sheet.dart';
import 'package:ryubreedacedemia/features/reports/presentation/reports_screen.dart';
import 'package:ryubreedacedemia/features/students/presentation/student_details_screen.dart';
import 'package:ryubreedacedemia/features/students/presentation/students_screen.dart';
import 'package:ryubreedacedemia/providers/app_state_provider.dart';
import 'package:ryubreedacedemia/providers/attendance_provider.dart';
import 'package:ryubreedacedemia/providers/batches_provider.dart';
import 'package:ryubreedacedemia/providers/fee_structures_provider.dart';
import 'package:ryubreedacedemia/providers/students_provider.dart';
import 'package:ryubreedacedemia/routes/app_routes.dart';
import 'package:ryubreedacedemia/state/app_state.dart';

class _TestAppState extends AppState {
  @override
  String get instituteId => 'inst-p3';
  @override
  String get instituteName => 'RyuBreed Test Academy';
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

class _FakeAttendanceRecordsNotifier extends AttendanceRecordsNotifier {
  @override
  Future<List<AttendanceRecordModel>> build() async => const [];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final sampleBatch = BatchModel(
    id: 'b-1',
    name: 'Morning Math',
    subject: 'Math',
    time: '08:00 - 09:00',
    room: 'Room 101',
    capacity: 30,
    enrolled: 1,
    teacher: 'Mr. Rao',
    badgeColor: Colors.blue,
  );

  final sampleStudent = StudentModel(
    id: 's-1',
    studentId: 'STD-001',
    name: 'Aarav Sharma',
    rollNo: 'R101',
    batchId: 'b-1',
    batch: 'Morning Math',
    phone: '9876543210',
    parentName: 'Rajesh Sharma',
    parentPhone: '9876543211',
    attendancePct: 92.0,
    feeDue: 0.0,
    feePaid: 2000.0,
    admissionDate: DateTime(2026, 10, 1),
    status: 'active',
    avatarUrl: '',
    recentRank: '-',
  );

  final sampleStructure = FeeStructureModel(
    id: 'fs-1',
    batchId: 'b-1',
    batchName: 'Morning Math',
    amount: 1000,
    frequency: 'Monthly',
    dueDay: 10,
    description: 'Monthly tuition fee',
  );

  final samplePayments = [
    FeePaymentModel(
      id: 'fp-1',
      studentId: 's-1',
      studentName: 'Aarav Sharma',
      batch: 'Morning Math',
      amount: 1000,
      paymentDate: DateTime(2026, 10, 5),
      paymentMethod: 'UPI',
      receiptNo: 'RCP-1001',
      status: FeePaymentStatus.success,
      notes: FeePaymentMonths.attachMonths('Oct fee', ['2026-10']),
    ),
    FeePaymentModel(
      id: 'fp-2',
      studentId: 's-1',
      studentName: 'Aarav Sharma',
      batch: 'Morning Math',
      amount: 1000,
      paymentDate: DateTime(2026, 11, 6),
      paymentMethod: 'Cash',
      receiptNo: 'RCP-1002',
      status: FeePaymentStatus.success,
      notes: FeePaymentMonths.attachMonths('Nov fee', ['2026-11']),
    ),
  ];

  testWidgets('StudentsScreen shows roll no, batch, and accurate Paid/Due amounts without Paid Status badge', (tester) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appStateProvider.overrideWith((ref) => _TestAppState()),
          studentsProvider.overrideWith(() => _FakeStudentsNotifier([sampleStudent])),
          batchesProvider.overrideWith(() => _FakeBatchesNotifier([sampleBatch])),
          feeStructuresProvider.overrideWith(() => _FakeFeeStructuresNotifier([sampleStructure])),
          feePaymentsProvider.overrideWith(() => _FakeFeePaymentsNotifier(samplePayments)),
        ],
        child: const MaterialApp(home: StudentsScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Aarav Sharma'), findsOneWidget);
    expect(find.text('#R101'), findsOneWidget);
    expect(find.text('Morning Math'), findsAtLeastNWidgets(1));
    expect(find.text('• Paid ₹2000'), findsOneWidget);
    expect(find.textContaining('• Due ₹'), findsOneWidget);
    expect(find.text('Paid in Full'), findsNothing);
  });

  testWidgets('StudentDetailsScreen fee card redirects to /fees route via GoRouter instead of pushing nested FeesScreen', (tester) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final router = GoRouter(
      initialLocation: AppRoutes.students,
      routes: [
        GoRoute(
          path: AppRoutes.students,
          builder: (context, state) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () => StudentDetailsScreen.push(context, sampleStudent),
                child: const Text('Open Student'),
              ),
            ),
          ),
        ),
        GoRoute(
          path: AppRoutes.fees,
          builder: (context, state) => const Scaffold(
            body: Center(child: Text('Home Fees Tab')),
          ),
        ),
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appStateProvider.overrideWith((ref) => _TestAppState()),
          studentsProvider.overrideWith(() => _FakeStudentsNotifier([sampleStudent])),
          feeStructuresProvider.overrideWith(() => _FakeFeeStructuresNotifier([sampleStructure])),
          feePaymentsProvider.overrideWith(() => _FakeFeePaymentsNotifier(samplePayments)),
          attendanceRecordsProvider.overrideWith(() => _FakeAttendanceRecordsNotifier()),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Open Student'));
    await tester.pumpAndSettle();
    expect(find.text('View / Collect →'), findsOneWidget);

    await tester.ensureVisible(find.text('View / Collect →'));
    await tester.tap(find.text('View / Collect →'));
    await tester.pumpAndSettle();

    expect(find.text('Home Fees Tab'), findsOneWidget);
  });

  test('PaymentCollectionSheet.buildParentWhatsAppUri formats parent WhatsApp URI with payment details', () {
    final uri = PaymentCollectionSheet.buildParentWhatsAppUri(
      student: sampleStudent,
      amount: 1000,
      paidMonths: ['2026-11'],
      paymentMethod: 'UPI',
      receiptNo: 'RCP-1002',
      paymentDate: DateTime(2026, 11, 6),
      instituteName: 'RyuBreed Test Academy',
    );
    expect(uri, isNotNull);
    expect(uri!.host, 'wa.me');
    expect(uri.path, '/919876543211');
    final decoded = uri.queryParameters['text'] ?? '';
    expect(decoded, contains('Aarav Sharma'));
    expect(decoded, contains('Roll #R101'));
    expect(decoded, contains('Morning Math'));
    expect(decoded, contains('₹1000'));
    expect(decoded, contains('Nov 2026'));
    expect(decoded, contains('RCP-1002'));
    expect(decoded, contains('UPI'));

    final noPhoneStudent = StudentModel(
      id: 's-no-phone',
      studentId: 'STD-999',
      name: 'No Phone',
      rollNo: 'R999',
      batch: 'Morning Math',
      phone: '',
      parentName: 'Parent',
      parentPhone: '',
      attendancePct: 100.0,
      feeDue: 0.0,
      feePaid: 0.0,
      admissionDate: DateTime(2026, 10, 1),
      avatarUrl: '',
      recentRank: '-',
    );
    expect(
      PaymentCollectionSheet.buildParentWhatsAppUri(
        student: noPhoneStudent,
        amount: 500,
        paidMonths: ['2026-11'],
        paymentMethod: 'Cash',
        receiptNo: 'RCP-0',
        paymentDate: DateTime(2026, 11, 6),
      ),
      isNull,
    );
  });

  testWidgets('ReportsScreen shows Total Fees, Paid, Dues, and filters Monthly Payment Details by selected month', (tester) async {
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appStateProvider.overrideWith((ref) => _TestAppState()),
          studentsProvider.overrideWith(() => _FakeStudentsNotifier([sampleStudent])),
          batchesProvider.overrideWith(() => _FakeBatchesNotifier([sampleBatch])),
          feeStructuresProvider.overrideWith(() => _FakeFeeStructuresNotifier([sampleStructure])),
          feePaymentsProvider.overrideWith(() => _FakeFeePaymentsNotifier(samplePayments)),
        ],
        child: const MaterialApp(home: ReportsScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Fee Collection Summary'), findsOneWidget);
    expect(find.text('Total Fees'), findsOneWidget);
    expect(find.text('Paid Months Breakdown'), findsOneWidget);
    expect(find.text('Monthly Payment Details'), findsOneWidget);
    expect(find.text('Receipt: RCP-1001'), findsOneWidget);
    expect(find.text('Receipt: RCP-1002'), findsOneWidget);

    // Filter by Oct 2026
    await tester.ensureVisible(find.text('All Months'));
    await tester.tap(find.text('All Months'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Oct 2026').last);
    await tester.pumpAndSettle();

    expect(find.text('Monthly Payment Details (Oct 2026)'), findsOneWidget);
    expect(find.text('Receipt: RCP-1001'), findsOneWidget);
    expect(find.text('Receipt: RCP-1002'), findsNothing);
  });
}
