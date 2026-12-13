import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:responsive_framework/responsive_framework.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ryubreedacedemia/app/navigation/app_shell.dart';
import 'package:ryubreedacedemia/app/navigation/floating_bottom_nav_bar.dart';
import 'package:ryubreedacedemia/core/subscription/subscription_model.dart';
import 'package:ryubreedacedemia/core/subscription/subscription_provider.dart';
import 'package:ryubreedacedemia/core/subscription/subscription_service.dart';
import 'package:ryubreedacedemia/core/ui/app_dialogs.dart';
import 'package:ryubreedacedemia/core/ui/gradient_button.dart';
import 'package:ryubreedacedemia/database/sqlite_service.dart';
import 'package:ryubreedacedemia/features/profile/presentation/profile_page.dart';
import 'package:ryubreedacedemia/features/settings/presentation/settings_screen.dart';
import 'package:ryubreedacedemia/features/students/presentation/students_screen.dart';
import 'package:ryubreedacedemia/features/subscription/presentation/subscription_page.dart';
import 'package:ryubreedacedemia/providers/academics_provider.dart';
import 'package:ryubreedacedemia/providers/app_providers.dart';
import 'package:ryubreedacedemia/providers/app_state_provider.dart';
import 'package:ryubreedacedemia/providers/batches_provider.dart';
import 'package:ryubreedacedemia/providers/staff_provider.dart';
import 'package:ryubreedacedemia/providers/students_provider.dart';
import 'package:ryubreedacedemia/services/file_export_service.dart';
import 'package:ryubreedacedemia/state/app_state.dart';
import 'package:ryubreedacedemia/sync/sync_manager.dart';
import 'package:ryubreedacedemia/theme/app_theme.dart';

class _EmptyBatchesNotifier extends BatchesNotifier {
  @override
  Future<List<BatchModel>> build() async => const [];
}

class _EmptyStudentsNotifier extends StudentsNotifier {
  @override
  Future<List<StudentModel>> build() async => const [];
}

class _EmptyStaffNotifier extends StaffNotifier {
  @override
  Future<List<StaffModel>> build() async => const [];
}

class _EmptyNoticesNotifier extends NoticesNotifier {
  @override
  Future<List<NoticeModel>> build() async => const [];
}

class _StubSubscriptionNotifier extends SubscriptionNotifier {
  _StubSubscriptionNotifier(SubscriptionModel initial) {
    state = initial;
  }
}

