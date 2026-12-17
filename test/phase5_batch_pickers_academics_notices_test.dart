import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ryubreedacedemia/core/subscription/subscription_model.dart';
import 'package:ryubreedacedemia/core/subscription/subscription_provider.dart';
import 'package:ryubreedacedemia/core/ui/app_pickers.dart';
import 'package:ryubreedacedemia/database/sqlite_service.dart';
import 'package:ryubreedacedemia/features/academics/presentation/academics_screen.dart';
import 'package:ryubreedacedemia/features/academics/presentation/homework_form_sheet.dart';
import 'package:ryubreedacedemia/features/academics/presentation/test_form_sheet.dart';
import 'package:ryubreedacedemia/features/batches/presentation/batch_form_sheet.dart';
import 'package:ryubreedacedemia/main.dart' show SmoothScrollBehavior;
import 'package:ryubreedacedemia/providers/academics_provider.dart';
import 'package:ryubreedacedemia/providers/app_state_provider.dart';
import 'package:ryubreedacedemia/providers/batches_provider.dart';
import 'package:ryubreedacedemia/providers/staff_provider.dart';
import 'package:ryubreedacedemia/providers/students_provider.dart';
import 'package:ryubreedacedemia/state/app_state.dart';

class _TestAppState extends AppState {
  @override
  String get instituteId => 'inst-p5';
}

class _FullSubNotifier extends SubscriptionNotifier {
  _FullSubNotifier() {
    state = SubscriptionModel(
      instituteId: 'inst-p5',
      planId: 'smart199',
      plan: PlanTier.smart199,
      status: 'active',
      validUntil: DateTime.now().toUtc().add(const Duration(days: 30)),
      serverIsValid: true,
      quotas: const PlanQuotas(
        maxStudents: 500,
        maxBatches: 25,
        maxStaff: 25,
        dailyBackupRestoreLimit: -1,
      ),
      screenPermissions: const {
        AppScreenKey.batches: AccessMode.full,
        AppScreenKey.academics: AccessMode.full,
      },
      featurePermissions: const {
        FeatureKey.homework: AccessMode.full,
        FeatureKey.tests: AccessMode.full,
      },
    );
  }
}

class _FakeBatchesNotifier extends BatchesNotifier {
  final List<BatchModel> _items;
  _FakeBatchesNotifier(this._items);
  @override
  Future<List<BatchModel>> build() async => _items;
}

class _FakeStudentsNotifier extends StudentsNotifier {
  @override
  Future<List<StudentModel>> build() async => const [];
}

