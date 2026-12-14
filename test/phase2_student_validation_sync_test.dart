import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ryubreedacedemia/core/validation/validators.dart';
import 'package:ryubreedacedemia/database/sqlite_service.dart';
import 'package:ryubreedacedemia/models/student_model.dart';
import 'package:ryubreedacedemia/repositories/student_repository.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Database db;
  late SQLiteService dbService;
  late StudentRepository repo;
  const instId = 'inst_phase2_val';

  setUp(() async {
    db = await openDatabase(
      inMemoryDatabasePath,
      version: 1,
      singleInstance: false,
      onCreate: (d, v) async {
        await d.execute('PRAGMA foreign_keys = ON;');
      },
    );
    dbService = SQLiteService();
    dbService.activeInstituteId = instId;
    dbService.setDatabaseForTesting(db);
    await dbService.createAllTablesForTesting(db);
    await dbService.ensureInstituteExists(instId);

    final now = DateTime.now().millisecondsSinceEpoch;
    await db.insert('Batches', {
      'id': 'b_math',
      'instituteId': instId,
      'name': 'Math Morning',
      'subject': 'Mathematics',
      'time': '08:00 AM - 09:00 AM',
      'capacity': 30,
      'enrolled': 0,
      'lastModified': now,
      'syncStatus': 0,
    });
    await db.insert('Batches', {
      'id': 'b_sci',
      'instituteId': instId,
      'name': 'Science Evening',
      'subject': 'Science',
      'time': '05:00 PM - 06:00 PM',
      'capacity': 30,
      'enrolled': 0,
      'lastModified': now,
      'syncStatus': 0,
    });

    repo = StudentRepository();
  });

  tearDown(() async {
    dbService.setDatabaseForTesting(null);
    await db.close();
  });

  test('Phone: indianMobile enforces exact 10 digits while preserving international Validators.phone', () {
    expect(Validators.indianMobile('9876543210'), isNull);
    expect(Validators.indianMobile('98765-43210'), isNull);
    expect(Validators.normalizeIndianMobile('98765 43210'), '9876543210');

    expect(Validators.indianMobile('987654321'), isNotNull); // 9 digits
    expect(Validators.indianMobile('98765432101'), isNotNull); // 11 digits
    expect(Validators.indianMobile('98765abc10'), isNotNull); // letters
    expect(Validators.indianMobile('+919876543210'), isNotNull); // >10 / +

    // International phone validator remains intact
    expect(Validators.phone('+919876543210'), isNull);
  });

  test('Phone: repository rejects invalid phone edit and preserves existing valid phone', () async {
    final stu = StudentModel(
      id: 'stu_ph_1',
      studentId: 'STD-001',
      name: 'Phone Student',
      batch: 'Math Morning',
      batchId: 'b_math',
      rollNo: '10',
      phone: '98765 43210',
      parentName: 'Parent',
      parentPhone: '98765-43211',
      attendancePct: 100,
      feeDue: 0,
      feePaid: 0,
      admissionDate: DateTime(2026, 2, 1),
      avatarUrl: '👨‍🎓',
      recentRank: '-',
    );
    await repo.insert(stu, instituteId: instId);

    final saved = await repo.getById('stu_ph_1');
    expect(saved!.phone, '9876543210');
    expect(saved.parentPhone, '9876543211');

    // Invalid update rejected; existing valid phone preserved
    await expectLater(
      repo.update(saved.copyWith(phone: '12345'), instituteId: instId),
      throwsArgumentError,
    );
    final afterInvalid = await repo.getById('stu_ph_1');
    expect(afterInvalid!.phone, '9876543210');

    // Valid edit persists
    await repo.update(saved.copyWith(phone: '9123456789'), instituteId: instId);
    final afterValid = await repo.getById('stu_ph_1');
    expect(afterValid!.phone, '9123456789');
  });

  test('Admission Date: timezone-safe normalization across month/year boundaries', () {
    final dec31 = SQLiteService.normalizeAdmissionDateMs('2025-12-31');
    final jan01 = SQLiteService.normalizeAdmissionDateMs('2026-01-01');
    final isoUtc = SQLiteService.normalizeAdmissionDateMs('2026-03-31T00:00:00.000Z');

    expect(dec31, DateTime.utc(2025, 12, 31).millisecondsSinceEpoch);
    expect(jan01, DateTime.utc(2026, 1, 1).millisecondsSinceEpoch);
    expect(isoUtc, DateTime.utc(2026, 3, 31).millisecondsSinceEpoch);

    // Epoch ms preserved as-is
    expect(SQLiteService.normalizeAdmissionDateMs(1700000000000), 1700000000000);
  });

  test('Batch Assignment: resolves batchId <-> batch cleanly and leaves unassigned students unassigned', () async {
    final now = DateTime.now().millisecondsSinceEpoch;

    // 1. Remote student with only batch name resolves batchId unambiguously
    await dbService.insertOrUpdateFromRemote('Students', {
      'id': 'stu_rem_name',
      'instituteId': instId,
      'studentId': 'STD-101',
      'name': 'Remote Name Only',
      'batch': 'Math Morning',
      'rollNo': '1',
      'admissionDate': '2026-04-01',
      'status': 'active',
      'lastModified': now,
    }, 'id');
    final s1 = await repo.getById('stu_rem_name');
    expect(s1!.batchId, 'b_math');
    expect(s1.batch, 'Math Morning');

    // 2. Remote student with only batchId resolves batch name
    await dbService.insertOrUpdateFromRemote('Students', {
      'id': 'stu_rem_id',
      'instituteId': instId,
      'studentId': 'STD-102',
      'name': 'Remote ID Only',
      'batchId': 'b_sci',
      'batch': '',
      'rollNo': '2',
      'admissionDate': '2026-04-01',
      'status': 'active',
      'lastModified': now,
    }, 'id');
    final s2 = await repo.getById('stu_rem_id');
    expect(s2!.batchId, 'b_sci');
    expect(s2.batch, 'Science Evening');

    // 3. Unassigned student is never assigned an arbitrary batch
    await dbService.insertOrUpdateFromRemote('Students', {
      'id': 'stu_unassigned',
      'instituteId': instId,
      'studentId': 'STD-103',
      'name': 'Unassigned Student',
      'batch': '',
      'rollNo': '3',
      'admissionDate': '2026-04-01',
      'status': 'active',
      'lastModified': now,
    }, 'id');
    final s3 = await repo.getById('stu_unassigned');
    expect(s3!.batchId, isNull);
    expect(s3.batch, '');

    // 4. Reassigning batch updates both batch and batchId
    await repo.update(s1.copyWith(batch: 'Science Evening', batchId: 'b_sci'), instituteId: instId);
    final s1Updated = await repo.getById('stu_rem_name');
    expect(s1Updated!.batchId, 'b_sci');
    expect(s1Updated.batch, 'Science Evening');
  });
}

