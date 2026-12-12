import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ryubreedacedemia/core/scheduling/schedule_timing.dart';
import 'package:ryubreedacedemia/core/subscription/subscription_model.dart';
import 'package:ryubreedacedemia/core/validation/form_validators.dart';
import 'package:ryubreedacedemia/database/platform/database_factory_io.dart';
import 'package:ryubreedacedemia/database/sqlite_service.dart';
import 'package:ryubreedacedemia/providers/scheduling_provider.dart';
import 'package:ryubreedacedemia/repositories/fee_repository.dart';
import 'package:ryubreedacedemia/repositories/student_repository.dart';
import 'package:ryubreedacedemia/services/backup_service.dart';
import 'package:ryubreedacedemia/state/app_state.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  group('Section 8 & 14: Dynamic Backup Quotas & Revoked Subscription Reason', () {
    test('DailyBackupOpsSummary supports dynamic and unlimited limits', () {
      final dynamicLimit = DailyBackupOpsSummary.fromJson({
        'dateKey': '2026-12-01',
        'used': 2,
        'limit': 10,
      });
      expect(dynamicLimit.limit, 10);
      expect(dynamicLimit.remaining, 8);
      expect(dynamicLimit.isUnlimited, isFalse);
      expect(dynamicLimit.canOperate, isTrue);

      final unlimited = DailyBackupOpsSummary.fromJson({
        'dateKey': '2026-12-01',
        'used': 50,
        'limit': -1,
      });
      expect(unlimited.isUnlimited, isTrue);
      expect(unlimited.canOperate, isTrue);
    });

    test('SubscriptionModel parses revoked/cancelled reason without fabricating when absent', () {
      final revoked = SubscriptionModel.fromBackendJson('inst_1', {
        'status': 'revoked',
        'accountStatus': 'active',
        'revokedReason': 'Chargeback dispute',
        'revokedAt': '2026-12-01T10:00:00.000Z',
        'isValid': false,
      });
      expect(revoked.isRevoked, isTrue);
      expect(revoked.statusReason, 'Chargeback dispute');
      expect(revoked.statusChangedAt, isNotNull);

      final noReason = SubscriptionModel.fromBackendJson('inst_1', {
        'status': 'revoked',
        'isValid': false,
      });
      expect(noReason.isRevoked, isTrue);
      expect(noReason.statusReason, isNull);
    });
  });

  group('Section 9 & 10: Two-Institute SQLite Isolation & JSON Backup Validation', () {
    test('Two separate institute contexts use isolated SQLite DB files and cannot cross', () async {
      final pathA = await getPlatformDatabasePath(instituteId: 'inst_alpha_iso');
      final pathB = await getPlatformDatabasePath(instituteId: 'inst_beta_iso');
      expect(pathA, isNot(equals(pathB)));
      expect(pathA.contains('ryubreed_inst_alpha_iso.db'), isTrue);
      expect(pathB.contains('ryubreed_inst_beta_iso.db'), isTrue);

      // Verify separate in-memory/file DB instances via SQLiteService isolation
      final dbA = await openDatabase(
        inMemoryDatabasePath,
        version: 6,
        onCreate: (db, v) async => await SQLiteService().createAllTablesForTesting(db),
      );
      final dbB = await openDatabase(
        inMemoryDatabasePath,
        version: 6,
        onCreate: (db, v) async => await SQLiteService().createAllTablesForTesting(db),
      );

      final sqlite = SQLiteService();
      sqlite.activeInstituteId = 'inst_alpha_iso';
      sqlite.setDatabaseForTesting(dbA);
      await sqlite.ensureInstituteExists('inst_alpha_iso', name: 'Alpha');
      await sqlite.insert('Students', {
        'id': 'stu_a1',
        'instituteId': 'inst_alpha_iso',
        'studentId': 'A1',
        'name': 'Alpha Student',
        'batch': 'B1',
        'rollNo': '1',
        'admissionDate': DateTime.now().millisecondsSinceEpoch,
      });
      expect((await sqlite.queryAll('Students')).length, 1);

      // Switch context to Beta
      sqlite.activeInstituteId = 'inst_beta_iso';
      sqlite.setDatabaseForTesting(dbB);
      await sqlite.ensureInstituteExists('inst_beta_iso', name: 'Beta');
      expect((await sqlite.queryAll('Students')).length, 0);

      // Cross-institute JSON restore is blocked
      final backupSvc = BackupService.instance;
      final blocked = await backupSvc.importFullBackup(
        {
          'version': 2,
          'institute': {'id': 'inst_alpha_iso', 'name': 'Alpha'},
          'data': {'Students': []},
        },
        instituteId: 'inst_beta_iso',
        allowCrossInstitute: false,
      );
      expect(blocked.success, isFalse);
      expect(blocked.message.contains('Cross-institute restore blocked'), isTrue);

      // Unsupported schema version is rejected
      final badSchema = await backupSvc.importFullBackup(
        {
          'version': 99,
          'institute': {'id': 'inst_beta_iso'},
          'data': {'Students': []},
        },
        instituteId: 'inst_beta_iso',
      );
      expect(badSchema.success, isFalse);

      await dbA.close();
      await dbB.close();
      sqlite.setDatabaseForTesting(null);
      sqlite.activeInstituteId = null;

      // Clean up any temp files if created
      for (final p in [pathA, pathB]) {
        final f = File(p);
        if (await f.exists()) await f.delete().catchError((_) => f);
      }
    });
  });

  group('Section 12: Batch Fee Assignment & Partial Payment Math', () {
    test('Batch fee ₹5,000 applies on admission and updates accurately across partial payments', () async {
      final db = await openDatabase(
        inMemoryDatabasePath,
        version: 6,
        onCreate: (d, v) async => await SQLiteService().createAllTablesForTesting(d),
      );
      final sqlite = SQLiteService();
      sqlite.activeInstituteId = 'inst_fee';
      sqlite.setDatabaseForTesting(db);
      await sqlite.ensureInstituteExists('inst_fee', name: 'Fee Academy');

      final feeRepo = FeeRepository(dbService: sqlite);
      final studentRepo = StudentRepository();

      await sqlite.insert('Batches', {
        'id': 'bat_1',
        'instituteId': 'inst_fee',
        'name': 'Physics A',
        'subject': 'Physics',
        'time': '09:00 - 12:00',
      });

      await feeRepo.upsertBatchFeeStructure(
        instituteId: 'inst_fee',
        batchId: 'bat_1',
        batchName: 'Physics A',
        amount: 5000,
      );
      // Updating batch fee upserts without duplicate FeeStructures row
      await feeRepo.upsertBatchFeeStructure(
        instituteId: 'inst_fee',
        batchId: 'bat_1',
        batchName: 'Physics A',
        amount: 5000,
      );
      expect((await feeRepo.getAllStructures()).length, 1);

      await studentRepo.admitStudentWithBatchUpdate(
        StudentModel(
          id: 'stu_1',
          studentId: 'S01',
          name: 'Rohan',
          batch: 'Physics A',
          rollNo: '1',
          phone: '9999999999',
          parentName: 'Parent',
          parentPhone: '8888888888',
          attendancePct: 100,
          feeDue: 0,
          feePaid: 0,
          recentRank: '1',
          admissionDate: DateTime(2026, 1, 1),
          avatarUrl: '',
        ),
        'bat_1',
        instituteId: 'inst_fee',
      );

      var stu = await studentRepo.getById('stu_1');
      expect(stu!.feeDue, 5000);
      expect(stu.feePaid, 0);

      // Payment 1: ₹2,000 -> ₹3,000 due
      await feeRepo.recordPaymentWithStudentBalanceUpdate(
        payment: FeePaymentModel(
          id: 'p1',
          studentId: 'stu_1',
          studentName: 'Rohan',
          batch: 'Physics A',
          amount: 2000,
          paymentDate: DateTime.now(),
          paymentMethod: 'Cash',
          receiptNo: 'R1',
          status: FeePaymentStatus.success,
        ),
        instituteId: 'inst_fee',
      );
      stu = await studentRepo.getById('stu_1');
      expect(stu!.feeDue, 3000);
      expect(stu.feePaid, 2000);

      // Overpayment ₹4,000 rejected
      await expectLater(
        feeRepo.recordPaymentWithStudentBalanceUpdate(
          payment: FeePaymentModel(
            id: 'p_over',
            studentId: 'stu_1',
            studentName: 'Rohan',
            batch: 'Physics A',
            amount: 4000,
            paymentDate: DateTime.now(),
            paymentMethod: 'Cash',
            receiptNo: 'ROVER',
            status: FeePaymentStatus.success,
          ),
          instituteId: 'inst_fee',
        ),
        throwsArgumentError,
      );

      // Payment 2: ₹1,500 -> ₹1,500 due
      await feeRepo.recordPaymentWithStudentBalanceUpdate(
        payment: FeePaymentModel(
          id: 'p2',
          studentId: 'stu_1',
          studentName: 'Rohan',
          batch: 'Physics A',
          amount: 1500,
          paymentDate: DateTime.now(),
          paymentMethod: 'UPI',
          receiptNo: 'R2',
          status: FeePaymentStatus.success,
        ),
        instituteId: 'inst_fee',
      );
      stu = await studentRepo.getById('stu_1');
      expect(stu!.feeDue, 1500);
      expect(stu.feePaid, 3500);

      // Payment 3: Final ₹1,500 -> ₹0 due
      await feeRepo.recordPaymentWithStudentBalanceUpdate(
        payment: FeePaymentModel(
          id: 'p3',
          studentId: 'stu_1',
          studentName: 'Rohan',
          batch: 'Physics A',
          amount: 1500,
          paymentDate: DateTime.now(),
          paymentMethod: 'UPI',
          receiptNo: 'R3',
          status: FeePaymentStatus.success,
        ),
        instituteId: 'inst_fee',
      );
      stu = await studentRepo.getById('stu_1');
      expect(stu!.feeDue, 0);
      expect(stu.feePaid, 5000);

      await db.close();
      sqlite.setDatabaseForTesting(null);
      sqlite.activeInstituteId = null;
    });
  });

  group('Section 11 & 15: Schedule Slot Timing & Form Validation', () {
    test('Generates sequential slots without gaps/overlaps and rejects invalid durations/bounds', () {
      final slots = ScheduleTiming.generateSequentialSlots(
        batchTime: '09:00 - 12:00',
        durationsMinutes: [45, 45, 45, 45],
      );
      expect(slots.length, 4);
      expect('${slots[0].startFormatted}-${slots[0].endFormatted}', '09:00-09:45');
      expect('${slots[1].startFormatted}-${slots[1].endFormatted}', '09:45-10:30');
      expect('${slots[2].startFormatted}-${slots[2].endFormatted}', '10:30-11:15');
      expect('${slots[3].startFormatted}-${slots[3].endFormatted}', '11:15-12:00');

      final variable = ScheduleTiming.generateSequentialSlots(
        batchTime: '09:00 AM - 12:00 PM',
        durationsMinutes: [30, 60, 45],
      );
      expect('${variable[0].startFormatted}-${variable[0].endFormatted}', '09:00-09:30');
      expect('${variable[1].startFormatted}-${variable[1].endFormatted}', '09:30-10:30');
      expect('${variable[2].startFormatted}-${variable[2].endFormatted}', '10:30-11:15');

      // Invalid duration
      expect(
        () => ScheduleTiming.generateSequentialSlots(
          batchTime: '09:00 - 12:00',
          durationsMinutes: [45, 0],
        ),
        throwsA(isA<ScheduleSlotValidationException>()),
      );

      // Exceeds batch end time
      expect(
        () => ScheduleTiming.generateSequentialSlots(
          batchTime: '09:00 - 10:00',
          durationsMinutes: [45, 30],
        ),
        throwsA(isA<ScheduleSlotValidationException>()),
      );

      // Gap and overlap detection
      expect(
        () => ScheduleTiming.validateSlotSequence([
          (startMinutes: 540, endMinutes: 585),
          (startMinutes: 600, endMinutes: 645),
        ], batchTime: '09:00 - 12:00'),
        throwsA(isA<ScheduleSlotValidationException>()),
      );
      expect(
        () => ScheduleTiming.validateSlotSequence([
          (startMinutes: 540, endMinutes: 600),
          (startMinutes: 590, endMinutes: 630),
        ], batchTime: '09:00 - 12:00'),
        throwsA(isA<ScheduleSlotValidationException>()),
      );
    });

    test('Synchronizes batch slots on batch time change while preserving custom slots', () {
      final initial = [
        const TimetableSlotModel(
          id: 'slot_1',
          batchId: 'b1',
          batchName: 'Batch 1',
          dayOfWeek: 'Monday',
          startTime: '09:00',
          endTime: '09:45',
          subject: 'Math',
          teacherName: 'T1',
          room: 'R1',
        ),
        const TimetableSlotModel(
          id: 'slot_custom_2',
          batchId: 'b1',
          batchName: 'Batch 1',
          dayOfWeek: 'Monday',
          startTime: '11:00',
          endTime: '11:45',
          subject: 'Lab',
          teacherName: 'T2',
          room: 'L1',
        ),
      ];

      final synced = ScheduleTiming.synchronizeBatchSlots(
        allSlots: initial,
        batchId: 'b1',
        newBatchTime: '10:00 - 13:00',
      );
      expect(synced.updatedCount, 1);
      expect(synced.slots[0].startTime, '10:00');
      expect(synced.slots[0].endTime, '10:45');
      // Custom slot preserved
      expect(synced.slots[1].startTime, '11:00');
    });

    test('FormValidators validates email, phone, amounts, and positive ints', () {
      expect(FormValidators.requiredText('  ', label: 'Name'), isNotNull);
      expect(FormValidators.email('invalid'), isNotNull);
      expect(FormValidators.email('admin@ryubreed.com'), isNull);
      expect(FormValidators.phone('123'), isNotNull);
      expect(FormValidators.phone('+91 9876543210'), isNull);
      expect(FormValidators.nonNegativeAmount('-5'), isNotNull);
      expect(FormValidators.positiveInt('0', label: 'Capacity'), isNotNull);
    });
  });
}

