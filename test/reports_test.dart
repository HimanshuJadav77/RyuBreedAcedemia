import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ryubreedacedemia/state/app_state.dart';
import 'package:ryubreedacedemia/providers/app_providers.dart';
import 'package:ryubreedacedemia/providers/students_provider.dart';
import 'package:ryubreedacedemia/providers/batches_provider.dart';
import 'package:ryubreedacedemia/features/reports/presentation/reports_screen.dart';
import 'package:ryubreedacedemia/services/pdf_service.dart';
import 'package:ryubreedacedemia/theme/app_theme.dart';

class FakeStudentsNotifier extends StudentsNotifier {
  final List<StudentModel> initialList;
  FakeStudentsNotifier([this.initialList = const []]);

  @override
  Future<List<StudentModel>> build() async => List.from(initialList);
}

class FakeBatchesNotifier extends BatchesNotifier {
  final List<BatchModel> initialBatches;
  FakeBatchesNotifier([this.initialBatches = const []]);

  @override
  Future<List<BatchModel>> build() async => initialBatches;
}

void main() {
  final sampleBatches = [
    BatchModel(
      id: 'b1',
      name: 'Grade 10 Physics',
      subject: 'Physics',
      time: '04:00 PM',
      room: 'Room 101',
      capacity: 30,
      enrolled: 25,
      teacher: 'Dr. Bose',
      badgeColor: AppColors.accent,
    ),
  ];

  final sampleStudents = [
    StudentModel(
      id: 's1',
      studentId: 's1',
      name: 'Aarav Patel',
      batch: 'Grade 10 Physics',
      rollNo: '101',
      phone: '9876543210',
      parentName: 'Ramesh Patel',
      parentPhone: '9876543211',
      attendancePct: 92.0,
      feeDue: 2500.0,
      feePaid: 15000.0,
      status: 'Active',
      admissionDate: DateTime.now(),
      attendanceToday: 'Present',
      avatarUrl: '👨‍🎓',
      recentRank: '1',
    ),
    StudentModel(
      id: 's2',
      studentId: 's2',
      name: 'Diya Sharma',
      batch: 'Grade 10 Physics',
      rollNo: '102',
      phone: '9876543212',
      parentName: 'Sanjay Sharma',
      parentPhone: '9876543213',
      attendancePct: 88.0,
      feeDue: 0.0,
      feePaid: 17500.0,
      status: 'Active',
      admissionDate: DateTime.now(),
      attendanceToday: 'Absent',
      avatarUrl: '👩‍🎓',
      recentRank: '2',
    ),
  ];

  Widget buildTestableWidget({
    List<BatchModel> batches = const [],
    List<StudentModel> students = const [],
  }) {
    return ProviderScope(
      overrides: [
        batchesProvider.overrideWith(() => FakeBatchesNotifier(batches)),
        studentsProvider.overrideWith(() => FakeStudentsNotifier(students)),
      ],
      child: const MaterialApp(
        home: ReportsScreen(),
      ),
    );
  }

  testWidgets('ReportsScreen renders tabs and overview metrics correctly', (tester) async {
    await tester.pumpWidget(buildTestableWidget(
      batches: sampleBatches,
      students: sampleStudents,
    ));
    await tester.pumpAndSettle();

    expect(find.text('Overview'), findsOneWidget);
    expect(find.text('Batches'), findsOneWidget);
    expect(find.text('Export Reports'), findsOneWidget);

    // Attendance Health
    expect(find.text('Attendance Health'), findsOneWidget);
    expect(find.text('90.0%'), findsOneWidget); // Avg of 92 and 88
    expect(find.text('1'), findsNWidgets(2)); // 1 present, 1 absent

    // Fee Collection Summary
    expect(find.text('Fee Collection Summary'), findsOneWidget);
    expect(find.text('₹32500'), findsOneWidget); // 15000 + 17500
    expect(find.text('₹2500'), findsOneWidget); // Total due
  });

  testWidgets('Batches tab displays batch metrics, attendance, and dues', (tester) async {
    await tester.pumpWidget(buildTestableWidget(
      batches: sampleBatches,
      students: sampleStudents,
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Batches'));
    await tester.pumpAndSettle();

    expect(find.text('Grade 10 Physics'), findsOneWidget);
    expect(find.text('2 / 30'), findsOneWidget);
    expect(find.text('Avg Attendance: 90.0%'), findsOneWidget);
    expect(find.text('Pending Dues: ₹2500'), findsOneWidget);
  });

  testWidgets('Export tab renders PDF and CSV export cards', (tester) async {
    await tester.pumpWidget(buildTestableWidget(
      batches: sampleBatches,
      students: sampleStudents,
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Export Reports'));
    await tester.pumpAndSettle();

    expect(find.text('Institute Summary PDF'), findsOneWidget);
    expect(find.text('Export & Share PDF'), findsOneWidget);
    expect(find.text('Student Academic Progress Report'), findsOneWidget);
    expect(find.text('Generate Student PDF'), findsOneWidget);
    expect(find.text('Roster CSV'), findsOneWidget);
    expect(find.text('Dues Ledger CSV'), findsOneWidget);
  });

  test('PdfService generates valid institute executive report bytes', () async {
    final bytes = await PdfService.instance.generateInstituteReportBytes(
      instituteName: 'Test Academy',
      totalStudents: 2,
      totalBatches: 1,
      totalFeeCollected: 32500.0,
      totalFeeDue: 2500.0,
      averageAttendancePct: 90.0,
      batches: sampleBatches,
    );

    expect(bytes, isNotEmpty);
    expect(bytes.length, greaterThan(100));
  });
}