class _ActiveTestSubscriptionNotifier extends SubscriptionNotifier {
  _ActiveTestSubscriptionNotifier() : super() {
    state = SubscriptionModel(
      instituteId: 'test_inst',
      planId: 'smart199',
      plan: PlanTier.smart199,
      status: 'active',
      validUntil: DateTime.now().toUtc().add(const Duration(days: 30)),
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfiNoIsolate;
  SharedPreferences.setMockInitialValues({});

  group('SQLite Direct Counts & Auto Background Sync Signals', () {
    late Database db;
    const instituteId = 'inst_counts_test_01';

    Future<void> openTestDb() async {
      db = await databaseFactory.openDatabase(
        inMemoryDatabasePath,
        options: OpenDatabaseOptions(
          version: 6,
          onConfigure: (d) async =>
              await d.execute('PRAGMA foreign_keys = ON;'),
        ),
      );
      await SQLiteService().createAllTablesForTesting(db);
      SQLiteService().setDatabaseForTesting(db);
      SQLiteService().activeInstituteId = instituteId;
      await SQLiteService().ensureInstituteExists(
        instituteId,
        name: 'Horizon Academy',
        email: 'admin@horizon.edu',
      );
    }

    Future<void> closeTestDb() async {
      SyncManager().stopAutoSyncListener();
      FileExportService.saveJsonOverrideForTesting = null;
      FileExportService.pickJsonOverrideForTesting = null;
      SQLiteService().activeInstituteId = null;
      SQLiteService().setDatabaseForTesting(null);
      SubscriptionService.instance.reset();
      await db.close();
    }

    test(
      'getInstituteCounts queries Batches and active Students directly from SQLite',
      () async {
        await openTestDb();
        try {
          final emittedTables = <String>[];
          final sub = SQLiteService().onLocalDataChanged.listen(
            emittedTables.add,
          );
          addTearDown(sub.cancel);

          await SQLiteService().insert('Batches', {
            'id': 'b1',
            'name': 'Physics 101',
            'subject': 'Physics',
            'teacher': 'Dr. A',
            'time': '09:00 AM',
            'room': '101',
            'capacity': 30,
            'enrolled': 1,
          });
          await SQLiteService().insert('Batches', {
            'id': 'b2',
            'name': 'Chemistry 101',
            'subject': 'Chemistry',
            'teacher': 'Dr. B',
            'time': '11:00 AM',
            'room': '102',
            'capacity': 25,
            'enrolled': 1,
          });
          final nowMs = DateTime.now().millisecondsSinceEpoch;
          await SQLiteService().insert('Students', {
            'id': 's1',
            'studentId': 'STD-1',
            'name': 'Aarav',
            'rollNo': '101',
            'batch': 'Physics 101',
            'admissionDate': nowMs,
            'status': 'Active',
          });
          await SQLiteService().insert('Students', {
            'id': 's2',
            'studentId': 'STD-2',
            'name': 'Diya',
            'rollNo': '102',
            'batch': 'Chemistry 101',
            'admissionDate': nowMs,
            'status': 'active',
          });
          await SQLiteService().insert('Students', {
            'id': 's3',
            'studentId': 'STD-3',
            'name': 'Inactive Student',
            'rollNo': '103',
            'batch': 'Physics 101',
            'admissionDate': nowMs,
            'status': 'Inactive',
          });

          final counts = await SQLiteService().getInstituteCounts(
            instituteId: instituteId,
          );
          expect(counts.batches, equals(2));
          expect(counts.students, equals(2));

          await Future<void>.delayed(const Duration(milliseconds: 10));
          expect(emittedTables, containsAll(<String>['Batches', 'Students']));

          // Cloud pulls must NOT trigger local mutation events (prevents sync loops)
          emittedTables.clear();
          await SQLiteService().insertOrUpdateFromRemote('Batches', {
            'id': 'b_remote',
            'name': 'Remote Batch',
            'subject': 'Bio',
            'teacher': 'Dr. C',
            'time': '01:00 PM',
            'instituteId': instituteId,
          }, 'id');
          await Future<void>.delayed(const Duration(milliseconds: 10));
          expect(emittedTables, isEmpty);
        } finally {
          await closeTestDb();
        }
      },
    );

    test(
      'Auto backup honors subscription checks and toggle preference',
      () async {
        await openTestDb();
        try {
          SubscriptionService.instance.setCurrentForTesting(
            SubscriptionModel.localOnly(instituteId),
          );
          expect(await SyncManager().runAutoBackupNow(instituteId), isNull);

          await SyncManager().setAutoBackupEnabled(false);
          expect(await SyncManager().isAutoBackupEnabled(), isFalse);
          expect(await SyncManager().runAutoBackupNow(instituteId), isNull);
        } finally {
          await closeTestDb();
        }
      },
    );

    testWidgets(
      'ProfilePage renders SQLite counts and AppBar Edit button updates profile',
      (tester) async {
        await tester.runAsync(() async {
          await openTestDb();
          await SQLiteService().insert('Batches', {
            'id': 'b1',
            'name': 'Math',
            'subject': 'Mathematics',
            'teacher': 'Prof. Roy',
            'time': '08:00 AM',
            'capacity': 40,
            'enrolled': 1,
          });
          await SQLiteService().insert('Students', {
            'id': 's1',
            'studentId': 'STD-1',
            'name': 'Rohan',
            'rollNo': '201',
            'batch': 'Math',
            'admissionDate': DateTime.now().millisecondsSinceEpoch,
            'status': 'Active',
          });
        });
        addTearDown(() => tester.runAsync(closeTestDb));

        final appState = AppState();
        await tester.runAsync(() async {
          appState.loginInstitute(
            id: instituteId,
            name: 'Horizon Academy',
            email: 'admin@horizon.edu',
          );
          await Future<void>.delayed(const Duration(milliseconds: 80));
        });

        final noNetTheme = ThemeData(
          useMaterial3: true,
          colorScheme: const ColorScheme.light(
            primary: AppColors.accent,
            onPrimary: Colors.white,
            secondary: AppColors.accentHover,
            onSecondary: Colors.white,
            secondaryContainer: AppColors.accentLight,
            onSecondaryContainer: AppColors.accentHover,
            surface: AppColors.lightSurface,
            onSurface: AppColors.lightTextPrimary,
          ),
        );

        await tester.pumpWidget(
          ProviderScope(
            key: const ValueKey('profile_page_scope'),
            overrides: [
              appStateProvider.overrideWith((ref) => appState),
              batchesProvider.overrideWith(() => _EmptyBatchesNotifier()),
              studentsProvider.overrideWith(() => _EmptyStudentsNotifier()),
            ],
            child: MaterialApp(theme: noNetTheme, home: const ProfilePage()),
          ),
        );
        await tester.pump();
        for (var i = 0; i < 40 && find.text('1').evaluate().length < 2; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 25)),
          );
          await tester.pump();
        }
        await tester.pumpAndSettle();

        expect(find.text('Horizon Academy'), findsWidgets);
        expect(find.text('admin@horizon.edu'), findsOneWidget);
        expect(find.text('H'), findsOneWidget);
        expect(
          find.text('1'),
          findsNWidgets(2),
        ); // 1 Batch + 1 Student from SQLite

        // Tap Edit in AppBar -> Edit Institute Profile dialog
        await tester.tap(find.text('Edit'));
        await tester.pumpAndSettle();
        expect(find.text('Edit Institute Profile'), findsOneWidget);

        await tester.enterText(
          find.widgetWithText(TextFormField, 'Institute Name *'),
          'Horizon Scholars',
        );
        await tester.tap(find.text('Save'));
        for (
          var i = 0;
          i < 40 && find.text('Profile Updated').evaluate().isEmpty;
          i++
        ) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 25)),
          );
          await tester.pump();
        }

        expect(appState.instituteName, equals('Horizon Scholars'));
        expect(find.text('Profile Updated'), findsOneWidget);
        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'SettingsScreen Export uses save location picker & Import supports File Pick and Paste JSON',
      (tester) async {
        await tester.runAsync(openTestDb);
        addTearDown(() => tester.runAsync(closeTestDb));

        String? capturedFilename;
        String? capturedJson;
        FileExportService.saveJsonOverrideForTesting = (json, filename) async {
          capturedJson = json;
          capturedFilename = filename;
          return const FileSaveResult(
            outcome: FileExportOutcome.saved,
            path: 'D:/Backups/ryubreed_backup.json',
          );
        };

        final sampleBackupJson = jsonEncode({
          'format': 'ryubreed_backup_v2',
          'version': 2,
          'institute': {'id': instituteId, 'name': 'Horizon Academy'},
          'data': {
            'Batches': [
              {
                'id': 'imp_b1',
                'instituteId': instituteId,
                'name': 'Imported Batch',
                'subject': 'Biology',
                'teacher': 'Dr. Sen',
                'time': '02:00 PM',
                'capacity': 30,
                'enrolled': 0,
              },
            ],
            'Students': [],
          },
        });
        FileExportService.pickJsonOverrideForTesting = () async =>
            sampleBackupJson;

        final appState = AppState();
        await tester.runAsync(() async {
          appState.loginInstitute(
            id: instituteId,
            name: 'Horizon Academy',
            email: 'admin@horizon.edu',
          );
          await Future<void>.delayed(const Duration(milliseconds: 80));
        });

        final noNetTheme = ThemeData(
          useMaterial3: true,
          colorScheme: const ColorScheme.light(
            primary: AppColors.accent,
            onPrimary: Colors.white,
            secondary: AppColors.accentHover,
            onSecondary: Colors.white,
            secondaryContainer: AppColors.accentLight,
            onSecondaryContainer: AppColors.accentHover,
            surface: AppColors.lightSurface,
            onSurface: AppColors.lightTextPrimary,
          ),
        );

        await tester.pumpWidget(
          ProviderScope(
            key: const ValueKey('settings_export_scope'),
            overrides: [
              appStateProvider.overrideWith((ref) => appState),
              batchesProvider.overrideWith(() => _EmptyBatchesNotifier()),
              studentsProvider.overrideWith(() => _EmptyStudentsNotifier()),
            ],
            child: MaterialApp(theme: noNetTheme, home: const SettingsScreen()),
          ),
        );
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 80)),
        );
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(find.text('Export Backup File'), 200);
        await tester.ensureVisible(find.text('Export'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Export'));
        for (
          var i = 0;
          i < 60 && find.text('Backup Exported').evaluate().isEmpty;
          i++
        ) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 25)),
          );
          await tester.pump();
        }
        await tester.pumpAndSettle();

        expect(capturedFilename, startsWith('ryubreed_backup_'));
        expect(capturedJson, isNotNull);
        expect(find.text('Backup Exported'), findsOneWidget);
        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.text('Restore Data From File'),
          200,
        );
        await tester.ensureVisible(find.text('Import'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Import'));
        await tester.pumpAndSettle();

        expect(find.text('Choose JSON File'), findsOneWidget);
        expect(find.text('Paste'), findsOneWidget);

        await tester.tap(find.text('Choose JSON File'));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 60)),
        );
        await tester.pumpAndSettle();
        expect(find.text('JSON file loaded'), findsOneWidget);

        await tester.tap(find.widgetWithText(FilledButton, 'Import'));
        await tester.pumpAndSettle();
        expect(find.text('Confirm Data Restore'), findsOneWidget);

        await tester.tap(find.widgetWithText(FilledButton, 'Restore'));
        for (
          var i = 0;
          i < 60 && find.text('Restore Complete').evaluate().isEmpty;
          i++
        ) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 25)),
          );
          await tester.pump();
        }
        await tester.pumpAndSettle();
        expect(find.text('Restore Complete'), findsOneWidget);
        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();

        final counts = await tester.runAsync(
          () => SQLiteService().getInstituteCounts(instituteId: instituteId),
        );
        expect(counts!.batches, equals(1));
      },
    );
  });

  group('SubscriptionPage States, Title Case & History Verification', () {
    test('formatPlanTitleCase formats various casing formats consistently', () {
      expect(
        SubscriptionModel.formatPlanTitleCase('LOCAL ONLY'),
        equals('Local Only'),
      );
      expect(
        SubscriptionModel.formatPlanTitleCase('smart plan'),
        equals('Smart Plan'),
      );
      expect(
        SubscriptionModel.formatPlanTitleCase('CORE ₹99'),
        equals('Core ₹99'),
      );
    });

    testWidgets(
      'SubscriptionPage shows Subscribe, plans, quotas, details, and Previous & Expired Plans when unsubscribed',
      (tester) async {
        final appState = AppState();
        appState.loginInstitute(
          id: 'inst_sub_1',
          name: 'Peak Academy',
          email: 'peak@edu.org',
        );

        await tester.pumpWidget(
          ProviderScope(
            key: const ValueKey('sub_unsub'),
            overrides: [
              appStateProvider.overrideWith((ref) => appState),
              subscriptionProvider.overrideWith(
                (ref) => _StubSubscriptionNotifier(
                  SubscriptionModel.localOnly('inst_sub_1'),
                ),
              ),
              subscriptionPlansProvider.overrideWith(
                (ref) async => [
                  {
                    'id': 'core99',
                    'name': 'Core Plan',
                    'price': 99,
                    'annualPrice': 990,
                    'durationDays': 30,
                    'quotas': {'maxStudents': 150, 'maxBatches': 10, 'maxStaff': 5},
                    'features': ['150 Students', '10 Batches'],
                    'isActive': true,
                  }
                ],
              ),
              subscriptionHistoryProvider.overrideWith((ref) async => const []),
              batchesProvider.overrideWith(() => _EmptyBatchesNotifier()),
              studentsProvider.overrideWith(() => _EmptyStudentsNotifier()),
              staffProvider.overrideWith(() => _EmptyStaffNotifier()),
            ],
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              home: const SubscriptionPage(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Available Quotas'), findsOneWidget);
        expect(find.text('Plan Details'), findsOneWidget);

        await tester.drag(find.byType(ListView), const Offset(0, -400));
        await tester.pumpAndSettle();

        expect(find.text('Available Plans'), findsOneWidget);
        expect(find.text('Subscribe'), findsOneWidget);
        expect(find.text('Start 7-Day Free Trial'), findsOneWidget);

        await tester.drag(find.byType(ListView), const Offset(0, -400));
        await tester.pumpAndSettle();

        expect(find.text('Previous & Expired Plans'), findsOneWidget);
      },
    );

    testWidgets(
      'SubscriptionPage shows Renew and history entries when subscription is expired',
      (tester) async {
        final appState = AppState();
        appState.loginInstitute(
          id: 'inst_sub_2',
          name: 'Peak Academy',
          email: 'peak@edu.org',
        );

        await tester.pumpWidget(
          ProviderScope(
            key: const ValueKey('sub_expired'),
            overrides: [
              appStateProvider.overrideWith((ref) => appState),
              subscriptionProvider.overrideWith(
                (ref) => _StubSubscriptionNotifier(
                  SubscriptionModel.expired(
                    'inst_sub_2',
                    validUntil: DateTime.utc(2026, 1, 10),
                    licenseKey: 'LIC-OLD-99',
                  ),
                ),
              ),
              subscriptionPlansProvider.overrideWith(
                (ref) async => [
                  {
                    'id': 'core99',
                    'name': 'Core Plan',
                    'price': 99,
                    'annualPrice': 990,
                    'durationDays': 30,
                    'quotas': {'maxStudents': 150, 'maxBatches': 10, 'maxStaff': 5},
                    'features': ['150 Students', '10 Batches'],
                    'isActive': true,
                  }
                ],
              ),
              subscriptionHistoryProvider.overrideWith(
                (ref) async => [
                  SubscriptionHistoryEntry(
                    id: 'h1',
                    planId: 'core99',
                    planName: 'Core Plan',
                    status: 'expired',
                    startedAt: DateTime.utc(2025, 12, 10),
                    endedAt: DateTime.utc(2026, 1, 10),
                    amountINR: 99,
                  ),
                ],
              ),
              batchesProvider.overrideWith(() => _EmptyBatchesNotifier()),
              studentsProvider.overrideWith(() => _EmptyStudentsNotifier()),
              staffProvider.overrideWith(() => _EmptyStaffNotifier()),
            ],
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              home: const SubscriptionPage(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.drag(find.byType(ListView), const Offset(0, -400));
        await tester.pumpAndSettle();

        expect(find.text('Renew'), findsOneWidget);
        expect(find.text('₹99'), findsOneWidget);
      },
    );
  });

  group('Dialogs, Swipe Conflict Guard & Accessibility Compliance', () {
    testWidgets(
      'AppDialogs showInfo and showConfirm work reliably without SnackBars',
      (tester) async {
        bool? confirmResult;
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: Builder(
              builder: (context) => Scaffold(
                body: Column(
                  children: [
                    ElevatedButton(
                      onPressed: () => AppDialogs.showInfo(
                        context,
                        title: 'Sync Notice',
                        message: 'Saved offline.',
                      ),
                      child: const Text('InfoBtn'),
                    ),
                    ElevatedButton(
                      onPressed: () async {
                        confirmResult = await AppDialogs.showConfirm(
                          context,
                          title: 'Proceed?',
                          message: 'Confirm action.',
                        );
                      },
                      child: const Text('ConfirmBtn'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('InfoBtn'));
        await tester.pumpAndSettle();
        expect(find.text('Sync Notice'), findsOneWidget);
        expect(find.text('Saved offline.'), findsOneWidget);
        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('ConfirmBtn'));
        await tester.pumpAndSettle();
        expect(find.text('Proceed?'), findsOneWidget);
        await tester.tap(find.text('Confirm'));
        await tester.pumpAndSettle();
        expect(confirmResult, isTrue);
      },
    );

    testWidgets(
      'Horizontal drag on Quick Actions strip stays on Dashboard instead of swiping tabs',
      (tester) async {
        tester.view.physicalSize = const Size(400, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        final appState = AppState();
        await tester.pumpWidget(
          ProviderScope(
            key: const ValueKey('swipe_conflict_scope'),
            overrides: [
              studentsCountProvider.overrideWith((ref) => 10),
              batchesCountProvider.overrideWith((ref) => 2),
              presentStudentsCountProvider.overrideWith((ref) => 8),
              totalFeePaidProvider.overrideWith((ref) => 1000.0),
              totalFeeDueProvider.overrideWith((ref) => 500.0),
              studentsProvider.overrideWith(() => _EmptyStudentsNotifier()),
              batchesProvider.overrideWith(() => _EmptyBatchesNotifier()),
            ],
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              builder: (context, child) => ResponsiveBreakpoints.builder(
                child: child!,
                breakpoints: const [
                  Breakpoint(start: 0, end: 480, name: MOBILE),
                  Breakpoint(start: 481, end: 800, name: TABLET),
                  Breakpoint(start: 801, end: double.infinity, name: DESKTOP),
                ],
              ),
              home: AppShell(state: appState),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Switch to Students tab and drag horizontally on the filter chip strip
        await tester.tap(
          find.descendant(
            of: find.byType(FloatingBottomNavBar),
            matching: find.text('Students'),
          ),
        );
        await tester.pumpAndSettle();

        await tester.drag(find.text('Inactive / Suspended'), const Offset(-200, 0));
        await tester.pumpAndSettle();

        expect(
          tester
              .widget<FloatingBottomNavBar>(find.byType(FloatingBottomNavBar))
              .selectedIndex,
          equals(1),
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'SettingsScreen and ProfilePage meet accessibility guidelines in light and dark mode',
      (tester) async {
        for (final theme in [AppTheme.lightTheme, AppTheme.darkTheme]) {
          final settingsState = AppState()
            ..loginInstitute(
              id: 'inst_a11y',
              name: 'Apex Institute',
              email: 'a11y@apex.edu',
            );

          await tester.pumpWidget(
            ProviderScope(
              key: ValueKey('settings_a11y_${theme.brightness}'),
              overrides: [
                appStateProvider.overrideWith((ref) => settingsState),
                subscriptionProvider.overrideWith(
                  (ref) => _StubSubscriptionNotifier(
                    SubscriptionModel.localOnly('inst_a11y'),
                  ),
                ),
                subscriptionPlansProvider.overrideWith((ref) async => const []),
                subscriptionHistoryProvider.overrideWith(
                  (ref) async => const [],
                ),
                batchesProvider.overrideWith(() => _EmptyBatchesNotifier()),
                studentsProvider.overrideWith(() => _EmptyStudentsNotifier()),
              ],
              child: MaterialApp(theme: theme, home: const SettingsScreen()),
            ),
          );
          await tester.pumpAndSettle();

          final SemanticsHandle handle = tester.ensureSemantics();
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
          await expectLater(tester, meetsGuideline(textContrastGuideline));
          handle.dispose();

          final profileState = AppState()
            ..loginInstitute(
              id: 'inst_a11y',
              name: 'Apex Institute',
              email: 'a11y@apex.edu',
            );

          await tester.pumpWidget(
            ProviderScope(
              key: ValueKey('profile_a11y_${theme.brightness}'),
              overrides: [
                appStateProvider.overrideWith((ref) => profileState),
                batchesProvider.overrideWith(() => _EmptyBatchesNotifier()),
                studentsProvider.overrideWith(() => _EmptyStudentsNotifier()),
              ],
              child: MaterialApp(theme: theme, home: const ProfilePage()),
            ),
          );
          await tester.pumpAndSettle();

          final SemanticsHandle profileHandle = tester.ensureSemantics();
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
          await expectLater(tester, meetsGuideline(textContrastGuideline));
          profileHandle.dispose();
        }
      },
    );

    testWidgets(
      'AppShell Dashboard and NavigationDrawer meet accessibility guidelines in light and dark mode',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        for (final theme in [AppTheme.lightTheme, AppTheme.darkTheme]) {
          final shellState = AppState()
            ..loginInstitute(
              id: '',
              name: 'Bigbhai Academy',
              email: 'admin@bigbhai.edu',
            );
          if (theme.brightness == Brightness.dark) {
            shellState.toggleTheme();
          }

          await tester.pumpWidget(
            ProviderScope(
              key: ValueKey('shell_a11y_${theme.brightness}'),
              overrides: [
                appStateProvider.overrideWith((ref) => shellState),
                studentsCountProvider.overrideWith((ref) => 12),
                batchesCountProvider.overrideWith((ref) => 3),
                presentStudentsCountProvider.overrideWith((ref) => 10),
                totalFeePaidProvider.overrideWith((ref) => 15000.0),
                totalFeeDueProvider.overrideWith((ref) => 3000.0),
                batchesProvider.overrideWith(() => _EmptyBatchesNotifier()),
                studentsProvider.overrideWith(() => _EmptyStudentsNotifier()),
              ],
              child: MaterialApp(
                theme: theme,
                builder: (context, child) => ResponsiveBreakpoints.builder(
                  child: child!,
                  breakpoints: const [
                    Breakpoint(start: 0, end: 480, name: MOBILE),
                    Breakpoint(start: 481, end: 800, name: TABLET),
                    Breakpoint(start: 801, end: double.infinity, name: DESKTOP),
                  ],
                ),
                home: AppShell(state: shellState),
              ),
            ),
          );
          await tester.pumpAndSettle();

          final SemanticsHandle shellHandle = tester.ensureSemantics();
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
          await expectLater(tester, meetsGuideline(textContrastGuideline));
          shellHandle.dispose();

          // Open NavigationDrawer and check contrast & labeled tap targets
          await tester.tap(find.byIcon(Icons.menu));
          await tester.pumpAndSettle();

          final SemanticsHandle drawerHandle = tester.ensureSemantics();
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
          await expectLater(tester, meetsGuideline(textContrastGuideline));
          drawerHandle.dispose();

          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 120)),
          );
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump(const Duration(seconds: 11));
        }
      },
    );

    testWidgets(
      'StudentsScreen AppGradientFab and FloatingBottomNavBar pass contrast & tap guidelines in light and dark mode',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        for (final theme in [AppTheme.lightTheme, AppTheme.darkTheme]) {
          await tester.pumpWidget(
            ProviderScope(
              key: ValueKey('students_fab_a11y_${theme.brightness}'),
              overrides: [
                studentsProvider.overrideWith(() => _EmptyStudentsNotifier()),
                batchesProvider.overrideWith(() => _EmptyBatchesNotifier()),
              ],
              child: MaterialApp(
                theme: theme,
                home: Scaffold(
                  extendBody: true,
                  body: const StudentsScreen(),
                  bottomNavigationBar: FloatingBottomNavBar(
                    selectedIndex: 1,
                    onDestinationSelected: (_) {},
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.byType(AppGradientFab), findsOneWidget);
          final SemanticsHandle handle = tester.ensureSemantics();
          await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
          await expectLater(tester, meetsGuideline(textContrastGuideline));
          handle.dispose();
        }
      },
    );

    testWidgets(
      'Dashboard, FloatingBottomNavBar, and SettingsScreen remain overflow-free at 1.6x text scale',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        final appState = AppState();
        await tester.pumpWidget(
          ProviderScope(
            key: const ValueKey('scale_dashboard'),
            overrides: [
              appStateProvider.overrideWith((ref) => appState),
              studentsCountProvider.overrideWith((ref) => 42),
              batchesCountProvider.overrideWith((ref) => 4),
              presentStudentsCountProvider.overrideWith((ref) => 38),
              totalFeePaidProvider.overrideWith((ref) => 45000.0),
              totalFeeDueProvider.overrideWith((ref) => 7500.0),
              studentsProvider.overrideWith(() => _EmptyStudentsNotifier()),
              batchesProvider.overrideWith(() => _EmptyBatchesNotifier()),
            ],
            child: MediaQuery(
              data: const MediaQueryData(
                size: Size(390, 844),
                textScaler: TextScaler.linear(1.6),
              ),
              child: MaterialApp(
                theme: AppTheme.lightTheme,
                builder: (context, child) => ResponsiveBreakpoints.builder(
                  child: child!,
                  breakpoints: const [
                    Breakpoint(start: 0, end: 480, name: MOBILE),
                    Breakpoint(start: 481, end: 800, name: TABLET),
                    Breakpoint(start: 801, end: double.infinity, name: DESKTOP),
                  ],
                ),
                home: AppShell(state: appState),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.pumpWidget(
          ProviderScope(
            key: const ValueKey('scale_settings'),
            overrides: [
              appStateProvider.overrideWith((ref) => appState),
              subscriptionProvider.overrideWith(
                (ref) => _StubSubscriptionNotifier(
                  SubscriptionModel.localOnly('inst_scale'),
                ),
              ),
              subscriptionPlansProvider.overrideWith((ref) async => const []),
              subscriptionHistoryProvider.overrideWith((ref) async => const []),
              batchesProvider.overrideWith(() => _EmptyBatchesNotifier()),
              studentsProvider.overrideWith(() => _EmptyStudentsNotifier()),
            ],
            child: MediaQuery(
              data: const MediaQueryData(
                size: Size(390, 844),
                textScaler: TextScaler.linear(1.6),
              ),
              child: MaterialApp(
                theme: AppTheme.darkTheme,
                home: const SettingsScreen(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 120)),
        );
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 11));
      },
    );

    testWidgets(
      'AppShell FABs sit strictly above FloatingBottomNavBar across Students, Batches, and Drawer modules with system bottom insets',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        tester.view.viewPadding = const FakeViewPadding(bottom: 36);
        tester.view.padding = const FakeViewPadding(bottom: 36);
        addTearDown(() {
          tester.view.resetViewPadding();
          tester.view.resetPadding();
          tester.view.resetPhysicalSize();
        });

        final appState = AppState();
        await tester.pumpWidget(
          ProviderScope(
            key: const ValueKey('fab_clearance_scope'),
            overrides: [
              appStateProvider.overrideWith((ref) => appState),
              studentsCountProvider.overrideWith((ref) => 0),
              batchesCountProvider.overrideWith((ref) => 0),
              presentStudentsCountProvider.overrideWith((ref) => 0),
              totalFeePaidProvider.overrideWith((ref) => 0.0),
              totalFeeDueProvider.overrideWith((ref) => 0.0),
              studentsProvider.overrideWith(() => _EmptyStudentsNotifier()),
              batchesProvider.overrideWith(() => _EmptyBatchesNotifier()),
              noticesProvider.overrideWith(() => _EmptyNoticesNotifier()),
              screenEntitlementProvider(AppScreenKey.notices).overrideWithValue(AccessMode.full),
              subscriptionProvider.overrideWith((ref) => _ActiveTestSubscriptionNotifier()),
            ],
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              builder: (context, child) => ResponsiveBreakpoints.builder(
                child: child!,
                breakpoints: const [
                  Breakpoint(start: 0, end: 480, name: MOBILE),
                  Breakpoint(start: 481, end: 800, name: TABLET),
                  Breakpoint(start: 801, end: double.infinity, name: DESKTOP),
                ],
              ),
              home: AppShell(state: appState, initialIndex: 1),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final navBarRect = tester.getRect(find.byType(FloatingBottomNavBar));

        // 1. Students tab FAB ('Add Student') sits strictly above FloatingBottomNavBar
        final studentsFabRect = tester.getRect(
          find.ancestor(
            of: find.text('Add Student'),
            matching: find.byType(FloatingActionButton),
          ),
        );
        expect(studentsFabRect.bottom, lessThanOrEqualTo(navBarRect.top - 12));

        // 2. Switch to Batches tab -> FAB ('Create Batch') sits strictly above FloatingBottomNavBar
        await tester.tap(
          find.descendant(
            of: find.byType(FloatingBottomNavBar),
            matching: find.text('Batches'),
          ),
        );
        await tester.pumpAndSettle();
        final batchesFabRect = tester.getRect(
          find.ancestor(
            of: find.text('Create Batch'),
            matching: find.byType(FloatingActionButton),
          ),
        );
        expect(batchesFabRect.bottom, lessThanOrEqualTo(navBarRect.top - 12));

        // 3. Switch to Drawer module (Notices) -> FAB ('Broadcast') sits strictly above FloatingBottomNavBar
        await tester.tap(find.byIcon(Icons.menu));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Notices'));
        await tester.pumpAndSettle();
        final noticesFabRect = tester.getRect(
          find.ancestor(
            of: find.text('Broadcast'),
            matching: find.byType(FloatingActionButton),
          ),
        );
        expect(noticesFabRect.bottom, lessThanOrEqualTo(navBarRect.top - 12));

        // Confirm FAB is directly interactive and unobstructed (not behind FloatingBottomNavBar)
        await tester.tap(
          find.ancestor(
            of: find.text('Broadcast'),
            matching: find.byType(FloatingActionButton),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Notice Title *'), findsOneWidget);
      },
    );
  });
}