class _FakeStaffNotifier extends StaffNotifier {
  @override
  Future<List<StaffModel>> build() async => const [];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Database db;
  late SQLiteService dbService;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = await openDatabase(
      inMemoryDatabasePath,
      version: 1,
      singleInstance: false,
      onCreate: (d, v) async {
        await d.execute('PRAGMA foreign_keys = ON;');
      },
    );
    dbService = SQLiteService();
    dbService.activeInstituteId = 'inst-p5';
    dbService.setDatabaseForTesting(db);
    await dbService.createAllTablesForTesting(db);
    await dbService.ensureInstituteExists('inst-p5');
  });

  tearDown(() async {
    await db.close();
  });

  final sampleBatch = BatchModel(
    id: 'b-1',
    name: 'Grade 12 Physics',
    subject: 'Physics',
    time: '09:00 - 10:30',
    startTime: '09:00',
    endTime: '10:30',
    room: 'Room 101',
    capacity: 30,
    enrolled: 10,
    teacher: 'Dr. Verma',
    badgeColor: Colors.blue,
  );

  testWidgets('BatchFormSheet displays Start Time and End Time side by side in one row', (tester) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appStateProvider.overrideWith((ref) => _TestAppState()),
          subscriptionProvider.overrideWith((ref) => _FullSubNotifier()),
          batchesProvider.overrideWith(() => _FakeBatchesNotifier([sampleBatch])),
          staffProvider.overrideWith(() => _FakeStaffNotifier()),
        ],
        child: MaterialApp(
          home: Scaffold(body: BatchFormSheet(batchToEdit: sampleBatch)),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final startFinder = find.widgetWithText(TextFormField, 'Start Time');
    final endFinder = find.widgetWithText(TextFormField, 'End Time');
    expect(startFinder, findsOneWidget);
    expect(endFinder, findsOneWidget);

    final startRect = tester.getRect(startFinder);
    final endRect = tester.getRect(endFinder);
    expect((startRect.top - endRect.top).abs(), lessThan(2.0));
    expect(endRect.left, greaterThan(startRect.right));
  });

  testWidgets('AppPickers.showAppDatePicker & showAppTimePicker select date and time under SmoothScrollBehavior', (tester) async {
    DateTime? pickedDate;
    TimeOfDay? pickedTime;

    await tester.pumpWidget(
      MaterialApp(
        scrollBehavior: const SmoothScrollBehavior(),
        home: Builder(
          builder: (context) => Scaffold(
            body: Column(
              children: [
                ElevatedButton(
                  onPressed: () async {
                    pickedDate = await AppPickers.showAppDatePicker(
                      context: context,
                      initialDate: DateTime(2026, 12, 15),
                      firstDate: DateTime(2025, 1, 1),
                      lastDate: DateTime(2027, 12, 31),
                    );
                  },
                  child: const Text('Pick Date'),
                ),
                ElevatedButton(
                  onPressed: () async {
                    pickedTime = await AppPickers.showAppTimePicker(
                      context: context,
                      initialTime: const TimeOfDay(hour: 9, minute: 0),
                    );
                  },
                  child: const Text('Pick Time'),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Pick Date'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('20'));
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(pickedDate, DateTime(2026, 12, 20));

    await tester.tap(find.text('Pick Time'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(pickedTime, const TimeOfDay(hour: 9, minute: 0));
  });

  testWidgets('HomeworkFormSheet & TestFormSheet save, persist in SQLite, and display descriptions in AcademicsScreen', (tester) async {
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final container = ProviderContainer(
      overrides: [
        appStateProvider.overrideWith((ref) => _TestAppState()),
        subscriptionProvider.overrideWith((ref) => _FullSubNotifier()),
        batchesProvider.overrideWith(() => _FakeBatchesNotifier([sampleBatch])),
        studentsProvider.overrideWith(() => _FakeStudentsNotifier()),
      ],
    );
    addTearDown(container.dispose);
    await tester.runAsync(() => container.read(homeworksProvider.future));
    await tester.runAsync(() => container.read(testsProvider.future));

    // 1. Homework Create with Description
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () => HomeworkFormSheet.show(context),
                child: const Text('Open HW'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open HW'));
    await tester.pumpAndSettle();

    await tester.enterText(find.widgetWithText(TextFormField, 'Assignment Title *'), 'Optics Sheet');
    await tester.enterText(find.widgetWithText(TextFormField, 'Subject *'), 'Physics');
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Grade 12 Physics').last);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Description'),
      'Solve Q1 to Q15 from Chapter 9.',
    );
    await tester.ensureVisible(find.text('Publish Assignment'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Publish Assignment'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pumpAndSettle();
    if (find.text('OK').evaluate().isNotEmpty) {
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
    }

    final savedHws = await tester.runAsync(() => container.read(homeworksProvider.future));
    expect(savedHws!.length, 1);
    expect(savedHws.first.description, 'Solve Q1 to Q15 from Chapter 9.');

    // 2. Test Create with Description
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () => TestFormSheet.show(context),
                child: const Text('Open Test'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open Test'));
    await tester.pumpAndSettle();

    await tester.enterText(find.widgetWithText(TextFormField, 'Test / Exam Title *'), 'Unit Test 1');
    await tester.enterText(find.widgetWithText(TextFormField, 'Subject *'), 'Physics');
    await tester.tap(find.byType(DropdownButtonFormField<String>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Grade 12 Physics').last);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Description'),
      'Covers Wave Optics and Interference.',
    );
    await tester.ensureVisible(find.text('Schedule Test').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Schedule Test').last);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pumpAndSettle();
    if (find.text('OK').evaluate().isNotEmpty) {
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
    }

    final savedTests = await tester.runAsync(() => container.read(testsProvider.future));
    expect(savedTests!.length, 1);
    expect(savedTests.first.description, 'Covers Wave Optics and Interference.');

    // 3. AcademicsScreen displays both descriptions and has no Materials tab
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: AcademicsScreen()),
      ),
    );
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();

    expect(find.text('Materials'), findsNothing);
    expect(find.text('Solve Q1 to Q15 from Chapter 9.'), findsOneWidget);

    await tester.tap(find.text('Tests'));
    await tester.pumpAndSettle();
    expect(find.text('Covers Wave Optics and Interference.'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
  });

  test('Notices route is disabled in main.dart and hidden in app_shell.dart while preserving source files', () {
    final mainContent = File('lib/main.dart').readAsStringSync();
    expect(mainContent, contains('AppRoutes.notices'));
    expect(mainContent, contains('AppRoutes.dashboard'));

    final shellContent = File('lib/app/navigation/app_shell.dart').readAsStringSync();
    expect(shellContent, contains('_noticesEnabled = false'));
    expect(File('lib/features/notices/presentation/notices_screen.dart').existsSync(), isTrue);
  });
}
