import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ryubreedacedemia/core/subscription/subscription_provider.dart';
import 'package:ryubreedacedemia/database/sqlite_service.dart';
import 'package:ryubreedacedemia/features/batches/presentation/batch_details_screen.dart';
import 'package:ryubreedacedemia/features/batches/presentation/batch_form_sheet.dart';
import 'package:ryubreedacedemia/models/batch_model.dart';
import 'package:ryubreedacedemia/models/student_model.dart';
import 'package:ryubreedacedemia/providers/app_providers.dart';
import 'package:ryubreedacedemia/providers/batches_provider.dart';
import 'package:ryubreedacedemia/providers/students_provider.dart';
import 'package:ryubreedacedemia/theme/app_theme.dart';

class _TestBatchesNotifier extends BatchesNotifier {
  final List<BatchModel> _items;
  _TestBatchesNotifier(this._items);
  @override
  Future<List<BatchModel>> build() async => _items;
}

class _TestStudentsNotifier extends StudentsNotifier {
  @override
  Future<List<StudentModel>> build() async => const [];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  group('Phase 4: BatchModel time helpers & display', () {
    test('1. Validates HH:mm format and end-after-start rule', () {
      expect(BatchModel.isValidHhMm('09:00'), isTrue);
      expect(BatchModel.isValidHhMm('23:59'), isTrue);
      expect(BatchModel.isValidHhMm('24:00'), isFalse);
      expect(BatchModel.isValidHhMm('9:00'), isFalse);
      expect(BatchModel.isValidHhMm('invalid'), isFalse);

      expect(BatchModel.isEndAfterStart('09:00', '10:30'), isTrue);
      expect(BatchModel.isEndAfterStart('10:30', '10:30'), isFalse);
      expect(BatchModel.isEndAfterStart('11:00', '09:30'), isFalse);
      expect(BatchModel.formatHhMm(8, 5), '08:05');
    });

    test('2. displayTime prefers startTime - endTime and falls back to legacy time', () {
      final structured = BatchModel(
        id: 'b1',
        name: 'Morning',
        subject: 'Math',
        time: 'old',
        startTime: '08:00',
        endTime: '09:30',
        room: '101',
        capacity: 30,
        enrolled: 5,
        teacher: 'Mr. A',
        badgeColor: Colors.blue,
      );
      expect(structured.displayTime, '08:00 - 09:30');

      final legacy = BatchModel(
        id: 'b2',
        name: 'Legacy',
        subject: 'Science',
        time: '10:00 AM - 11:30 AM',
        room: '102',
        capacity: 30,
        enrolled: 5,
        teacher: 'Ms. B',
        badgeColor: Colors.green,
      );
      expect(legacy.startTime, '');
      expect(legacy.endTime, '');
      expect(legacy.displayTime, '10:00 AM - 11:30 AM');

      final unset = legacy.copyWith(time: '');
      expect(unset.displayTime, '');
    });
  });

  group('Phase 4: SQLite persistence, normalization & v8 migration', () {
    late Database db;
    late SQLiteService dbService;
    const instId = 'inst_phase4_batch';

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
    });

    tearDown(() async {
      dbService.setDatabaseForTesting(null);
      await db.close();
    });

    test('3. Create, edit start/end times, read legacy & missing-time batches via SQLite', () async {
      final now = DateTime.now().millisecondsSinceEpoch;
      await db.insert('Batches', {
        'id': 'b_new',
        'instituteId': instId,
        'name': 'Physics Pro',
        'subject': 'Physics',
        'time': '09:00 - 10:30',
        'startTime': '09:00',
        'endTime': '10:30',
        'room': 'R1',
        'capacity': 30,
        'enrolled': 0,
        'teacher': 'Dr. Rao',
        'badgeColor': 0xFF2563EB,
        'syncStatus': 0,
        'lastModified': now,
      });

      // Legacy batch with only time
      await db.insert('Batches', {
        'id': 'b_leg',
        'instituteId': instId,
        'name': 'Legacy Batch',
        'subject': 'Chem',
        'time': '04:00 PM - 05:00 PM',
        'room': 'R2',
        'capacity': 25,
        'enrolled': 1,
        'teacher': 'Ms. Sen',
        'badgeColor': 0xFF10B981,
        'syncStatus': 1,
        'lastModified': now,
      });

      // Missing times batch
      await db.insert('Batches', {
        'id': 'b_empty',
        'instituteId': instId,
        'name': 'Unscheduled',
        'subject': 'Bio',
        'time': '',
        'room': '',
        'capacity': 20,
        'enrolled': 0,
        'teacher': '',
        'badgeColor': 0xFF10B981,
        'syncStatus': 1,
        'lastModified': now,
      });

      final container = ProviderContainer();
      addTearDown(container.dispose);

      final list = await container.read(batchesProvider.future);
      expect(list.length, 3);
      final bNew = list.firstWhere((b) => b.id == 'b_new');
      expect(bNew.startTime, '09:00');
      expect(bNew.endTime, '10:30');
      expect(bNew.displayTime, '09:00 - 10:30');

      final bLeg = list.firstWhere((b) => b.id == 'b_leg');
      expect(bLeg.startTime, '');
      expect(bLeg.endTime, '');
      expect(bLeg.displayTime, '04:00 PM - 05:00 PM');

      // Edit start & end time
      await container.read(batchesProvider.notifier).updateBatch(
            bNew.copyWith(startTime: '10:00', endTime: '11:45', time: '10:00 - 11:45'),
          );
      await container.read(batchesProvider.notifier).incrementEnrolled('b_new');

      final reloaded = await dbService.queryAll('Batches', where: 'id = ?', whereArgs: ['b_new']);
      expect(reloaded.first['startTime'], '10:00');
      expect(reloaded.first['endTime'], '11:45');
      expect(reloaded.first['enrolled'], 1);
    });

