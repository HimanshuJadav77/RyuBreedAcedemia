import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ryubreedacedemia/state/app_state.dart';
import 'package:ryubreedacedemia/providers/app_providers.dart';
import 'package:ryubreedacedemia/providers/app_state_provider.dart';
import 'package:ryubreedacedemia/providers/batches_provider.dart';
import 'package:ryubreedacedemia/providers/staff_provider.dart';
import 'package:ryubreedacedemia/features/staff/presentation/staff_screen.dart';
import 'package:ryubreedacedemia/core/ui/empty_view.dart';
import 'package:ryubreedacedemia/theme/app_theme.dart';

class FakeStaffNotifier extends StaffNotifier {
  final List<StaffModel> initialList;
  FakeStaffNotifier([this.initialList = const []]);

  @override
  Future<List<StaffModel>> build() async => List.from(initialList);

  @override
  Future<void> refresh() async {
    state = AsyncValue.data(List.from(initialList));
  }

  @override
  Future<void> addStaff(StaffModel staff) async {
    final current = List<StaffModel>.from(state.value ?? []);
    state = AsyncValue.data([...current, staff]);
  }

  @override
  Future<void> updateStaff(StaffModel staff) async {
    final current = List<StaffModel>.from(state.value ?? []);
    final index = current.indexWhere((s) => s.id == staff.id);
    if (index != -1) {
      current[index] = staff;
      state = AsyncValue.data(current);
    }
  }

  @override
  Future<void> removeStaff(String staffId) async {
    final current = List<StaffModel>.from(state.value ?? []);
    current.removeWhere((s) => s.id != staffId);
    state = AsyncValue.data(current);
  }