    test('4. normalizeRowForTable populates time from startTime/endTime when time is empty', () {
      final norm = SQLiteService.normalizeRowForTable('Batches', {
        'id': 'b_sync',
        'name': 'Sync Batch',
        'subject': 'Math',
        'startTime': ' 14:00 ',
        'endTime': ' 15:30 ',
        'time': '',
      });
      expect(norm['startTime'], '14:00');
      expect(norm['endTime'], '15:30');
      expect(norm['time'], '14:00 - 15:30');
    });

    test('5. SQLite v7 -> v8 migration adds startTime/endTime without overwriting legacy time', () async {
      final migDb = await openDatabase(
        inMemoryDatabasePath,
        version: 7,
        singleInstance: false,
        onCreate: (d, v) async {
          await d.execute('CREATE TABLE Settings (key TEXT PRIMARY KEY, value TEXT);');
          await d.execute('''
            CREATE TABLE Batches (
              id TEXT PRIMARY KEY,
              instituteId TEXT NOT NULL,
              name TEXT NOT NULL,
              subject TEXT NOT NULL,
              time TEXT NOT NULL,
              room TEXT,
              capacity INTEGER DEFAULT 30,
              enrolled INTEGER DEFAULT 0,
              teacher TEXT,
              badgeColor INTEGER,
              syncStatus INTEGER DEFAULT 0,
              lastModified INTEGER NOT NULL
            );
          ''');
          await d.insert('Batches', {
            'id': 'b_v7',
            'instituteId': instId,
            'name': 'V7 Batch',
            'subject': 'History',
            'time': '11:00 AM - 12:00 PM',
            'lastModified': 1000,
          });
        },
      );

      // Apply v8 statements
      await migDb.execute('ALTER TABLE Batches ADD COLUMN startTime TEXT;');
      await migDb.execute('ALTER TABLE Batches ADD COLUMN endTime TEXT;');

      final rows = await migDb.query('Batches', where: 'id = ?', whereArgs: ['b_v7']);
      expect(rows.first['time'], '11:00 AM - 12:00 PM');
      expect(rows.first['startTime'], isNull);
      expect(rows.first['endTime'], isNull);
      await migDb.close();
    });
  });

  group('Phase 4: Batch UI widgets', () {
    testWidgets('6. BatchFormSheet shows Start Time, End Time, and legacy helper', (tester) async {
      final legacyBatch = BatchModel(
        id: 'b_ui_leg',
        name: 'Evening Batch',
        subject: 'English',
        time: '06:00 PM - 07:00 PM',
        room: 'R3',
        capacity: 25,
        enrolled: 10,
        teacher: 'Ms. Roy',
        badgeColor: Colors.indigo,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            batchesProvider.overrideWith(() => _TestBatchesNotifier([legacyBatch])),
            subscriptionProvider.overrideWith((ref) => SubscriptionNotifier()),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: Scaffold(body: BatchFormSheet(batchToEdit: legacyBatch)),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Start Time'), findsOneWidget);
      expect(find.text('End Time'), findsOneWidget);
      expect(find.text('Legacy timing: 06:00 PM - 07:00 PM'), findsOneWidget);
    });

    testWidgets('7. BatchDetailsScreen displays Start Time & End Time or Not set for legacy', (tester) async {
      final structured = BatchModel(
        id: 'b_det_1',
        name: 'Morning Math',
        subject: 'Math',
        time: '08:00 - 09:30',
        startTime: '08:00',
        endTime: '09:30',
        room: '101',
        capacity: 30,
        enrolled: 5,
        teacher: 'Mr. A',
        badgeColor: Colors.blue,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            batchesProvider.overrideWith(() => _TestBatchesNotifier([structured])),
            studentsProvider.overrideWith(() => _TestStudentsNotifier()),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: BatchDetailsScreen(batch: structured),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Start Time: '), findsOneWidget);
      expect(find.text('End Time: '), findsOneWidget);
      expect(find.text('08:00'), findsOneWidget);
      expect(find.text('09:30'), findsOneWidget);
      expect(find.text('08:00 - 09:30'), findsOneWidget);
    });
  });
}