  @override
  Future<void> toggleStaffStatus(String staffId) async {
    final current = List<StaffModel>.from(state.value ?? []);
    final index = current.indexWhere((s) => s.id == staffId);
    if (index != -1) {
      current[index] = current[index].copyWith(isActive: !current[index].isActive);
      state = AsyncValue.data(current);
    }
  }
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
      name: 'Class 10 Science',
      subject: 'Physics',
      teacher: 'Dr. Vikram Sarabhai',
      time: '10:00 AM',
      room: 'Room 101',
      capacity: 30,
      enrolled: 15,
      badgeColor: AppColors.accent,
    ),
    BatchModel(
      id: 'b2',
      name: 'Class 12 Maths',
      subject: 'Calculus',
      teacher: 'Prof. Ramanujan',
      time: '11:30 AM',
      room: 'Room 202',
      capacity: 25,
      enrolled: 20,
      badgeColor: AppColors.accent,
    ),
  ];

  final sampleStaff = [
    StaffModel(
      id: 's1',
      name: 'Dr. Vikram Sarabhai',
      email: 'vikram@ryubreed.edu',
      phone: '9876543210',
      role: 'teacher',
      batchIds: ['b1'],
      isActive: true,
      createdAt: DateTime(2025, 1, 1),
    ),
    StaffModel(
      id: 's2',
      name: 'Anita Sharma',
      email: 'anita@ryubreed.edu',
      phone: '9876500000',
      role: 'admin',
      batchIds: [],
      isActive: true,
      createdAt: DateTime(2025, 1, 5),
    ),
    StaffModel(
      id: 's3',
      name: 'Rajesh Gupta',
      email: 'rajesh@ryubreed.edu',
      phone: '9876511111',
      role: 'accountant',
      batchIds: [],
      isActive: false,
      createdAt: DateTime(2025, 1, 10),
    ),
  ];

  Widget buildTestWidget({
    List<StaffModel> staff = const [],
    List<BatchModel> batches = const [],
    AppState? appState,
  }) {
    final state = appState ?? AppState();
    return ProviderScope(
      overrides: [
        appStateProvider.overrideWith((ref) => state),
        staffProvider.overrideWith(() => FakeStaffNotifier(staff)),
        batchesProvider.overrideWith(() => FakeBatchesNotifier(batches)),
      ],
      child: MaterialApp(
        theme: AppTheme.lightTheme,
        home: const StaffScreen(),
      ),
    );
  }

  testWidgets('StaffScreen shows EmptyView when directory is empty', (tester) async {
    await tester.pumpWidget(buildTestWidget(
      staff: [],
      batches: sampleBatches,
    ));
    await tester.pumpAndSettle();

    expect(find.byType(EmptyView), findsOneWidget);
    expect(find.text('No Staff Members Found'), findsNothing);
    expect(find.text('No Staff Members'), findsOneWidget);
    expect(find.text('+ Add Staff'), findsOneWidget);
  });

  testWidgets('StaffScreen renders staff members with role badges and contact information', (tester) async {
    await tester.pumpWidget(buildTestWidget(
      staff: sampleStaff,
      batches: sampleBatches,
    ));
    await tester.pumpAndSettle();

    expect(find.text('Dr. Vikram Sarabhai'), findsOneWidget);
    expect(find.text('Anita Sharma'), findsOneWidget);
    expect(find.text('Rajesh Gupta'), findsOneWidget);

    expect(find.text('TEACHER'), findsOneWidget);
    expect(find.text('ADMIN'), findsOneWidget);
    expect(find.text('ACCOUNTANT'), findsOneWidget);

    // Active/Inactive indicators
    expect(find.text('Active'), findsNWidgets(2));
    expect(find.text('Inactive'), findsOneWidget);

    // Assigned batch badge
    expect(find.text('Class 10 Science'), findsOneWidget);
  });

  testWidgets('StaffScreen searches by name and email dynamically', (tester) async {
    await tester.pumpWidget(buildTestWidget(
      staff: sampleStaff,
      batches: sampleBatches,
    ));
    await tester.pumpAndSettle();

    final searchField = find.byType(TextField);
    expect(searchField, findsOneWidget);

    await tester.enterText(searchField, 'Anita');
    await tester.pumpAndSettle();

    expect(find.text('Anita Sharma'), findsOneWidget);
    expect(find.text('Dr. Vikram Sarabhai'), findsNothing);
    expect(find.text('Rajesh Gupta'), findsNothing);

    await tester.enterText(searchField, 'rajesh@ryubreed.edu');
    await tester.pumpAndSettle();

    expect(find.text('Rajesh Gupta'), findsOneWidget);
    expect(find.text('Anita Sharma'), findsNothing);
  });

  testWidgets('StaffScreen filters by role using filter chips', (tester) async {
    await tester.pumpWidget(buildTestWidget(
      staff: sampleStaff,
      batches: sampleBatches,
    ));
    await tester.pumpAndSettle();

    // Tap on Admins filter chip
    await tester.tap(find.text('Admins'));
    await tester.pumpAndSettle();

    expect(find.text('Anita Sharma'), findsOneWidget);
    expect(find.text('Dr. Vikram Sarabhai'), findsNothing);
    expect(find.text('Rajesh Gupta'), findsNothing);

    // Tap on Accountants filter chip
    await tester.tap(find.text('Accountants'));
    await tester.pumpAndSettle();

    expect(find.text('Rajesh Gupta'), findsOneWidget);
    expect(find.text('Dr. Vikram Sarabhai'), findsNothing);
    expect(find.text('Anita Sharma'), findsNothing);
  });

  testWidgets('StaffScreen shows quota indicator and handles limit banner', (tester) async {
    final state = AppState();
    await tester.pumpWidget(buildTestWidget(
      staff: sampleStaff,
      batches: sampleBatches,
      appState: state,
    ));
    await tester.pumpAndSettle();

    // State maxStaff by default on free plan is 1
    expect(find.textContaining('Staff Quota:'), findsOneWidget);
    expect(find.textContaining('Limit Reached'), findsOneWidget);
  });
}
